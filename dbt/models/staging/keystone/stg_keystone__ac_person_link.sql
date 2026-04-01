-- Staging: AC_PERSON_LINK
-- Non-primary account relationships (joint owners, beneficiaries, etc.)
-- CATEGORY decodes to a human-readable relationship role via decode_relationship_role.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'ac_person_link') }}
)

SELECT
    serial          AS ac_person_link_serial,
    account_serial,
    person_serial,
    category        AS relationship_role_code,
    {{ decode_relationship_role('category') }} AS relationship_role

FROM source
