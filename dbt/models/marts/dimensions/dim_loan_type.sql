{#
  dim_loan_type.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  Loan product type lookup (~100 rows in production).
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    ln_type_serial,
    ln_type_description,
    ln_type_status_code,
    ln_type_status,
    ln_type_code,
    ln_type_category_code,
    ln_type_category,
    last_fm_date

FROM {{ ref('stg_keystone__ln_type') }}
