{#
  snap_loan.sql — SCD Type 2 snapshot of the LOAN table
  ────────────────────────────────────────────────────────────────────────────
  Strategy: timestamp, using LAST_FM_DATE (last file maintenance date).
  Keystone updates this column whenever any field on the LOAN record changes,
  including balance movements, delinquency updates, and status changes.

  dbt adds:
    dbt_scd_id      – row-level hash key
    dbt_updated_at  – when this snapshot row was written
    dbt_valid_from  – effective start of this version
    dbt_valid_to    – effective end (NULL for current record)

  Primary consumer: fact_daily_balance (full-refresh backfill path).
  Delinquency bucket columns are carried through so fact_daily_balance
  can decode the worst-case bucket for each day's snapshot version.
#}

{% snapshot snap_loan %}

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
    original_balance,
    interest_rate,
    open_date,
    close_date,
    payment_count_dq_30_to_59,
    payment_count_dq_60_to_89,
    payment_count_dq_90_to_119,
    payment_count_dq_120_and_up,
    last_fm_date

FROM {{ source('keystone', 'loan') }}

{% endsnapshot %}
