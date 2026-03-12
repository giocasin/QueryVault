-- ============================================================
-- DATABASE SIZE & GROWTH ANALYSIS
-- ============================================================
-- Overview of data/log file sizes, free space, and autogrowth
-- settings for all databases on the instance.
--
-- Also includes per-table size breakdown for the current DB,
-- so you can quickly find the largest tables.
--
-- When to use:
--   Capacity planning, disk pressure diagnosis,
--   before/after a large data migration.
-- ============================================================

-- PART 1: All databases — size and autogrowth settings
SELECT
    db.name                             AS database_name,
    db.state_desc                       AS state,
    mf.type_desc                        AS file_type,       -- ROWS or LOG
    mf.name                             AS logical_name,
    mf.physical_name,

    ROUND(mf.size * 8.0 / 1024, 2)     AS size_mb,
    CASE mf.max_size
        WHEN -1  THEN 'Unlimited'
        WHEN 0   THEN 'No growth'
        ELSE CAST(ROUND(mf.max_size * 8.0 / 1024, 2) AS VARCHAR) + ' MB'
    END                                 AS max_size,

    -- Autogrowth settings
    CASE mf.is_percent_growth
        WHEN 1 THEN CAST(mf.growth AS VARCHAR) + '%'
        ELSE        CAST(ROUND(mf.growth * 8.0 / 1024, 2) AS VARCHAR) + ' MB'
    END                                 AS autogrowth,

    -- ⚠️  Fixed-size autogrowth under 64 MB is a common perf anti-pattern
    CASE
        WHEN mf.is_percent_growth = 0 AND mf.growth * 8 < 65536
            THEN '⚠️  Consider increasing autogrowth size'
        WHEN mf.is_percent_growth = 1
            THEN '⚠️  Percent-based autogrowth not recommended in production'
        ELSE 'OK'
    END                                 AS recommendation

FROM sys.master_files mf
JOIN sys.databases db ON db.database_id = mf.database_id

ORDER BY db.name, mf.type;


-- ============================================================
-- PART 2: Per-table size in the CURRENT database
-- ============================================================
SELECT
    OBJECT_SCHEMA_NAME(i.object_id)     AS schema_name,
    OBJECT_NAME(i.object_id)            AS table_name,
    SUM(a.total_pages)  * 8 / 1024.0   AS total_mb,
    SUM(a.used_pages)   * 8 / 1024.0   AS used_mb,
    SUM(a.data_pages)   * 8 / 1024.0   AS data_mb,
    SUM(p.rows)                         AS row_count

FROM sys.indexes i
JOIN sys.partitions p   ON p.object_id = i.object_id AND p.index_id = i.index_id
JOIN sys.allocation_units a ON a.container_id = p.partition_id

WHERE OBJECT_SCHEMA_NAME(i.object_id) != 'sys'

GROUP BY i.object_id

ORDER BY total_mb DESC;
