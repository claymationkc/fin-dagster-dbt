{#
  int_person_account_summary.sql
  ─────────────────────────────────────────────────────────────────────────────
  Aggregates account-level counts and dates per person.

  Paths:
    Primary accounts: ACCOUNT.PRIMARY_PERSON_SERIAL = PERSON.SERIAL
    Linked accounts:  AC_PERSON_LINK.PERSON_SERIAL = PERSON.SERIAL

  This intermediate model is ephemeral (no table created).
  It feeds directly into dim_person.
#}

WITH primary_accounts AS (
    SELECT
        p.person_serial,
        COUNT(a.account_serial)  AS primary_account_count,
        MIN(a.open_date)         AS first_account_open_date,
        MAX(a.open_date)         AS newest_account_open_date
    FROM {{ ref('stg_keystone__person') }}  p
    LEFT JOIN {{ ref('stg_keystone__account') }} a
        ON a.primary_person_serial = p.person_serial
    GROUP BY p.person_serial
),

linked_accounts AS (
    SELECT
        apl.person_serial,
        COUNT(DISTINCT apl.account_serial)  AS linked_account_count,
        STRING_AGG(DISTINCT apl.relationship_role, ', ')
                                            AS relationship_role_list,
        MAX(CASE WHEN apl.relationship_role = 'Joint Owner' THEN 1 ELSE 0 END) = 1
                                            AS is_joint_owner
    FROM (
        SELECT
            apl_raw.person_serial,
            apl_raw.account_serial,
            {{ decode_relationship_role('apl_raw.category') }} AS relationship_role
        FROM {{ source('keystone', 'ac_person_link') }} apl_raw
    ) apl
    GROUP BY apl.person_serial
)

SELECT
    pa.person_serial,
    COALESCE(pa.primary_account_count, 0)                                  AS primary_account_count,
    COALESCE(pa.primary_account_count, 0)
        + COALESCE(la.linked_account_count, 0)                             AS total_account_count,
    pa.first_account_open_date,
    pa.newest_account_open_date,
    COALESCE(la.linked_account_count, 0)                                   AS linked_account_count,
    COALESCE(la.is_joint_owner, FALSE)                                     AS is_joint_owner,
    la.relationship_role_list

FROM primary_accounts pa
LEFT JOIN linked_accounts la
    ON la.person_serial = pa.person_serial
