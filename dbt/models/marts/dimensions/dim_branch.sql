{#
  dim_branch.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  ~20 rows. Branches rarely open/close so full refresh is appropriate.
  Airbyte syncs this with full_refresh_overwrite.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    branch_serial,
    branch_description,
    branch_status_code,
    branch_status,
    last_fm_date

FROM {{ ref('stg_keystone__branch') }}
