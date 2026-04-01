{#
  assert_fact_monetary_incremental_completeness.sql — Singular test
  ─────────────────────────────────────────────────────────────────────────────
  Validates that incremental loads are not silently dropping rows.

  Checks:
    1. No monetary_serials present in staging (posted transactions only) are
       missing from the fact table. This catches filter bugs in the incremental
       WHERE clause.
    2. The total_amount computation is consistent between staging and fact
       (catches truncation/rounding bugs introduced by casting).
    3. No duplicate monetary_serial rows in the fact table (unique_key integrity).

  This test PASSES when it returns 0 rows.
  Run after a full --full-refresh to establish baseline, then run incrementally
  to confirm new periods are captured.
#}

WITH staged_posted AS (
    -- All posted monetary records from staging (ground truth)
    SELECT
        m.monetary_serial,
        m.total_amount AS staged_total_amount
    FROM {{ ref('stg_keystone__monetary') }} m
    INNER JOIN {{ ref('stg_keystone__transaction') }} t
        ON t.transaction_serial = m.transaction_serial
    WHERE t.is_posted = TRUE
),

fact_rows AS (
    SELECT
        monetary_serial,
        total_amount AS fact_total_amount,
        COUNT(*) OVER (PARTITION BY monetary_serial) AS dup_count
    FROM {{ ref('fact_monetary') }}
),

-- Check 1: Any staged row not in fact
missing_from_fact AS (
    SELECT
        s.monetary_serial,
        'Missing from fact_monetary after incremental load' AS failure_reason
    FROM staged_posted s
    LEFT JOIN fact_rows f ON f.monetary_serial = s.monetary_serial
    WHERE f.monetary_serial IS NULL
),

-- Check 2: Amount mismatch between staging and fact
amount_mismatch AS (
    SELECT
        s.monetary_serial,
        'total_amount mismatch between staging and fact: staged='
            || CAST(s.staged_total_amount AS VARCHAR)
            || ' fact='
            || CAST(f.fact_total_amount AS VARCHAR) AS failure_reason
    FROM staged_posted s
    INNER JOIN fact_rows f ON f.monetary_serial = s.monetary_serial
    WHERE ABS(s.staged_total_amount - f.fact_total_amount) > 0.001
),

-- Check 3: Duplicate monetary_serial in fact
duplicates AS (
    SELECT
        monetary_serial,
        'Duplicate monetary_serial in fact_monetary (unique_key violation)' AS failure_reason
    FROM fact_rows
    WHERE dup_count > 1
),

all_failures AS (
    SELECT monetary_serial, failure_reason FROM missing_from_fact
    UNION ALL
    SELECT monetary_serial, failure_reason FROM amount_mismatch
    UNION ALL
    SELECT monetary_serial, failure_reason FROM duplicates
)

SELECT * FROM all_failures
