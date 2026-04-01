-- Staging: SHARE (deposit products)
-- STORED_ACCESS_KEY is used as the join key from MONETARY.TARGET_ACCESS_KEY
-- when MONETARY.TARGET_CATEGORY = 'S'.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'share') }}
)

SELECT
    serial            AS share_serial,
    parent_serial     AS account_serial,
    type_serial       AS sh_type_serial,
    id                AS share_id,
    balance,
    opening_balance,
    original_amount,
    original_date,
    stored_access_key,
    open_date,
    close_date,
    maturity_date,
    opened_by_user_serial,
    last_fm_date,
    close_date IS NOT NULL AS is_closed

FROM source
