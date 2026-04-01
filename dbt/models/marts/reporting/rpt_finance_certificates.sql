{#
  rpt_finance_certificates.sql
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per (maturity_month, sh_type_description, maturity_type).
  maturity_type IN ('PAST', 'FUTURE').

  Ported from analytics.finance_certificates_dashboard_v
  (data-lake-queries, feature/matview-usage branch).

  Provides data for:
    - Finance: CD maturity schedule (past 2 years + next 12 months) by type
    - Finance: Monthly average CD balance by type (from fact_daily_balance)
    - Finance: Cost of Funds rate (see TODO below)

  Cost of Funds:
    The Redshift source had dividend_payments commented out — it was not yet
    implemented. In Snowflake/dbt, stg_keystone__sh_ytd provides annual
    dividends per share by tax year. To compute a monthly CoF rate you would
    amortize: SUM(dividend) / 12 per month, divided by avg_daily_balance.
    This is a simplification (assumes equal monthly dividend accrual).
    cost_of_funds_rate is scaffolded as NULL until this is validated.
    See PORTING_NOTES.md.

  maturity_last_date:
    The Redshift source referenced share_fact_v.maturity_last_date for CDs
    that have already rolled over. That field is a derived/computed attribute
    not present in the raw Keystone SHARE table. This model uses SHARE.maturity_date
    which reflects the current (possibly rolled-over) maturity. Past maturities
    are based on close_date < CURRENT_DATE on certificate shares.
    See PORTING_NOTES.md.
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH share_types AS (
    SELECT
        sh_type_serial,
        sh_type_description,
        sh_type_category_code,
        sh_type_category
    FROM {{ ref('stg_keystone__sh_type') }}
    WHERE sh_type_category_code = 'C'
),

-- Monthly average daily CD balances from fact_daily_balance snapshots
cd_balances_monthly AS (
    SELECT
        DATE_TRUNC('month', fdb.balance_date)  AS balance_month,
        st.sh_type_description,
        COUNT(DISTINCT fdb.product_serial)     AS cd_count,
        AVG(fdb.balance)                       AS avg_daily_balance,
        SUM(fdb.balance)                       AS sum_daily_balances,
        COUNT(DISTINCT fdb.balance_date)       AS days_with_data
    FROM {{ ref('fact_daily_balance') }} fdb
    INNER JOIN share_types st
        ON st.sh_type_serial = fdb.product_type_serial
    WHERE fdb.product_type_code = 'S'
    GROUP BY 1, 2
),

-- Past CD maturities (last 2 years): CDs whose maturity_date has elapsed
cd_maturities_past AS (
    SELECT
        DATE_TRUNC('month', s.maturity_date)  AS maturity_month,
        st.sh_type_description,
        COUNT(DISTINCT s.share_serial)        AS maturing_cd_count,
        SUM(s.balance)                        AS maturing_cd_balance,
        'PAST'                                AS maturity_type
    FROM {{ ref('stg_keystone__share') }} s
    INNER JOIN share_types st
        ON st.sh_type_serial = s.sh_type_serial
    WHERE s.maturity_date IS NOT NULL
      AND s.maturity_date >= CURRENT_DATE - INTERVAL '2 years'
      AND s.maturity_date < CURRENT_DATE
    GROUP BY 1, 2
),

-- Future CD maturities (next 12 months): open CDs with upcoming maturity
cd_maturities_future AS (
    SELECT
        DATE_TRUNC('month', s.maturity_date)  AS maturity_month,
        st.sh_type_description,
        COUNT(DISTINCT s.share_serial)        AS maturing_cd_count,
        SUM(s.balance)                        AS maturing_cd_balance,
        'FUTURE'                              AS maturity_type
    FROM {{ ref('stg_keystone__share') }} s
    INNER JOIN share_types st
        ON st.sh_type_serial = s.sh_type_serial
    WHERE s.maturity_date IS NOT NULL
      AND s.maturity_date >= CURRENT_DATE
      AND s.maturity_date <= CURRENT_DATE + INTERVAL '12 months'
      AND s.is_closed = FALSE
    GROUP BY 1, 2
),

cd_maturities AS (
    SELECT * FROM cd_maturities_past
    UNION ALL
    SELECT * FROM cd_maturities_future
),

all_months AS (
    SELECT DISTINCT
        maturity_month       AS report_month,
        sh_type_description,
        maturity_type
    FROM cd_maturities
    WHERE maturity_month IS NOT NULL
)

SELECT
    -- Time dimensions
    am.report_month,
    EXTRACT(YEAR    FROM am.report_month)  AS report_year,
    EXTRACT(QUARTER FROM am.report_month)  AS report_quarter,
    EXTRACT(MONTH   FROM am.report_month)  AS report_month_num,

    -- CD type
    am.sh_type_description,
    am.maturity_type,

    -- CD balance metrics (from daily snapshots for the same month)
    cbm.cd_count,
    cbm.avg_daily_balance                  AS total_cd_balance,
    cbm.sum_daily_balances,
    cbm.days_with_data,

    -- Maturity metrics
    COALESCE(cm.maturing_cd_count,   0)    AS maturing_cd_count,
    COALESCE(cm.maturing_cd_balance, 0)    AS maturing_cd_balance,

    -- Cost of Funds rate (TODO: implement from stg_keystone__sh_ytd)
    -- Formula: SUM(annual_dividend / 12) / avg_daily_balance for the month
    -- Blocked until monthly amortization approach is validated with finance.
    CAST(NULL AS DECIMAL(16, 6))           AS cost_of_funds_rate,

    CURRENT_DATE                           AS data_as_of_date

FROM all_months am
LEFT JOIN cd_balances_monthly cbm
    ON  cbm.balance_month    = am.report_month
    AND cbm.sh_type_description = am.sh_type_description
LEFT JOIN cd_maturities cm
    ON  cm.maturity_month    = am.report_month
    AND cm.sh_type_description = am.sh_type_description
    AND cm.maturity_type     = am.maturity_type
