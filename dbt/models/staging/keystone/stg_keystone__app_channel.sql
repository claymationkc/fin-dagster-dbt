-- Staging: APP_CHANNEL (~5 rows)
-- Application channel lookup: Physical Branch, Member Connect, Online, Indirect, Mobile.
-- Used for consumer lending channel breakdown (IDL-25-25).

WITH source AS (
    SELECT * FROM {{ source('keystone', 'app_channel') }}
)

SELECT
    serial            AS app_channel_serial,
    description       AS channel_description,
    status            AS channel_status_code,
    {{ decode_generic_status('status') }} AS channel_status,
    indirect_option   AS is_indirect_code,
    indirect_option = 'Y' AS is_indirect,
    last_fm_date

FROM source
