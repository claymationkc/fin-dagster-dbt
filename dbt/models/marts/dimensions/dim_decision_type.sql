{#
  dim_decision_type.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  Decision type lookup (~17 rows in production). Airbyte full-refresh sync.
  decision_type_category_code identifies whether the type is an approval, denial,
  counter-offer, etc. — use this for grouped reporting rather than free-text description.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    decision_type_serial,
    decision_type_description,
    decision_type_status_code,
    decision_type_status,
    decision_type_category_code,
    last_fm_date

FROM {{ ref('stg_keystone__decision_type') }}
