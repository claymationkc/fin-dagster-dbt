{#
  dim_adverse_action_reason_type.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  Adverse action reason type lookup (~38 rows in production). Airbyte full-refresh sync.
  hmda_denial_reason_code maps to HMDA Form denial reason codes for regulatory reporting.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    adverse_action_reason_type_serial,
    adverse_action_reason_description,
    adverse_action_reason_status_code,
    adverse_action_reason_status,
    hmda_denial_reason_code,
    last_fm_date

FROM {{ ref('stg_keystone__adverse_action_reason_type') }}
