-- Staging: BRANCH (~20 rows)

WITH source AS (
    SELECT * FROM {{ source('keystone', 'branch') }}
)

SELECT
    serial       AS branch_serial,
    description  AS branch_description,
    status       AS branch_status_code,
    {{ decode_generic_status('status') }} AS branch_status,
    last_fm_date

FROM source
