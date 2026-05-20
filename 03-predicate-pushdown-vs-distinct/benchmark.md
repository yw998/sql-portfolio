# Benchmark — Pattern 3

Both queries run against the same seeded database:

- `patients`: ~10,000 rows
- `intakes`: ~15,000 rows
- `assessments`: ~70,000 rows (~70% with `admin_signed_date` set)
- `assessment_answers`: ~750,000 rows
- plus `questions`, `picklist_answers`, `tool_questions`, `assessors`, `assessment_tools`

## Setup

```sql
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
```

Each query was run 3 times; numbers below are from the third run (first runs
pay for plan compilation and cold buffer pool).

## Headline result

| metric                                            |  naive | optimized |    ratio |
| ------------------------------------------------- | -----: | --------: | -------: |
| `assessment_answers` logical reads                | 22,069 |    20,154 |     1.1× |
| `assessments` logical reads                       |    350 |       271 |     1.3× |
| roster probes (`patients` + `intakes` + `assessors`) | 12,528 |         0 |        — |
| total logical reads (all tables)                  | 41,218 |    26,694 |     1.5× |
| CPU time                                          |  94 ms |     15 ms | **6.3×** |
| elapsed time                                      | 349 ms |    147 ms | **2.4×** |

The IO win is modest (1.5×) because SQL Server's optimizer already
eliminated *full scans* of the roster tables in the naive query — it kept
only FK probe seeks (`Scan count 0`, ~4k reads each). The wide `DISTINCT`'s
real cost shows up in **CPU time**, where the optimized version is 6× faster
sorting/hashing one column instead of fourteen.

## Sanity check before benchmarking

Verify the seed produced rows matching the narrow filter:

```sql
SELECT COUNT(*) AS matching_answer_rows
FROM dbo.assessment_answers aa
INNER JOIN dbo.assessments a       ON a.assessment_id = aa.assessment_id
INNER JOIN dbo.assessment_tools t  ON a.tool_id       = t.tool_id
INNER JOIN dbo.questions q         ON aa.question_id  = q.question_id
WHERE (t.tool_name = 'Transitions Facility Discharge Assessment'
       OR t.tool_name LIKE '%TFDA%')
  AND a.assessment_date BETWEEN '2025-01-01' AND '2025-12-31'
  AND q.question_text = 'Discharge summary received:'
  AND a.admin_signed_date IS NOT NULL
  AND a.patient_id <> 1;
```

Expect ~700–800 matching rows at the 10k-patient seed (DISTINCT collapses
that to ~3 picklist values + Faker-generated freeform text variants).

## Naive (wide DISTINCT)

<details>
<summary>Raw STATISTICS IO / TIME output</summary>

```
Table 'assessment_answers'. Scan count 2088, logical reads 22069.
Table 'questions'.          Scan count 1,    logical reads 6264.
Table 'intakes'.            Scan count 0,    logical reads 4176.
Table 'patients'.           Scan count 0,    logical reads 4176.
Table 'assessors'.          Scan count 0,    logical reads 4176.
Table 'assessments'.        Scan count 1,    logical reads 350.
Table 'assessment_tools'.   Scan count 1,    logical reads 2.
Table 'picklist_answers'.   Scan count 1,    logical reads 3.
Table 'tool_questions'.     Scan count 1,    logical reads 2.

 SQL Server Execution Times:
   CPU time = 94 ms,  elapsed time = 349 ms.
```

</details>

## Optimized (pushed-down, pruned joins)

<details>
<summary>Raw STATISTICS IO / TIME output</summary>

```
Table 'assessment_answers'. Scan count 2088, logical reads 20154.
Table 'questions'.          Scan count 1,    logical reads 6264.
Table 'assessments'.        Scan count 1,    logical reads 271.
Table 'assessment_tools'.   Scan count 1,    logical reads 2.
Table 'picklist_answers'.   Scan count 1,    logical reads 3.

 SQL Server Execution Times:
   CPU time = 15 ms,  elapsed time = 147 ms.
```

</details>

## Plan notes

- **Naive plan:** all 9 tables appear, but `patients` / `intakes` / `assessors`
  have `Scan count = 0` — the optimizer eliminated full scans on them and
  only performs FK probe seeks. The wide `DISTINCT` is still there, doing a
  Sort or Hash Match (Aggregate) across 14 columns.
- **Optimized plan:** only 5 tables. `patients`, `intakes`, `assessors`, and
  `tool_questions` are gone entirely. Filter predicates on `tool_name` and
  `question_text` appear inside the JOIN operators, not at a final filter
  node. `DISTINCT` collapses to a Stream Aggregate over a single string
  column.

## Caveats: why the win isn't 10×

The headline ratio (1.5× IO, 6× CPU) is honest but smaller than the project
README's "10× rewrite" framing. Three things conspire:

1. **The optimizer already eliminates roster scans.** In the naive plan,
   `patients` / `intakes` / `assessors` are joined but never scanned —
   reduced to FK probe seeks costing ~4k reads each. The "wide-DISTINCT
   anti-pattern" textbook assumes the optimizer would scan these fully; in
   modern SQL Server it doesn't.
2. **`assessment_answers` reads barely change.** Both queries probe
   `assessment_answers` ~2088 times (driven by the same set of matching
   assessments), reading ~20k pages either way. That dominates the IO
   total in both queries, leaving little room for the rewrite to differ.
3. **The wide-DISTINCT cost lives in CPU, not IO.** Sorting/hashing
   14-column rows vs 1-column rows differs in memory pressure and CPU
   cycles — visible in the 6× CPU ratio — but not in logical reads.

This is the actual lesson at SQL Server 2019+ scale: the optimizer is
smart enough to defang most of the join-elimination part of the
anti-pattern. The *DISTINCT cost itself* is what you save by rewriting.

## Plans

- [naive-plan.sqlplan](naive-plan.sqlplan) (77 KB) — open in SSMS or Azure Data Studio
- [optimized-plan.sqlplan](optimized-plan.sqlplan) (31 KB)

Plan file size is a 2.5× proxy for complexity: naive is 77 KB (9 tables in
the plan, wide DISTINCT, many operators), optimized is 31 KB (5 tables,
narrow DISTINCT, much shorter pipeline).
