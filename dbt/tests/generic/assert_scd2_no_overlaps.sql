{#
  assert_scd2_no_overlaps.sql — Generic test
  ─────────────────────────────────────────────────────────────────────────────
  Reusable generic test that asserts no two rows for the same entity_key
  have overlapping valid_from / valid_to ranges.

  Usage in schema YAML:
    - name: some_scd2_table
      columns:
        - name: entity_key_column
          tests:
            - assert_scd2_no_overlaps:
                valid_from_column: valid_from
                valid_to_column:   valid_to

  Example:
    - name: dim_member
      columns:
        - name: person_serial
          tests:
            - assert_scd2_no_overlaps:
                valid_from_column: valid_from
                valid_to_column:   valid_to
#}

{% test assert_scd2_no_overlaps(model, column_name, valid_from_column, valid_to_column) %}

WITH ordered AS (
    SELECT
        {{ column_name }}          AS entity_key,
        {{ valid_from_column }}    AS valid_from,
        {{ valid_to_column }}      AS valid_to,

        -- Get the previous row's valid_to for this entity
        LAG({{ valid_to_column }}) OVER (
            PARTITION BY {{ column_name }}
            ORDER BY {{ valid_from_column }}
        ) AS prev_valid_to
    FROM {{ model }}
),

overlap_check AS (
    SELECT
        entity_key,
        valid_from,
        valid_to,
        prev_valid_to
    FROM ordered
    WHERE
        -- An overlap exists when this row starts before the previous row ended
        prev_valid_to IS NOT NULL
        AND valid_from < prev_valid_to
)

SELECT * FROM overlap_check

{% endtest %}
