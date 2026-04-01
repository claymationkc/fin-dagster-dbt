-- Staging: CREDIT_PULL
-- Credit bureau pull records. Referenced by APPLICANT.CREDIT_PULL_SERIAL.
-- BUREAU is a variable-length code (e.g. 'X' = Experian, 'XCP' = Experian Credit Profile).

WITH source AS (
    SELECT * FROM {{ source('keystone', 'credit_pull') }}
)

SELECT
    serial                              AS credit_pull_serial,
    bureau                              AS credit_bureau_code,
    {{ decode_credit_pull_bureau('bureau') }} AS credit_bureau,
    status                              AS credit_pull_status_code,
    {{ decode_credit_pull_status('status') }} AS credit_pull_status,
    finished_time                       AS pull_finished_at,
    last_fm_date

FROM source
