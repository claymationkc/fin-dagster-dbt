"""
Dagster asset: dbt transformation layer (RAW → staging → marts → reporting).

dagster-dbt parses the dbt manifest and creates one Dagster asset per model.
Source dependencies declared in sources.yml (source('keystone', '<table>'))
are automatically resolved to the upstream keystone_ingest assets, giving
complete lineage: DB2 → raw → stg_* → dim_* / fact_* → rpt_*.

Prerequisite: run `dbt parse` (or `dbt compile`) inside greenfield/dbt/ at
least once to generate target/manifest.json before starting Dagster.
In development, DbtProject(prepare_project_cli_args=["parse"]) handles this automatically.
"""

from pathlib import Path

from dagster import AssetExecutionContext
from dagster_dbt import DbtCliResource, DbtProject, dbt_assets

# ── Paths ──────────────────────────────────────────────────────────────────────
# __file__ = greenfield/orchestration/keystone_pipeline/assets/transform.py
# parents[3] = greenfield/
DBT_PROJECT_DIR = Path(__file__).parents[3] / "dbt"

# DbtProject handles manifest path resolution and can auto-run `dbt parse`
# in development so you don't have to do it manually.
dbt_project = DbtProject(
    project_dir=DBT_PROJECT_DIR,
    prepare_project_cli_args=["parse"],
)


# ── dbt asset ──────────────────────────────────────────────────────────────────

@dbt_assets(
    manifest=dbt_project.manifest_path,
    project=dbt_project,
)
def keystone_dbt_assets(context: AssetExecutionContext, dbt: DbtCliResource):
    """
    Runs `dbt build` — executes models, snapshots, seeds, and tests in
    dependency order.  Each dbt model surfaces as a separate Dagster asset
    so you can see per-model run history, freshness, and lineage in the UI.
    """
    yield from dbt.cli(["build"], context=context).stream()
