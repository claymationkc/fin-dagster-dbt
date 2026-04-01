-- Staging: ADVERSE_ACTION_REASON
-- One or more adverse action reasons per DECISION. ORDINAL = 0 is the primary reason.
-- Only present when the decision results in a denial or counter-offer.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'adverse_action_reason') }}
)

SELECT
    serial                              AS adverse_action_reason_serial,
    parent_serial                       AS decision_serial,
    ordinal                             AS reason_ordinal,
    type_serial                         AS adverse_action_reason_type_serial,
    explanation,
    last_fm_date

FROM source
