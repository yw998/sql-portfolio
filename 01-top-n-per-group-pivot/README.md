# 01 — Top-N-per-group via conditional-aggregation pivot

**Problem.** For each enrolled patient, show their three most recent *attended*
clinic visits as flat columns: `last_visit_date`, `last_visit_clinic`,
`last_visit_type`, `second_last_…`, `third_last_…`. A common roster shape
when you want a one-row-per-patient export.

**Naive.** Rank attended visits with `ROW_NUMBER()`, then `LEFT JOIN` the
ranked CTE three times — once per `rn` value. SQL Server inlines CTE
definitions on every reference, so the underlying table is scanned three
times.

**Optimized.** Rank once, then `MAX(CASE WHEN rn = k THEN col END)` for each
(k, col) pair, grouped by patient. One scan of the visits table.

## Files

- Schema & seed live at the [repo root](../) — `schema.sql` defines the whole toy database; `seed.py` generates `seed.sql` for it.
- [naive.sql](naive.sql) — 3-join version
- [optimized.sql](optimized.sql) — conditional-aggregation pivot (T-SQL)
- [optimized.postgres.sql](optimized.postgres.sql) — same query in Postgres dialect using `FILTER (WHERE ...)`
- [benchmark.md](benchmark.md) — `STATISTICS IO`/`TIME` numbers + plan screenshots

## Running it

```powershell
# from repo root, one-time:
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt

# generate the seed (one-time, or whenever you change NUM_PATIENTS):
python seed.py
```

Then in SSMS or `sqlcmd`, against a throwaway database:

```sql
:r ..\schema.sql
:r ..\seed.sql
SET STATISTICS IO, TIME ON;
:r naive.sql
:r optimized.sql
```

## Dialect notes

- **SQL Server.** Shown here. CTEs are inlined on every reference.
- **Postgres.** Use `MAX(col) FILTER (WHERE rn = k)` for clarity. Postgres
  also inlines CTEs by default since v12, so the same anti-pattern applies.
- **MySQL 8+.** Same `MAX(CASE ...)` form; no `FILTER` clause.

## `PIVOT` operator vs. manual `CASE`

T-SQL has a built-in `PIVOT` operator — tempting, but it loses on this use
case. `PIVOT` accepts exactly **one** value column and **one** aggregate. To
produce three columns per rank position (date, clinic, type), you'd need
three separate `PIVOT` subqueries joined back together — three scans of the
ranked CTE, defeating the whole point.

The manual `MAX(CASE WHEN ...)` form pivots all three value columns in a
single `GROUP BY` pass:

| dimension                    | `PIVOT` operator      | `MAX(CASE WHEN ...)`  |
| ---------------------------- | --------------------- | --------------------- |
| Value columns per pivot pass | 1                     | unlimited             |
| Aggregate function           | fixed for the `PIVOT` | can mix per column    |
| Dynamic pivot                | requires dynamic SQL  | requires dynamic SQL  |
| Reads well to a beginner     | arguably more         | arguably less         |

`PIVOT` wins only when you're pivoting *one* wide column into many output
columns — then it's more concise. For multi-column pivots like this one,
manual `CASE` wins, both in clarity and in number of scans.

## When this pattern doesn't apply

If you only need *one* column from the top row (e.g. just the latest visit
date), prefer `WHERE rn = 1` in a single CTE — no pivot needed. The pivot
shines when you need multiple columns from multiple rank positions.
