"""
Keystone pipeline — Dagster Definitions entry point.

Asset lineage:
  DB2 (Keystone)
    └─ Airbyte sync  [group: ingest]
         └─ stg_keystone__*  [dbt views]
              └─ int_*  [dbt ephemeral]
                   ├─ dim_*  [dbt tables]
                   ├─ fact_*  [dbt incremental]
                   └─ rpt_*  [dbt tables]
"""

from dagster import Definitions

from .assets.ingest import airbyte_assets
from .assets.transform import keystone_dbt_assets
from .jobs import full_pipeline_job, ingest_job, transform_job
from .resources import get_resources
from .schedules import evening_schedule, morning_schedule

defs = Definitions(
    # airbyte_assets is a list; keystone_dbt_assets is a single asset definition
    assets=[*airbyte_assets, keystone_dbt_assets],
    jobs=[ingest_job, transform_job, full_pipeline_job],
    schedules=[morning_schedule, evening_schedule],
    resources=get_resources(),
)
