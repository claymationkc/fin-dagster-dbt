# Keystone Pipeline — Runbook

Dagster orchestrates two steps:

1. **Ingest** — Dagster triggers Airbyte to sync Keystone tables from DB2 into Snowflake `RAW`, then waits for completion
2. **Transform** — Dagster runs `dbt build` on Snowflake (staging → dimensions → facts → reporting)

Schedules run the full pipeline at **5 AM and 5 PM UTC** daily.
Airbyte connection schedules must be set to **Manual** — Dagster owns the schedule.

---

## Prerequisites

- Python 3.10+
- [abctl](https://github.com/airbytehq/abctl) — Airbyte's local CLI
- Docker (or Colima on macOS)
- A Snowflake account with the `KEYSTONE_DWH` database and `DBT_ROLE` provisioned

---

## Environment Variables

Create a `.env` file in `greenfield/orchestration/` (never commit it):

```bash
# Airbyte API — local dev defaults shown
AIRBYTE_HOST=localhost
AIRBYTE_PORT=8000
AIRBYTE_USE_HTTPS=false
AIRBYTE_WORKSPACE_ID=<from Airbyte UI URL or abctl local credentials>
AIRBYTE_CLIENT_ID=<from abctl local credentials>
AIRBYTE_CLIENT_SECRET=<from abctl local credentials>
AIRBYTE_CONNECTION_NAME=<exact connection name shown in Airbyte UI — filters out DuckDB/dev connections>

# Snowflake — matches greenfield/dbt/profiles.yml
SNOWFLAKE_ACCOUNT=your-account.snowflakecomputing.com
SNOWFLAKE_USER=your_user
SNOWFLAKE_PASSWORD=your_password
SNOWFLAKE_DATABASE=KEYSTONE_DWH
SNOWFLAKE_WAREHOUSE=AIRBYTE_WH
SNOWFLAKE_ROLE=DBT_ROLE

# dbt target: "prod" for Snowflake, "dev" for local DuckDB
DBT_TARGET=prod
```

---

## Running Locally

**Order matters.** Airbyte must be running before Dagster starts, because
`load_assets_from_airbyte_instance` calls the Airbyte API at startup to
discover connections and build the asset graph.

### 1. Start Airbyte with abctl

```bash
# First time — installs Airbyte into a local kind cluster
abctl local install

# Subsequent runs
abctl local up
```

Airbyte UI will be available at [http://localhost:8000](http://localhost:8000).
Credentials are printed on first install — save them.

```bash
# Check status
abctl local status

# Stop when done
abctl local down
```

> Your Airbyte connections (DB2 source → Snowflake destination) must already
> exist. Dagster discovers and triggers existing connections — it does not
> create them. Set each connection's schedule to **Manual** in the Airbyte UI.

### 2. Install Dagster dependencies

```bash
cd greenfield/orchestration
python -m venv .venv
source .venv/bin/activate
pip install -e .
```

### 3. Generate the dbt manifest

dagster-dbt reads `target/manifest.json` to build the asset graph from your
dbt models. `DbtProject(prepare_if_dev=True)` handles this automatically, but
you can also run it manually:

```bash
cd ../dbt
dbt deps       # first time only
dbt parse      # writes target/manifest.json
cd ../orchestration
```

### 4. Load environment variables

```bash
export $(cat .env | xargs)
```

Or use [direnv](https://direnv.net/) — place the exports in `.envrc` at the
repo root and run `direnv allow`.

### 5. Start Dagster

```bash
dagster dev
```

Opens at [http://localhost:3000](http://localhost:3000).

From the UI you can:
- View the full asset lineage graph (Airbyte → raw → stg → dim/fact → rpt)
- Manually trigger any job via **Materialize**
- Inspect per-asset run history and logs
- Enable/disable schedules

### Running jobs from the CLI (no UI)

```bash
# Full pipeline (Airbyte sync + dbt build)
dagster job execute -m keystone_pipeline -j full_pipeline_job

# Airbyte sync only
dagster job execute -m keystone_pipeline -j ingest_job

# dbt build only (assumes RAW is already fresh)
dagster job execute -m keystone_pipeline -j transform_job
```

### Iterating on dbt models locally (no Airbyte needed)

If you're only working on dbt models and don't need to run syncs, you can
bypass Dagster and use the dbt CLI directly against DuckDB:

```bash
export DBT_TARGET=dev
cd ../dbt
dbt build      # runs against local keystone_dev.duckdb using seed data
```

---

## Running in Production

### Recommended setup: single `r6i.xlarge` EC2

Airbyte and Dagster run on the same instance. The `r6i.xlarge` (4 vCPU, 32 GB)
comfortably fits both services — Airbyte idles at ~2-3 GB RAM, Dagster at ~500 MB,
leaving headroom for connector pods during active syncs.

After the initial full loads complete, downsize to `r6i.large` (2 vCPU, 16 GB)
if cost is a concern.

### 1. Provision the server and install Airbyte

```bash
# On the EC2 instance (Ubuntu 22.04)
sudo apt-get update
sudo apt-get install -y python3.11 python3.11-venv git docker.io
sudo usermod -aG docker $USER

# Install abctl
curl -LsfS https://get.airbyte.com | bash

# Install Airbyte (first time)
abctl local install --port 8000

# Subsequent starts
abctl local up
```

Configure your DB2 source and Snowflake destination in the Airbyte UI, create
the connections, and set each connection's schedule to **Manual**.

### 2. Install Dagster

```bash
git clone <repo-url> /opt/datalake
cd /opt/datalake/greenfield/orchestration

python3.11 -m venv .venv
source .venv/bin/activate
pip install -e .
```

### 3. Configure environment

```bash
sudo mkdir -p /etc/dagster
sudo tee /etc/dagster/.env <<EOF
AIRBYTE_HOST=localhost
AIRBYTE_PORT=8000
AIRBYTE_USE_HTTPS=false
SNOWFLAKE_ACCOUNT=...
SNOWFLAKE_USER=...
SNOWFLAKE_PASSWORD=...
SNOWFLAKE_DATABASE=KEYSTONE_DWH
SNOWFLAKE_WAREHOUSE=AIRBYTE_WH
SNOWFLAKE_ROLE=DBT_ROLE
DBT_TARGET=prod
EOF
sudo chmod 600 /etc/dagster/.env
```

### 4. Generate the manifest on deploy

```bash
source /opt/datalake/greenfield/orchestration/.venv/bin/activate
cd /opt/datalake/greenfield/dbt
dbt deps
dbt parse
```

### 5. Run Dagster as systemd services

Dagster requires two long-running processes: the **webserver** (UI) and the
**daemon** (fires schedules, polls Airbyte sync status).

**`/etc/systemd/system/dagster-webserver.service`**

```ini
[Unit]
Description=Dagster Webserver
After=network.target

[Service]
User=ubuntu
WorkingDirectory=/opt/datalake/greenfield/orchestration
EnvironmentFile=/etc/dagster/.env
ExecStart=/opt/datalake/greenfield/orchestration/.venv/bin/dagster-webserver \
    -h 0.0.0.0 -p 3000
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

**`/etc/systemd/system/dagster-daemon.service`**

```ini
[Unit]
Description=Dagster Daemon (schedules + run monitoring)
After=network.target

[Service]
User=ubuntu
WorkingDirectory=/opt/datalake/greenfield/orchestration
EnvironmentFile=/etc/dagster/.env
ExecStart=/opt/datalake/greenfield/orchestration/.venv/bin/dagster-daemon run
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable dagster-webserver dagster-daemon
sudo systemctl start  dagster-webserver dagster-daemon

# Verify
sudo systemctl status dagster-webserver
sudo systemctl status dagster-daemon
```

The UI is at `http://<ec2-ip>:3000`. Restrict access via security group to
your IP or put it behind an ALB with authentication.

### 6. Enable schedules

Schedules are paused by default on first deploy:

1. Open the Dagster UI → **Automation** → **Schedules**
2. Toggle on `keystone_pipeline_morning` and `keystone_pipeline_evening`

### 7. Deploying code changes

```bash
cd /opt/datalake && git pull

# Regenerate manifest if any dbt models changed
source greenfield/orchestration/.venv/bin/activate
cd greenfield/dbt && dbt parse

# Restart Dagster to pick up Python changes
sudo systemctl restart dagster-webserver dagster-daemon
```

Airbyte does **not** need to be restarted for code changes — only Dagster.

---

## Jobs Reference

| Job | What it runs | When to use |
|---|---|---|
| `full_pipeline_job` | Airbyte sync → dbt build | Normal scheduled run |
| `ingest_job` | Airbyte sync only | Re-sync tables without rebuilding models |
| `transform_job` | dbt build only | Re-run models after a code change |

---

## Troubleshooting

**Dagster fails to start — Airbyte API unreachable**
`load_assets_from_airbyte_instance` calls the Airbyte API at startup. Airbyte
must be running before Dagster. Run `abctl local status` to confirm.

**`target/manifest.json` not found**
Run `dbt parse` inside `greenfield/dbt/` and restart Dagster.

**Airbyte sync triggered but no data arrives in Snowflake**
Check the sync logs in the Airbyte UI (Connections → select connection → Sync History).
Common causes: Snowflake warehouse suspended, credentials rotated, DB2 host unreachable.

**dbt test failures**
Check the `TEST_FAILURES` schema in Snowflake — dbt writes failing rows
there (`+store_failures: true` in `dbt_project.yml`).

**Schedules not firing**
The `dagster-daemon` process must be running:
```bash
sudo systemctl status dagster-daemon
journalctl -u dagster-daemon -n 50
```
