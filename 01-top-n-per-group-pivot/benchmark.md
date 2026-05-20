# Benchmark — Pattern 1

Both queries run against the same seeded schema:

- `patients`: ~10,000 rows
- `clinic_visits`: ~50,000 rows (≈75% with `attended = 1`)

## Setup

```sql
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
```

Each query was run twice; numbers below are from the second run (first run
pays for plan compilation and a cold buffer pool).

## Headline result

| metric                              |    naive | optimized |    ratio |
| ----------------------------------- | -------: | --------: | -------: |
| `clinic_visits` scan count          |        3 |         1 |       3× |
| `clinic_visits` logical reads       |    1,773 |       591 | **3.0×** |
| `patients` logical reads            |       94 |        94 |     1.0× |
| CPU time                            | 1,485 ms |  1,218 ms |     1.2× |
| elapsed time                        | 3,048 ms |  2,474 ms |     1.2× |

The IO ratio is the clean signal: **exactly 3×** on `clinic_visits`,
matching the prediction (one ranked-pass vs three). CPU and elapsed compress
to ~1.2× because both queries share the same `patients` scan and the same
10k-row result projection — the wasted CTE re-references are still a fixed
cost, just a smaller share of total work at this scale.

## Naive (3-join)

<details>
<summary>Raw STATISTICS IO / TIME output</summary>

```
Table 'clinic_visits'. Scan count 3, logical reads 1773.
Table 'patients'.      Scan count 1, logical reads 94.

 SQL Server Execution Times:
   CPU time = 1485 ms,  elapsed time = 3048 ms.
```

</details>

## Optimized (pivot)

<details>
<summary>Raw STATISTICS IO / TIME output</summary>

```
Warning: Null value is eliminated by an aggregate or other SET operation.
Table 'clinic_visits'. Scan count 1, logical reads 591.
Table 'patients'.      Scan count 1, logical reads 94.

 SQL Server Execution Times:
   CPU time = 1218 ms,  elapsed time = 2474 ms.
```

</details>

The "Null value is eliminated" warning is `MAX(CASE WHEN rn = k THEN col END)`
returning NULL for patients with fewer than three attended visits. Harmless;
silence with `ISNULL` if you don't like the noise.

## Plan notes

- **Naive plan:** the `clinic_visits` Index Scan appears **three times**,
  each feeding its own Sequence Project + Filter (`rn = 1`, `rn = 2`,
  `rn = 3`) branch, joined back to `patients`.
- **Optimized plan:** `clinic_visits` Index Scan appears **once**, feeding
  one Sequence Project + Filter, then a Stream Aggregate (the per-patient
  pivot) Merge-Joined to `patients`.
- `IX_visits_patient_date` was used by both (covering scan, no key lookup) —
  so this is a pure query-shape win, not an index-tuning artifact.

## Caveats

The **3× IO ratio** is the trustworthy signal of the pattern. CPU and
elapsed times compress to ~1.2× because both queries share fixed overhead:
the patients scan, the per-row projection of 10k output rows, the final
ORDER BY. The wasted CTE re-references in the naive version are a real
cost, but at this scale they're not the dominant cost.

For a wider elapsed-time gap, scale further (`NUM_PATIENTS = 50_000` →
~250k visits) or measure cold-cache. The IO ratio stays 3× regardless.

## Plans

- [naive-plan.sqlplan](naive-plan.sqlplan) (39 KB) — open in SSMS or Azure Data Studio
- [optimized-plan.sqlplan](optimized-plan.sqlplan) (27 KB)

Captured at the 10k-patient seed. Plan file size is a quick proxy for
complexity: naive is ~40 KB (three CTE branches with their own Sequence
Project + Filter legs), optimized is ~28 KB (one CTE branch, one Stream
Aggregate).
