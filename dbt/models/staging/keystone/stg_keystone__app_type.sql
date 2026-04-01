-- Staging: APP_TYPE
-- Application type lookup (~16 rows). Airbyte full-refresh sync.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'app_type') }}
)

SELECT
    serial                  AS app_type_serial,
    description             AS app_type_description,
    status                  AS app_type_status_code,
    {{ decode_generic_status('status') }} AS app_type_status,
    category                AS app_type_category_code,
    last_fm_date

FROM source
