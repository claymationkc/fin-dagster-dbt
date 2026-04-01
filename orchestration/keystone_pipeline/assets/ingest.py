"""
Dagster asset: DB2 → Snowflake RAW ingestion via Airbyte.

build_airbyte_assets_definitions connects to the Airbyte API at code-location
load time, discovers all enabled connections in the workspace, and generates
one Dagster asset per stream.

Each stream asset is keyed AssetKey(["keystone", "<stream_name>"]) via
_KeystoneTranslator, which matches dbt's source('keystone', '<table>')
declarations in sources.yml — wiring automatic upstream deps in the Dagster
asset graph without any manual configuration.

Stream names are lowercased automatically to match dbt source table names
(DB2 → Airbyte often produces uppercase stream names).

Only the connection named by AIRBYTE_CONNECTION_NAME is included; all other
connections (e.g. a DuckDB dev connection) are excluded so they don't pollute
the asset graph.  Set AIRBYTE_CONNECTION_NAME to the exact name shown in the
Airbyte UI for the DB2 → Snowflake connection.

Environment variables required at runtime:
  AIRBYTE_HOST              hostname or IP of the self-hosted Airbyte server
  AIRBYTE_PORT              Airbyte API port (default: 8000)
  AIRBYTE_WORKSPACE_ID      from Airbyte UI URL or abctl local credentials
  AIRBYTE_CLIENT_ID         from abctl local credentials
  AIRBYTE_CLIENT_SECRET     from abctl local credentials
  AIRBYTE_CONNECTION_NAME   name of the DB2→Snowflake connection in Airbyte UI
"""

import os

from dagster import AssetKey, AssetSpec
from dagster_airbyte import DagsterAirbyteTranslator, build_airbyte_assets_definitions
from dagster_airbyte.translator import AirbyteConnection, AirbyteConnectionTableProps

from ..resources import airbyte_workspace

_CONNECTION_NAME = os.environ.get("AIRBYTE_CONNECTION_NAME", "")


def _only_snowflake_connection(connection: AirbyteConnection) -> bool:
    """Exclude connections not matching AIRBYTE_CONNECTION_NAME (e.g. DuckDB dev connections)."""
    if not _CONNECTION_NAME:
        return True  # no filter configured — include all (not recommended)
    return connection.name == _CONNECTION_NAME


class _KeystoneTranslator(DagsterAirbyteTranslator):
    """
    - Prefixes every stream key with 'keystone' → AssetKey(["keystone", "<table>"])
    - Lowercases stream names so they match dbt source table names
    - Labels assets with group_name="ingest"
    """

    def get_asset_spec(self, props: AirbyteConnectionTableProps) -> AssetSpec:
        spec = super().get_asset_spec(props)
        lowercased_name = props.stream_name.lower()
        return spec.replace_attributes(
            key=AssetKey(["keystone", lowercased_name]),
            group_name="ingest",
        )


# ── Airbyte assets ─────────────────────────────────────────────────────────────
#
# Dagster calls the Airbyte API here at code-location load time to discover
# connections in the workspace and generate one asset per stream.
# Airbyte must be reachable when Dagster starts.
# In local dev without Airbyte running, comment this out and use dbt directly.

airbyte_assets = build_airbyte_assets_definitions(
    workspace=airbyte_workspace,
    connection_selector_fn=_only_snowflake_connection,
    dagster_airbyte_translator=_KeystoneTranslator(),
)


# ── dlt alternative (commented out) ───────────────────────────────────────────
#
# Swap back to dlt by uncommenting this block and commenting the Airbyte block
# above.  Also update resources.py and pyproject.toml accordingly.
#
# import os
# import dlt
# from dlt.sources.sql_database import sql_table
# from dagster import AssetExecutionContext, AssetKey, AssetOut, Output, multi_asset
#
# INCREMENTAL_TABLES = [
#     "person", "account", "ac_person_link", "share", "loan", "transaction",
#     "monetary", "app", "applicant", "loan_request", "decision",
#     "adverse_action_reason", "credit_pull", "sh_ytd", "fm_action", "fm_field",
# ]
# FULL_REFRESH_TABLES = [
#     "person_type", "sh_type", "ln_type", "branch", "user", "app_type",
#     "decision_type", "adverse_action_reason_type", "account_close_reason",
#     "app_channel", "ln_life_insurance", "ln_disability_insurance",
# ]
# ALL_TABLES = INCREMENTAL_TABLES + FULL_REFRESH_TABLES
#
# def _snowflake_credentials():
#     return {
#         "account":   os.environ["SNOWFLAKE_ACCOUNT"],
#         "username":  os.environ["SNOWFLAKE_USER"],
#         "password":  os.environ["SNOWFLAKE_PASSWORD"],
#         "database":  os.environ.get("SNOWFLAKE_DATABASE", "KEYSTONE_DWH"),
#         "warehouse": os.environ.get("SNOWFLAKE_WAREHOUSE", "AIRBYTE_WH"),
#         "role":      os.environ.get("SNOWFLAKE_ROLE", "DBT_ROLE"),
#     }
#
# def _build_pipeline():
#     return dlt.pipeline(
#         pipeline_name="keystone_ingest",
#         destination=dlt.destinations.snowflake(credentials=_snowflake_credentials()),
#         dataset_name="raw",
#     )
#
# def _build_source():
#     db2_conn   = os.environ["DB2_CONNECTION_STRING"]
#     db2_schema = os.environ.get("DB2_SCHEMA", "KEYSTONE")
#     resources  = []
#     for table_name in INCREMENTAL_TABLES:
#         r = sql_table(
#             credentials=db2_conn, table=table_name.upper(), schema=db2_schema,
#             incremental=dlt.sources.incremental("LAST_FM_DATE"),
#             write_disposition="merge", primary_key="SERIAL",
#         )
#         r.name = table_name
#         resources.append(r)
#     for table_name in FULL_REFRESH_TABLES:
#         r = sql_table(
#             credentials=db2_conn, table=table_name.upper(), schema=db2_schema,
#             write_disposition="replace",
#         )
#         r.name = table_name
#         resources.append(r)
#     return resources
#
# @multi_asset(
#     outs={
#         table: AssetOut(key=AssetKey(["keystone", table]), group_name="ingest", is_required=False)
#         for table in ALL_TABLES
#     },
#     name="keystone_ingest",
#     compute_kind="dlt",
# )
# def keystone_ingest(context: AssetExecutionContext):
#     load_info = _build_pipeline().run(_build_source())
#     context.log.info(str(load_info))
#     for table_name in ALL_TABLES:
#         yield Output(value=None, output_name=table_name)


# ── Custom key fn example (if Airbyte stream names are uppercase) ──────────────
#
# from dagster import AssetKey
#
# def _lowercase_key_fn(connection, stream_name):
#     return AssetKey(["keystone", stream_name.lower()])
#
# airbyte_assets = load_assets_from_airbyte_instance(
#     airbyte_resource,
#     connection_to_asset_key_fn=_lowercase_key_fn,
#     group_name="ingest",
# )
