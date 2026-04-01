# Porting Notes: data-lake-queries → Snowflake dbt

This document describes the logic ported from the legacy Redshift repository
(`data-lake-queries`, branch `feature/matview-usage`) into this dbt project,
the simplifications made, and what a human reviewer needs to verify before
treating each model as production-ready.

---

## What was ported

| Redshift source | dbt equivalent | Status |
|---|---|---|
| `analytics.new_money_v` + `analytics.new_money_report_v` | `int_new_money_openings` → `rpt_new_money` | ✅ Ported with simplification |
| `analytics.new_money_current_month_averages_v` | `rpt_new_money` (30/60/90 columns NULL) | ⚠️ Partial — see below |
| `analytics.credit_cards_v` | `rpt_credit_cards` | ✅ Ported with simplification |
| `analytics.account_closures_dashboard_v` | `rpt_account_closures` | ✅ Ported with simplification |
| `analytics.finance_certificates_dashboard_v` | `rpt_finance_certificates` | ✅ Ported with simplification |
| `analytics.loan_debt_protection_v` | — | 🚫 Blocked — see below |
| `sp_refresh_new_money_report_historical` | `rpt_new_money` (incremental TODO) | ⚠️ Partial — see below |

---

## Staging model changes

Three staging models were updated to expose columns needed by the new reporting
models. These columns exist in the raw Keystone source tables and were simply
not selected previously.

### `stg_keystone__share`
Added: `opening_balance`, `original_amount`, `original_date`

- `opening_balance` — balance at the time the share was opened; the key signal
  for new money identification
- `original_amount` — the face value of the CD at issuance
- `original_date` — the date a CD was originated (may differ from `open_date`
  when a CD is renewed); certificates use this date for new money attribution

### `stg_keystone__monetary`
Added: `new_balance`, `effective_date`

- `new_balance` — the running balance of the target product after this
  transaction posts; used to match the opening deposit to `opening_balance`
- `effective_date` — the value date of the transaction; may differ from
  `posting_date` for future-dated entries; used in 30/60/90-day avg calculations

### `stg_keystone__loan`
Added: `credit_score`, `credit_score_category`, `processor_user_serial`, `branch_serial`

- `credit_score` / `credit_score_category` — pulled credit score and bureau model
  code; decoded in `rpt_credit_cards` (QBJ → Equifax Beacon 5.0, etc.)
- `processor_user_serial` — user who processed the loan (distinct from opener)
- `branch_serial` — the branch the loan is associated with (used in credit cards report)

---

## New Money (`rpt_new_money` + `int_new_money_openings`)

### Original sources
- `data-lake-queries/redshift/analytics/views/analytics.new_money_report_v.sql`
- `data-lake-queries/redshift/analytics/views/analytics.new_money_v.sql`
- `data-lake-queries/redshift/procedures/sp_refresh_new_money_amounts.sql`
- `data-lake-queries/redshift/procedures/sp_refresh_new_money_report_historical.sql`
- `data-lake-queries/redshift/procedures/README.md`

### Core logic (fully ported)

**New money identification:**
A share's opening deposit is identified as the `MONETARY` record where:
1. `target_access_key = SHARE.stored_access_key` (deposit channel)
2. `transfer_option != 'T'` (not a transfer-out)
3. `principal > 0` (credit)
4. `TRANSACTION.status = 'P'` (posted)
5. `TRANSACTION.posting_date = SHARE.original_date` (same calendar day)
6. `MONETARY.new_balance = SHARE.opening_balance` (balance settles at opening amount)

Journal reversals (`source = 'J'`) are excluded when the same transaction
contains a negative-principal sibling — these are net-zero journal entries that
are not true new money.

**Certificate vs. regular share date logic (fully ported):**
- Certificate (`sh_type_category_code = 'C'`): `new_money_date = original_date`
- All other shares: `new_money_date = open_date`
This distinction matters for monthly attribution — a CD opened in July but
with an `original_date` in June belongs to June's new money.

