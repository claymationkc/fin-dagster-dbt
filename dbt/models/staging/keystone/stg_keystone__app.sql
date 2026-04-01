-- Staging: APP
-- Application header. Parent of APPLICANT and LOAN_REQUEST.
-- WITHDRAWN_INDICATOR = 'Y' means the applicant withdrew before a decision was rendered.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'app') }}
)

SELECT
    serial                              AS app_serial,
    type_serial                         AS app_type_serial,
    branch_serial,
    channel_serial,
    application_date,
    close_date,
    processor_user_serial,
    opened_by_user_serial,
    application_number,
    withdrawn_indicator                 AS withdrawn_indicator_code,
    {{ decode_withdrawn_indicator('withdrawn_indicator') }} AS withdrawn_status,
    withdrawn_indicator = 'Y'           AS is_withdrawn,
    indirect_status                     AS indirect_status_code,
    indirect_vehicle_class              AS indirect_vehicle_class_code,
    indirect_vehicle_category           AS indirect_vehicle_category_code,
    indirect_lender_id,
    indirect_dealer_id,
    last_fm_date,
    close_date IS NOT NULL              AS is_closed

FROM source
