{#
  dim_share_type.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  Deposit product type lookup (~50 rows in production).
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    sh_type_serial,
    sh_type_description,
    sh_type_status_code,
    sh_type_status,
    sh_type_code,
    sh_type_category_code,
    sh_type_category,
    last_fm_date

FROM {{ ref('stg_keystone__sh_type') }}
