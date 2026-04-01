-- Staging: LN_TYPE (loan product types)

WITH source AS (
    SELECT * FROM {{ source('keystone', 'ln_type') }}
)

SELECT
    serial       AS ln_type_serial,
    description  AS ln_type_description,
    status       AS ln_type_status_code,
    {{ decode_generic_status('status') }} AS ln_type_status,
    code         AS ln_type_code,
    category     AS ln_type_category_code,
    {{ decode_ln_type_category('category') }} AS ln_type_category,
    last_fm_date

FROM source
