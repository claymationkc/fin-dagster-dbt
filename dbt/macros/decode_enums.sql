{#
  decode_enums.sql
  ────────────────────────────────────────────────────────────────────────────
  CASE statement generators for Keystone/Symitar single-character enum codes.

  Usage:  {{ decode_monetary_source('mon.source') }}
          → produces a CASE WHEN ... END expression

  CRITICAL: SOURCE is case-sensitive in Keystone.
    'a' (lowercase) = ACH     ← this is the #1 source of bugs
    'A' (uppercase) = ATM
  ────────────────────────────────────────────────────────────────────────────
#}

-- ── Monetary SOURCE ────────────────────────────────────────────────────────
{% macro decode_monetary_source(column) %}
CASE {{ column }}
    WHEN 'T' THEN 'Teller'
    WHEN 'a' THEN 'ACH'
    WHEN 'A' THEN 'ATM'
    WHEN 'B' THEN 'Bill Pay'
    WHEN 'H' THEN 'Home Banking'
    WHEN 'M' THEN 'Mobile'
    WHEN 'S' THEN 'Shared Branch'
    WHEN 'I' THEN 'IVR'
    WHEN 'D' THEN 'Direct Deposit'
    WHEN 'N' THEN 'ACH Notification'
    WHEN 'V' THEN 'Voice Response'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Monetary CATEGORY ─────────────────────────────────────────────────────
{% macro decode_monetary_category(column) %}
CASE {{ column }}
    WHEN 'D' THEN 'Deposit'
    WHEN 'W' THEN 'Withdrawal'
    WHEN 'P' THEN 'Payment'
    WHEN 'I' THEN 'Insurance'
    WHEN 'F' THEN 'Fee'
    WHEN 'T' THEN 'Transfer'
    WHEN 'S' THEN 'Service Charge'
    WHEN 'A' THEN 'Adjustment'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Monetary TRANSFER_OPTION ──────────────────────────────────────────────
{% macro decode_transfer_option(column) %}
CASE {{ column }}
    WHEN '0' THEN 'Non-Transfer'
    WHEN '1' THEN 'Transfer'
    WHEN '2' THEN 'Transfer From'
    WHEN '3' THEN 'Transfer To'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Monetary TARGET_CATEGORY (Share vs Loan) ──────────────────────────────
{% macro decode_target_category(column) %}
CASE {{ column }}
    WHEN 'S' THEN 'Share'
    WHEN 'L' THEN 'Loan'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Transaction STATUS ────────────────────────────────────────────────────
{% macro decode_transaction_status(column) %}
CASE {{ column }}
    WHEN 'P' THEN 'Posted'
    WHEN 'V' THEN 'Voided'
    WHEN 'H' THEN 'Hold'
    WHEN 'D' THEN 'Draft'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Transaction CATEGORY ──────────────────────────────────────────────────
{% macro decode_transaction_category(column) %}
CASE {{ column }}
    WHEN 'D' THEN 'Deposit'
    WHEN 'W' THEN 'Withdrawal'
    WHEN 'P' THEN 'Payment'
    WHEN 'T' THEN 'Transfer'
    WHEN 'M' THEN 'Miscellaneous'
    WHEN 'F' THEN 'Fee'
    WHEN 'S' THEN 'Sweep'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person GENDER ─────────────────────────────────────────────────────────
{% macro decode_gender(column) %}
CASE {{ column }}
    WHEN 'M' THEN 'Male'
    WHEN 'F' THEN 'Female'
    WHEN 'U' THEN 'Unknown'
    WHEN 'N' THEN 'Non-Binary'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person MARITAL_STATUS ─────────────────────────────────────────────────
{% macro decode_marital_status(column) %}
CASE {{ column }}
    WHEN 'S' THEN 'Single'
    WHEN 'M' THEN 'Married'
    WHEN 'D' THEN 'Divorced'
    WHEN 'W' THEN 'Widowed'
    WHEN 'U' THEN 'Unknown'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person CITIZENSHIP_STATUS ─────────────────────────────────────────────
{% macro decode_citizenship_status(column) %}
CASE {{ column }}
    WHEN 'C' THEN 'Citizen'
    WHEN 'R' THEN 'Resident'
    WHEN 'N' THEN 'Non-Resident'
    WHEN 'U' THEN 'Unknown'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person TIN_TYPE ───────────────────────────────────────────────────────
{% macro decode_tin_type(column) %}
CASE {{ column }}
    WHEN 'S' THEN 'SSN'
    WHEN 'E' THEN 'EIN'
    WHEN 'I' THEN 'ITIN'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person CATEGORY (member vs non-member) ────────────────────────────────
{% macro decode_person_category(column) %}
CASE {{ column }}
    WHEN '0' THEN 'No Relationship'
    WHEN '1' THEN 'Member'
    WHEN '2' THEN 'Staff'
    WHEN '3' THEN 'Sponsor'
    WHEN '4' THEN 'SEG'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Person MARKETING_OPT_OUT ──────────────────────────────────────────────
{% macro decode_marketing_opt_out(column) %}
CASE {{ column }}
    WHEN 'Y' THEN 'Opted Out'
    WHEN 'N' THEN 'Opted In'
    ELSE 'Unknown'
END
{% endmacro %}

-- ── Person ESIGN_CONSENT ──────────────────────────────────────────────────
{% macro decode_esign_consent(column) %}
CASE {{ column }}
    WHEN 'Y' THEN 'Consented'
    WHEN 'N' THEN 'Not Consented'
    ELSE 'Unknown'
END
{% endmacro %}

-- ── AC_PERSON_LINK CATEGORY (relationship role) ───────────────────────────
{% macro decode_relationship_role(column) %}
CASE {{ column }}
    WHEN 'J' THEN 'Joint Owner'
    WHEN 'B' THEN 'Beneficiary'
    WHEN 'T' THEN 'Trustee'
    WHEN 'G' THEN 'Guardian'
    WHEN 'P' THEN 'Power of Attorney'
    WHEN 'C' THEN 'Cosigner'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Generic STATUS (A=Active, I=Inactive, C=Closed) ──────────────────────
{% macro decode_generic_status(column) %}
CASE {{ column }}
    WHEN 'A' THEN 'Active'
    WHEN 'I' THEN 'Inactive'
    WHEN 'C' THEN 'Closed'
    WHEN 'O' THEN 'Open'
    WHEN 'D' THEN 'Delinquent'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Max delinquency bucket (from LOAN DQ count columns) ──────────────────
{% macro decode_delinquency_bucket(dq_30, dq_60, dq_90, dq_120) %}
CASE
    WHEN {{ dq_120 }} > 0 THEN '120+ Days'
    WHEN {{ dq_90 }}  > 0 THEN '90-119 Days'
    WHEN {{ dq_60 }}  > 0 THEN '60-89 Days'
    WHEN {{ dq_30 }}  > 0 THEN '30-59 Days'
    ELSE 'Current'
END
{% endmacro %}

-- ── Loan COLLECTION_STATUS ────────────────────────────────────────────────
{% macro decode_collection_status(column) %}
CASE {{ column }}
    WHEN 'O' THEN 'Normal'
    WHEN 'D' THEN 'Delinquent'
    WHEN 'C' THEN 'Charged Off'
    WHEN 'W' THEN 'Written Off'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Applicant CATEGORY ────────────────────────────────────────────────────
{% macro decode_applicant_category(column) %}
CASE {{ column }}
    WHEN '0' THEN 'Primary'
    WHEN '1' THEN 'Co-Borrower'
    WHEN '2' THEN 'Guarantor'
    WHEN '3' THEN 'Entity'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Credit Pull BUREAU ─────────────────────────────────────────────────────
{% macro decode_credit_pull_bureau(column) %}
CASE {{ column }}
    WHEN '-'   THEN 'None'
    WHEN 'X'   THEN 'Experian'
    WHEN 'T'   THEN 'TransUnion'
    WHEN 'Q'   THEN 'Equifax'
    WHEN 'C'   THEN 'ChexSystems'
    WHEN 'XCP' THEN 'Experian Credit Profile'
    WHEN 'XMS' THEN 'Experian MLA Standalone'
    WHEN 'XFS' THEN 'Experian FastStart'
    WHEN 'XAU' THEN 'Experian Address Update'
    WHEN 'XBE' THEN 'Experian Bullseye'
    WHEN 'XCR' THEN 'Experian Collection Report'
    WHEN 'TCR' THEN 'TransUnion Credit Report'
    WHEN 'TCC' THEN 'TransUnion Collection Credit Report'
    WHEN 'TAR' THEN 'TransUnion Account Reporting Review'
    WHEN 'TIP' THEN 'TransUnion Instant Prescreen'
    WHEN 'THR' THEN 'TransUnion High Risk Fraud Search'
    WHEN 'QCR' THEN 'Equifax Credit Report'
    WHEN 'QMS' THEN 'Equifax MLA Standalone'
    WHEN 'CCR' THEN 'ChexSystems Consumer Report'
    WHEN 'CBR' THEN 'ChexSystems Business Report'
    WHEN 'CBZ' THEN 'ChexSystems BizChex Report'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Credit Pull STATUS ─────────────────────────────────────────────────────
{% macro decode_credit_pull_status(column) %}
CASE {{ column }}
    WHEN '-' THEN 'None'
    WHEN 'Q' THEN 'Queued'
    WHEN 'R' THEN 'Retry Required'
    WHEN 'C' THEN 'Cancelled'
    WHEN 'F' THEN 'Failed'
    WHEN 'P' THEN 'Completed'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Withdrawn Indicator (APP / LOAN_REQUEST) ──────────────────────────────
{% macro decode_withdrawn_indicator(column) %}
CASE {{ column }}
    WHEN 'Y' THEN 'Withdrawn'
    WHEN 'N' THEN 'Active'
    ELSE 'Unknown (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── SH_TYPE CATEGORY (share product category) ──────────────────────────
{% macro decode_sh_type_category(column) %}
CASE {{ column }}
    WHEN 'D' THEN 'Checking'
    WHEN 'S' THEN 'Savings'
    WHEN 'C' THEN 'Certificate'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── LN_TYPE CATEGORY (loan product category) ────────────────────────────
{% macro decode_ln_type_category(column) %}
CASE {{ column }}
    WHEN 'CD' THEN 'Consumer Direct'
    WHEN 'CI' THEN 'Consumer Indirect'
    WHEN 'CU' THEN 'Consumer Unsecured'
    WHEN 'RE' THEN 'Real Estate'
    WHEN 'CM' THEN 'Commercial'
    WHEN 'CC' THEN 'Credit Card'
    WHEN 'LC' THEN 'Line of Credit'
    ELSE 'Other (' || CAST({{ column }} AS VARCHAR) || ')'
END
{% endmacro %}

-- ── Cross-database date subtraction ──────────────────────────────────────
{# Returns an expression for: <date_column> minus N days (cross-db safe) #}
{% macro subtract_days(date_col, n_days) %}
    {% if target.type == 'snowflake' %}
        DATEADD(day, -{{ n_days }}, {{ date_col }})
    {% elif target.type == 'duckdb' %}
        ({{ date_col }}) - INTERVAL '{{ n_days }} days'
    {% else %}
        {{ date_col }} - INTERVAL '{{ n_days }}' DAY
    {% endif %}
{% endmacro %}

-- ── Cross-database string aggregation ────────────────────────────────────
{# Wraps dbt_utils.listagg with a sensible default separator #}
{% macro string_agg(column, separator=', ', order_by=none) %}
    {{ dbt_utils.listagg(measure=column, delimiter_text="'" ~ separator ~ "'", order_by_clause=order_by) }}
{% endmacro %}
