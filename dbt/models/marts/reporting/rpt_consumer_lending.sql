{#
  rpt_consumer_lending.sql — IDL-25-25 (Consumer Lending Activity)
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per LOAN_REQUEST (same as fact_loan_application).

  Provides the data needed for:
    25.1 — Apps Received: count/amount by channel and product type
    25.2 — Approved vs. Denied: approval %, denial %, by amount
    25.3 — Apps Funded: count/amount by channel (funded = approved_loan_serial IS NOT NULL)

  Business rules:
    - Scope: Consumer Direct (CD) and Consumer Unsecured (CU) only
    - Channels: Physical Branch, Member Connect, Online
    - 25.1/25.2 filter by APPLICATION_DATE
    - 25.3 filters by ORIGINAL_FUNDING_DATE on the LOAN record
    - Requested amount = LOAN_REQUEST.CREDIT_LIMIT

  This model enriches fact_loan_application with channel + funded date,
  pre-filtered to the consumer lending scope.
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH loan_requests AS (
    SELECT
        loan_request_serial,
        app_serial,
        loan_request_ordinal,
        ln_type_serial,
        credit_limit,
        credit_score,
        interest_rate,
        is_approved,
        approved_loan_serial,
        is_withdrawn,
        last_fm_date
    FROM {{ ref('stg_keystone__loan_request') }}
),

apps AS (
    SELECT
        app_serial,
        app_type_serial,
        branch_serial,
        channel_serial,
        application_date,
        opened_by_user_serial,
        is_withdrawn    AS app_is_withdrawn
    FROM {{ ref('stg_keystone__app') }}
),

-- Primary decision per loan request (ORDINAL = 0)
primary_decisions AS (
    SELECT
        loan_request_serial,
        decision_serial,
        decision_type_serial,
        decision_date
    FROM {{ ref('stg_keystone__decision') }}
    WHERE decision_ordinal = 0
),

loan_types AS (
    SELECT
        ln_type_serial,
        ln_type_description,
        ln_type_category_code,
        ln_type_category
    FROM {{ ref('stg_keystone__ln_type') }}
),

decision_types AS (
    SELECT
        decision_type_serial,
        decision_type_description
    FROM {{ ref('stg_keystone__decision_type') }}
),

channels AS (
    SELECT
        app_channel_serial,
        channel_description
    FROM {{ ref('stg_keystone__app_channel') }}
),

branches AS (
    SELECT branch_serial, branch_description
    FROM {{ ref('stg_keystone__branch') }}
),

-- Funded loan details (for 25.3 — funded date)
funded_loans AS (
    SELECT
        loan_serial,
        original_funding_date,
        original_balance   AS funded_amount
    FROM {{ ref('stg_keystone__loan') }}
    WHERE original_funding_date IS NOT NULL
)

SELECT
    -- Grain
    lr.loan_request_serial,

    -- Application context
    a.app_serial,
    a.application_date,
    lr.loan_request_ordinal,

    -- Product
    lt.ln_type_serial,
    lt.ln_type_description,
    lt.ln_type_category_code,
    lt.ln_type_category,

    -- Channel
    ch.app_channel_serial,
    ch.channel_description,

    -- Branch
    a.branch_serial,
    b.branch_description,

    -- Financials
    lr.credit_limit               AS requested_amount,
    lr.credit_score,
    lr.interest_rate,

    -- Decision outcome
    pd.decision_serial,
    pd.decision_date,
    pd.decision_type_serial,
    dt.decision_type_description,
    lr.is_approved,
    lr.is_withdrawn,
    a.app_is_withdrawn,

    -- Funding (for 25.3)
    lr.approved_loan_serial,
    fl.original_funding_date      AS funded_date,
    fl.funded_amount,
    lr.approved_loan_serial IS NOT NULL AS is_funded,

    -- Watermark
    lr.last_fm_date

FROM loan_requests lr
INNER JOIN apps a
    ON a.app_serial = lr.app_serial
INNER JOIN loan_types lt
    ON lt.ln_type_serial = lr.ln_type_serial
LEFT JOIN primary_decisions pd
    ON pd.loan_request_serial = lr.loan_request_serial
LEFT JOIN decision_types dt
    ON dt.decision_type_serial = pd.decision_type_serial
LEFT JOIN channels ch
    ON ch.app_channel_serial = a.channel_serial
LEFT JOIN branches b
    ON b.branch_serial = a.branch_serial
LEFT JOIN funded_loans fl
    ON fl.loan_serial = lr.approved_loan_serial
-- Scope: Consumer Direct + Consumer Unsecured only
WHERE lt.ln_type_category_code IN ('CD', 'CU')
