# 🗄️ QueryVault

Look, we've all been there. The app is slow, the client is calling, and you're googling the same DMV query you wrote two years ago on a laptop you no longer have. This repo exists because I got tired of rewriting the same SQL from scratch every time.

It's a collection of queries I actually use — for performance debugging, routine maintenance, and patterns that come up constantly in .NET/Linux backends. Everything has comments explaining *why* it works, not just *what* it does, because future-me tends to forget and apparently so does everyone else.

If you're lazy and pragmatic, you're in the right place.

---

## 📂 Structure

```
QueryVault/
├── sqlserver/
│   ├── performance/
│   │   ├── find-missing-indexes.sql
│   │   ├── top-expensive-queries.sql
│   │   └── index-fragmentation-analysis.sql
│   ├── maintenance/
│   │   ├── database-size-and-growth.sql
│   │   └── detect-blocking-and-deadlocks.sql
│   └── patterns/
│       ├── pagination-keyset-vs-offset.sql
│       ├── upsert-merge.sql
│       └── recursive-cte-hierarchy.sql
└── mysql/
    ├── performance/
    │   └── slow-queries-and-missing-indexes.sql
    ├── maintenance/
    │   └── table-health-and-cleanup.sql
    └── patterns/
        └── pagination-keyset.sql
```

---

## ⚡ "My app is slow, where do I start?"

