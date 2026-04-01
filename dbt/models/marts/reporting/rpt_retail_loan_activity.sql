{#
  rpt_retail_loan_activity.sql — IDL-25-23 (Loan Activity)
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per LOAN record.

  Provides the data needed for:
    - KPI cards: new consumer direct/indirect/commercial/credit card/LOC loans
    - New loan counts by category bar chart

  Branch/Employee resolution:
    Same virtual branch mapping as share activity.
    Additional loan-specific mappings:
      - Infuzion, ofcusvc-data-bellatrix → "Mortgage" branch

  Note: "New Consumer Real Estate" KPI was removed (9/9/2025).
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH loans AS (
    SELECT
        loan_serial,
        account_serial,
        ln_type_serial,
        balance,
        original_balance,
        credit_limit,
        interest_rate,
        open_date,
        close_date,
        original_funding_date,
        opened_by_user_serial,
        is_closed
    FROM {{ ref('stg_keystone__loan') }}
),

accounts AS (
    SELECT
        account_serial,
        opened_by_user_serial  AS account_opened_by_user_serial,
        primary_person_serial
    FROM {{ ref('stg_keystone__account') }}
),

loan_types AS (
    SELECT
        ln_type_serial,
        ln_type_description,
        ln_type_category_code,
        ln_type_category
    FROM {{ ref('stg_keystone__ln_type') }}
),

virtual_branches AS (
    SELECT * FROM {{ ref('int_user_virtual_branch') }}
),

persons AS (
    SELECT person_serial, full_name
    FROM {{ ref('stg_keystone__person') }}
)

SELECT
    -- Grain
    l.loan_serial,

    -- Dates (FK → dim_date)
    l.open_date,
    l.close_date,
    l.original_funding_date,

    -- Product
    lt.ln_type_serial,
    lt.ln_type_description,
    lt.ln_type_category_code,
    lt.ln_type_category,

    -- Financials
    l.balance,
    l.original_balance,
    l.credit_limit,
    l.interest_rate,
    l.is_closed,

    -- Branch/Employee resolution
    COALESCE(l.opened_by_user_serial, a.account_opened_by_user_serial) AS opened_by_user_serial,
    vb.username                   AS opened_by_username,
    vb.effective_branch_name,
    vb.is_virtual_branch,
    vb.raw_branch_description     AS user_physical_branch,

    -- Employee name for Employee tab
    p_emp.full_name               AS employee_name,

    -- Member
    a.account_serial,
    a.primary_person_serial

FROM loans l
INNER JOIN accounts a
    ON a.account_serial = l.account_serial
LEFT JOIN loan_types lt
    ON lt.ln_type_serial = l.ln_type_serial
LEFT JOIN virtual_branches vb
    ON vb.user_serial = COALESCE(l.opened_by_user_serial, a.account_opened_by_user_serial)
LEFT JOIN persons p_emp
    ON p_emp.person_serial = vb.person_serial
