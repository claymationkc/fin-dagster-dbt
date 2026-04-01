{#
  rpt_retail_share_activity.sql — IDL-25-23 (Share Activity)
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per SHARE record.

  Provides the data needed for:
    - KPI cards: new checking/savings/business/youth/CD/high yield deposits
    - Close reason bar chart
    - New share counts by category donut chart

  Filters available to QuickSight:
    - effective_branch_name (with virtual branch resolution)
    - employee_name (user who opened the share)
    - open_date (date range, default MTD)

  Branch/Employee resolution chain:
    SHARE.OPENED_BY_USER_SERIAL → USER → virtual branch mapping
    (falls back to ACCOUNT.OPENED_BY_USER_SERIAL if share-level is NULL)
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
        opened_by_user_serial,
        is_closed
    FROM {{ ref('stg_keystone__share') }}
),

accounts AS (
    SELECT
        account_serial,
        opened_by_user_serial  AS account_opened_by_user_serial,
        close_reason_serial,
        primary_person_serial
    FROM {{ ref('stg_keystone__account') }}
),

share_types AS (
    SELECT
        sh_type_serial,
        sh_type_description,
        sh_type_category_code,
        sh_type_category
    FROM {{ ref('stg_keystone__sh_type') }}
),

close_reasons AS (
    SELECT
        close_reason_serial,
        close_reason_description
    FROM {{ ref('stg_keystone__account_close_reason') }}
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
    s.share_serial,

    -- Dates (FK → dim_date)
    s.open_date,
    s.close_date,
    s.maturity_date,

    -- Product
    st.sh_type_serial,
    st.sh_type_description,
    st.sh_type_category_code,
    st.sh_type_category,

    -- Financials
    s.balance,
    s.is_closed,

    -- Branch/Employee resolution (prefer share-level user, fallback to account-level)
    COALESCE(s.opened_by_user_serial, a.account_opened_by_user_serial) AS opened_by_user_serial,
    vb.username                   AS opened_by_username,
    vb.effective_branch_name,
    vb.is_virtual_branch,
    vb.raw_branch_description     AS user_physical_branch,

    -- Employee name for Employee tab
    p_emp.full_name               AS employee_name,

    -- Close reason for bar chart
    a.close_reason_serial,
    cr.close_reason_description,

    -- Member
    a.account_serial,
    a.primary_person_serial

FROM shares s
INNER JOIN accounts a
    ON a.account_serial = s.account_serial
LEFT JOIN share_types st
    ON st.sh_type_serial = s.sh_type_serial
LEFT JOIN virtual_branches vb
    ON vb.user_serial = COALESCE(s.opened_by_user_serial, a.account_opened_by_user_serial)
LEFT JOIN close_reasons cr
    ON cr.close_reason_serial = a.close_reason_serial
LEFT JOIN persons p_emp
    ON p_emp.person_serial = vb.person_serial
