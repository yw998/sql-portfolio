# 02 — CTE materialization: when to use a `#temp` table

**Problem.** A CTE that does expensive aggregation, referenced multiple times
in the same query, runs multiple times. Intuition says "the engine should
cache it" — it doesn't. SQL Server (and modern Postgres) inlines CTE
definitions on every reference. Each reference re-executes the underlying
joins and aggregations.

**Demonstration.** A `patient_visit_stats` CTE that joins `patients` to
`clinic_visits` and aggregates per patient, referenced four times in a query
that compares each patient to their program-level averages. `STATISTICS IO`
shows `clinic_visits` and `patients` each scanned four times.

**Fix.** `SELECT INTO #patient_visit_stats` once, then reference the temp
table for the comparisons. `clinic_visits` is scanned exactly once; the
program-level aggregates now run against ~2,000 pre-aggregated rows.

## Files

This pattern uses the `patients` + `clinic_visits` tables from the repo-root
schema. Load schema and seed first if you haven't already:

```sql
:r ..\schema.sql
:r ..\seed.sql
```

Then this pattern's files:

- [naive.sql](naive.sql) — single CTE referenced four times
- [optimized.sql](optimized.sql) — `SELECT INTO #temp`, then reference (T-SQL)
- [optimized.postgres.sql](optimized.postgres.sql) — Postgres equivalent using `WITH ... AS MATERIALIZED`
- [benchmark.md](benchmark.md) — IO/time numbers + plan notes

## Running it

```sql
SET STATISTICS IO, TIME ON;
:r naive.sql
:r optimized.sql
```

## Decision rubric

Use a `#temp` table when **all** of these are true:

1. The expensive CTE is referenced **more than once**.
2. You **can't easily collapse** the references into a single pass (e.g.
   via window functions or conditional aggregation — Pattern 1's lesson).
3. The intermediate result is **small enough** that re-scanning it from
   tempdb beats re-running the CTE.

Avoid `#temp` when:

- The CTE is referenced once. (No benefit; just tempdb pressure.)
- The optimizer already pushes downstream filters into the CTE. (Materializing
  breaks that pushdown — you'd lose the win.)
- The intermediate result is huge. (Spill / tempdb cost dominates.)

## Preferred fix when it applies: collapse to one pass

If the comparison logic fits cleanly into window functions, the temp table is
unnecessary — a single-pass rewrite beats it:

```sql
SELECT
    patient_id,
    full_name,
    program_name,
    attended_count,
    AVG(CAST(attended_count AS DECIMAL(10, 2)))
        OVER (PARTITION BY program_name) AS program_avg_attended,
    AVG(CAST(noshow_count AS DECIMAL(10, 2)))
        OVER (PARTITION BY program_name) AS program_avg_noshow,
    MAX(last_attended_date)
        OVER (PARTITION BY program_name) AS program_max_last_attended
FROM (
    SELECT
        p.patient_id, p.full_name, p.program_name,
        COUNT(CASE WHEN v.attended = 1 THEN 1 END) AS attended_count,
        COUNT(CASE WHEN v.attended = 0 THEN 1 END) AS noshow_count,
        MAX(CASE WHEN v.attended = 1 THEN v.visit_date END) AS last_attended_date
    FROM dbo.patients p
    LEFT JOIN dbo.clinic_visits v ON v.patient_id = p.patient_id
    GROUP BY p.patient_id, p.full_name, p.program_name
) s;
```

One scan of `clinic_visits`. No tempdb. This is the *real* best answer when
it's available. Pattern 2 exists for the cases where it isn't — multi-step
analytical pipelines, joins back to the aggregate, conditional branching that
doesn't fit a window frame.

## Dialect notes

- **SQL Server.** `SELECT ... INTO #name`. Auto-drops at end of session.
  Index after the fact with `CREATE INDEX ... ON #name`.
- **Postgres.** `WITH name AS MATERIALIZED (...)` — explicit hint, available
  since v12. Before v12, all CTEs were materialized by default (the opposite
  problem: filters didn't push down). See [optimized.postgres.sql](optimized.postgres.sql).
- **MySQL 8+.** No materialized-CTE hint and no session-scoped `#temp`.
  Use `CREATE TEMPORARY TABLE name AS SELECT ...` explicitly.
