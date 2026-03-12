-- ============================================================
-- MYSQL: SLOW QUERY ANALYSIS & MISSING INDEXES
-- ============================================================
-- MySQL doesn't have DMVs like SQL Server, but the Performance
-- Schema (enabled by default in MySQL 5.7+) exposes similar data.
--
-- Prerequisites:
--   Performance Schema enabled (performance_schema = ON in my.cnf)
--   Slow query log enabled (optional but recommended):
--     slow_query_log = 1
--     long_query_time = 1    -- log queries > 1 second
--     log_queries_not_using_indexes = 1
-- ============================================================

-- ============================================================
-- PART 1: Top slow statements (from Performance Schema)
-- ============================================================
SELECT
    DIGEST_TEXT                         AS query_pattern,
    COUNT_STAR                          AS executions,
    ROUND(SUM_TIMER_WAIT / 1e12, 3)    AS total_sec,
    ROUND(AVG_TIMER_WAIT / 1e12, 3)    AS avg_sec,
    ROUND(MAX_TIMER_WAIT / 1e12, 3)    AS max_sec,
    SUM_ROWS_EXAMINED                   AS total_rows_examined,
    SUM_ROWS_SENT                       AS total_rows_sent,

    -- High ratio = inefficient index usage
    ROUND(SUM_ROWS_EXAMINED / NULLIF(SUM_ROWS_SENT, 0), 1) AS rows_examined_per_sent,

    SUM_NO_INDEX_USED                   AS full_table_scans,
    SUM_NO_GOOD_INDEX_USED              AS bad_index_used,
    FIRST_SEEN,
    LAST_SEEN

FROM performance_schema.events_statements_summary_by_digest

WHERE SCHEMA_NAME = DATABASE()  -- current database
  AND COUNT_STAR > 5            -- ignore one-off queries
  AND DIGEST_TEXT NOT LIKE 'SHOW%'
  AND DIGEST_TEXT NOT LIKE 'SET%'

ORDER BY total_sec DESC
LIMIT 20;


-- ============================================================
-- PART 2: Tables with NO indexes (potential full-scan traps)
-- ============================================================
SELECT
    t.TABLE_SCHEMA,
    t.TABLE_NAME,
    t.TABLE_ROWS,
    t.ENGINE,
    ROUND(t.DATA_LENGTH / 1024 / 1024, 2)   AS data_mb
FROM information_schema.TABLES t
LEFT JOIN information_schema.STATISTICS s
       ON s.TABLE_SCHEMA = t.TABLE_SCHEMA
      AND s.TABLE_NAME   = t.TABLE_NAME
      AND s.INDEX_NAME   != 'PRIMARY'   -- ignore PK
WHERE t.TABLE_SCHEMA = DATABASE()
  AND t.TABLE_TYPE = 'BASE TABLE'
  AND s.TABLE_NAME IS NULL               -- no non-PK index found
  AND t.TABLE_ROWS > 1000               -- ignore tiny tables
ORDER BY t.TABLE_ROWS DESC;


-- ============================================================
-- PART 3: EXPLAIN helper — run before any suspect query
-- ============================================================
-- Replace the SELECT below with your query to inspect.
-- Key columns to check:
--   type:  'ALL' = full table scan (bad), 'ref'/'range'/'index' = OK
--   rows:  estimated rows examined (lower = better)
--   Extra: 'Using filesort' or 'Using temporary' = potential issue

EXPLAIN FORMAT=JSON
SELECT *
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'your_database'
  AND TABLE_ROWS > 1000;


-- ============================================================
-- PART 4: Duplicate indexes — wasted space and write overhead
-- ============================================================
-- MySQL doesn't warn you when you create a duplicate index.
-- This query finds indexes whose columns are a prefix of another.
SELECT
    s1.TABLE_NAME,
    s1.INDEX_NAME                       AS redundant_index,
    GROUP_CONCAT(s1.COLUMN_NAME ORDER BY s1.SEQ_IN_INDEX) AS redundant_cols,
    s2.INDEX_NAME                       AS covered_by,
    GROUP_CONCAT(s2.COLUMN_NAME ORDER BY s2.SEQ_IN_INDEX) AS covering_cols
FROM information_schema.STATISTICS s1
JOIN information_schema.STATISTICS s2
  ON  s1.TABLE_SCHEMA  = s2.TABLE_SCHEMA
  AND s1.TABLE_NAME    = s2.TABLE_NAME
  AND s1.INDEX_NAME   != s2.INDEX_NAME
  AND s1.SEQ_IN_INDEX  = s2.SEQ_IN_INDEX
  AND s1.COLUMN_NAME   = s2.COLUMN_NAME
WHERE s1.TABLE_SCHEMA = DATABASE()
  AND s1.SEQ_IN_INDEX  = 1   -- start from first column only
GROUP BY s1.TABLE_NAME, s1.INDEX_NAME, s2.INDEX_NAME
ORDER BY s1.TABLE_NAME;
