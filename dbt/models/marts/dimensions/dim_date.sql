{#
  dim_date.sql — Calendar dimension
  ─────────────────────────────────────────────────────────────────────────────
  Generated using dbt_utils.date_spine (cross-database compatible).
  Range is driven by vars dim_date_start and dim_date_end in dbt_project.yml.

  Materialization: table (built once, no source data dependency).
#}

{{
    config(
        materialized = 'table',
    )
}}

WITH date_spine AS (
    {{
        dbt_utils.date_spine(
            datepart   = 'day',
            start_date = "cast('" ~ var('dim_date_start') ~ "' as date)",
            end_date   = "cast('" ~ var('dim_date_end')   ~ "' as date)"
        )
    }}
),

dates AS (
    SELECT CAST(date_day AS DATE) AS date_day
    FROM date_spine
)

SELECT
    date_day                                                        AS date_key,   -- DATE used as natural key; no surrogate needed

    -- Calendar attributes
    EXTRACT(YEAR        FROM date_day)::INTEGER                    AS calendar_year,
    EXTRACT(QUARTER     FROM date_day)::INTEGER                    AS calendar_quarter,
    EXTRACT(MONTH       FROM date_day)::INTEGER                    AS calendar_month,
    EXTRACT(DAY         FROM date_day)::INTEGER                    AS calendar_day,
    EXTRACT(DOW         FROM date_day)::INTEGER                    AS day_of_week,   -- 0=Sun, 6=Sat (DuckDB/Snowflake consistent)
    EXTRACT(DOY         FROM date_day)::INTEGER                    AS day_of_year,
    EXTRACT(WEEK        FROM date_day)::INTEGER                    AS week_of_year,

    -- Human-readable
    {% if target.type == 'duckdb' %}
    strftime(date_day, '%Y-%m')                                    AS year_month,
    strftime(date_day, '%b %Y')                                    AS month_name_year,
    strftime(date_day, '%A')                                       AS day_name,
    strftime(date_day, '%Y') || 'Q' || EXTRACT(QUARTER FROM date_day)::VARCHAR
                                                                   AS year_quarter,
    {% else %}
    TO_CHAR(date_day, 'YYYY-MM')                                   AS year_month,
    TO_CHAR(date_day, 'Mon YYYY')                                  AS month_name_year,
    TO_CHAR(date_day, 'Day')                                       AS day_name,
    TO_CHAR(date_day, 'YYYY"Q"Q')                                  AS year_quarter,
    {% endif %}

    -- Period start/end (useful for range filters)
    DATE_TRUNC('week',    date_day)                                AS week_start_date,
    DATE_TRUNC('month',   date_day)                                AS month_start_date,
    DATE_TRUNC('quarter', date_day)                                AS quarter_start_date,
    DATE_TRUNC('year',    date_day)                                AS year_start_date,

    -- Boolean flags
    EXTRACT(DOW FROM date_day) IN (0, 6)                           AS is_weekend,
    EXTRACT(DOW FROM date_day) NOT IN (0, 6)                       AS is_weekday,
    date_day = DATE_TRUNC('month', date_day)                       AS is_first_of_month,
    date_day = LAST_DAY(date_day)                                  AS is_last_of_month,
    date_day <= CURRENT_DATE                                        AS is_past_or_present

FROM dates

ORDER BY date_day
