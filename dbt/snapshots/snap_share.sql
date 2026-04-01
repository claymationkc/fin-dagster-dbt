{#
  snap_share.sql — SCD Type 2 snapshot of the SHARE table
  ────────────────────────────────────────────────────────────────────────────
  Strategy: timestamp, using LAST_FM_DATE (last file maintenance date).
  Keystone updates this column whenever any field on the SHARE record changes,
  including balance movements.

  dbt adds:
    dbt_scd_id      – row-level hash key
    dbt_updated_at  – when this snapshot row was written
    dbt_valid_from  – effective start of this version
    dbt_valid_to    – effective end (NULL for current record)

  Primary consumer: fact_daily_balance (full-refresh backfill path).
  The date spine + snapshot join reconstructs a daily balance for each
  share for every day it was open.
#}

{% snapshot snap_share %}

{{
    config(
        target_schema  = 'snapshots',
        unique_key     = 'serial',
        strategy       = 'timestamp',
        updated_at     = 'last_fm_date',
        invalidate_hard_deletes = true,
    )
}}

SELECT
    serial,
    parent_serial,
    type_serial,
    id,
    balance,
    open_date,
    close_date,
    last_fm_date

FROM {{ source('keystone', 'share') }}

{% endsnapshot %}
