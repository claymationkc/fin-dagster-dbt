{#
  fact_daily_balance.sql — Daily balance snapshot fact
  ────────────────────────────────────────────────────────────────────────────
  Grain: one row per (product_type_code, product_serial, balance_date).

  Covers both shares (product_type_code = 'S') and loans ('L') in one table.
  Loan-specific columns (interest_rate, delinquency_bucket) are NULL for shares.

  Closed product behavior:
    A product appears for every day it was open, including its closing day.
    Subsequent days after close are excluded — no accumulating $0 rows.
    Condition: close_date IS NULL OR balance_date <= close_date

  Materialization: incremental with two branches:

    Full refresh (--full-refresh):
      Joins snap_share / snap_loan to the dim_date spine.
      For each day, finds the snapshot version active on that day and uses
      its balance. This reconstructs historical daily balances from the
      beginning of the snapshot history.

    Incremental (daily):
      Reads current balances directly from stg_keystone__share/loan and
      stamps them with CURRENT_DATE. Faster than re-joining snapshots daily.
      unique_key ensures idempotency — running twice on the same day upserts
      rather than duplicating.

  FK relationships:
    balance_date   → dim_date.date_key
    person_serial  -> dim_person.person_serial
#}

-- depends_on: {{ ref('stg_keystone__share') }}
-- depends_on: {{ ref('stg_keystone__loan') }}

{{
    config(
        materialized     = 'incremental',
        unique_key       = ['product_type_code', 'product_serial', 'balance_date'],
        on_schema_change = 'fail',
        cluster_by       = ['balance_date'],
    )
}}

{% if is_incremental() %}

-- ── Incremental path: today's snapshot from current staging ───────────────
WITH share_today AS (
    SELECT
        CURRENT_DATE                            AS balance_date,
        'S'                                     AS product_type_code,
        s.share_serial                          AS product_serial,
        s.share_id                              AS product_id,
        s.account_serial,
        a.primary_person_serial                 AS person_serial,
        s.sh_type_serial                        AS product_type_serial,
        sht.sh_type_description                 AS product_type_description,
        s.balance,
        s.open_date,
        s.close_date,
        s.is_closed,
        CAST(NULL AS DECIMAL)                   AS interest_rate,
        CAST(NULL AS VARCHAR)                   AS delinquency_bucket
    FROM {{ ref('stg_keystone__share') }} s
    JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial = s.account_serial
    LEFT JOIN {{ ref('stg_keystone__sh_type') }} sht
        ON sht.sh_type_serial = s.sh_type_serial
    WHERE s.is_closed = FALSE
       OR s.close_date = CURRENT_DATE
),

loan_today AS (
    SELECT
        CURRENT_DATE                            AS balance_date,
        'L'                                     AS product_type_code,
        l.loan_serial                           AS product_serial,
        l.loan_id                               AS product_id,
        l.account_serial,
        a.primary_person_serial                 AS person_serial,
        l.ln_type_serial                        AS product_type_serial,
        lnt.ln_type_description                 AS product_type_description,
        l.balance,
        l.open_date,
        l.close_date,
        l.is_closed,
        l.interest_rate,
        l.delinquency_bucket
    FROM {{ ref('stg_keystone__loan') }} l
    JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial = l.account_serial
    LEFT JOIN {{ ref('stg_keystone__ln_type') }} lnt
        ON lnt.ln_type_serial = l.ln_type_serial
    WHERE l.is_closed = FALSE
       OR l.close_date = CURRENT_DATE
)

SELECT * FROM share_today
UNION ALL
SELECT * FROM loan_today

{% else %}

-- ── Full refresh path: reconstruct daily history from snapshots ────────────
WITH date_spine AS (
    SELECT date_key
    FROM {{ ref('dim_date') }}
    WHERE date_key <= CURRENT_DATE
),

share_daily AS (
    SELECT
        d.date_key                              AS balance_date,
        'S'                                     AS product_type_code,
        ss.serial                               AS product_serial,
        ss.id                                   AS product_id,
        ss.parent_serial                        AS account_serial,
        a.primary_person_serial                 AS person_serial,
        ss.type_serial                          AS product_type_serial,
        sht.sh_type_description                 AS product_type_description,
        ss.balance,
        ss.open_date,
        ss.close_date,
        (ss.close_date IS NOT NULL)             AS is_closed,
        CAST(NULL AS DECIMAL)                   AS interest_rate,
        CAST(NULL AS VARCHAR)                   AS delinquency_bucket
    FROM date_spine d
    -- Join to the snapshot version that was active on this day
    JOIN {{ ref('snap_share') }} ss
        ON d.date_key >= CAST(ss.dbt_valid_from AS DATE)
        AND (ss.dbt_valid_to IS NULL OR d.date_key < CAST(ss.dbt_valid_to AS DATE))
    JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial = ss.parent_serial
    LEFT JOIN {{ ref('stg_keystone__sh_type') }} sht
        ON sht.sh_type_serial = ss.type_serial
    -- Exclude days after the share closed
    WHERE ss.close_date IS NULL
       OR d.date_key <= ss.close_date
),

loan_daily AS (
    SELECT
        d.date_key                              AS balance_date,
        'L'                                     AS product_type_code,
        sl.serial                               AS product_serial,
        sl.id                                   AS product_id,
        sl.parent_serial                        AS account_serial,
        a.primary_person_serial                 AS person_serial,
        sl.type_serial                          AS product_type_serial,
        lnt.ln_type_description                 AS product_type_description,
        sl.balance,
        sl.open_date,
        sl.close_date,
        (sl.close_date IS NOT NULL)             AS is_closed,
        sl.interest_rate,
        {{ decode_delinquency_bucket(
            'sl.payment_count_dq_30_to_59',
            'sl.payment_count_dq_60_to_89',
            'sl.payment_count_dq_90_to_119',
            'sl.payment_count_dq_120_and_up'
        ) }}                                    AS delinquency_bucket
    FROM date_spine d
    -- Join to the snapshot version that was active on this day
    JOIN {{ ref('snap_loan') }} sl
        ON d.date_key >= CAST(sl.dbt_valid_from AS DATE)
        AND (sl.dbt_valid_to IS NULL OR d.date_key < CAST(sl.dbt_valid_to AS DATE))
    JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial = sl.parent_serial
    LEFT JOIN {{ ref('stg_keystone__ln_type') }} lnt
        ON lnt.ln_type_serial = sl.type_serial
    -- Exclude days after the loan closed
    WHERE sl.close_date IS NULL
       OR d.date_key <= sl.close_date
)

SELECT * FROM share_daily
UNION ALL
SELECT * FROM loan_daily

{% endif %}
