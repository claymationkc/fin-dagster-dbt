{#
  int_user_virtual_branch.sql — Ephemeral
  ─────────────────────────────────────────────────────────────────────────────
  Resolves the "virtual branch" mapping for the Retail Dashboard (IDL-25-23).

  Business rules (from use_case_context.md):
    - IMS & Narmi usernames    → "Online"
    - TCI                      → "Indirect Lending"
    - Infuzion, ofcusvc-data-bellatrix → "Mortgage"
    - American Way + Parkway   → combined under one label
    - NULL user                → "System User"

  IMPORTANT: The username pattern matching below uses ILIKE for case-insensitive
  matching. If your CU adds new virtual branch users, update the CASE statement.

  TODO: Confirm exact username patterns with the CU — these are inferred from
  the use case doc. The actual usernames may be prefixes (e.g., 'IMS%') or
  exact matches (e.g., 'IMS').
#}

WITH users AS (
    SELECT
        user_serial,
        username,
        branch_serial,
        person_serial,
        is_system_user
    FROM {{ ref('stg_keystone__user') }}
),

branches AS (
    SELECT
        branch_serial,
        branch_description
    FROM {{ ref('stg_keystone__branch') }}
),

resolved AS (
    SELECT
        u.user_serial,
        u.username,
        u.person_serial,
        u.is_system_user,
        u.branch_serial                     AS raw_branch_serial,
        b.branch_description                AS raw_branch_description,

        -- Virtual branch override: username-based routing
        CASE
            WHEN u.username IS NULL
                THEN 'System User'
            WHEN u.is_system_user
                THEN 'System User'
            WHEN LOWER(u.username) LIKE 'ims%'
              OR LOWER(u.username) LIKE 'narmi%'
                THEN 'Online'
            WHEN LOWER(u.username) LIKE 'tci%'
                THEN 'Indirect Lending'
            WHEN LOWER(u.username) LIKE 'infuzion%'
              OR LOWER(u.username) = 'ofcusvc-data-bellatrix'
                THEN 'Mortgage'
            ELSE b.branch_description
        END AS effective_branch_name,

        -- Flag whether this user was overridden
        CASE
            WHEN u.username IS NULL OR u.is_system_user
                THEN TRUE
            WHEN LOWER(u.username) LIKE 'ims%'
              OR LOWER(u.username) LIKE 'narmi%'
              OR LOWER(u.username) LIKE 'tci%'
              OR LOWER(u.username) LIKE 'infuzion%'
              OR LOWER(u.username) = 'ofcusvc-data-bellatrix'
                THEN TRUE
            ELSE FALSE
        END AS is_virtual_branch

    FROM users u
    LEFT JOIN branches b ON b.branch_serial = u.branch_serial
)

SELECT
    user_serial,
    username,
    person_serial,
    is_system_user,
    raw_branch_serial,
    raw_branch_description,
    -- American Way + Parkway consolidation
    CASE
        WHEN effective_branch_name IN ('American Way', 'Parkway')
            THEN 'American Way/Parkway'
        ELSE effective_branch_name
    END AS effective_branch_name,
    is_virtual_branch

FROM resolved
