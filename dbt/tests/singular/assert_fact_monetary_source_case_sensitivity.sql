{#
  assert_fact_monetary_source_case_sensitivity.sql — Singular test
  ─────────────────────────────────────────────────────────────────────────────
  Guards against the #1 Keystone gotcha: SOURCE is case-sensitive.

    'a' (lowercase) = ACH
    'A' (uppercase) = ATM

  If any row has source_description = 'Unknown (...)', the macro failed to
  decode a source code. This catches new source codes added by Keystone as
  well as case-handling bugs introduced by upstream changes.

  Additionally validates that the set of observed source codes are within
  the expected set, providing an early warning when Keystone introduces
  new channel codes.

  This test PASSES when it returns 0 rows.
#}

WITH source_distribution AS (
    SELECT
        source_code,
        source_description,
        COUNT(*) AS row_count
    FROM {{ ref('fact_monetary') }}
    GROUP BY source_code, source_description
),

violations AS (
    SELECT
        source_code,
        source_description,
        row_count,
        CASE
            WHEN source_description LIKE 'Unknown%'
                THEN 'Unrecognized source_code — update decode_monetary_source macro'
            WHEN source_code = 'A' AND source_description != 'ATM'
                THEN 'Uppercase A should decode to ATM (not ' || source_description || ')'
            WHEN source_code = 'a' AND source_description != 'ACH'
                THEN 'Lowercase a should decode to ACH (not ' || source_description || ')'
        END AS failure_reason
    FROM source_distribution
    WHERE
        source_description LIKE 'Unknown%'
        OR (source_code = 'A' AND source_description != 'ATM')
        OR (source_code = 'a' AND source_description != 'ACH')
)

SELECT * FROM violations
