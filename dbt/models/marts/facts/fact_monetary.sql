{#
  fact_monetary.sql — Core financial transaction fact
  ─────────────────────────────────────────────────────────────────────────────
  Grain: one row per MONETARY record (61M rows in production).

  Materialization: incremental (new rows appended, duplicates merged by unique_key)
  Cluster key: posting_date (Snowflake; DuckDB ignores this)

  Incremental strategy:
    Watermark on posting_date with a {{ var('incremental_lookback_days') }}-day
    lookback to catch late-arriving DB2 records that replicate after cutover.
    unique_key = monetary_serial ensures idempotency — re-running won't duplicate.

  CRITICAL JOIN PATTERN — STORED_ACCESS_KEY:
    MONETARY.target_access_key is a VARCHAR(200) that matches either:
      SHARE.stored_access_key  (when target_category = 'S')
      LOAN.stored_access_key   (when target_category = 'L')
    This is NOT a normal FK. Always LEFT JOIN both and COALESCE the result.

  CRITICAL: SOURCE is case-sensitive in Keystone:
    'a' (lowercase) = ACH
    'A' (uppercase) = ATM
    Decoding is done in stg_keystone__monetary via macro.

  TRANSACTION.STATUS = 'P' filter:
    Only posted transactions are included. Voided transactions are excluded.
    This is enforced via the is_posted column in stg_keystone__transaction.
#}

{{
    config(
        materialized  = 'incremental',
        unique_key    = 'monetary_serial',
        on_schema_change = 'fail',
        cluster_by    = ['posting_date'],
    )
}}

WITH transactions AS (
    SELECT
        transaction_serial,
        posting_date,
        effective_date,
        transaction_status_code,
        transaction_status,
        transaction_category_code,
        transaction_category,
        branch_serial,
        user_serial
    FROM {{ ref('stg_keystone__transaction') }}
    WHERE is_posted = TRUE
    {% if is_incremental() %}
        AND posting_date >= {{ subtract_days(
            "(SELECT MAX(posting_date) FROM " ~ this ~ ")",
            var('incremental_lookback_days', 3)
        ) }}
    {% endif %}
),

monetary AS (
    SELECT
        m.monetary_serial,
        m.transaction_serial,
        m.target_access_key,
        m.target_category_code,
        m.target_category,
        m.source_code,
        m.source_description,
        m.category_code,
        m.category_description,
        m.transfer_option_code,
        m.transfer_option_description,
        m.sub_category_code,
        m.reg_e_option,
        m.principal,
        m.interest,
        m.impound,
        m.late_fee,
        m.other_charges,
        m.fee,
        m.total_amount
    FROM {{ ref('stg_keystone__monetary') }} m
    -- Only bring in monetary rows whose transactions are in scope
    INNER JOIN transactions t
        ON t.transaction_serial = m.transaction_serial
),

-- STORED_ACCESS_KEY join: try Share first, then Loan
-- TARGET_CATEGORY tells us which table to expect, but we LEFT JOIN both
-- to surface any data quality issues (unresolvable access keys).
share_targets AS (
    SELECT
        s.stored_access_key,
        s.share_serial              AS target_share_serial,
        s.share_id                  AS target_share_id,
        s.account_serial,
        s.sh_type_serial
    FROM {{ ref('stg_keystone__share') }} s
),

loan_targets AS (
    SELECT
        l.stored_access_key,
        l.loan_serial               AS target_loan_serial,
        l.loan_id                   AS target_loan_id,
        l.account_serial,
        l.ln_type_serial
    FROM {{ ref('stg_keystone__loan') }} l
),

accounts AS (
    SELECT
        account_serial,
        account_number,
        primary_person_serial
    FROM {{ ref('stg_keystone__account') }}
),

persons AS (
    SELECT
        person_serial,
        full_name AS member_name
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

share_types AS (
    SELECT sh_type_serial, sh_type_description
    FROM {{ ref('stg_keystone__sh_type') }}
),

loan_types AS (
    SELECT ln_type_serial, ln_type_description
    FROM {{ ref('stg_keystone__ln_type') }}
),

-- Resolve the target account and product type from the access key
resolved AS (
    SELECT
        m.*,
        t.posting_date,
        t.effective_date,
        t.transaction_status_code,
        t.transaction_status,
        t.transaction_category_code,
        t.transaction_category,
        t.branch_serial,
        t.user_serial,

        -- Share resolution
        sh.target_share_serial,
        sh.target_share_id,
        sh_acct.account_serial     AS share_account_serial,
        sh_acct.account_number     AS share_account_number,
        sh_acct.primary_person_serial AS share_person_serial,
        sht.sh_type_description    AS share_product_type,

        -- Loan resolution
        ln.target_loan_serial,
        ln.target_loan_id,
        ln_acct.account_serial     AS loan_account_serial,
        ln_acct.account_number     AS loan_account_number,
        ln_acct.primary_person_serial AS loan_person_serial,
        lnt.ln_type_description    AS loan_product_type,

        -- Unified target account (whichever matched)
        COALESCE(sh_acct.account_number, ln_acct.account_number)
                                   AS target_account_number,
        COALESCE(sh_acct.primary_person_serial, ln_acct.primary_person_serial)
                                   AS target_person_serial,
        COALESCE(sht.sh_type_description, lnt.ln_type_description)
                                   AS target_product_type,

        -- Flag unresolvable access keys for data quality monitoring
        (sh.stored_access_key IS NULL AND ln.stored_access_key IS NULL)
                                   AS is_unresolvable_access_key

    FROM monetary m
    INNER JOIN transactions t
        ON t.transaction_serial = m.transaction_serial

    -- STORED_ACCESS_KEY join — LEFT JOIN both, then COALESCE
    LEFT JOIN share_targets sh
        ON sh.stored_access_key = m.target_access_key
        AND m.target_category_code = 'S'
    LEFT JOIN accounts sh_acct
        ON sh_acct.account_serial = sh.account_serial
    LEFT JOIN share_types sht
        ON sht.sh_type_serial = sh.sh_type_serial

    LEFT JOIN loan_targets ln
        ON ln.stored_access_key = m.target_access_key
        AND m.target_category_code = 'L'
    LEFT JOIN accounts ln_acct
        ON ln_acct.account_serial = ln.account_serial
    LEFT JOIN loan_types lnt
        ON lnt.ln_type_serial = ln.ln_type_serial
)

SELECT
    -- ── Keys ─────────────────────────────────────────────────────
    r.monetary_serial,
    r.transaction_serial,

    -- ── Date dimension FK ─────────────────────────────────────────
    r.posting_date,
    r.effective_date,

    -- ── Conformed dimension FKs ───────────────────────────────────
    r.target_person_serial      AS person_serial,          -- FK -> dim_person.person_serial
    r.branch_serial,                                       -- FK → dim_branch.branch_serial
    r.user_serial,                                         -- FK → dim_user.user_serial
    r.target_share_serial       AS share_serial,           -- FK → stg_keystone__share (if S)
    r.target_loan_serial        AS loan_serial,            -- FK → stg_keystone__loan (if L)

    -- ── Transaction context ───────────────────────────────────────
    r.transaction_status_code,
    r.transaction_status,
    r.transaction_category_code,
    r.transaction_category,

    -- ── Monetary classification ───────────────────────────────────
    r.target_category_code,
    r.target_category,
    r.source_code,
    r.source_description,
    r.category_code,
    r.category_description,
    r.transfer_option_code,
    r.transfer_option_description,
    r.sub_category_code,
    r.reg_e_option,

    -- ── Target account context ────────────────────────────────────
    r.target_account_number,
    r.target_product_type,
    r.target_share_id,
    r.target_loan_id,

    -- ── Lookup enrichment (denormalized for BI convenience) ───────
    b.branch_description,
    u.username,
    p.member_name,

    -- ── Amount components ─────────────────────────────────────────
    r.principal,
    r.interest,
    r.impound,
    r.late_fee,
    r.other_charges,
    r.fee,
    r.total_amount,

    -- ── Data quality flag ─────────────────────────────────────────
    r.is_unresolvable_access_key

FROM resolved r
LEFT JOIN branches b ON b.branch_serial = r.branch_serial
LEFT JOIN users    u ON u.user_serial    = r.user_serial
LEFT JOIN persons  p ON p.person_serial  = r.target_person_serial
