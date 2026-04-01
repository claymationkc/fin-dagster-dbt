-- Staging: SH_YTD (share year-to-date totals)
-- One row per share per tax year. DIVIDEND is the YTD dividend amount.
-- Used for Cost of Funds = Dividends / Avg Balance (IDL-25-24.1).

WITH source AS (
    SELECT * FROM {{ source('keystone', 'sh_ytd') }}
)

SELECT
    serial            AS sh_ytd_serial,
    parent_serial     AS share_serial,
    stored_access_key,
    tax_year,
    dividend,
    cert_penalty,
    promotional_premium,
    last_fm_date

FROM source
