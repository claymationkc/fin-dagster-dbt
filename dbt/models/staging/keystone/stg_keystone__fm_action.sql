-- Staging: FM_ACTION
-- File maintenance action audit log. One row per change event.
-- OPERATION: I=Insert, U=Update, D=Delete.
-- Used to identify debt protection added after loan origination and
-- to verify opening deposit amounts in new money identification.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'fm_action') }}
)

SELECT
    serial              AS fm_action_serial,
    parent_serial       AS transaction_serial,
    operation           AS operation_code,
    table_name,
    target_access_key,
    target_serial,
    posting_date,
    last_fm_date

FROM source
