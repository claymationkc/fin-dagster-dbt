{#
  dim_person.sql — SCD Type 2
  ─────────────────────────────────────────────────────────────────────────────
  One row per PERSON *version*. Multiple rows per person when their record
  changes (name change, category change, marketing opt-out change, etc.).

  Source of truth: snap_person (dbt snapshot on PERSON table)
    - dbt_valid_from  : when this version became effective
    - dbt_valid_to    : when this version ended (NULL = current)
    - dbt_scd_id      : unique row hash (use as PK for BI tools)

  Grain: one row per (person_serial, dbt_valid_from)

  Covers ALL person types — members, non-members, POA holders, beneficiaries, etc.
  Use PERSON.CATEGORY (decoded in the `category` column) to filter by person type.

  IMPORTANT for BI / reporting:
    - To get CURRENT state: WHERE dbt_valid_to IS NULL
    - To point-in-time a report as of date D:
        WHERE dbt_valid_from <= D AND (dbt_valid_to > D OR dbt_valid_to IS NULL)

  Account/share/loan aggregates are current-state only (joined from live staging).
  To avoid joining stale aggregates to historical person versions, these columns
  are NULL on closed-out historical versions and populated only on the current row.
  This is intentional: the aggregates describe the person AS OF NOW.

  For purely historical aggregate snapshots, a separate snapshot on the
  aggregated fact is more appropriate.
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH person_history AS (
    -- All versions from the snapshot (current + historical)
    SELECT
        dbt_scd_id,
        dbt_valid_from,
        dbt_valid_to,
        dbt_updated_at,
        serial                                              AS person_serial,
        first_name,
        last_name,
        TRIM(first_name) || ' ' || TRIM(last_name)         AS full_name,
        gender                                              AS gender_code,
        {{ decode_gender('gender') }}                       AS gender,
        marital_status                                      AS marital_status_code,
        {{ decode_marital_status('marital_status') }}       AS marital_status,
        citizenship_status                                  AS citizenship_status_code,
        {{ decode_citizenship_status('citizenship_status') }} AS citizenship_status,
        tin_type                                            AS tin_type_code,
        {{ decode_tin_type('tin_type') }}                   AS tin_type,
        category                                            AS category_code,
        {{ decode_person_category('category') }}            AS category,
        marketing_opt_out                                   AS marketing_opt_out_flag,
        {{ decode_marketing_opt_out('marketing_opt_out') }} AS marketing_opt_out,
        esign_consent                                       AS esign_consent_flag,
        {{ decode_esign_consent('esign_consent') }}         AS esign_consent,
        type_serial,
        close_date,
        last_fm_date,
        close_date IS NOT NULL                              AS is_closed,
        dbt_valid_to IS NULL                                AS is_current_version
    FROM {{ ref('snap_person') }}
),

person_type AS (
    SELECT
        serial     AS type_serial,
        description AS person_type_description
    FROM {{ source('keystone', 'person_type') }}
),

account_summary AS (
    SELECT * FROM {{ ref('int_person_account_summary') }}
),

share_loan_summary AS (
    SELECT * FROM {{ ref('int_person_share_loan_summary') }}
)

SELECT
    -- SCD2 row identity
    ph.dbt_scd_id                       AS person_version_key,     -- PK for this row
    ph.dbt_valid_from                   AS valid_from,
    ph.dbt_valid_to                     AS valid_to,
    ph.dbt_updated_at,
    ph.is_current_version,

    -- Natural key
    ph.person_serial,

    -- Demographics (as of this version)
    ph.first_name,
    ph.last_name,
    ph.full_name,
    ph.gender_code,
    ph.gender,
    ph.marital_status_code,
    ph.marital_status,
    ph.citizenship_status_code,
    ph.citizenship_status,
    ph.tin_type_code,
    ph.tin_type,
    ph.category_code,
    ph.category,
    ph.marketing_opt_out_flag,
    ph.marketing_opt_out,
    ph.esign_consent_flag,
    ph.esign_consent,
    ph.close_date,
    ph.is_closed,
    ph.last_fm_date,

    -- Person type description (SCD1 lookup — current description only)
    pt.person_type_description,

    -- Account aggregates (current-state, NULL on historical rows)
    -- These reflect the live state of the person's accounts.
    -- Point-in-time reporting of balances requires a separate fact snapshot.
    CASE WHEN ph.is_current_version THEN acct.primary_account_count    END AS primary_account_count,
    CASE WHEN ph.is_current_version THEN acct.total_account_count      END AS total_account_count,
    CASE WHEN ph.is_current_version THEN acct.first_account_open_date  END AS first_account_open_date,
    CASE WHEN ph.is_current_version THEN acct.newest_account_open_date END AS newest_account_open_date,
    CASE WHEN ph.is_current_version THEN acct.is_joint_owner           END AS is_joint_owner,
    CASE WHEN ph.is_current_version THEN acct.relationship_role_list   END AS relationship_role_list,

    -- Share (deposit) aggregates (current-state)
    CASE WHEN ph.is_current_version THEN sl.open_share_count           END AS open_share_count,
    CASE WHEN ph.is_current_version THEN sl.total_share_balance        END AS total_share_balance,
    CASE WHEN ph.is_current_version THEN sl.share_product_list         END AS share_product_list,

    -- Loan aggregates (current-state)
    CASE WHEN ph.is_current_version THEN sl.open_loan_count            END AS open_loan_count,
    CASE WHEN ph.is_current_version THEN sl.total_loan_balance         END AS total_loan_balance,
    CASE WHEN ph.is_current_version THEN sl.loan_product_list          END AS loan_product_list,
    CASE WHEN ph.is_current_version THEN sl.max_delinquency_bucket     END AS max_delinquency_bucket

FROM person_history ph

LEFT JOIN person_type pt
    ON pt.type_serial = ph.type_serial

-- Aggregates only join to the current version (most recent row per person)
LEFT JOIN account_summary acct
    ON acct.person_serial = ph.person_serial
    AND ph.is_current_version

LEFT JOIN share_loan_summary sl
    ON sl.person_serial = ph.person_serial
    AND ph.is_current_version
