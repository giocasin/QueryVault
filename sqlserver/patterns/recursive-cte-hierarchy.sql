-- ============================================================
-- RECURSIVE CTE: Navigating Hierarchical Data
-- ============================================================
-- Hierarchies (org charts, category trees, bill of materials,
-- folder structures) are stored as self-referencing tables.
-- Recursive CTEs let you traverse them without app-side loops.
--
-- Pattern: anchor member (root) UNION ALL recursive member (children)
-- SQL Server stops when the recursive member returns no rows.
-- ============================================================

-- Setup: employee org chart
CREATE TABLE #Employees (
    EmployeeId  INT PRIMARY KEY,
    Name        NVARCHAR(100),
    ManagerId   INT NULL,           -- NULL = CEO (root)
    Department  NVARCHAR(50),
    Salary      DECIMAL(10,2)
);

INSERT INTO #Employees VALUES
(1,  'Alice (CEO)',     NULL, 'Executive', 200000),
(2,  'Bob (CTO)',       1,    'Tech',      150000),
(3,  'Carol (CFO)',     1,    'Finance',   140000),
(4,  'Dave',            2,    'Tech',       90000),
(5,  'Eve',             2,    'Tech',       85000),
(6,  'Frank',           3,    'Finance',    75000),
(7,  'Grace',           4,    'Tech',       70000),
(8,  'Heidi',           4,    'Tech',       72000);


-- ============================================================
-- EXAMPLE 1: Full org chart — every node with depth and path
-- ============================================================
WITH OrgChart AS (

    -- Anchor: start from the root (no manager)
    SELECT
        EmployeeId,
        Name,
        ManagerId,
        Department,
        Salary,
        0                           AS depth,
        CAST(Name AS NVARCHAR(MAX)) AS path,        -- Alice
        CAST(EmployeeId AS VARCHAR(MAX)) AS id_path -- 1

    FROM #Employees
    WHERE ManagerId IS NULL

    UNION ALL

    -- Recursive: join each employee to their manager found so far
    SELECT
        e.EmployeeId,
        e.Name,
        e.ManagerId,
        e.Department,
        e.Salary,
        oc.depth + 1,
        oc.path + ' → ' + e.Name,                  -- Alice → Bob → Dave
        oc.id_path + '.' + CAST(e.EmployeeId AS VARCHAR)
    FROM #Employees e
    JOIN OrgChart oc ON oc.EmployeeId = e.ManagerId
)
SELECT
    REPLICATE('    ', depth) + Name     AS org_chart,   -- indented display
    depth,
    path,
    Salary,
    -- Total salary of this node + all descendants (window function)
    SUM(Salary) OVER (PARTITION BY LEFT(id_path, 1))    AS ceo_total_payroll
FROM OrgChart
ORDER BY id_path;


-- ============================================================
-- EXAMPLE 2: All reports under a specific manager (subtree)
-- ============================================================
DECLARE @ManagerId INT = 2;   -- Bob and all his reports

WITH Reports AS (
    SELECT EmployeeId, Name, ManagerId, 0 AS depth
    FROM #Employees
    WHERE EmployeeId = @ManagerId   -- start from Bob

    UNION ALL

    SELECT e.EmployeeId, e.Name, e.ManagerId, r.depth + 1
    FROM #Employees e
    JOIN Reports r ON r.EmployeeId = e.ManagerId
)
SELECT * FROM Reports ORDER BY depth, Name;


-- ============================================================
-- EXAMPLE 3: Path from a leaf node up to the root (ancestors)
-- ============================================================
DECLARE @EmployeeId INT = 7;   -- Grace — find her full chain of command

WITH Ancestors AS (
    SELECT EmployeeId, Name, ManagerId, 0 AS level
    FROM #Employees
    WHERE EmployeeId = @EmployeeId

    UNION ALL

    SELECT e.EmployeeId, e.Name, e.ManagerId, a.level + 1
    FROM #Employees e
    JOIN Ancestors a ON a.ManagerId = e.EmployeeId   -- walk UP
)
SELECT level, Name FROM Ancestors ORDER BY level DESC;  -- CEO first


-- ============================================================
-- ⚠️  SAFETY: add MAXRECURSION to avoid infinite loops
--    (SQL Server default is 100; use 0 for unlimited — with caution)
-- ============================================================
-- OPTION (MAXRECURSION 200);

DROP TABLE #Employees;
