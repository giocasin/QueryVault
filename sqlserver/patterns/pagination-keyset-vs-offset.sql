-- ============================================================
-- PAGINATION: KEYSET vs OFFSET — why it matters
-- ============================================================
-- OFFSET/FETCH (the naive approach) gets slower and slower
-- as page number grows, because SQL Server must scan and discard
-- all previous rows on every page request.
--
-- KEYSET pagination (also called "seek method" or "cursor pagination")
-- uses the last seen value as a WHERE condition instead.
-- Performance stays constant regardless of which page you're on.
--
-- Rule of thumb:
--   OFFSET   → fine for pages 1–10, simple to implement, acceptable for admin panels
--   KEYSET   → required for large datasets, infinite scroll, APIs
-- ============================================================

-- Setup: demo table
CREATE TABLE #Orders (
    OrderId     INT IDENTITY PRIMARY KEY,
    CustomerId  INT           NOT NULL,
    OrderDate   DATETIME2     NOT NULL,
    TotalAmount DECIMAL(10,2) NOT NULL
);

-- Recommended index for keyset on (OrderDate, OrderId)
CREATE INDEX IX_Orders_Keyset ON #Orders (OrderDate DESC, OrderId DESC);


-- ============================================================
-- ❌ AVOID: OFFSET/FETCH — O(n) cost, gets slower every page
-- ============================================================
DECLARE @PageSize   INT = 20;
DECLARE @PageNumber INT = 500;   -- page 500 → scans 10,000 rows

SELECT OrderId, CustomerId, OrderDate, TotalAmount
FROM #Orders
ORDER BY OrderDate DESC, OrderId DESC
OFFSET  (@PageNumber - 1) * @PageSize ROWS
FETCH NEXT @PageSize ROWS ONLY;
-- On page 500 SQL Server reads and discards 9,980 rows. Ouch.


-- ============================================================
-- ✅ PREFER: KEYSET pagination — O(1) cost, always fast
-- Client sends back the last (OrderDate, OrderId) it received.
-- ============================================================
DECLARE @LastOrderDate DATETIME2 = '2024-06-15 10:30:00';
DECLARE @LastOrderId   INT       = 4823;

SELECT TOP (@PageSize)
    OrderId, CustomerId, OrderDate, TotalAmount
FROM #Orders
WHERE
    -- The "seek predicate" — equivalent to "after this row"
    (OrderDate < @LastOrderDate)
    OR
    (OrderDate = @LastOrderDate AND OrderId < @LastOrderId)
ORDER BY OrderDate DESC, OrderId DESC;
-- SQL Server hits the index directly. No wasted reads.


-- ============================================================
-- ✅ CLEANER version with ROW VALUES comparison (SQL Server 2022+)
-- ============================================================
SELECT TOP (@PageSize)
    OrderId, CustomerId, OrderDate, TotalAmount
FROM #Orders
WHERE (OrderDate, OrderId) < (@LastOrderDate, @LastOrderId)
ORDER BY OrderDate DESC, OrderId DESC;


-- ============================================================
-- API response shape: always return the cursor for the next page
-- ============================================================
-- {
--   "data": [ ... 20 items ... ],
--   "nextCursor": {
--     "lastOrderDate": "2024-06-14T08:12:00",
--     "lastOrderId": 4803
--   }
-- }
-- Client sends nextCursor values as @LastOrderDate / @LastOrderId
-- on the next request. No page numbers needed.


-- ============================================================
-- When OFFSET is still acceptable
-- ============================================================
-- • Total rows < 10,000 and user rarely goes beyond page 5
-- • You need to jump to a specific page number (keyset can't do that)
-- • Admin/reporting panels where performance is less critical

DROP TABLE #Orders;
