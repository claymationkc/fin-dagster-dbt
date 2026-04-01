{#
  assert_monetary_access_key_coverage.sql — Singular test
  ─────────────────────────────────────────────────────────────────────────────
  Validates that every posted MONETARY record's target_access_key resolves to
  a known SHARE or LOAN record via the STORED_ACCESS_KEY join.

  Unresolvable access keys are a critical data quality signal:
    - Could indicate a Keystone delete/archive that wasn't replicated
    - Could indicate a DB2 schema mismatch on STORED_ACCESS_KEY
    - Documented as the #1 gotcha in fact_monetary design

  This test PASSES when it returns 0 rows.
  A warning-level version is in _facts__models.yml on is_unresolvable_access_key.
#}

WITH posted_monetary AS (
    SELECT
        mon.monetary_serial,
        mon.transaction_serial,
        mon.target_access_key,
        mon.target_category_code
    FROM {{ ref('stg_keystone__monetary') }} mon
    INNER JOIN {{ ref('stg_keystone__transaction') }} txn
        ON txn.transaction_serial = mon.transaction_serial
    WHERE txn.is_posted = TRUE
),

share_keys AS (
    SELECT stored_access_key FROM {{ ref('stg_keystone__share') }}
),

loan_keys AS (
    SELECT stored_access_key FROM {{ ref('stg_keystone__loan') }}
),

unresolvable AS (
    SELECT
        m.monetary_serial,
        m.transaction_serial,
        m.target_access_key,
        m.target_category_code,
        'STORED_ACCESS_KEY does not resolve to SHARE or LOAN' AS failure_reason
    FROM posted_monetary m
    WHERE
        -- For Share targets: access key must be in SHARE
        (m.target_category_code = 'S' AND m.target_access_key NOT IN (SELECT stored_access_key FROM share_keys))
        OR
        -- For Loan targets: access key must be in LOAN
        (m.target_category_code = 'L' AND m.target_access_key NOT IN (SELECT stored_access_key FROM loan_keys))
        OR
        -- Target category must be S or L — any other value is unexpected
        m.target_category_code NOT IN ('S', 'L')
)

SELECT * FROM unresolvable
