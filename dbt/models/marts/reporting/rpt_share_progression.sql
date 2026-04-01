{#
  rpt_share_progression.sql — IDL-25-24.1 (Share Progression)
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per SHARE record (with YTD dividend data joined).

  Provides the data needed for:
    - KPI: Cost of Funds = Dividends / Avg Balance (YoY comparison)
    - Chart: Maturing CDs bar graph (current month → +12 months)

  Business rules:
    - Exclude IRA and Second Chance Checking from all calculations
    - Cost of Funds: current month uses day-adjusted avg balance;
      prior months use Keystone Month End Avg Balance (TODO: need snapshot source)
    - CD maturity chart: x-axis = 13 months, y-axis = sum of current balance

  THINGS TO THINK THROUGH:
    - Avg Balance for prior months requires a Keystone month-end snapshot table
      that is NOT in the current source list. We need to either:
      (a) add a new Airbyte source for the Keystone month-end snapshot, or
      (b) compute it from fact_daily_balance (which already tracks daily snapshots)
    - The "day-adjusted avg balance" for current month can be computed from
      fact_daily_balance: SUM(balance) / COUNT(DISTINCT balance_date)
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH shares AS (
    SELECT
        share_serial,
        account_serial,
        sh_type_serial,
        balance,
        open_date,
        close_date,
        maturity_date,
        is_closed
    FROM {{ ref('stg_keystone__share') }}
),

share_types AS (
    SELECT
        sh_type_serial,
        sh_type_description,
        sh_type_category_code,
        sh_type_category
    FROM {{ ref('stg_keystone__sh_type') }}
),

-- Current-year dividends per share
sh_ytd_current AS (
    SELECT
        share_serial,
        tax_year,
        dividend
    FROM {{ ref('stg_keystone__sh_ytd') }}
),

-- Previous-year dividends for YoY comparison
sh_ytd_prior AS (
    SELECT
        share_serial,
        tax_year,
        dividend
    FROM {{ ref('stg_keystone__sh_ytd') }}
)

SELECT
    -- Grain
    s.share_serial,

    -- Product
    st.sh_type_serial,
    st.sh_type_description,
    st.sh_type_category_code,
    st.sh_type_category,

    -- Dates
    s.open_date,
    s.close_date,
    s.maturity_date,
    s.is_closed,

    -- Financials
    s.balance                     AS current_balance,

    -- Dividend data (current year)
    ytd_cur.tax_year              AS current_tax_year,
    ytd_cur.dividend              AS current_year_dividend,

    -- Dividend data (prior year for YoY)
    ytd_prior.tax_year            AS prior_tax_year,
    ytd_prior.dividend            AS prior_year_dividend,

    -- CD maturity flag (for maturity chart)
    s.maturity_date IS NOT NULL
        AND s.maturity_date >= CURRENT_DATE
        AND st.sh_type_category_code = 'C'
        AS is_maturing_cd

FROM shares s
LEFT JOIN share_types st
    ON st.sh_type_serial = s.sh_type_serial
LEFT JOIN sh_ytd_current ytd_cur
    ON ytd_cur.share_serial = s.share_serial
    AND ytd_cur.tax_year = EXTRACT(YEAR FROM CURRENT_DATE)
LEFT JOIN sh_ytd_prior ytd_prior
    ON ytd_prior.share_serial = s.share_serial
    AND ytd_prior.tax_year = EXTRACT(YEAR FROM CURRENT_DATE) - 1
-- Exclude IRA and Second Chance Checking per business rules
WHERE st.sh_type_description NOT ILIKE '%IRA%'
  AND st.sh_type_description NOT ILIKE '%Second Chance%'
