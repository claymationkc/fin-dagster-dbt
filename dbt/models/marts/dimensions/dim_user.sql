{#
  dim_user.sql — SCD Type 1 (overwrite)
  ─────────────────────────────────────────────────────────────────────────────
  ~500 rows. Username and status changes are rare; overwrite is appropriate.
  The is_system_user flag identifies "Standard Batch" and other automated users
  so analysts can exclude them from human-activity reports.
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH users AS (
    SELECT * FROM {{ ref('stg_keystone__user') }}
),

persons AS (
    SELECT person_serial, full_name
    FROM {{ ref('stg_keystone__person') }}
),

branches AS (
    SELECT branch_serial, branch_description
    FROM {{ ref('stg_keystone__branch') }}
)

SELECT
    u.user_serial,
    u.username,
    u.user_status_code,
    u.user_status,
    u.branch_serial,
    b.branch_description     AS user_branch_description,
    u.person_serial,
    p.full_name              AS user_full_name,
    u.hire_date,
    u.termination_date,
    u.is_system_user,
    u.last_fm_date

FROM users u
LEFT JOIN persons  p ON p.person_serial  = u.person_serial
LEFT JOIN branches b ON b.branch_serial  = u.branch_serial
