-- Staging: LN_LIFE_INSURANCE
-- Life insurance product lookup for debt protection reporting.
-- ~11 active products; Airbyte full-refresh.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'ln_life_insurance') }}
)

SELECT
    serial       AS life_insurance_serial,
    description  AS life_insurance_description,
    status       AS life_insurance_status_code,
    {{ decode_generic_status('status') }} AS life_insurance_status,
    code         AS life_insurance_code,
    last_fm_date

FROM source
