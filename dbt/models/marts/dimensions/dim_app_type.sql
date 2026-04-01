{#
  dim_app_type.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  Application type lookup (~16 rows in production). Airbyte full-refresh sync.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    app_type_serial,
    app_type_description,
    app_type_status_code,
    app_type_status,
    app_type_category_code,
    last_fm_date

FROM {{ ref('stg_keystone__app_type') }}
