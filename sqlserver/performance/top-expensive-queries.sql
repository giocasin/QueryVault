-- ============================================================
-- TOP EXPENSIVE QUERIES (from Plan Cache)
-- ============================================================
-- Reads the Query Plan Cache to find the queries that are
-- consuming the most resources since the last SQL Server restart
-- (or since plans were evicted).
--
-- When to use:
--   First step in any performance investigation.
--   Run this before looking at individual queries.
--
-- Sort options (change ORDER BY accordingly):
--   total_cpu_ms       → CPU hogs
--   total_logical_reads → I/O hogs (most common bottleneck)
--   total_elapsed_ms   → slowest wall-clock queries
--   execution_count    → most frequently called
--
-- Requires: VIEW SERVER STATE permission
-- ============================================================

SELECT TOP 25
    qs.execution_count,

    -- Totals since plan was cached
    ROUND(qs.total_worker_time   / 1000.0, 2) AS total_cpu_ms,
    ROUND(qs.total_elapsed_time  / 1000.0, 2) AS total_elapsed_ms,
    qs.total_logical_reads,
    qs.total_logical_writes,

    -- Averages per execution (more useful for comparison)
    ROUND(qs.total_worker_time   / 1000.0 / qs.execution_count, 2) AS avg_cpu_ms,
    ROUND(qs.total_elapsed_time  / 1000.0 / qs.execution_count, 2) AS avg_elapsed_ms,
    ROUND(qs.total_logical_reads * 1.0    / qs.execution_count, 2) AS avg_logical_reads,

    qs.creation_time        AS plan_cached_at,
    qs.last_execution_time,

    -- First 500 chars of the query text (enough to identify it)
    SUBSTRING(
        REPLACE(REPLACE(qt.text, CHAR(13), ' '), CHAR(10), ' '),
        (qs.statement_start_offset / 2) + 1,
        CASE qs.statement_end_offset
            WHEN -1 THEN LEN(qt.text) * 2
            ELSE qs.statement_end_offset
        END - qs.statement_start_offset / 2 + 1
    ) AS query_text,

    qp.query_plan           -- XML execution plan (click to open in SSMS)

FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle)  qt
CROSS APPLY sys.dm_exec_query_plan(qs.plan_handle) qp

WHERE qt.dbid = DB_ID()     -- current database only
  AND qt.text NOT LIKE '%sys.dm_exec%'  -- exclude this query itself

ORDER BY qs.total_logical_reads DESC;  -- ← change metric here
