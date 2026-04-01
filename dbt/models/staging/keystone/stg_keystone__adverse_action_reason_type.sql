-- Staging: ADVERSE_ACTION_REASON_TYPE
-- Adverse action reason type lookup (~38 rows). Airbyte full-refresh sync.
-- HMDA_DENIAL_REASON maps to HMDA Form denial reason codes for regulatory reporting.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'adverse_action_reason_type') }}
)

SELECT
    serial                              AS adverse_action_reason_type_serial,
    description                         AS adverse_action_reason_description,
    status                              AS adverse_action_reason_status_code,
    {{ decode_generic_status('status') }} AS adverse_action_reason_status,
    hmda_denial_reason                  AS hmda_denial_reason_code,
    last_fm_date

FROM source
