-- Staging: LOAN
-- STORED_ACCESS_KEY is the join key from MONETARY.TARGET_ACCESS_KEY
-- when MONETARY.TARGET_CATEGORY = 'L'.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'loan') }}
)

SELECT
    serial                  AS loan_serial,
    parent_serial           AS account_serial,
    type_serial             AS ln_type_serial,
    application_serial,
    id                      AS loan_id,
    balance,
    original_balance,
    credit_limit,
    interest_rate,
    stored_access_key,
    open_date,
    close_date,
    original_funding_date,
    payment_due_date,
    opened_by_user_serial,
    processor_user_serial,
    branch_serial,
    credit_score,
    credit_score_category,
    collection_status       AS collection_status_code,
    {{ decode_collection_status('collection_status') }} AS collection_status,
    life_insurance_serial,
    disability_insurance_serial,
    payment_count_dq_30_to_59,
    payment_count_dq_60_to_89,
    payment_count_dq_90_to_119,
    payment_count_dq_120_and_up,
    {{ decode_delinquency_bucket(
        'payment_count_dq_30_to_59',
        'payment_count_dq_60_to_89',
        'payment_count_dq_90_to_119',
        'payment_count_dq_120_and_up'
    ) }}                    AS delinquency_bucket,
    last_fm_date,
    close_date IS NOT NULL  AS is_closed

FROM source
