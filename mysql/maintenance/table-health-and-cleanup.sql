-- ============================================================
-- MYSQL: TABLE HEALTH CHECK & MAINTENANCE
-- ============================================================
-- Over time, MySQL tables accumulate fragmentation (especially
-- InnoDB after many DELETE/UPDATE operations) and data overhead.
-- This script helps identify and fix these issues.
-- ============================================================

-- ============================================================
-- PART 1: Table size + fragmentation overview
-- ============================================================
SELECT
    TABLE_NAME,
    ENGINE,
    TABLE_ROWS                                              AS approx_rows,
    ROUND(DATA_LENGTH    / 1024 / 1024, 2)                 AS data_mb,
    ROUND(INDEX_LENGTH   / 1024 / 1024, 2)                 AS index_mb,
    ROUND(DATA_FREE      / 1024 / 1024, 2)                 AS fragmented_mb,
    ROUND(DATA_FREE * 100.0 / NULLIF(DATA_LENGTH, 0), 1)   AS fragmentation_pct,

    -- Action suggestion
    CASE
        WHEN DATA_FREE / 1024 / 1024 > 100 THEN '⚠️  Consider OPTIMIZE TABLE'
        WHEN DATA_FREE * 100.0 / NULLIF(DATA_LENGTH, 0) > 20 THEN '⚠️  Fragmentation > 20%'
        ELSE 'OK'
    END AS recommendation,

    CREATE_TIME,
    UPDATE_TIME

FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_TYPE   = 'BASE TABLE'

ORDER BY DATA_FREE DESC;


-- ============================================================
-- PART 2: Reclaim fragmented space
-- OPTIMIZE TABLE rebuilds the table and its indexes.
-- ⚠️  Locks the table! Run during maintenance window.
--     For large InnoDB tables, use pt-online-schema-change instead.
-- ============================================================
-- OPTIMIZE TABLE your_table_name;


-- ============================================================
-- PART 3: Check and repair table integrity
-- ============================================================
-- CHECK TABLE: read-only analysis
-- CHECK TABLE your_table_name EXTENDED;

-- REPAIR TABLE: attempt to fix corrupted MyISAM tables
-- (InnoDB uses crash recovery — run CHECK TABLE first)
-- REPAIR TABLE your_table_name;


-- ============================================================
-- PART 4: AUTO_INCREMENT gap analysis
-- Large gaps mean wasted IDs (often from failed transactions
-- or bulk deletes). Useful before INT overflow is a risk.
-- ============================================================
SELECT
    TABLE_NAME,
    AUTO_INCREMENT                                          AS next_id,
    TABLE_ROWS                                             AS approx_rows,
    AUTO_INCREMENT - TABLE_ROWS                            AS approx_gap,

    -- Warn if approaching INT limit (2,147,483,647)
    CASE
        WHEN AUTO_INCREMENT > 2000000000 THEN '🚨 Near INT overflow! Switch to BIGINT'
        WHEN AUTO_INCREMENT > 1000000000 THEN '⚠️  Over 1B — monitor closely'
        ELSE 'OK'
    END AS overflow_risk

FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE()
  AND AUTO_INCREMENT IS NOT NULL

ORDER BY AUTO_INCREMENT DESC;


-- ============================================================
-- PART 5: Unused tables (no reads or writes recently)
-- Uses Performance Schema table I/O stats
-- ============================================================
SELECT
    OBJECT_SCHEMA                                          AS db_name,
    OBJECT_NAME                                            AS table_name,
    COUNT_READ + COUNT_WRITE                               AS total_io,
    COUNT_READ,
    COUNT_WRITE,
    COUNT_FETCH                                            AS selects
FROM performance_schema.table_io_waits_summary_by_table
WHERE OBJECT_SCHEMA = DATABASE()
  AND COUNT_READ + COUNT_WRITE = 0   -- zero activity since last restart

ORDER BY OBJECT_NAME;
