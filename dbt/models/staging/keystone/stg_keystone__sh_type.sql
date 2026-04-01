-- Staging: SH_TYPE (share/deposit product types)

WITH source AS (
    SELECT * FROM {{ source('keystone', 'sh_type') }}
)

SELECT
    serial       AS sh_type_serial,
    description  AS sh_type_description,
    status       AS sh_type_status_code,
    {{ decode_generic_status('status') }} AS sh_type_status,
    code         AS sh_type_code,
    category     AS sh_type_category_code,
    {{ decode_sh_type_category('category') }} AS sh_type_category,
    last_fm_date

FROM source
