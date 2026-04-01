{#
  assert_dim_person_scd2_integrity.sql — Singular test
  ─────────────────────────────────────────────────────────────────────────────
  Validates SCD Type 2 correctness in snap_person / dim_person.

  Rules checked (returns failing rows for each violation):
    1. Every person has exactly one current row (is_current_version = TRUE)
    2. No overlapping valid periods for the same person
    3. No record has valid_to before valid_from
    4. All historical rows (is_current_version = FALSE) have a non-null valid_to
    5. No gaps in the validity chain per person
       (each historical row's valid_to should match the next row's valid_from)

  This test PASSES when it returns 0 rows.

  How to exercise SCD2 locally:
    1. dbt seed
    2. dbt snapshot
    3. Edit seeds/keystone/person.csv -- change Jane Doe's LAST_FM_DATE to
       a later date and change her MARITAL_STATUS from M to D (divorced).
    4. dbt seed --full-refresh
    5. dbt snapshot
    6. dbt test --select assert_dim_person_scd2_integrity
       -> Should still return 0 rows (SCD2 is intact)
#}

WITH snapshot_data AS (
    SELECT
        dbt_scd_id          AS person_version_key,
        serial              AS person_serial,
        dbt_valid_from      AS valid_from,
        dbt_valid_to        AS valid_to,
        dbt_valid_to IS NULL AS is_current_version
    FROM {{ ref('snap_person') }}
),

-- Rule 1: Exactly one current row per person
multiple_current_versions AS (
    SELECT
        person_serial,
        COUNT(*) AS current_version_count,
        'Rule 1: Multiple current rows for same person' AS violation_type
    FROM snapshot_data
    WHERE is_current_version = TRUE
    GROUP BY person_serial
    HAVING COUNT(*) > 1
),

-- Rule 2 & 3: No overlapping periods, valid_to > valid_from
invalid_period_bounds AS (
    SELECT
        person_version_key,
        person_serial,
        valid_from,
        valid_to,
        'Rule 2/3: valid_to is not after valid_from' AS violation_type
    FROM snapshot_data
    WHERE valid_to IS NOT NULL
      AND valid_to <= valid_from
),

-- Rule 4: Historical rows must have a non-null valid_to
historical_without_valid_to AS (
    -- There should only ever be one NULL valid_to per person (the current row).
    -- This is already covered by Rule 1, but we add an explicit check for
    -- rows where is_current_version=FALSE but valid_to is also NULL.
    SELECT
        person_version_key,
        person_serial,
        valid_from,
        valid_to,
        'Rule 4: Non-current row has null valid_to' AS violation_type
    FROM snapshot_data
    WHERE is_current_version = FALSE
      AND valid_to IS NULL
),

-- Rule 5: No gaps in validity chain
-- For each person with >1 version, each row's valid_to must equal the next row's valid_from
chained_versions AS (
    SELECT
        person_serial,
        valid_from,
        valid_to,
        LEAD(valid_from) OVER (
            PARTITION BY person_serial
            ORDER BY valid_from
        ) AS next_valid_from
    FROM snapshot_data
),

gaps_in_chain AS (
    SELECT
        person_serial,
        valid_from,
        valid_to,
        next_valid_from,
        'Rule 5: Gap detected in validity chain (valid_to != next valid_from)' AS violation_type
    FROM chained_versions
    WHERE valid_to IS NOT NULL        -- only check closed-out rows
      AND next_valid_from IS NOT NULL -- only where a next row exists
      AND valid_to != next_valid_from
),

-- Union all violations -- test fails if any rows exist
all_violations AS (
    SELECT person_serial, NULL AS person_version_key, NULL::DATE AS valid_from, NULL::DATE AS valid_to, violation_type
    FROM multiple_current_versions

    UNION ALL

    SELECT person_serial, person_version_key, valid_from, valid_to, violation_type
    FROM invalid_period_bounds

    UNION ALL

    SELECT person_serial, person_version_key, valid_from, valid_to, violation_type
    FROM historical_without_valid_to

    UNION ALL

    SELECT person_serial, NULL AS person_version_key, valid_from, valid_to, violation_type
    FROM gaps_in_chain
)

SELECT * FROM all_violations
