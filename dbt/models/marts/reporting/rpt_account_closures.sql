{#
  rpt_account_closures.sql
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per closed SHARE (close_date IS NOT NULL, within 3-year window).

  Ported from analytics.account_closures_dashboard_v
  (data-lake-queries, feature/matview-usage branch).

  Provides data for:
    - Close reason bar chart
    - Account lifespan analysis (0-30 / 31-90 / 91-365 / 1+ year buckets)
    - Closure volume and trends by branch, employee, period

  Branch / employee attribution:
    Uses int_user_virtual_branch on the share's opened_by_user_serial.
    Note: this reflects who opened the share, not necessarily who closed it.
    Keystone does not reliably track the closing user for shares.

  SIMPLIFICATION vs. Redshift source:
    - Redshift source referenced branch_dim.region and branch_dim.channel_type;
      those enriched attributes don't exist in raw Keystone BRANCH data.
    - closing_balance_estimate was a placeholder (opening_balance) in Redshift;
      it is dropped here. Actual closing balance requires historical snapshots
      from fact_daily_balance (close_date = balance_date).
    - Data-as-of cross join to core.env replaced with CURRENT_DATE.
    See PORTING_NOTES.md.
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
        share_id,
        balance,
        open_date,
        close_date,
        opening_balance,
        opened_by_user_serial,
        is_closed
    FROM {{ ref('stg_keystone__share') }}
    WHERE close_date IS NOT NULL
      AND close_date >= CURRENT_DATE - INTERVAL '3 years'
),

share_types AS (
    SELECT
        sh_type_serial,
        sh_type_description,
        sh_type_category_code,
        sh_type_category
    FROM {{ ref('stg_keystone__sh_type') }}
),

accounts AS (
    SELECT
        account_serial,
        account_number,
        primary_person_serial,
        close_reason_serial
    FROM {{ ref('stg_keystone__account') }}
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
    s.share_id,

    -- Close event date dimensions
    s.close_date,
    DATE_TRUNC('month',   s.close_date)  AS close_month,
    DATE_TRUNC('quarter', s.close_date)  AS close_quarter,
    EXTRACT(YEAR  FROM    s.close_date)  AS close_year,
    EXTRACT(MONTH FROM    s.close_date)  AS close_month_num,

    -- Account
    a.account_serial,
    a.account_number,

    -- Product
    st.sh_type_serial,
    st.sh_type_description,
    st.sh_type_category_code,
    st.sh_type_category,

    -- Close reason
    a.close_reason_serial,
    COALESCE(cr.close_reason_description, 'No Reason Specified')  AS close_reason_description,

    -- Lifecycle metrics
    s.open_date,
    DATEDIFF('day', s.open_date, s.close_date)  AS days_account_open,
    CASE
        WHEN DATEDIFF('day', s.open_date, s.close_date) <=  30 THEN '0-30 days'
        WHEN DATEDIFF('day', s.open_date, s.close_date) <=  90 THEN '31-90 days'
        WHEN DATEDIFF('day', s.open_date, s.close_date) <= 365 THEN '91-365 days'
        ELSE '1+ years'
    END                                          AS account_lifespan_category,

    -- Financials
    s.opening_balance,
    s.balance                                    AS balance_at_snapshot,

    -- Branch / employee (who opened the share)
    vb.effective_branch_name,
    vb.username                                  AS opened_by_username,
    vb.is_virtual_branch,
    p_emp.full_name                              AS employee_name,

    -- Member
    a.primary_person_serial,
    p_member.full_name                           AS member_name,

    -- Aggregate helper
    1                                            AS closure_count,

    CURRENT_DATE                                 AS data_as_of_date

FROM shares s
INNER JOIN accounts a
    ON a.account_serial = s.account_serial
LEFT JOIN share_types st
    ON st.sh_type_serial = s.sh_type_serial
LEFT JOIN close_reasons cr
    ON cr.close_reason_serial = a.close_reason_serial
LEFT JOIN virtual_branches vb
    ON vb.user_serial = s.opened_by_user_serial
LEFT JOIN persons p_emp
    ON p_emp.person_serial = vb.person_serial
LEFT JOIN persons p_member
    ON p_member.person_serial = a.primary_person_serial
