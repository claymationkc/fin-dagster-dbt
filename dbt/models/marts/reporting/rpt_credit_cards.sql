{#
  rpt_credit_cards.sql
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per credit card LOAN (ln_type_category_code = 'CC').

  Ported from analytics.credit_cards_v (data-lake-queries, feature/matview-usage).

  Credit cards are processed through an external system; only basic details are
  funneled into Keystone. This model covers portfolio overview, credit score
  distribution, balance, and branch/employee attribution.

  SIMPLIFICATION vs. Redshift source:
    analytics.credit_cards_v includes an 'fm_username' field derived from
    FM_ACTION → TRANSACTION → USER — the first user who touched the application
    via a posted transaction with category='A'. FM_ACTION is not yet an Airbyte
    source. The fm_username column is omitted here; the three other user fields
    (new_loan_user, processing_user, application_opened_by) cover the same
    attribution use case for most purposes.
    See PORTING_NOTES.md.

  Filter change vs. Redshift:
    Redshift used WHERE UPPER(ln_type.description) LIKE '%CARD%'.
    This model uses WHERE ln_type_category_code = 'CC', which relies on the
    decode_ln_type_category macro and is more explicit. Verify that all credit
    card product types carry category_code = 'CC' in the CU's sh_type table.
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
        application_serial,
        loan_id,
        balance,
        original_balance,
        credit_limit,
        interest_rate,
        open_date,
        close_date,
        opened_by_user_serial,
        processor_user_serial,
        branch_serial,
        credit_score,
        credit_score_category,
        is_closed
    FROM {{ ref('stg_keystone__loan') }}
),

loan_types AS (
    SELECT
        ln_type_serial,
        ln_type_description,
        ln_type_category_code,
        ln_type_category
    FROM {{ ref('stg_keystone__ln_type') }}
),

accounts AS (
    SELECT
        account_serial,
        account_number,
        primary_person_serial
    FROM {{ ref('stg_keystone__account') }}
),

persons AS (
    SELECT person_serial, full_name, first_name, last_name
    FROM {{ ref('stg_keystone__person') }}
),

branches AS (
    SELECT branch_serial, branch_description
    FROM {{ ref('stg_keystone__branch') }}
),

users AS (
    SELECT user_serial, username
    FROM {{ ref('stg_keystone__user') }}
),

apps AS (
    SELECT
        app_serial,
        opened_by_user_serial   AS app_opened_by_user_serial,
        branch_serial           AS app_branch_serial
    FROM {{ ref('stg_keystone__app') }}
)

SELECT
    -- Grain
    l.loan_serial,

    -- Dates
    l.open_date,
    l.close_date,
    l.is_closed,

    -- Product
    lt.ln_type_serial,
    lt.ln_type_description      AS ln_type,
    lt.ln_type_category_code,
    lt.ln_type_category,

    -- Account / Member
    l.account_serial,
    a.account_number || ' L ' || l.loan_id  AS acct,
    p.full_name                 AS primary_name,
    p.last_name,
    p.first_name,
    a.primary_person_serial,

    -- Financials
    l.credit_limit,
    l.credit_limit              AS orig_balance,
    l.balance                   AS loan_balance,
    l.interest_rate             AS rate,
    l.credit_score,
    CASE
        WHEN l.credit_score_category = 'QBJ' THEN 'Equifax Beacon 5.0'
        WHEN l.credit_score_category = 'QBG' THEN 'Equifax FACTA Beacon'
        ELSE l.credit_score_category
    END                         AS score_category,

    -- Branch / Users (loan-level)
    b.branch_description        AS branch_name,
    u_opened.username           AS new_loan_user,
    u_processor.username        AS processing_user,

    -- Application-level attribution
    u_app.username              AS application_opened_by,
    b_app.branch_description    AS app_branch_name,

    -- Tracking keys
    l.application_serial

FROM loans l
INNER JOIN loan_types lt
    ON lt.ln_type_serial = l.ln_type_serial
INNER JOIN accounts a
    ON a.account_serial = l.account_serial
INNER JOIN persons p
    ON p.person_serial = a.primary_person_serial
INNER JOIN branches b
    ON b.branch_serial = l.branch_serial
INNER JOIN users u_opened
    ON u_opened.user_serial = l.opened_by_user_serial
LEFT JOIN users u_processor
    ON u_processor.user_serial = l.processor_user_serial
LEFT JOIN apps app
    ON app.app_serial = l.application_serial
LEFT JOIN users u_app
    ON u_app.user_serial = app.app_opened_by_user_serial
LEFT JOIN branches b_app
    ON b_app.branch_serial = app.app_branch_serial

WHERE lt.ln_type_category_code = 'CC'
