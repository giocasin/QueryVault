-- ============================================================
-- MYSQL: KEYSET PAGINATION
-- ============================================================
-- Same principle as the SQL Server version, adapted for MySQL syntax.
-- OFFSET/LIMIT is extremely common in MySQL apps — and extremely
-- slow on large tables. Keyset pagination fixes this.
--
-- See: sqlserver/patterns/pagination-keyset-vs-offset.sql
--      for a detailed explanation of why OFFSET degrades.
-- ============================================================

-- Setup
CREATE TEMPORARY TABLE tmp_orders (
    order_id    INT AUTO_INCREMENT PRIMARY KEY,
    customer_id INT          NOT NULL,
    order_date  DATETIME     NOT NULL,
    total       DECIMAL(10,2) NOT NULL,
    INDEX ix_keyset (order_date DESC, order_id DESC)
);


-- ============================================================
-- ❌ AVOID: LIMIT with OFFSET — O(n) cost
-- ============================================================
SET @page_size   = 20;
SET @page_number = 500;  -- MySQL scans 10,000 rows to skip them

SELECT order_id, customer_id, order_date, total
FROM tmp_orders
ORDER BY order_date DESC, order_id DESC
LIMIT 20 OFFSET 9980;   -- (page_number - 1) * page_size


-- ============================================================
-- ✅ PREFER: Keyset — O(1) cost regardless of page
-- Client sends last seen (order_date, order_id) as cursor
-- ============================================================
SET @last_order_date = '2024-06-15 10:30:00';
SET @last_order_id   = 4823;

SELECT order_id, customer_id, order_date, total
FROM tmp_orders
WHERE (order_date < @last_order_date)
   OR (order_date = @last_order_date AND order_id < @last_order_id)
ORDER BY order_date DESC, order_id DESC
LIMIT 20;


-- ============================================================
-- ✅ FOR APIs: return cursor in response
-- ============================================================
-- The last row of each page becomes the cursor for the next page.
-- Example response JSON:
-- {
--   "items": [...],
--   "next_cursor": {
--     "order_date": "2024-06-14T08:12:00",
--     "order_id": 4803
--   }
-- }


-- ============================================================
-- MySQL-specific note: FOUND_ROWS() for total count
-- When you need both a page AND the total count, avoid running
-- the full COUNT(*) query separately — use SQL_CALC_FOUND_ROWS.
-- ⚠️  This was deprecated in MySQL 8.0.17. Use COUNT(*) in a
--     separate query or a subquery with window functions instead.
-- ============================================================

-- Modern approach (MySQL 8+):
SELECT
    order_id, customer_id, order_date, total,
    COUNT(*) OVER () AS total_matching_rows
FROM tmp_orders
WHERE order_date >= '2024-01-01'
ORDER BY order_date DESC, order_id DESC
LIMIT 20;

DROP TEMPORARY TABLE IF EXISTS tmp_orders;
