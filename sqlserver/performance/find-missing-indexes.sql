-- ============================================================
-- FIND MISSING INDEXES
-- ============================================================
-- SQL Server tracks index usage and "wishes" internally via DMVs.
-- This query surfaces the indexes that would have the highest
-- estimated impact on query performance if they were created.
--
-- When to use:
--   After a performance complaint, or periodically in production
--   to spot optimization opportunities.
--
-- ⚠️  WARNING: Do NOT blindly create every suggested index.
--   Each index slows down INSERT/UPDATE/DELETE.
--   Evaluate impact_score, review the query that benefits,
--   and consolidate overlapping suggestions.
--
-- Requires: VIEW SERVER STATE permission
-- ============================================================

SELECT
    -- Impact score: higher = more benefit expected
    ROUND(
        s.avg_total_user_cost
        * s.avg_user_impact
        * (s.user_seeks + s.user_scans),
    2) AS impact_score,

    s.avg_user_impact                           AS estimated_improvement_pct,
    s.user_seeks                                AS seeks,
    s.user_scans                                AS scans,
    s.last_user_seek                            AS last_seek,

    d.statement                                 AS table_name,
    d.equality_columns,
    d.inequality_columns,
    d.included_columns,

    -- Ready-to-use CREATE INDEX statement (review before running!)
    'CREATE NONCLUSTERED INDEX [IX_' 
        + REPLACE(REPLACE(d.statement, '[', ''), ']', '')
        + '_missing] ON ' + d.statement
        + ' (' + ISNULL(d.equality_columns, '')
        + CASE 
            WHEN d.inequality_columns IS NOT NULL 
                AND d.equality_columns IS NOT NULL THEN ', ' 
            ELSE '' 
          END
        + ISNULL(d.inequality_columns, '') + ')'
        + ISNULL(' INCLUDE (' + d.included_columns + ')', '')
        AS suggested_create_index

FROM sys.dm_db_missing_index_groups g
JOIN sys.dm_db_missing_index_group_stats s ON s.group_handle = g.index_group_handle
JOIN sys.dm_db_missing_index_details d     ON d.index_handle = g.index_handle

WHERE d.database_id = DB_ID()   -- current database only

ORDER BY impact_score DESC;
