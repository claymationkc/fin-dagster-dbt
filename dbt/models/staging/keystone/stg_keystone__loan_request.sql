-- Staging: LOAN_REQUEST
-- One or more loan requests per APP. Most applications have exactly one.
-- APPROVED_LOAN_SERIAL is populated when the loan request was funded.
-- CREDIT_SCORE and CREDIT_LIMIT are the values used for underwriting.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'loan_request') }}
)

SELECT
    serial                              AS loan_request_serial,
    parent_serial                       AS app_serial,
    ordinal                             AS loan_request_ordinal,
    id                                  AS loan_request_id,
    description                         AS loan_request_description,
    type_serial                         AS ln_type_serial,
    branch_serial,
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
    payment_frequency                   AS payment_frequency_code,
    payment_due_date,
    down_payment,
    withdrawn_indicator                 AS withdrawn_indicator_code,
    {{ decode_withdrawn_indicator('withdrawn_indicator') }} AS withdrawn_status,
    withdrawn_indicator = 'Y'           AS is_withdrawn,
    last_fm_date,
    approved_loan_serial IS NOT NULL    AS is_approved

FROM source
