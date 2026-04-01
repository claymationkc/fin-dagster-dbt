{#
  int_new_money_openings.sql — Ephemeral
  ─────────────────────────────────────────────────────────────────────────────
  Identifies the opening deposit transaction for each share.
  One row per share (deduped by earliest matching transaction).

  New money identification logic (ported from analytics.new_money_report_v
  in data-lake-queries, feature/matview-usage branch):

    A share's opening deposit is the MONETARY record where:
      - target_access_key = share.stored_access_key (share channel)
      - transfer_option != 'T' (not a transfer-out)
      - principal > 0 (deposit)
      - transaction.status = 'P' (posted)
      - transaction.posting_date = share.original_date (same calendar day)
      - monetary.new_balance = share.opening_balance (balance settles at opening amount)

    Journal ('J') source transactions are excluded when the same transaction
    contains a negative-principal sibling — this is the reversal pattern that
    disqualifies a journal entry from being treated as true new money.

  SIMPLIFICATION vs. Redshift source:
    analytics.new_money_report_v additionally verifies the OPENING_BALANCE
    field changed from '0.00' via FM_ACTION → FM_FIELD chain. Those audit-log
    tables (FM_ACTION, FM_FIELD) are not yet sourced via Airbyte. The
    new_balance = opening_balance condition is used as the proxy.
    False-positive risk: a re-deposit that happens to equal opening_balance on
    the original_date could be included. In practice this is extremely rare.
    Add fm_action/fm_field verification once those tables are Airbyte sources.
    See PORTING_NOTES.md for details.

  new_money_date (certificate vs. regular share logic):
    - Certificate (sh_type_category_code = 'C'): use original_date
    - All other share types:                     use open_date
#}

WITH shares AS (
    SELECT
        share_serial,
        account_serial,
        sh_type_serial,
        share_id,
        stored_access_key,
        open_date,
        close_date,
        original_date,
        original_amount,
        opening_balance,
        balance                 AS current_balance,
        opened_by_user_serial
    FROM {{ ref('stg_keystone__share') }}
    WHERE opening_balance IS NOT NULL
      AND opening_balance > 0
),

share_types AS (
    SELECT
        sh_type_serial,
        sh_type_category_code,
        sh_type_category,
        sh_type_description
    FROM {{ ref('stg_keystone__sh_type') }}
),

monetary AS (
    SELECT
        monetary_serial,
        transaction_serial,
        target_access_key,
        target_category_code,
        source_code,
        transfer_option_code,
        principal,
        new_balance
    FROM {{ ref('stg_keystone__monetary') }}
    WHERE transfer_option_code != 'T'
      AND principal > 0
      AND target_category_code = 'S'
),

transactions AS (
    SELECT
        transaction_serial,
        posting_date,
        user_serial,
        branch_serial,
        transaction_status_code
    FROM {{ ref('stg_keystone__transaction') }}
    WHERE transaction_status_code = 'P'
),

-- Journal reversals: 'J' source transactions where the same transaction also
-- has a negative-principal monetary record (net-zero entries are not new money).
journal_reversal_transactions AS (
    SELECT DISTINCT m1.transaction_serial
    FROM {{ ref('stg_keystone__monetary') }} m1
    WHERE m1.source_code = 'J'
      AND EXISTS (
          SELECT 1
          FROM {{ ref('stg_keystone__monetary') }} m2
          WHERE m2.transaction_serial = m1.transaction_serial
            AND m2.principal < 0
      )
),

openings AS (
    SELECT
        s.share_serial,
        s.account_serial,
        s.sh_type_serial,
        s.share_id,
        s.open_date,
        s.close_date,
        s.original_date,
        s.original_amount,
        s.opening_balance,
        s.current_balance,
        s.opened_by_user_serial,
        m.monetary_serial,
        m.transaction_serial,
        m.source_code           AS monetary_source_code,
        m.new_balance           AS new_money_amount,
        t.posting_date          AS transaction_date,
        t.user_serial           AS transaction_user_serial,
        t.branch_serial         AS transaction_branch_serial,
        -- Deduplicate: if multiple monetary records match, take the earliest
        ROW_NUMBER() OVER (
            PARTITION BY s.share_serial
            ORDER BY t.posting_date ASC, m.monetary_serial ASC
        )                       AS rn
    FROM shares s
    INNER JOIN monetary m
        ON m.target_access_key = s.stored_access_key
       AND m.new_balance = s.opening_balance
    INNER JOIN transactions t
        ON t.transaction_serial = m.transaction_serial
       AND t.posting_date = s.original_date
    -- Exclude journal reversals
    LEFT JOIN journal_reversal_transactions jr
        ON jr.transaction_serial = m.transaction_serial
       AND m.source_code = 'J'
    WHERE jr.transaction_serial IS NULL
)

SELECT
    o.share_serial,
    o.account_serial,
    o.sh_type_serial,
    o.share_id,
    o.open_date,
    o.close_date,
    o.original_date,
    o.original_amount,
    o.opening_balance,
    o.current_balance,
    o.opened_by_user_serial,
    o.monetary_serial,
    o.transaction_serial,
    o.monetary_source_code,
    o.new_money_amount,
    o.transaction_date,
    o.transaction_user_serial,
    o.transaction_branch_serial,
    st.sh_type_category_code,
    st.sh_type_category,
    st.sh_type_description,
    -- Certificate vs. regular share date logic (core new money business rule)
    CASE
        WHEN st.sh_type_category_code = 'C' THEN o.original_date
        ELSE o.open_date
    END AS new_money_date

FROM openings o
LEFT JOIN share_types st ON st.sh_type_serial = o.sh_type_serial
WHERE o.rn = 1
