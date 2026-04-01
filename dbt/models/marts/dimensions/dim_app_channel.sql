{#
  dim_app_channel.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  ~5 rows. Application channel lookup for IDL-25-25 consumer lending dashboard.
#}

{{
    config(
        materialized = 'table',
    )
}}

SELECT
    app_channel_serial,
    channel_description,
    channel_status_code,
    channel_status,
    is_indirect_code,
    is_indirect,
    last_fm_date

FROM {{ ref('stg_keystone__app_channel') }}
