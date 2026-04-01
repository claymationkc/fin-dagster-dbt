{#
  dim_account_close_reason.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  ~45 rows. Account close reason lookup for IDL-25-23 bar chart.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    close_reason_serial,
    close_reason_description,
    close_reason_status_code,
    close_reason_status,
    close_reason_code,
    last_fm_date

FROM {{ ref('stg_keystone__account_close_reason') }}
