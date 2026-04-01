"""
Schedules — full pipeline runs twice daily at 5 AM and 5 PM UTC.

Two separate ScheduleDefinition objects are used because a single cron
expression can only represent one time of day.  Both trigger full_pipeline_job
(ingest + dbt build).
"""

from dagster import ScheduleDefinition

from .jobs import full_pipeline_job

morning_schedule = ScheduleDefinition(
    name="keystone_pipeline_morning",
    job=full_pipeline_job,
    cron_schedule="0 5 * * *",        # 05:00 UTC daily
    execution_timezone="UTC",
    description="Full pipeline run — 5 AM UTC (pre-business-day refresh).",
)

evening_schedule = ScheduleDefinition(
    name="keystone_pipeline_evening",
    job=full_pipeline_job,
    cron_schedule="0 17 * * *",       # 17:00 UTC daily
    execution_timezone="UTC",
    description="Full pipeline run — 5 PM UTC (end-of-business refresh).",
)