**Branch overrides (fully ported from `analytics.new_money_report_v`):**
- `username = 'MDM'` AND `branch = 'Online'` → `branch_adjusted = 'Whitehaven'`
- `account_number IN ('0002071517','0002082810','0002084170')` AND
  `share_id IN ('0000','0020')` → `branch_adjusted = 'Collierville'`,
  `processor_adjusted = 'sgwyn'`

These are hardcoded in `rpt_new_money.sql`. They should be confirmed still
valid with the CU and ideally promoted to a seed table so changes don't require
code deployments.

**System user flag (fully ported):**
Usernames `'ims', 'batch_server', 'rharris', 'bdescoteau'` are flagged as
`is_system_user = TRUE`. Filter these out in QuickSight for branch-level
reporting.

### Simplifications / gaps

**FM_ACTION / FM_FIELD verification (not ported):**
The Redshift `new_money_report_v` added an `INNER JOIN core.fm_action` and
`INNER JOIN core.fm_field` chain to verify that the `OPENING_BALANCE` field
was updated from `'0.00'` to a positive value in the same transaction. This
is the most precise way to detect the opening deposit.

In this dbt model, `monetary.new_balance = share.opening_balance` is used as
the proxy. The false-positive risk is a re-deposit on `original_date` that
happens to equal `opening_balance` — in practice this is extremely rare given
the combination of date and amount constraints.

**To add FM_ACTION/FM_FIELD verification:**
1. Add `fm_action` and `fm_field` as Airbyte sources in `_keystone__sources.yml`
2. Create `stg_keystone__fm_action.sql` and `stg_keystone__fm_field.sql`
3. Update `int_new_money_openings.sql` to add the JOIN:
   ```sql
   INNER JOIN stg_keystone__fm_action fa
       ON fa.transaction_serial = t.transaction_serial
      AND fa.table_name = 'SHARE'
      AND fa.operation = 'U'
      AND fa.target_access_key = s.stored_access_key
   INNER JOIN stg_keystone__fm_field ff
       ON ff.fm_action_serial = fa.fm_action_serial
      AND ff.column_name = 'OPENING_BALANCE'
      AND ff.old_contents = '0.00'
      AND ff.new_contents::DECIMAL = s.opening_balance
   ```

**30/60/90-day average balances (not yet implemented):**
The Redshift `new_money_current_month_averages_v` computed these by aggregating
transaction principals weighted by the number of days before each window closes.
The calculation logic is complex but the output is straightforward.

In Snowflake/dbt these are derivable from `fact_daily_balance` once it has
sufficient history:
```sql
-- 30-day average for a given share
AVG(balance) FILTER (WHERE balance_date BETWEEN new_money_date AND new_money_date + 30)
```

`rpt_new_money` scaffolds `avg_balance_30_day`, `avg_balance_60_day`,
`avg_balance_90_day` as `NULL`. These can be computed as a downstream
QuickSight calculated field once `fact_daily_balance` is populated, or as
a secondary reporting model.

**Historical snapshot path (partially addressed):**
The Redshift procedure `sp_refresh_new_money_report_historical()` merged monthly
snapshot data (from `curated.monetary_fact_historical`) into a permanent table.
In this dbt project, `snap_share` and `snap_loan` (dbt snapshots) serve the
same purpose. The full historical backfill path using `fact_daily_balance
--full-refresh` covers this.

### How to verify
1. Pick a known new money month (e.g., the most recently closed month).
2. Query `rpt_new_money WHERE new_money_month = '<YYYY-MM-01>'`.
3. Compare total `SUM(new_money_amount)` and `COUNT(share_serial)` against the
   corresponding month in `analytics.new_money_report_historical` in Redshift.
4. Spot-check 3-5 individual shares: confirm `share_serial`, `new_money_date`,
   `new_money_amount`, `branch_adjusted`, `processor_adjusted` match.
5. Verify the system user filter — rows with `is_system_user = TRUE` should
   match the filter applied in the legacy QuickSight dataset.

---

## Credit Cards (`rpt_credit_cards`)

### Original source
`data-lake-queries/redshift/analytics/views/analytics.credit_cards_v.sql`

### Logic (fully ported)

Joins `LOAN → ACCOUNT → PERSON → BRANCH → USER (opened_by) → USER (processor)
→ APP → USER (app opener) → BRANCH (app branch)`.

