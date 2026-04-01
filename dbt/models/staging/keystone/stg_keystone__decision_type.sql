-- Staging: DECISION_TYPE
-- Decision type lookup (~17 rows). Airbyte full-refresh sync.
-- CATEGORY indicates whether the type represents an approval, denial, counter-offer, etc.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'decision_type') }}
)

SELECT
    serial                              AS decision_type_serial,
    description                         AS decision_type_description,
    status                              AS decision_type_status_code,
    {{ decode_generic_status('status') }} AS decision_type_status,
    category                            AS decision_type_category_code,
    last_fm_date

FROM source
