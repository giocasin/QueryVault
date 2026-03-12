-- ============================================================
-- DETECT BLOCKING & ACTIVE LOCKS
-- ============================================================
-- Blocking happens when one session holds a lock and another
-- session is waiting for the same resource. If two sessions
-- wait for each other, it becomes a DEADLOCK (SQL Server
-- automatically kills one of them — the "deadlock victim").
--
-- This script shows:
--   1. Active blocking chains (who is blocking whom, and for how long)
--   2. Lock details per session
--   3. Deadlock history (if Extended Events or trace is active)
--
-- When to use:
--   App timeouts, "spinning" queries, sudden slowdowns in production.
-- ============================================================

-- PART 1: Blocking chain
-- head_blocker = the session causing the chain
-- blocked_session = sessions waiting because of it
SELECT
    r.session_id,
    r.blocking_session_id,
    r.wait_type,
    r.wait_time / 1000.0            AS wait_seconds,
    r.status,
    r.command,
    SUBSTRING(qt.text,
        (r.statement_start_offset / 2) + 1,
        CASE r.statement_end_offset
            WHEN -1 THEN LEN(qt.text) * 2
            ELSE r.statement_end_offset
        END - r.statement_start_offset / 2 + 1
    )                               AS current_statement,
    s.login_name,
    s.host_name,
    s.program_name,
    s.last_request_start_time,

    -- Is this the head blocker?
    CASE WHEN r.blocking_session_id = 0 THEN 'HEAD BLOCKER' ELSE 'WAITING' END AS role

FROM sys.dm_exec_requests r
JOIN sys.dm_exec_sessions s ON s.session_id = r.session_id
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) qt

WHERE r.session_id != @@SPID      -- exclude this session
  AND (r.blocking_session_id > 0  -- sessions being blocked
       OR r.session_id IN (        -- or sessions that are blocking others
           SELECT DISTINCT blocking_session_id
           FROM sys.dm_exec_requests
           WHERE blocking_session_id > 0
       ))

ORDER BY r.blocking_session_id, r.wait_time DESC;


-- ============================================================
-- PART 2: Current locks held — useful to see what a session owns
-- ============================================================
SELECT
    l.request_session_id            AS session_id,
    l.resource_type,
    l.resource_description,
    l.request_mode                  AS lock_mode,
    l.request_status,
    OBJECT_NAME(p.object_id)        AS object_name
FROM sys.dm_tran_locks l
LEFT JOIN sys.partitions p ON p.hobt_id = l.resource_associated_entity_id
WHERE l.resource_type != 'DATABASE'
ORDER BY l.request_session_id, l.resource_type;


-- ============================================================
-- PART 3: Kill a blocking session (use with extreme caution!)
-- Replace 99 with the actual blocking session_id from PART 1.
-- ============================================================
-- KILL 99;


-- ============================================================
-- PART 4: Deadlock history via system_health Extended Events
-- (Available in SQL Server 2008+ without any configuration)
-- ============================================================
SELECT
    xdr.value('@timestamp', 'datetime2')    AS deadlock_time,
    xdr.query('.')                          AS deadlock_graph_xml
FROM (
    SELECT CAST(target_data AS XML) AS target_data
    FROM sys.dm_xe_session_targets t
    JOIN sys.dm_xe_sessions s ON s.address = t.event_session_address
    WHERE s.name = 'system_health'
      AND t.target_name = 'ring_buffer'
) AS data
CROSS APPLY target_data.nodes('//RingBufferTarget/event[@name="xml_deadlock_report"]') AS xdt(xdr)
ORDER BY deadlock_time DESC;
