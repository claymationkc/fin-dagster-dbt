-- Staging: TRANSACTION
-- Parent of MONETARY. One transaction → many monetaries.
-- STATUS = 'P' (Posted) is the standard filter for analysis.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'transaction') }}
)

SELECT
    serial                                              AS transaction_serial,
    posting_date,
    effective_date,
    status                                              AS transaction_status_code,
    {{ decode_transaction_status('status') }}           AS transaction_status,
    category                                            AS transaction_category_code,
    {{ decode_transaction_category('category') }}       AS transaction_category,
    branch_serial,
    user_serial,
    status = 'P'                                        AS is_posted

FROM source
