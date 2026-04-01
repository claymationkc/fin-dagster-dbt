-- Staging: FM_FIELD
-- File maintenance field detail. One row per column changed within an FM_ACTION.
-- PARENT_SERIAL links to FM_ACTION.SERIAL.
-- OLD_CONTENTS / NEW_CONTENTS are varchar representations of before/after values.

WITH source AS (
    SELECT * FROM {{ source('keystone', 'fm_field') }}
)

SELECT
    serial          AS fm_field_serial,
    parent_serial   AS fm_action_serial,
    column_name,
    old_contents,
    new_contents

FROM source
