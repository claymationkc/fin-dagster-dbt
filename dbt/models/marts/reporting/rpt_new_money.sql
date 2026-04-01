{#
  rpt_new_money.sql
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per new share opening (new money event).

  Ported from analytics.new_money_report_v + analytics.new_money_v
  (data-lake-queries, feature/matview-usage branch).

  Provides data for:
    - New money total by branch, employee, period
    - YoY / QoQ new money comparisons
    - Active vs. closed share tracking after opening

  Branch/employee resolution:
    Virtual branch routing via int_user_virtual_branch handles channel-based
    overrides (IMS→Online, TCI→Indirect Lending, Infuzion→Mortgage, etc.).

    Two account-level overrides are preserved verbatim from the Redshift source
    (analytics.new_money_report_v):
      1. username='MDM' AND branch='Online'  →  branch_adjusted = 'Whitehaven'
      2. account_number IN ('0002071517','0002082810','0002084170')
         AND share_id IN ('0000','0020')     →  branch_adjusted = 'Collierville',
                                                processor_adjusted = 'sgwyn'
    These hardcoded overrides should be confirmed with the CU and ideally moved
    to a seed table so they don't require code changes when accounts change.

  System user flag:
    Usernames 'ims', 'batch_server', 'rharris', 'bdescoteau' are flagged as
    automated/batch users and are typically filtered out in branch-level reporting.
    QuickSight filter: WHERE is_system_user = FALSE.
    Note: int_user_virtual_branch.is_system_user flags only 'Standard Batch'.
    This model extends that list with the new money-specific usernames.

  30/60/90-day average balances:
    The Redshift source computed these from monthly transaction history
    (new_money_current_month_averages_v). In Snowflake/dbt they are derivable
    from fact_daily_balance once that table is populated:
      30-day avg = AVG(balance) FROM fact_daily_balance
                   WHERE product_serial = share_serial
                   AND balance_date BETWEEN new_money_date AND new_money_date + 30
    These columns are scaffolded as NULL here; a follow-up model or QuickSight
    calculated field should compute them from fact_daily_balance.
    See PORTING_NOTES.md.
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH new_money AS (
    SELECT * FROM {{ ref('int_new_money_openings') }}
),

accounts AS (
    SELECT
        account_serial,
        account_number,
        primary_person_serial
    FROM {{ ref('stg_keystone__account') }}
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
    nm.share_serial,

    -- New money date (certificate = original_date; regular = open_date)
    nm.new_money_date,
    DATE_TRUNC('month',   nm.new_money_date)  AS new_money_month,
    DATE_TRUNC('quarter', nm.new_money_date)  AS new_money_quarter,
    EXTRACT(YEAR  FROM    nm.new_money_date)  AS new_money_year,
    EXTRACT(MONTH FROM    nm.new_money_date)  AS new_money_month_num,

    -- Share dates
    nm.open_date,
    nm.original_date,
    nm.close_date,

    -- Product
    nm.sh_type_serial,
    nm.sh_type_description,
    nm.sh_type_category_code,
    nm.sh_type_category,
    nm.share_id,

    -- Financials
    nm.new_money_amount,
    nm.opening_balance,
    nm.original_amount,
    nm.current_balance,

    -- Account
    nm.account_serial,
    a.account_number,
    a.account_number || 'S' || nm.share_id   AS full_share_id,

    -- Transaction identifiers
    nm.transaction_serial,
    nm.transaction_date,
    nm.monetary_source_code,

    -- Branch / employee (virtual branch resolved)
    vb.username                              AS processor,
    vb.effective_branch_name,
    vb.is_virtual_branch,

    -- Account-level branch overrides (verbatim from analytics.new_money_report_v)
    CASE
        WHEN vb.username = 'MDM'
         AND vb.effective_branch_name = 'Online'                              THEN 'Whitehaven'
        WHEN a.account_number IN ('0002071517', '0002082810', '0002084170')
         AND nm.share_id IN ('0000', '0020')                                  THEN 'Collierville'
        ELSE vb.effective_branch_name
    END                                      AS branch_adjusted,

    CASE
        WHEN a.account_number IN ('0002071517', '0002082810', '0002084170')
         AND nm.share_id IN ('0000', '0020')                                  THEN 'sgwyn'
        ELSE vb.username
    END                                      AS processor_adjusted,

    -- System user flag (automated/batch users; filter out for branch reporting)
    (
        vb.username IN ('ims', 'batch_server', 'rharris', 'bdescoteau')
        OR vb.is_system_user
    )                                        AS is_system_user,

    -- Closure flag
    nm.close_date IS NULL                    AS is_share_open,

    -- Member
    a.primary_person_serial,
    p_member.full_name                       AS member_name,

    -- Employee (person who processed the opening transaction)
    vb_emp.full_name                         AS employee_name,

    -- 30/60/90-day average balances (TODO: compute from fact_daily_balance)
    -- Derivation: AVG(balance) from fact_daily_balance for days 0-30/60/90
    -- after new_money_date for this share_serial.
    CAST(NULL AS DECIMAL(16, 2))             AS avg_balance_30_day,
    CAST(NULL AS DECIMAL(16, 2))             AS avg_balance_60_day,
    CAST(NULL AS DECIMAL(16, 2))             AS avg_balance_90_day

FROM new_money nm
INNER JOIN accounts a
    ON a.account_serial = nm.account_serial
LEFT JOIN virtual_branches vb
    ON vb.user_serial = nm.transaction_user_serial
LEFT JOIN persons p_member
    ON p_member.person_serial = a.primary_person_serial
LEFT JOIN persons vb_emp
    ON vb_emp.person_serial = vb.person_serial
