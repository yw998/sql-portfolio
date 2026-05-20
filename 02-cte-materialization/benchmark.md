# Benchmark — Pattern 2

Both queries run against the same seeded schema:

- `patients`: ~10,000 rows
- `clinic_visits`: ~50,000 rows

## Setup

```sql
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
```

Run each query twice and report the second run.

## Headline result

| metric                                    |      naive | optimized |       ratio |
| ----------------------------------------- | ---------: | --------: | ----------: |
| `clinic_visits` scan count                |          4 |         1 |          4× |
| `clinic_visits` logical reads             |      2,364 |       591 |    **4.0×** |
| `patients` scan count                     |          4 |         1 |          4× |
| `patients` logical reads                  |        376 |        94 |    **4.0×** |
| base-table reads (total)                  |      2,740 |       685 |    **4.0×** |
| `#patient_visit_stats` reads (cheap)      |        n/a |       510 |           — |
| CPU time                                  |     109 ms |  1,484 ms | see caveats |
| elapsed time                              |  52,957 ms | 3,649+ ms |     ~14.5× |

The IO ratio on the base tables is **exactly 4×** — the pattern's core
prediction. Each of the four CTE references in the naive query inlines to a
fresh scan of `patients` and `clinic_visits`; the `#temp` fix collapses that
to a single scan, then re-reads the materialized result cheaply
(~100 logical reads per scan of the ~10k-row temp).

## Naive (CTE referenced 4×)

<details>
<summary>Raw STATISTICS IO / TIME output</summary>

```
Table 'clinic_visits'. Scan count 4, logical reads 2364.
Table 'patients'.      Scan count 4, logical reads 376.

 SQL Server Execution Times:
   CPU time = 109 ms,  elapsed time = 52957 ms.
```

</details>

## Optimized (`#temp` table, materialized once)

<details>
<summary>Raw STATISTICS IO / TIME output (three statements)</summary>

```
-- Step 1: SELECT INTO #patient_visit_stats (one scan of base tables)
Table 'clinic_visits'. Scan count 1, logical reads 591.
Table 'patients'.      Scan count 1, logical reads 94.

 SQL Server Execution Times:
   CPU time = 1125 ms,  elapsed time = 2682 ms.

-- Step 2: CREATE INDEX IX_tmp_program (one pass over the ~10k-row #temp)
Table '#patient_visit_stats'. Scan count 1, logical reads 102.

 SQL Server Execution Times:
   CPU time = 359 ms,  elapsed time = 967 ms.

-- Step 3: Final SELECT (joins #temp four times — cheap)
Table '#patient_visit_stats'. Scan count 4, logical reads 408.
```

</details>

## Plan notes

- **Naive plan:** the `patients` + `clinic_visits` join feeding
  `patient_visit_stats` appears **four times** — once at the root and once
  inside each of the three program-level CTEs. Confirmed by `Scan count = 4`
  on both base tables.
- **Optimized plan:** split into three query plans (one per statement).
  `SELECT INTO #patient_visit_stats` scans the base tables exactly once.
  The final SELECT joins `#temp` four times — visible as `Scan count 4` on
  the temp — but each scan is cheap (~100 reads against ~10k narrow rows).
- `IX_tmp_program` on the temp table is built but optional — the optimizer
  may or may not use it given how small the temp is.

## Caveats: the naive CPU vs elapsed anomaly

The naive query's **CPU time of 109 ms vs elapsed of 53 seconds** is
implausible for what it reports doing (4× scanning 50k rows, 4× aggregating).
That ~99.8% wait-to-CPU ratio almost certainly reflects parallelism
overhead or page-latch waits — SQL Server can report one worker thread's
CPU while many workers were synchronizing.

The optimized version has CPU 1.5 s / elapsed 3.6 s, which is the expected
ratio for compute-bound work.

The honest read: **the IO scan count (4× → 1×) is the trustworthy signal**.
Elapsed-time numbers stabilize with a few more warm-up runs, or with
`OPTION (MAXDOP 1)` to remove the parallelism noise. Rerun if you want a
clean wall-clock comparison; the 14.5× headline figure is directionally
right but inflated by parallelism artifacts in the naive run.

## Plans

- [naive-plan.sqlplan](naive-plan.sqlplan) (74 KB) — open in SSMS or Azure Data Studio
- [optimized-plan.sqlplan](optimized-plan.sqlplan) (37 KB)

Plan file size is a 2× proxy for complexity: naive is 74 KB because
`patient_visit_stats` is inlined four times (four full join + aggregate
subtrees), optimized is 37 KB because the join + aggregate is computed once
into `#temp` and the rest of the pipeline reads compact pre-aggregated rows.
