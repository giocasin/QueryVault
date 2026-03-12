-- ============================================================
-- UPSERT PATTERNS: MERGE vs alternatives
-- ============================================================
-- "Upsert" = INSERT if row doesn't exist, UPDATE if it does.
-- There are several ways to do this in SQL Server, each with
-- different trade-offs for performance and concurrency safety.
-- ============================================================

-- Setup
CREATE TABLE #Products (
    ProductId   INT           PRIMARY KEY,
    Name        NVARCHAR(100) NOT NULL,
    Price       DECIMAL(10,2) NOT NULL,
    UpdatedAt   DATETIME2     DEFAULT SYSUTCDATETIME()
);

-- Source data (could be a TVP from your app, a staging table, etc.)
CREATE TABLE #Incoming (
    ProductId INT, Name NVARCHAR(100), Price DECIMAL(10,2)
);
INSERT INTO #Incoming VALUES (1,'Widget A',9.99),(2,'Widget B',19.99),(3,'Widget C',4.99);


-- ============================================================
-- ✅ OPTION 1: MERGE — clean, handles INSERT/UPDATE/DELETE in one shot
-- Best for: batch upserts from a staging table
-- ============================================================
MERGE #Products AS target
USING #Incoming  AS source
   ON target.ProductId = source.ProductId

WHEN MATCHED AND (
    target.Name  != source.Name OR
    target.Price != source.Price
) THEN
    UPDATE SET
        target.Name      = source.Name,
        target.Price     = source.Price,
        target.UpdatedAt = SYSUTCDATETIME()

WHEN NOT MATCHED BY TARGET THEN
    INSERT (ProductId, Name, Price)
    VALUES (source.ProductId, source.Name, source.Price)

-- Optional: remove rows that no longer exist in source
-- WHEN NOT MATCHED BY SOURCE THEN DELETE

OUTPUT
    $action                AS action,   -- 'INSERT' or 'UPDATE'
    inserted.ProductId,
    inserted.Name;


-- ============================================================
-- ✅ OPTION 2: IF EXISTS / INSERT+UPDATE — simpler, single row
-- Best for: single-row upsert from application code
-- ⚠️  Not safe under high concurrency without a transaction!
-- ============================================================
DECLARE @Id INT = 1, @Name NVARCHAR(100) = 'Widget A v2', @Price DECIMAL(10,2) = 11.99;

BEGIN TRANSACTION;
    IF EXISTS (SELECT 1 FROM #Products WHERE ProductId = @Id)
        UPDATE #Products
        SET Name = @Name, Price = @Price, UpdatedAt = SYSUTCDATETIME()
        WHERE ProductId = @Id;
    ELSE
        INSERT INTO #Products (ProductId, Name, Price)
        VALUES (@Id, @Name, @Price);
COMMIT;


-- ============================================================
-- ✅ OPTION 3: INSERT ... ON CONFLICT (SQL Server 2022+ preview)
-- Closest to PostgreSQL's ON CONFLICT DO UPDATE.
-- Limited availability — check your version first.
-- ============================================================
INSERT INTO #Products (ProductId, Name, Price)
VALUES (@Id, @Name, @Price)
	ON CONFLICT (ProductId) DO UPDATE
SET Name = EXCLUDED.Name, Price = EXCLUDED.Price;


-- ============================================================
-- ❌ AVOID: separate SELECT then INSERT/UPDATE without transaction
-- Race condition: two sessions can both see "not exists" and
-- both try to INSERT, causing a primary key violation.
-- ============================================================

DROP TABLE #Products;
DROP TABLE #Incoming;
