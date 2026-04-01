-- Staging: USER (~500 rows)
-- Note: "user" is a reserved word in SQL — the source table is quoted.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'user') }}
)

SELECT
    serial       AS user_serial,
    username,
    status       AS user_status_code,
    {{ decode_generic_status('status') }} AS user_status,
    branch_serial,
    person_serial,
    hire_date,
    termination_date,
    last_fm_date,
    username = 'Standard Batch' AS is_system_user

FROM source
