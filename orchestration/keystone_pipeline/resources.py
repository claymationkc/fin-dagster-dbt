"""
Dagster resources shared across the pipeline.

Aligns with the env var names already used in greenfield/dbt/profiles.yml
so a single .env file covers both dbt and Dagster.
"""

import os
from pathlib import Path

from dagster_airbyte import AirbyteWorkspace
from dagster_dbt import DbtCliResource

# ── Paths ──────────────────────────────────────────────────────────────────────
# __file__ = greenfield/orchestration/keystone_pipeline/resources.py
# parents[2] = greenfield/
DBT_PROJECT_DIR = Path(__file__).parents[2] / "dbt"

# ── Airbyte ────────────────────────────────────────────────────────────────────
# Connects to self-hosted Airbyte (abctl / kind cluster) via the public REST API.
# Requires Airbyte 1.6.0+ OAuth credentials from `abctl local credentials`.

_host = os.environ.get("AIRBYTE_HOST", "localhost")
_port = os.environ.get("AIRBYTE_PORT", "8000")
_scheme = "https" if os.environ.get("AIRBYTE_USE_HTTPS", "false").lower() == "true" else "http"
_base = f"{_scheme}://{_host}:{_port}"

airbyte_workspace = AirbyteWorkspace(
    workspace_id=os.environ["AIRBYTE_WORKSPACE_ID"],
    rest_api_base_url=f"{_base}/api/public/v1",
    configuration_api_base_url=f"{_base}/api/v1",
    client_id=os.environ.get("AIRBYTE_CLIENT_ID"),
    client_secret=os.environ.get("AIRBYTE_CLIENT_SECRET"),
)


def get_resources() -> dict:
    return {
        "airbyte": airbyte_workspace,
        "dbt": DbtCliResource(
            project_dir=str(DBT_PROJECT_DIR),
            # Switch target via env var: DBT_TARGET=dev for local DuckDB,
            # DBT_TARGET=prod (default) for Snowflake.
            target=os.environ.get("DBT_TARGET", "prod"),
        ),
    }
