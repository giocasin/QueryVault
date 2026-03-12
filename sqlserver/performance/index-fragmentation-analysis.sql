-- ============================================================
-- INDEX FRAGMENTATION ANALYSIS
-- ============================================================
-- Fragmentation happens when index pages become out-of-order
-- due to INSERT/UPDATE/DELETE operations. It causes SQL Server
-- to do more I/O than necessary.
--
-- Rule of thumb:
--   fragmentation  5% - 30%  → REORGANIZE  (online, minimal lock)
--   fragmentation > 30%      → REBUILD     (faster, but locks table)
--   fragmentation < 5%       → ignore it
--
-- ⚠️  sys.dm_db_index_physical_stats is expensive on large DBs.
--   Use SAMPLED mode (default here) or LIMITED for a quick scan.
--   Avoid DETAILED in production unless targeting a specific index.
--
-- Requires: VIEW DATABASE STATE permission
-- ============================================================

-- STEP 1: Fragmentation report
SELECT
    OBJECT_SCHEMA_NAME(i.object_id)     AS schema_name,
    OBJECT_NAME(i.object_id)            AS table_name,
    i.name                              AS index_name,
    s.index_type_desc,
    ROUND(s.avg_fragmentation_in_percent, 2) AS fragmentation_pct,
    s.page_count,
    s.record_count,

    -- Suggested action
    CASE
        WHEN s.avg_fragmentation_in_percent > 30 THEN 'REBUILD'
        WHEN s.avg_fragmentation_in_percent > 5  THEN 'REORGANIZE'
        ELSE 'OK'
    END AS recommended_action,

    -- Ready-to-use maintenance statement
    CASE
        WHEN s.avg_fragmentation_in_percent > 30
            THEN 'ALTER INDEX [' + i.name + '] ON ['
                 + OBJECT_SCHEMA_NAME(i.object_id) + '].['
                 + OBJECT_NAME(i.object_id) + '] REBUILD WITH (ONLINE = ON);'
        WHEN s.avg_fragmentation_in_percent > 5
            THEN 'ALTER INDEX [' + i.name + '] ON ['
                 + OBJECT_SCHEMA_NAME(i.object_id) + '].['
                 + OBJECT_NAME(i.object_id) + '] REORGANIZE;'
        ELSE '-- no action needed'
    END AS maintenance_statement

FROM sys.indexes i
JOIN sys.dm_db_index_physical_stats(
    DB_ID(),    -- current database
    NULL,       -- all tables
    NULL,       -- all indexes
    NULL,       -- all partitions
    'SAMPLED'   -- SAMPLED | LIMITED | DETAILED
) s ON s.object_id = i.object_id
   AND s.index_id  = i.index_id

WHERE i.type > 0                    -- exclude heaps
  AND s.page_count > 100            -- ignore tiny indexes (not worth it)
  AND s.avg_fragmentation_in_percent > 5

ORDER BY s.avg_fragmentation_in_percent DESC;


-- ============================================================
-- STEP 2: Batch rebuild/reorganize script
-- Copy output of STEP 1 and run, or use the cursor below
-- for fully automated maintenance (use with caution in prod).
-- ============================================================

/*
DECLARE @sql NVARCHAR(MAX);

DECLARE cur CURSOR FOR
    SELECT maintenance_statement FROM (
        -- paste STEP 1 query here
    ) sub
    WHERE maintenance_statement NOT LIKE '--%';

OPEN cur;
FETCH NEXT FROM cur INTO @sql;
WHILE @@FETCH_STATUS = 0
BEGIN
    PRINT @sql;
    EXEC sp_executesql @sql;
    FETCH NEXT FROM cur INTO @sql;
END;
CLOSE cur;
DEALLOCATE cur;
*/
