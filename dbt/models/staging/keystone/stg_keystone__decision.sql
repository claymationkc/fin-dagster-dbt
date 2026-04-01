-- Staging: DECISION
-- One or more decisions per LOAN_REQUEST. ORDINAL = 0 is the primary decision.
-- COUNTER_OFFER_LR_SERIAL points to an alternate LOAN_REQUEST when a counter-offer
-- proposes different terms than originally requested.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'decision') }}
)

SELECT
    serial                              AS decision_serial,
    parent_serial                       AS loan_request_serial,
    ordinal                             AS decision_ordinal,
    type_serial                         AS decision_type_serial,
    decision_date,
    decision_maker_user_serial,
    decision_maker_2_user_serial,
    counter_offer_amount,
    counter_offer_expiration_date,
    counter_offer_description,
    counter_offer_lr_serial,
    last_fm_date

FROM source
