-- Staging: APPLICANT
-- One or more applicants per APP. ORDINAL = 0 is the primary applicant.
-- SOURCE_PERSON_SERIAL links to the PERSON record when the applicant is an existing member.
-- CREDIT_PULL_SERIAL references the bureau pull used for underwriting.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'applicant') }}
)

SELECT
    serial                          AS applicant_serial,
    parent_serial                   AS app_serial,
    ordinal                         AS applicant_ordinal,
    category                        AS applicant_category_code,
    {{ decode_applicant_category('category') }} AS applicant_category,
    source_person_serial,
    credit_pull_serial,
    first_name,
    last_name,
    gender                          AS gender_code,
    {{ decode_gender('gender') }} AS gender,
    birth_date,
    tin_type                        AS tin_type_code,
    {{ decode_tin_type('tin_type') }} AS tin_type,
    marital_status                  AS marital_status_code,
    {{ decode_marital_status('marital_status') }} AS marital_status,
    citizenship_status              AS citizenship_status_code,
    {{ decode_citizenship_status('citizenship_status') }} AS citizenship_status,
    employment_status               AS employment_status_code,
    bankruptcy                      AS has_bankruptcy,
    presently_delinquent            AS is_presently_delinquent,
    last_fm_date

FROM source
