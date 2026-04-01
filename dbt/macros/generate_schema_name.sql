{#
  generate_schema_name.sql
  ────────────────────────────────────────────────────────────────────────────
  Custom schema name generator.

  Always uses the custom_schema_name directly so DuckDB dev schemas
  mirror Snowflake prod schemas exactly (e.g. "raw", "staging", "marts").
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- set default_schema = target.schema -%}
    {%- if custom_schema_name is none -%}
        {{ default_schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