Decodes `credit_score_category` codes inline:
- `'QBJ'` → `'Equifax Beacon 5.0'`
- `'QBG'` → `'Equifax FACTA Beacon'`

**Filter change:** Redshift used `WHERE UPPER(ln_type.description) LIKE '%CARD%'`.
This model uses `WHERE ln_type_category_code = 'CC'` (relies on
`decode_ln_type_category` macro). These should produce the same result — verify
by comparing row counts between the two.

### Simplification

**fm_username (not ported):**
The Redshift source computed `fm_username` as the username of the first user who
touched the application via a posted transaction with `category = 'A'`, joined
through `FM_ACTION`. This requires `FM_ACTION` as an Airbyte source (same
dependency as new money verification above). `application_opened_by` covers
the primary use case.

### How to verify
1. Compare `COUNT(*)` against `SELECT COUNT(*) FROM analytics.credit_cards_v` in Redshift.
2. Verify the `ln_type_category_code = 'CC'` filter captures the same loans as
   `UPPER(description) LIKE '%CARD%'` — run both filters and compare.
3. Spot-check 3-5 loans: confirm `loan_serial`, `credit_score`, `branch_name`,
   `new_loan_user` match.

---

## Account Closures (`rpt_account_closures`)

### Original source
`data-lake-queries/redshift/analytics/views/analytics.account_closures_dashboard_v.sql`

### Logic (fully ported)

Filter: `close_date IS NOT NULL AND close_date >= DATEADD('year', -3, CURRENT_DATE)`.
This 3-year window matches the Redshift source.

`close_reason_description` comes from `ACCOUNT.close_reason_serial → ACCOUNT_CLOSE_REASON`.
The Redshift source joined through `account_dim.fk_close_reason_key`; this
model joins directly from `stg_keystone__account.close_reason_serial`.

`account_lifespan_category` buckets match the Redshift source exactly:
`0-30 days / 31-90 days / 91-365 days / 1+ years`.

Branch attribution uses `int_user_virtual_branch` on `share.opened_by_user_serial`
(consistent with `rpt_retail_share_activity`).

### Simplifications

- `branch.region` and `branch.channel_type`: referenced in Redshift's enriched
  `branch_dim` but do not exist in the raw Keystone `BRANCH` table. Not included.
- `closing_balance_estimate`: the Redshift source used `opening_balance` as a
  placeholder comment. Dropped — `balance_at_snapshot` (current balance from
  staging) is a better proxy, though true closing balance requires
  `fact_daily_balance WHERE balance_date = close_date`.
- `data_as_of_date` was a cross-join to `core.env.posting_date` in Redshift;
  replaced with `CURRENT_DATE`.

### How to verify
1. Compare total `COUNT(*)` for a given close month against Redshift source.
2. Verify `close_reason_description` distribution matches for a sample month.
3. Confirm `account_lifespan_category` bucket logic produces expected proportions.

---

## Finance Certificates (`rpt_finance_certificates`)

### Original source
`data-lake-queries/redshift/analytics/views/analytics.finance_certificates_dashboard_v.sql`

### Logic (fully ported)

**CD maturity schedule (fully ported):**
- Past 2 years: `sh_type_category_code = 'C'` AND `maturity_date >= today - 2yr`
  AND `maturity_date < today`, grouped by `(maturity_month, sh_type_description)`.
- Future 12 months: same but `maturity_date >= today AND maturity_date <= today + 12mo`
  AND `is_closed = FALSE`.

**CD balance by month (ported via `fact_daily_balance`):**
Redshift used `curated.monetary_daily_snapshots`. This model uses
`fact_daily_balance` (the dbt equivalent) aggregated by month.
Column mapping: `avg_daily_balance → total_cd_balance`, `sum_daily_balances`,
`days_with_data` (data quality: should equal days in month when fully loaded).

### Simplifications

**Cost of Funds rate (not implemented):**
The Redshift source had the dividend calculation commented out — it was never
implemented. `cost_of_funds_rate` is `NULL` here too.

