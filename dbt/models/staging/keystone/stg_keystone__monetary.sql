-- Staging: MONETARY
-- Core financial transaction fact — 61M rows.
--
-- CRITICAL NOTES:
--   1. SOURCE is case-sensitive: 'a'=ACH (lowercase), 'A'=ATM (uppercase).
--   2. TARGET_ACCESS_KEY joins to SHARE.STORED_ACCESS_KEY (when TARGET_CATEGORY='S')
--      or LOAN.STORED_ACCESS_KEY (when TARGET_CATEGORY='L'). NOT a normal FK.
--   3. total_amount is a computed column — never sum individual components blindly,
--      interest/impound have different sign conventions.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'monetary') }}
)

SELECT
    serial                                              AS monetary_serial,
    parent_serial                                       AS transaction_serial,
    target_access_key,
    target_category                                     AS target_category_code,
    {{ decode_target_category('target_category') }}     AS target_category,

    -- SOURCE: case-sensitive — decode carefully
    source                                              AS source_code,
    {{ decode_monetary_source('source') }}              AS source_description,

    category                                            AS category_code,
    {{ decode_monetary_category('category') }}          AS category_description,

    transfer_option                                     AS transfer_option_code,
    {{ decode_transfer_option('transfer_option') }}     AS transfer_option_description,

    TRIM(sub_category)                                  AS sub_category_code,
    reg_e_option,

    -- Running balance after this transaction
    CAST(new_balance   AS DECIMAL(16,2))    AS new_balance,
    effective_date,

    -- Amount components
    CAST(principal     AS DECIMAL(16,2))    AS principal,
    CAST(interest      AS DECIMAL(16,2))    AS interest,
    CAST(impound       AS DECIMAL(16,2))    AS impound,
    CAST(late_fee      AS DECIMAL(16,2))    AS late_fee,
    CAST(other_charges AS DECIMAL(16,2))    AS other_charges,
    CAST(fee           AS DECIMAL(16,2))    AS fee,

    -- Computed total (principal + all charges/fees)
    CAST(principal + interest + impound + late_fee + other_charges + fee AS DECIMAL(16,2))
                                            AS total_amount

FROM source
