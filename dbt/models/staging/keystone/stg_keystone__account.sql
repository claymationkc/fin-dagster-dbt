-- Staging: ACCOUNT
-- Container for shares and loans. Each account has one primary person.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'account') }}
)

SELECT
    serial                       AS account_serial,
    account_number,
    primary_person_serial,
    open_date,
    close_date,
    branch_serial,
    opened_by_user_serial,
    close_reason_serial,
    last_fm_date,
    close_date IS NOT NULL        AS is_closed

FROM source
