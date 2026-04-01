{#
  snap_person.sql — SCD Type 2 snapshot of the PERSON table
  ────────────────────────────────────────────────────────────────────────────
  Strategy: timestamp, using LAST_FM_DATE (last file maintenance date).
  Keystone updates this column whenever any field on the PERSON record changes.

  The snapshot captures a new row whenever LAST_FM_DATE advances.
  dbt adds:
    dbt_scd_id      – row-level hash key
    dbt_updated_at  – when this snapshot row was written
    dbt_valid_from  – effective start of this version (= LAST_FM_DATE at capture)
    dbt_valid_to    – effective end (NULL for current record)

  dim_member reads ONLY current records (dbt_valid_to IS NULL).
  Historical queries JOIN on dbt_valid_from / dbt_valid_to to point-in-time
  the member dimension.

  Local DuckDB SCD2 test workflow:
    1. dbt seed                           — load initial person.csv
    2. dbt snapshot                       — captures initial state
    3. Manually edit person.csv (bump Jane Doe's LAST_FM_DATE, change a field)
    4. dbt seed --full-refresh            — reload modified data
    5. dbt snapshot                       — captures the change → 2 rows for Jane
    6. dbt test --select snap_person      — verifies SCD2 integrity rules
#}

{% snapshot snap_person %}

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
    first_name,
    last_name,
    gender,
    marital_status,
    citizenship_status,
    tin_type,
    category,
    marketing_opt_out,
    esign_consent,
    type_serial,
    close_date,
    last_fm_date

FROM {{ source('keystone', 'person') }}

{% endsnapshot %}
