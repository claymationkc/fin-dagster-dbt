-- Staging: LN_DISABILITY_INSURANCE
-- Disability insurance product lookup for debt protection reporting.
-- Airbyte full-refresh.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'ln_disability_insurance') }}
)

SELECT
    serial       AS disability_insurance_serial,
    description  AS disability_insurance_description,
    status       AS disability_insurance_status_code,
    {{ decode_generic_status('status') }} AS disability_insurance_status,
    code         AS disability_insurance_code,
    last_fm_date

FROM source
