-- Staging: ACCOUNT_CLOSE_REASON (~45 rows)
-- Lookup for account close reason bar chart (IDL-25-23).

WITH source AS (
    SELECT * FROM {{ source('keystone', 'account_close_reason') }}
)

SELECT
    serial       AS close_reason_serial,
    description  AS close_reason_description,
    status       AS close_reason_status_code,
    {{ decode_generic_status('status') }} AS close_reason_status,
    code         AS close_reason_code,
    last_fm_date

FROM source
