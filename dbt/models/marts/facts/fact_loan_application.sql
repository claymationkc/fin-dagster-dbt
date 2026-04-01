{#
  fact_loan_application.sql — Loan application fact
  -----------------------------------------------------------------------------
  Grain: one row per LOAN_REQUEST record (~219K rows in production).

  Materialization: incremental (new rows appended, duplicates merged by unique_key)
  Cluster key: application_date (Snowflake; DuckDB ignores this)

  Incremental strategy:
    Watermark on LOAN_REQUEST.last_fm_date — catches all updates regardless of when
    the application was originally submitted (decisions, funding, withdrawals all
    update last_fm_date on the LOAN_REQUEST record).
    unique_key = loan_request_serial ensures idempotency — re-running won't duplicate.

  Chain: APP -> LOAN_REQUEST (grain) -> DECISION (ORDINAL=0) -> ADVERSE_ACTION_REASON (ORDINAL=0)
  Side join: APP -> APPLICANT (ORDINAL=0) -> CREDIT_PULL

  ORDINAL = 0 is the primary record in Keystone.
  Multiple loan requests per APP are preserved as separate fact rows (loan_request_ordinal).

  FK relationships:
    person_serial                    -> dim_person.person_serial
    branch_serial                    -> dim_branch.branch_serial
    opened_by_user_serial            -> dim_user.user_serial
    decision_maker_user_serial       -> dim_user.user_serial
    approval_officer_serial          -> dim_user.user_serial
    app_type_serial                  -> dim_app_type.app_type_serial
    ln_type_serial                   -> dim_loan_type.ln_type_serial
    decision_type_serial             -> dim_decision_type.decision_type_serial
    adverse_action_reason_type_serial -> dim_adverse_action_reason_type.adverse_action_reason_type_serial
    application_date                 -> dim_date.date_key
    decision_date                    -> dim_date.date_key
    approval_date                    -> dim_date.date_key
#}

{{
    config(
        materialized     = 'incremental',
        unique_key       = 'loan_request_serial',
        on_schema_change = 'fail',
        cluster_by       = ['application_date'],
    )
}}

WITH loan_requests AS (
    SELECT
        loan_request_serial,
        app_serial,
        loan_request_ordinal,
        loan_request_description,
        ln_type_serial,
        processor_user_serial,
        approval_officer_serial,
        approval_date,
        approved_loan_serial,
        maturity_date,
        credit_limit,
        credit_score,
        credit_score_category,
        interest_rate,
        interest_apr,
        payment_amount,
        payment_count_scheduled,
        payment_frequency_code,
        down_payment,
        is_withdrawn        AS lr_is_withdrawn,
        is_approved,
        last_fm_date
    FROM {{ ref('stg_keystone__loan_request') }}
    {% if is_incremental() %}
        WHERE last_fm_date >= {{ subtract_days(
            "(SELECT MAX(last_fm_date) FROM " ~ this ~ ")",
            var('incremental_lookback_days', 3)
        ) }}
    {% endif %}
),

apps AS (
    SELECT
        app_serial,
        app_type_serial,
        branch_serial,
        opened_by_user_serial,
        application_date,
        application_number,
        is_withdrawn        AS app_is_withdrawn,
        indirect_status_code,
        indirect_vehicle_class_code,
        indirect_vehicle_category_code,
        indirect_lender_id,
        indirect_dealer_id
    FROM {{ ref('stg_keystone__app') }}
),

-- Primary applicant per APP (ORDINAL = 0)
primary_applicants AS (
    SELECT
        app_serial,
        applicant_serial,
        applicant_category_code,
        applicant_category,
        source_person_serial,
        credit_pull_serial,
        -- Demographics (carried for prospects; members can also join dim_person)
        first_name              AS applicant_first_name,
        last_name               AS applicant_last_name,
        gender_code             AS applicant_gender_code,
        gender                  AS applicant_gender,
        birth_date              AS applicant_birth_date,
        tin_type_code           AS applicant_tin_type_code,
        tin_type                AS applicant_tin_type,
        marital_status_code     AS applicant_marital_status_code,
        marital_status          AS applicant_marital_status,
        citizenship_status_code AS applicant_citizenship_status_code,
        citizenship_status      AS applicant_citizenship_status,
        -- Underwriting risk flags
        employment_status_code,
        has_bankruptcy,
        is_presently_delinquent
    FROM {{ ref('stg_keystone__applicant') }}
    WHERE applicant_ordinal = 0
),

-- Primary decision per LOAN_REQUEST (ORDINAL = 0)
primary_decisions AS (
    SELECT
        loan_request_serial,
        decision_serial,
        decision_type_serial,
        decision_date,
        decision_maker_user_serial,
        counter_offer_amount,
        counter_offer_expiration_date,
        counter_offer_description
    FROM {{ ref('stg_keystone__decision') }}
    WHERE decision_ordinal = 0
),

-- Primary adverse action reason per DECISION (ORDINAL = 0)
primary_adverse_reasons AS (
    SELECT
        decision_serial,
        adverse_action_reason_serial,
        adverse_action_reason_type_serial,
        explanation         AS adverse_action_explanation
    FROM {{ ref('stg_keystone__adverse_action_reason') }}
    WHERE reason_ordinal = 0
),

credit_pulls AS (
    SELECT
        credit_pull_serial,
        credit_bureau_code,
        credit_bureau,
        credit_pull_status_code,
        credit_pull_status,
        pull_finished_at
    FROM {{ ref('stg_keystone__credit_pull') }}
),

-- Lookup enrichment
app_types AS (
    SELECT app_type_serial, app_type_description
    FROM {{ ref('stg_keystone__app_type') }}
),

loan_types AS (
    SELECT ln_type_serial, ln_type_description
    FROM {{ ref('stg_keystone__ln_type') }}
),

decision_types AS (
    SELECT decision_type_serial, decision_type_description
    FROM {{ ref('stg_keystone__decision_type') }}
),

adverse_reason_types AS (
    SELECT
        adverse_action_reason_type_serial,
        adverse_action_reason_description
    FROM {{ ref('stg_keystone__adverse_action_reason_type') }}
),

branches AS (
    SELECT branch_serial, branch_description
    FROM {{ ref('stg_keystone__branch') }}
),

users AS (
    SELECT user_serial, username
    FROM {{ ref('stg_keystone__user') }}
),

persons AS (
    SELECT person_serial, full_name AS member_name
    FROM {{ ref('stg_keystone__person') }}
),

-- Assemble the fact
joined AS (
    SELECT
        -- -- Grain key -----------------------------------------------------
        lr.loan_request_serial,

        -- -- Parent keys ---------------------------------------------------
        ap.app_serial,
        pa.applicant_serial,
        pd.decision_serial,

        -- -- Date dimension FKs --------------------------------------------
        ap.application_date,                            -- FK -> dim_date
        pd.decision_date,                               -- FK -> dim_date (NULL if no decision yet)
        lr.approval_date,                               -- FK -> dim_date (NULL if not approved)

        -- -- Conformed dimension FKs ---------------------------------------
        pa.source_person_serial     AS person_serial,   -- FK -> dim_person.person_serial
        ap.branch_serial,                               -- FK -> dim_branch.branch_serial
        ap.opened_by_user_serial,                       -- FK -> dim_user.user_serial
        pd.decision_maker_user_serial,                  -- FK -> dim_user.user_serial
        lr.approval_officer_serial,                     -- FK -> dim_user.user_serial
        ap.app_type_serial,                             -- FK -> dim_app_type.app_type_serial
        lr.ln_type_serial,                              -- FK -> dim_loan_type.ln_type_serial
        pd.decision_type_serial,                        -- FK -> dim_decision_type.decision_type_serial
        par.adverse_action_reason_type_serial,          -- FK -> dim_adverse_action_reason_type

        -- -- Application context -------------------------------------------
        ap.application_number,
        lr.loan_request_ordinal,

        -- -- Credit & financial metrics ------------------------------------
        lr.credit_limit,
        lr.credit_score,
        lr.credit_score_category,
        lr.interest_rate,
        lr.interest_apr,
        lr.down_payment,
        lr.payment_amount,
        lr.payment_count_scheduled,
        lr.payment_frequency_code,
        lr.maturity_date,

        -- -- Decision outcome ----------------------------------------------
        lr.is_approved,
        lr.approved_loan_serial,                        -- FK -> LOAN.loan_serial (when funded)
        ap.app_is_withdrawn,
        lr.lr_is_withdrawn,

        -- -- Counter-offer context -----------------------------------------
        pd.counter_offer_amount,
        pd.counter_offer_expiration_date,
        pd.counter_offer_description,

        -- -- Credit pull ---------------------------------------------------
        cp.credit_bureau_code,
        cp.credit_bureau,
        cp.credit_pull_status_code,
        cp.credit_pull_status,
        cp.pull_finished_at,

        -- -- Applicant context ---------------------------------------------
        pa.applicant_category_code,
        pa.applicant_category,
        pa.applicant_first_name,
        pa.applicant_last_name,
        pa.applicant_gender_code,
        pa.applicant_gender,
        pa.applicant_birth_date,
        pa.applicant_tin_type_code,
        pa.applicant_tin_type,
        pa.applicant_marital_status_code,
        pa.applicant_marital_status,
        pa.applicant_citizenship_status_code,
        pa.applicant_citizenship_status,
        pa.employment_status_code,
        pa.has_bankruptcy,
        pa.is_presently_delinquent,

        -- -- Indirect lending context --------------------------------------
        ap.indirect_status_code,
        ap.indirect_vehicle_class_code,
        ap.indirect_vehicle_category_code,
        ap.indirect_lender_id,
        ap.indirect_dealer_id,

        -- -- Adverse action ------------------------------------------------
        par.adverse_action_explanation,

        -- -- Incremental watermark column ----------------------------------
        lr.last_fm_date

    FROM loan_requests lr
    INNER JOIN apps ap
        ON ap.app_serial = lr.app_serial
    LEFT JOIN primary_applicants pa
        ON pa.app_serial = ap.app_serial
    LEFT JOIN primary_decisions pd
        ON pd.loan_request_serial = lr.loan_request_serial
    LEFT JOIN primary_adverse_reasons par
        ON par.decision_serial = pd.decision_serial
    LEFT JOIN credit_pulls cp
        ON cp.credit_pull_serial = pa.credit_pull_serial
)

SELECT
    -- -- Keys --------------------------------------------------------------
    j.loan_request_serial,
    j.app_serial,
    j.applicant_serial,
    j.decision_serial,

    -- -- Date dimension FKs ------------------------------------------------
    j.application_date,
    j.decision_date,
    j.approval_date,

    -- -- Conformed dimension FKs -------------------------------------------
    j.person_serial,                                -- FK -> dim_person.person_serial
    j.branch_serial,                                -- FK -> dim_branch.branch_serial
    j.opened_by_user_serial,                        -- FK -> dim_user.user_serial
    j.decision_maker_user_serial,                   -- FK -> dim_user.user_serial
    j.approval_officer_serial,                      -- FK -> dim_user.user_serial
    j.app_type_serial,                              -- FK -> dim_app_type.app_type_serial
    j.ln_type_serial,                               -- FK -> dim_loan_type.ln_type_serial
    j.decision_type_serial,                         -- FK -> dim_decision_type.decision_type_serial
    j.adverse_action_reason_type_serial,            -- FK -> dim_adverse_action_reason_type

    -- -- Application context -----------------------------------------------
    j.application_number,
    j.loan_request_ordinal,

    -- -- Credit & financial metrics ----------------------------------------
    j.credit_limit,
    j.credit_score,
    j.credit_score_category,
    j.interest_rate,
    j.interest_apr,
    j.down_payment,
    j.payment_amount,
    j.payment_count_scheduled,
    j.payment_frequency_code,
    j.maturity_date,

    -- -- Decision outcome --------------------------------------------------
    j.is_approved,
    j.approved_loan_serial,
    j.app_is_withdrawn,
    j.lr_is_withdrawn,

    -- -- Counter-offer context ---------------------------------------------
    j.counter_offer_amount,
    j.counter_offer_expiration_date,
    j.counter_offer_description,

    -- -- Credit pull context -----------------------------------------------
    j.credit_bureau_code,
    j.credit_bureau,
    j.credit_pull_status_code,
    j.credit_pull_status,
    j.pull_finished_at,

    -- -- Applicant context -------------------------------------------------
    j.applicant_category_code,
    j.applicant_category,
    j.applicant_first_name,
    j.applicant_last_name,
    j.applicant_gender_code,
    j.applicant_gender,
    j.applicant_birth_date,
    j.applicant_tin_type_code,
    j.applicant_tin_type,
    j.applicant_marital_status_code,
    j.applicant_marital_status,
    j.applicant_citizenship_status_code,
    j.applicant_citizenship_status,
    j.employment_status_code,
    j.has_bankruptcy,
    j.is_presently_delinquent,

    -- -- Indirect lending context ------------------------------------------
    j.indirect_status_code,
    j.indirect_vehicle_class_code,
    j.indirect_vehicle_category_code,
    j.indirect_lender_id,
    j.indirect_dealer_id,

    -- -- Adverse action ----------------------------------------------------
    j.adverse_action_explanation,

    -- -- Lookup enrichment (denormalized for BI convenience) ---------------
    apt.app_type_description,
    lt.ln_type_description,
    dt.decision_type_description,
    art.adverse_action_reason_description,
    b.branch_description,
    ou.username                         AS opened_by_username,
    dmu.username                        AS decision_maker_username,
    aou.username                        AS approval_officer_username,
    p.member_name,

    -- -- Incremental watermark ---------------------------------------------
    j.last_fm_date

FROM joined j
LEFT JOIN app_types       apt ON apt.app_type_serial                   = j.app_type_serial
LEFT JOIN loan_types      lt  ON lt.ln_type_serial                     = j.ln_type_serial
LEFT JOIN decision_types  dt  ON dt.decision_type_serial               = j.decision_type_serial
LEFT JOIN adverse_reason_types art
                               ON art.adverse_action_reason_type_serial = j.adverse_action_reason_type_serial
LEFT JOIN branches        b   ON b.branch_serial                       = j.branch_serial
LEFT JOIN users           ou  ON ou.user_serial                        = j.opened_by_user_serial
LEFT JOIN users           dmu ON dmu.user_serial                       = j.decision_maker_user_serial
LEFT JOIN users           aou ON aou.user_serial                       = j.approval_officer_serial
LEFT JOIN persons         p   ON p.person_serial                       = j.person_serial
