-- Staging: PERSON
-- Renames columns to snake_case, decodes enums, enforces types.
-- No joins — staging is always single-table.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'person') }}
)

SELECT
    serial                                              AS person_serial,
    first_name,
    last_name,
    TRIM(first_name) || ' ' || TRIM(last_name)         AS full_name,
    gender                                              AS gender_code,
    {{ decode_gender('gender') }}                       AS gender,
    marital_status                                      AS marital_status_code,
    {{ decode_marital_status('marital_status') }}       AS marital_status,
    citizenship_status                                  AS citizenship_status_code,
    {{ decode_citizenship_status('citizenship_status') }} AS citizenship_status,
    tin_type                                            AS tin_type_code,
    {{ decode_tin_type('tin_type') }}                   AS tin_type,
    category                                            AS category_code,
    {{ decode_person_category('category') }}            AS category,
    marketing_opt_out                                   AS marketing_opt_out_flag,
    {{ decode_marketing_opt_out('marketing_opt_out') }} AS marketing_opt_out,
    esign_consent                                       AS esign_consent_flag,
    {{ decode_esign_consent('esign_consent') }}         AS esign_consent,
    type_serial,
    close_date,
    last_fm_date,
    close_date IS NOT NULL                              AS is_closed

FROM source