Planned path to implement:
```sql
-- Monthly CoF = (annual_dividend / 12) / avg_daily_balance
-- Join rpt_finance_certificates to stg_keystone__sh_ytd:
SELECT
    DATE_TRUNC('month', CURRENT_DATE) AS month,
    st.sh_type_description,
    SUM(ytd.dividend / 12) / NULLIF(AVG(fdb.balance), 0) AS monthly_cof_rate
FROM stg_keystone__sh_ytd ytd
JOIN stg_keystone__share s ON s.share_serial = ytd.share_serial
...
```
This assumes equal monthly accrual; confirm with Finance before using.

**maturity_last_date (not available):**
The Redshift `share_fact_v` carried a `maturity_last_date` field for CDs that
have rolled over. This is a derived field not in raw Keystone data. This model
uses `SHARE.maturity_date`, which is the current maturity (whether original or
rolled). For past maturities this means a CD that has rolled over shows its
new maturity date, not the original. This affects the `PAST` maturity bucket.

### How to verify
1. Compare `maturing_cd_count` and `maturing_cd_balance` for the most recent past
   month against Redshift `analytics.finance_certificates_dashboard_v`.
2. Verify future maturity counts for the next 1-3 months seem plausible.
3. Confirm `avg_daily_balance` for a completed month matches known CD portfolio
   balance (e.g., from the balance sheet).

---

## Loan Debt Protection — NOT YET PORTED

### Original source
`data-lake-queries/redshift/analytics/views/analytics.loan_debt_protection_v.sql`

### Why it's blocked

This view requires three sources not yet available in Snowflake via Airbyte:
1. `FM_ACTION` — audit log of field changes; identifies when `LIFE_INSURANCE_SERIAL`
   was updated on a loan (the "purchased after loan" path)
2. `FM_FIELD` — details of each FM_ACTION change
3. `LN_LIFE_INSURANCE` — lookup table for life insurance product names
4. `LN_DISABILITY_INSURANCE` — lookup table for disability insurance product names

### To implement
1. Add all four tables as Airbyte sources and create staging models.
2. Create `rpt_loan_debt_protection.sql` with the two-union pattern from the
   Redshift source:
   - **PurchasedAfterLoan**: `FM_ACTION (operation='U', table='LOAN',
     column='LIFE_INSURANCE_SERIAL') → TRANSACTION → LOAN → LN_LIFE_INSURANCE`
   - **PurchasedWithLoan**: `LOAN → LN_LIFE_INSURANCE + LN_DISABILITY_INSURANCE`
     (filtered to known product names)
3. The hardcoded `loan.type_serial IN (2211, 2204, 2205, 2206, 2207, 2208, 2209, 404)`
   list determines whether to use `credit_limit` vs `original_balance` as the
   loan amount. Confirm these serials are still current and consider promoting to
   a seed table.

---

## General verification checklist

For each ported model, run this against both Snowflake (dbt) and Redshift
(legacy) and compare:

```sql
-- Row count
SELECT COUNT(*) FROM <model>;

-- Null rate on key measures
SELECT
    COUNT(*) FILTER (WHERE <measure> IS NULL) * 100.0 / COUNT(*) AS null_pct
FROM <model>;

-- Date range coverage
SELECT MIN(<date_col>), MAX(<date_col>) FROM <model>;

-- Spot-check known records
SELECT * FROM <model> WHERE <grain_key> IN (<known_serials>);
```

## Open TODOs in priority order

1. **Validate branch overrides** in `rpt_new_money` with the CU — confirm
   the three account numbers and share IDs are still current.
2. **Implement 30/60/90-day averages** in `rpt_new_money` from `fact_daily_balance`.
3. **Implement Cost of Funds rate** in `rpt_finance_certificates` using `stg_keystone__sh_ytd`.
4. **Add FM_ACTION + FM_FIELD + LN_LIFE_INSURANCE + LN_DISABILITY_INSURANCE**
   as Airbyte sources, then implement `rpt_loan_debt_protection`.
5. **Add FM_ACTION/FM_FIELD verification** to `int_new_money_openings` for
   more precise opening deposit identification.
6. **Promote hardcoded lists to seeds**: account number overrides, credit score
   category codes, debt protection product names.
