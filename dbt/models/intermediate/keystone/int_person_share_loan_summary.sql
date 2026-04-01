{#
  int_person_share_loan_summary.sql
  ─────────────────────────────────────────────────────────────────────────────
  Aggregates share (deposit) and loan summaries per person.

  Path: PERSON -> ACCOUNT (primary) -> SHARE / LOAN
  Note: There is NO direct PERSON -> SHARE or PERSON -> LOAN FK.
        Must go through ACCOUNT.PRIMARY_PERSON_SERIAL.

  Includes:
    - Open and total product counts
    - Balance aggregates
    - Product type lists (for display)
    - Worst-case delinquency bucket across all loans
#}

WITH person_accounts AS (
    -- Get each person's primary accounts
    SELECT
        a.primary_person_serial AS person_serial,
        a.account_serial
    FROM {{ ref('stg_keystone__account') }} a
),

share_summary AS (
    SELECT
        pa.person_serial,
        COUNT(s.share_serial)                                   AS total_share_count,
        COUNT(s.share_serial) FILTER (WHERE NOT s.is_closed)   AS open_share_count,
        COALESCE(SUM(s.balance) FILTER (WHERE NOT s.is_closed), 0)
                                                                AS total_share_balance,
        STRING_AGG(DISTINCT CASE WHEN NOT s.is_closed THEN sht.sh_type_description END, ', ')
                                                                AS share_product_list
    FROM person_accounts pa
    LEFT JOIN {{ ref('stg_keystone__share') }} s
        ON s.account_serial = pa.account_serial
    LEFT JOIN {{ ref('stg_keystone__sh_type') }} sht
        ON sht.sh_type_serial = s.sh_type_serial
    GROUP BY pa.person_serial
),

loan_summary AS (
    SELECT
        pa.person_serial,
        COUNT(l.loan_serial)                                     AS total_loan_count,
        COUNT(l.loan_serial) FILTER (WHERE NOT l.is_closed)     AS open_loan_count,
        COALESCE(SUM(l.balance) FILTER (WHERE NOT l.is_closed), 0)
                                                                 AS total_loan_balance,
        STRING_AGG(DISTINCT CASE WHEN NOT l.is_closed THEN lnt.ln_type_description END, ', ')
                                                                 AS loan_product_list,

        -- Worst delinquency bucket: rank and pick the most severe
        CASE
            WHEN MAX(l.payment_count_dq_120_and_up) > 0 THEN '120+ Days'
            WHEN MAX(l.payment_count_dq_90_to_119)  > 0 THEN '90-119 Days'
            WHEN MAX(l.payment_count_dq_60_to_89)   > 0 THEN '60-89 Days'
            WHEN MAX(l.payment_count_dq_30_to_59)   > 0 THEN '30-59 Days'
            ELSE 'Current'
        END                                                      AS max_delinquency_bucket
    FROM person_accounts pa
    LEFT JOIN {{ ref('stg_keystone__loan') }} l
        ON l.account_serial = pa.account_serial
    LEFT JOIN {{ ref('stg_keystone__ln_type') }} lnt
        ON lnt.ln_type_serial = l.ln_type_serial
    GROUP BY pa.person_serial
)

SELECT
    ss.person_serial,

    -- Share metrics
    COALESCE(ss.total_share_count, 0)   AS total_share_count,
    COALESCE(ss.open_share_count, 0)    AS open_share_count,
    COALESCE(ss.total_share_balance, 0) AS total_share_balance,
    ss.share_product_list,

    -- Loan metrics
    COALESCE(ls.total_loan_count, 0)    AS total_loan_count,
    COALESCE(ls.open_loan_count, 0)     AS open_loan_count,
    COALESCE(ls.total_loan_balance, 0)  AS total_loan_balance,
    ls.loan_product_list,
    COALESCE(ls.max_delinquency_bucket, 'Current') AS max_delinquency_bucket

FROM share_summary ss
LEFT JOIN loan_summary ls
    ON ls.person_serial = ss.person_serial
