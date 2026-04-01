{#
  rpt_loan_debt_protection.sql
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per debt-protection event (loan × insert_type).
  A loan can appear in BOTH unions if it has both an FM_ACTION update and
  an active insurance product at origination.

  Ported from analytics.loan_debt_protection_v
  (data-lake-queries, feature/matview-usage branch).

  Two union legs:
    PurchasedAfterLoan  — debt protection added post-origination, identified
                          via FM_ACTION where operation='U', table_name='LOAN',
                          fm_field.column_name='LIFE_INSURANCE_SERIAL'.
                          transaction.posting_date is used as the event date.
    PurchasedWithLoan   — debt protection present at loan opening; sourced
                          directly from loan.life_insurance_serial or
                          loan.disability_insurance_serial.
                          loan.open_date is used as the event date.

  CREDIT_LIMIT vs ORIGINAL_BALANCE:
    Type serials 2211, 2204-2209, 404 use credit_limit as the loan amount
    (revolving products). All others use original_balance.
    Confirm these serials are still current in production.
#}

{{
    config(
        materialized = 'table',
    )
}}

-- ── PurchasedAfterLoan ────────────────────────────────────────────────────
WITH purchased_after AS (
    SELECT
        a.account_number                                             AS acct,
        'PurchasedAfterLoan'                                         AS insert_type,
        l.loan_id                                                    AS lnid,
        t.posting_date                                               AS trans_date,
        lli.life_insurance_description                               AS debt_protection,
        COALESCE(emp.first_name, '') || ' ' || COALESCE(emp.last_name, '')
                                                                     AS opened_by_user,
        br.branch_description                                               AS branch,
        app_br.branch_description                                           AS app_branch,
        app_u.username                                               AS app_user,
        l.loan_serial,
        lnt.ln_type_description                                      AS loan_type,
        CASE
            WHEN l.ln_type_serial IN (2211,2204,2205,2206,2207,2208,2209,404)
            THEN l.credit_limit
            ELSE l.original_balance
        END                                                          AS loan_amount

    FROM {{ ref('stg_keystone__fm_field') }}     ff
    INNER JOIN {{ ref('stg_keystone__fm_action') }} fa
        ON fa.fm_action_serial   = ff.fm_action_serial
       AND fa.operation_code     = 'U'
       AND fa.table_name         = 'LOAN'
       AND ff.column_name        = 'LIFE_INSURANCE_SERIAL'
    INNER JOIN {{ ref('stg_keystone__transaction') }} t
        ON t.transaction_serial  = fa.transaction_serial
    INNER JOIN {{ ref('stg_keystone__loan') }}    l
        ON l.loan_serial         = fa.target_serial
    INNER JOIN {{ ref('stg_keystone__ln_life_insurance') }} lli
        ON lli.life_insurance_serial = l.life_insurance_serial
       AND lli.life_insurance_description IN (
           'Single Life Only',
           'Joint Life Only',
           'Joint debt plus life',
           'Co-Borrower Life Only',
           'Co-Borrower Debt Protection',
           'Heloc Co-Borrower Debt Protection',
           'Heloc Co-Borrower Life Only',
           'Heloc Joint Debt Protection',
           'Heloc Joint Life Only',
           'Heloc Single Debt Protection',
           'Heloc Single Life Only'
       )
    INNER JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial      = l.account_serial
    LEFT JOIN {{ ref('stg_keystone__branch') }}   br
        ON br.branch_serial      = t.branch_serial
    LEFT JOIN {{ ref('stg_keystone__user') }}     u
        ON u.user_serial         = t.user_serial
    LEFT JOIN {{ ref('stg_keystone__person') }}   emp
        ON emp.person_serial     = u.person_serial
    LEFT JOIN {{ ref('stg_keystone__ln_type') }}  lnt
        ON lnt.ln_type_serial    = l.ln_type_serial
    LEFT JOIN {{ ref('stg_keystone__loan_request') }} lr
        ON lr.approved_loan_serial = l.loan_serial
    LEFT JOIN {{ ref('stg_keystone__app') }}      app
        ON app.app_serial        = lr.app_serial
    LEFT JOIN {{ ref('stg_keystone__branch') }}   app_br
        ON app_br.branch_serial  = app.branch_serial
    LEFT JOIN {{ ref('stg_keystone__user') }}     app_u
        ON app_u.user_serial     = app.opened_by_user_serial
),

-- ── PurchasedWithLoan ─────────────────────────────────────────────────────
purchased_with AS (
    SELECT
        a.account_number                                             AS acct,
        'PurchasedWithLoan'                                          AS insert_type,
        l.loan_id                                                    AS lnid,
        l.open_date                                                  AS trans_date,
        CASE
            WHEN lli.life_insurance_description IS NULL
            THEN ldi.disability_insurance_description
            WHEN ldi.disability_insurance_description IS NULL
            THEN lli.life_insurance_description
            ELSE 'NA'
        END                                                          AS debt_protection,
        COALESCE(emp.first_name, '') || ' ' || COALESCE(emp.last_name, '')
                                                                     AS opened_by_user,
        br.branch_description                                               AS branch,
        app_br.branch_description                                           AS app_branch,
        app_u.username                                               AS app_user,
        l.loan_serial,
        lnt.ln_type_description                                      AS loan_type,
        CASE
            WHEN l.ln_type_serial IN (2211,2204,2205,2206,2207,2208,2209,404)
            THEN l.credit_limit
            ELSE l.original_balance
        END                                                          AS loan_amount

    FROM {{ ref('stg_keystone__loan') }}          l
    INNER JOIN {{ ref('stg_keystone__account') }} a
        ON a.account_serial      = l.account_serial
    LEFT JOIN {{ ref('stg_keystone__ln_life_insurance') }}  lli
        ON lli.life_insurance_serial = l.life_insurance_serial
    LEFT JOIN {{ ref('stg_keystone__ln_disability_insurance') }} ldi
        ON ldi.disability_insurance_serial = l.disability_insurance_serial
    LEFT JOIN {{ ref('stg_keystone__branch') }}   br
        ON br.branch_serial      = l.branch_serial
    LEFT JOIN {{ ref('stg_keystone__user') }}     u
        ON u.user_serial         = l.opened_by_user_serial
    LEFT JOIN {{ ref('stg_keystone__person') }}   emp
        ON emp.person_serial     = u.person_serial
    LEFT JOIN {{ ref('stg_keystone__ln_type') }}  lnt
        ON lnt.ln_type_serial    = l.ln_type_serial
    LEFT JOIN {{ ref('stg_keystone__loan_request') }} lr
        ON lr.approved_loan_serial = l.loan_serial
    LEFT JOIN {{ ref('stg_keystone__app') }}      app
        ON app.app_serial        = lr.app_serial
    LEFT JOIN {{ ref('stg_keystone__branch') }}   app_br
        ON app_br.branch_serial  = app.branch_serial
    LEFT JOIN {{ ref('stg_keystone__user') }}     app_u
        ON app_u.user_serial     = app.opened_by_user_serial
    WHERE
        lli.life_insurance_description IN (
            'Single Life Only',
            'Joint Life Only',
            'Joint debt plus life',
            'Co-Borrower Life Only',
            'Co-Borrower Debt Protection',
            'Heloc Co-Borrower Debt Protection',
            'Heloc Co-Borrower Life Only',
            'Heloc Joint Debt Protection',
            'Heloc Joint Life Only',
            'Heloc Single Debt Protection',
            'Heloc Single Life Only'
        )
        OR ldi.disability_insurance_description = 'Single debt plus life'
)

SELECT * FROM purchased_after
UNION ALL
SELECT * FROM purchased_with
