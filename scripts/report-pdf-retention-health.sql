-- Read-only scheduler and backlog summary for a privileged operator.
-- A successful cron run confirms the database check, not an HTTP deletion.
BEGIN READ ONLY;

WITH retention_job AS (
    SELECT jobid, active, schedule
    FROM cron.job
    WHERE jobname = 'temple-pdf-retention'
), recent_runs AS (
    SELECT run.status, run.end_time
    FROM cron.job_run_details run
    JOIN retention_job job ON job.jobid = run.jobid
    WHERE run.start_time >= now() - interval '24 hours'
), next_batch AS (
    SELECT 1
    FROM temple_private.expired_temple_pdf_paths()
)
SELECT
    coalesce((SELECT active FROM retention_job), false) AS schedule_enabled,
    (SELECT schedule FROM retention_job) AS schedule,
    count(*) FILTER (WHERE status = 'succeeded') AS successful_checks_last_24h,
    count(*) FILTER (WHERE status = 'failed') AS failed_checks_last_24h,
    max(end_time) FILTER (WHERE status = 'succeeded') AS last_successful_check,
    (SELECT count(*) FROM next_batch) AS due_in_next_batch
FROM recent_runs;

COMMIT;