| Symptom | Go here |
|---------|---------|
| Everything feels sluggish, no idea why | [top-expensive-queries.sql](#-top-expensive-queries) |
| Was fast last week, now slow | [index-fragmentation-analysis.sql](#-index-fragmentation-analysis) |
| Random timeouts, requests hang | [detect-blocking-and-deadlocks.sql](#-detect-blocking--deadlocks) |
| Pagination collapses at page 50+ | [pagination-keyset-vs-offset.sql](#-pagination-keyset-vs-offset) |
| "I think we might be missing some indexes" | [find-missing-indexes.sql](#-find-missing-indexes) |
| Disk growing suspiciously fast | [database-size-and-growth.sql](#-database-size--growth) |

---

## 🔍 SQL Server

### Performance

---

#### 🔎 Find Missing Indexes
📄 [`sqlserver/performance/find-missing-indexes.sql`](sqlserver/performance/find-missing-indexes.sql)

SQL Server quietly tracks every time the query optimizer wishes an index existed but didn't find one. This query reads those internal statistics and surfaces the indexes that would have the highest positive impact — along with a ready-to-run `CREATE INDEX` statement for each.

**What it gives you:**
- An `impact_score` calculated from how often the index was needed × how much it would have helped
- The exact columns for the index (equality, inequality, includes)
- A generated `CREATE INDEX` statement you can review and run

**Real-world scenario:** You deploy a new feature with a couple of new query patterns. Two days later a colleague says "the new orders screen is slow." You run this, see an impact score of 48,000 on `Orders(CustomerId, StatusId) INCLUDE (CreatedAt, TotalAmount)`, create the index, done in 10 minutes.

**⚠️ Don't just run all suggested indexes blindly.** Every index you add speeds up reads but slows down writes. Two indexes that overlap can often be merged into one. Treat the output as a shortlist to evaluate, not a TODO list to execute wholesale.

---

#### 🔥 Top Expensive Queries
📄 [`sqlserver/performance/top-expensive-queries.sql`](sqlserver/performance/top-expensive-queries.sql)

Reads the query plan cache to find the queries consuming the most resources since the last SQL Server restart. The first thing to run in any performance investigation — it tells you *where* the problem actually is instead of guessing.

**What it gives you:**
- Total and average CPU time, elapsed time, and logical reads per query
- Execution count (so you can distinguish "one terrible query" from "one decent query called 10,000 times")
- The query text (first 500 chars) and a link to the XML execution plan in SSMS
- Sortable by CPU, I/O, or wall-clock time — just change the `ORDER BY`

**Real-world scenario:** Client calls at 9am saying the dashboard is slow. You run this sorted by `total_logical_reads`, and in 30 seconds you see a reporting query doing 4 million logical reads on every load because someone forgot a WHERE clause on the date range. That's your culprit.

**Note:** The cache resets on SQL Server restart and when plans are evicted under memory pressure. If you just restarted the server, the data won't be representative yet.

---

#### 🧩 Index Fragmentation Analysis
📄 [`sqlserver/performance/index-fragmentation-analysis.sql`](sqlserver/performance/index-fragmentation-analysis.sql)

After months of inserts, updates, and deletes, index pages get out of order. SQL Server ends up doing more I/O than it should because it can't read pages sequentially. This query scans all indexes, calculates how fragmented each one is, and tells you whether to REORGANIZE (light, online) or REBUILD (heavier but faster).

**What it gives you:**
- Fragmentation percentage per index
- A clear recommendation: OK / REORGANIZE / REBUILD
- A ready-to-run maintenance statement for each index that needs attention
- Filtered to skip tiny indexes (under 100 pages) where fragmentation doesn't matter

**Real-world scenario:** You're on a Monday morning and queries that were fast on Friday are now slow. Nothing changed in the code. The weekend batch job ran and deleted 40% of the rows in a table. The indexes are now 70% fragmented. Run this, execute the REBUILD statements, back to normal.

**Rule of thumb:** Schedule this as a weekly SQL Agent job during off-hours. Fragmentation above 30% on a busy OLTP table will hurt.

---

### Maintenance

---

#### 💾 Database Size & Growth
📄 [`sqlserver/maintenance/database-size-and-growth.sql`](sqlserver/maintenance/database-size-and-growth.sql)

Two things in one: a per-database file overview (data file, log file, autogrowth settings) and a per-table size breakdown for the current database. Useful for capacity planning, spotting misconfigured autogrowth, or finding which table ate all your disk.

**What it gives you:**
- Current size and max size for every data and log file across all databases
- Autogrowth configuration with warnings for common anti-patterns (growth by percentage, or fixed growth under 64 MB)
- Per-table breakdown: data MB, index MB, row count — sorted by largest first

**Real-world scenarios:**
- You get an alert that the disk is at 85% capacity. You run the per-table query and discover a logging table with 200GB that nobody told you about.
- A new database keeps pausing for a fraction of a second under load. You check autogrowth and find it's set to grow by 1 MB at a time — so it's triggering hundreds of growth events per day. Change it to 512 MB or 1 GB and the pauses disappear.

---

#### 🔒 Detect Blocking & Deadlocks
📄 [`sqlserver/maintenance/detect-blocking-and-deadlocks.sql`](sqlserver/maintenance/detect-blocking-and-deadlocks.sql)

Blocking happens when session A holds a lock and session B is stuck waiting for it. Deadlocks are when A waits for B and B waits for A — SQL Server kills one of them automatically (the "deadlock victim"), which usually surfaces as a cryptic error in your application logs.

This script shows you exactly who is blocking whom, what query they're running, and how long they've been waiting. It also reads deadlock history from the built-in Extended Events session — no configuration needed.

**What it gives you:**
- The full blocking chain: head blocker, victims, wait time, query text
- Lock details per session (what resource each session is holding)
- Deadlock history with XML graphs you can open in SSMS
- The `KILL` statement ready to go (commented out — don't run it blindly)

**Real-world scenarios:**
- Support ticket: "the checkout button just spins." You run Part 1 and see a reporting query from the BI team has been holding a table lock for 8 minutes, blocking 15 other sessions. You kill it, everything unblocks immediately.
- You're getting sporadic "transaction was deadlocked" errors in the logs every few hours. Part 4 shows you the deadlock graph, you identify two stored procedures accessing the same tables in opposite order, you fix the order, deadlocks stop.

---

### Patterns

---

#### 📄 Pagination: Keyset vs OFFSET
📄 [`sqlserver/patterns/pagination-keyset-vs-offset.sql`](sqlserver/patterns/pagination-keyset-vs-offset.sql)

The classic `OFFSET x ROWS FETCH NEXT y ROWS ONLY` is fine for small tables, but it degrades linearly as the page number grows — because SQL Server has to read and discard all the rows before the one you want. Page 1 reads 20 rows. Page 500 reads 10,020 rows and throws away 10,000 of them.

Keyset pagination (also called "seek method") sidesteps this entirely by using the last seen value as a WHERE condition instead of a page number. Performance stays constant no matter which "page" you're on.

**What it gives you:**
- Side-by-side comparison of OFFSET vs keyset with comments on what SQL Server is actually doing internally
- The keyset pattern with multi-column sort (date + ID, the most common real-world case)
- The cleaner SQL Server 2022+ row value syntax
- An example of what the API response cursor should look like

**Real-world scenario:** You have an orders list endpoint used by mobile clients for infinite scroll. With OFFSET it's fast in dev (100 orders) and fine in staging (5,000 orders). In production with 2M orders, customers scrolling past the first few pages start reporting 3+ second load times. Switching to keyset cuts that to under 50ms, and it stays there forever as the table grows.

---

#### 🔄 Upsert with MERGE
📄 [`sqlserver/patterns/upsert-merge.sql`](sqlserver/patterns/upsert-merge.sql)

"Insert if it doesn't exist, update if it does." Sounds simple, but there are three different ways to do it in SQL Server and each has different trade-offs for performance, readability, and concurrency safety.

**What it gives you:**
- `MERGE` — best for batch upserts from a staging table, handles INSERT/UPDATE/DELETE in one statement with `OUTPUT` for logging what changed
- `IF EXISTS / BEGIN TRANSACTION` — cleaner for single-row upserts from application code
- `INSERT ON CONFLICT` — the modern SQL Server 2022+ approach (Postgres-style)
- An explanation of the race condition in the naive "SELECT then INSERT" pattern, and why wrapping in a transaction fixes it

**Real-world scenarios:**
- You receive a nightly CSV of product prices from a supplier. 80% are updates to existing products, 20% are new ones. MERGE handles both in a single pass through a staging table, with an OUTPUT clause that logs what changed.
- Your API receives user preference updates that may or may not have a pre-existing row. The `IF EXISTS` single-row pattern with a transaction is the safest, most readable choice here.

---

#### 🌳 Recursive CTE for Hierarchies
📄 [`sqlserver/patterns/recursive-cte-hierarchy.sql`](sqlserver/patterns/recursive-cte-hierarchy.sql)

Categories, org charts, folder structures, bill of materials — they all end up as a self-referencing table. Recursive CTEs let you traverse them in pure SQL without loading everything into memory and looping in application code.

**What it gives you:**
- Full tree traversal with depth level and path string (e.g. `Alice → Bob → Dave`)
- Subtree query: give me a manager and all their direct and indirect reports
- Ancestor query: give me an employee and their full chain of command up to the CEO
- `MAXRECURSION` safety note to prevent infinite loops on corrupt data

**Real-world scenarios:**
- You need to render a category tree for an e-commerce site. One recursive CTE returns the whole thing in a single query with depth and path, which your frontend uses to indent nodes correctly. No recursive function in C#, no N+1 queries.
- You need to calculate the total salary cost under each department head, including all nested sub-departments. The recursive CTE + `SUM() OVER()` window function handles it without any application code.
- A user is deleted and you need to find all their subordinates to reassign them. The subtree query returns the full list in one shot.

---

## 🐬 MySQL

### Performance

---

#### 🐢 Slow Queries & Missing Indexes
📄 [`mysql/performance/slow-queries-and-missing-indexes.sql`](mysql/performance/slow-queries-and-missing-indexes.sql)

MySQL's Performance Schema has been solid for years and most developers never touch it. This query does the heavy lifting: it finds your slowest query patterns, tables that have no non-primary-key index at all, and duplicate indexes that are wasting space and hurting write performance.

**What it gives you:**
- Top slow statements from `events_statements_summary_by_digest`, with total time, average time, and a `rows_examined / rows_sent` ratio (a high ratio means the query is scanning a lot to return a little — classic sign of a missing or wrong index)
- Tables with no useful indexes and more than 1,000 rows — every query against these is a full scan
- Duplicate index detection (MySQL creates them without warning you)
- A ready-to-use `EXPLAIN FORMAT=JSON` block to analyze any suspect query

**Real-world scenario:** You inherit a legacy codebase and run the duplicate index check. A table has 6 indexes, two of which are identical — created months apart by different developers with no awareness of each other. You drop the duplicates, INSERT performance on that table improves measurably overnight.

---

### Maintenance

---

#### 🧹 Table Health & Cleanup
📄 [`mysql/maintenance/table-health-and-cleanup.sql`](mysql/maintenance/table-health-and-cleanup.sql)

InnoDB accumulates fragmented space after heavy DELETE/UPDATE workloads. The freed space isn't returned to the OS automatically — it sits there as `DATA_FREE`, unused but still consuming disk. This query shows which tables are bloated, flags `AUTO_INCREMENT` values approaching the INT overflow limit (a silent production killer), and identifies tables nobody has queried since the server started.

**What it gives you:**
- Per-table fragmentation percentage with a recommendation when `OPTIMIZE TABLE` is worth running
- `AUTO_INCREMENT` overflow risk assessment — tables approaching 2.1 billion get a clear warning flag
- Tables with zero I/O since last restart, useful for finding dead tables in old systems

**Real-world scenarios:**
- A nightly job deletes 30-day-old log rows. After six months, the logs table shows `DATA_FREE = 18GB`. You run `OPTIMIZE TABLE` during the maintenance window and reclaim the space.
- You're auditing a database before a migration and need to figure out which tables are still actively used. The zero-I/O query immediately shows you a handful of tables that haven't been touched in months.
- You're switching an INT primary key to BIGINT before it overflows. The AUTO_INCREMENT check shows two tables already past 1.8 billion — you prioritize those before anything else.

---

### Patterns

---

#### 📄 Pagination: Keyset (MySQL)
📄 [`mysql/patterns/pagination-keyset.sql`](mysql/patterns/pagination-keyset.sql)

Same concept as the SQL Server version, adapted for MySQL syntax. Includes a note on `SQL_CALC_FOUND_ROWS` (deprecated in MySQL 8.0.17 — here's what to use instead) and the MySQL 8 window function approach for getting a page of results and a total count in a single query.

`LIMIT x OFFSET y` is everywhere in PHP/Laravel/Django backends and it silently destroys performance on large tables. If you have a table over 100k rows and a user-facing list, keyset is worth the small added complexity.

---

## 🛡️ Permissions

Most read-only queries need:
- **SQL Server:** `VIEW SERVER STATE`, `VIEW DATABASE STATE`
- **MySQL:** `SELECT` on `performance_schema` and `information_schema`

Anything destructive (`KILL`, `OPTIMIZE`, `REBUILD`, `DROP`) is always commented out with a clear label. Nothing in this repo will modify your data unless you deliberately uncomment and run it.

---

## 🤝 Contributing

If you have a query that you've found genuinely useful in production (not a textbook example — an actual war story), PRs are welcome.

Please follow the existing style: a header block explaining the purpose and when to use it, inline comments on anything non-obvious, and at least one real-world scenario. Queries that just "work" without explaining why they work are not a great fit here.

---

## 📄 License

MIT. Use it, modify it, ship it. A star on the repo is appreciated but not required.
