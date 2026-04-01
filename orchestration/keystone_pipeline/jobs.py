"""
Dagster job definitions.

  ingest_job          — trigger all Airbyte syncs (DB2 → Snowflake RAW)
  transform_job       — run dbt build (assumes RAW is already fresh)
  full_pipeline_job   — ingest then transform; Dagster orders by asset deps
"""

from dagster import AssetSelection, define_asset_job

# ── Jobs ───────────────────────────────────────────────────────────────────────

ingest_job = define_asset_job(
    name="ingest_job",
    selection=AssetSelection.groups("ingest"),
    description="Trigger all Airbyte connections to sync Keystone DB2 tables into Snowflake RAW.",
)

transform_job = define_asset_job(
    name="transform_job",
    selection=AssetSelection.all() - AssetSelection.groups("ingest"),
    description="Run dbt build: staging → intermediate → dimensions → facts → reporting.",
)

full_pipeline_job = define_asset_job(
    name="full_pipeline_job",
    selection=AssetSelection.all(),
    description=(
        "Full pipeline: Airbyte sync from DB2, then dbt build. "
        "Dagster respects asset dependencies to run ingest before transform."
    ),
)
