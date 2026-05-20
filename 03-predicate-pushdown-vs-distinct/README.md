# 03 — Predicate pushdown vs. wide `DISTINCT`

**Problem.** A "kitchen-sink" CTE selects 14+ columns from 9 joined tables,
deduplicates with `DISTINCT`, and downstream code filters to a small slice.
The narrow filters live *outside* the wide CTE, so the optimizer materializes
the full deduplicated wide rowset before applying them.

**Modeled on.** A real production query I worked on — a 9-table EAV-style
CTE common in healthcare assessment systems, with a wide `DISTINCT` and
narrow downstream filter. Same shape here against a generic toy schema.

**Naive.** One big CTE joins 9 tables, `SELECT DISTINCT` over 14+ columns,
then the outer query applies the actually-selective filters: specific tool,
2025 date range, specific question text. The optimizer can't push those
filters through the `DISTINCT`, so it sorts/hashes the full wide result first.

**Optimized.** Push the narrow filters into the join predicates of the CTE,
and drop the joins whose only contribution was an unused column. `DISTINCT`
collapses to a single answer column. Memory grant drops dramatically.

## Files

Schema & seed live at the [repo root](../) and cover the whole toy database
— ~10k patients, ~70k assessments, ~750k assessment_answers, plus all the
clinical and definition tables this pattern needs.

- [naive.sql](naive.sql) — wide-DISTINCT kitchen-sink CTE
- [optimized.sql](optimized.sql) — predicate-pushed, joins pruned (T-SQL)
- [optimized.postgres.sql](optimized.postgres.sql) — same in Postgres dialect
- [benchmark.md](benchmark.md) — IO/time numbers + plan notes

## Schema overview

Nine tables this pattern joins, organized into three "tiers":

- **Roster tier** — `patients`, `intakes`, `assessors`
- **Definition tier** — `assessment_tools`, `questions`, `tool_questions`, `picklist_answers`
- **Event tier** — `assessments`, `assessment_answers` (the EAV)

The naive CTE joins all nine. The optimized query only touches the event
tier plus the two definition tables that supply filter predicates
(`assessment_tools` for tool name, `questions` for question text).

## Running it

```powershell
# from repo root, one-time:
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt

# generate the seed (covers patients, visits, assessments, answers — everything):
python seed.py
```

In SSMS / `sqlcmd`, against a throwaway database:

```sql
:r ..\schema.sql
:r ..\seed.sql
SET STATISTICS IO, TIME ON;
:r naive.sql
:r optimized.sql
```

See [benchmark.md](benchmark.md) for a sanity-check query that confirms the
narrow filter actually returns rows.

## When `DISTINCT` is a real requirement vs. a symptom

A wide `DISTINCT` in a production CTE often does two jobs at once:

1. **De-duping legitimate join cardinality** — e.g., if `picklist_answers`
   ever had multiple rows for the same (question_id, answer_id) pair.
2. **Papering over a join that produced too many rows.**

Often (1) is a real requirement and (2) is a bug masquerading as a feature.
Before reaching for `DISTINCT`, check whether the underlying joins should
return unique rows on their own. Fixing the cardinality (a missing join key,
a many-to-many table being treated as one-to-many) is almost always cheaper
than deduping wide rows after the fact.

In this pattern's toy schema, the joins *are* unique per
(assessment, question) — so the `DISTINCT` in the naive query is actually
pointless once the right joins are chosen. That's the second hidden lesson:
sometimes the right fix is to delete the `DISTINCT` entirely.

## When the rewrite *isn't* possible

The wide CTE is sometimes reused by multiple downstream queries that each
filter differently. In that case you can't push every consumer's filter into
the CTE definition. Two viable options:

- **View per consumer** — write a narrow view for each filtering need.
- **Materialize the wide result into a temp table** — Pattern 2's lesson.
  Pay the wide-DISTINCT cost once, then let consumers filter cheaply against
  the materialized result.

## Dialect notes

- **SQL Server.** Shown here. The optimizer almost never pushes predicates
  through `DISTINCT` — the DISTINCT column set defines row identity, and
  removing rows would change semantics.
- **Postgres.** Same behavior; see [optimized.postgres.sql](optimized.postgres.sql).
- **MySQL 8+.** Same. Some versions of MySQL will fold trivial `DISTINCT`
  into `GROUP BY` but won't push predicates through either form.
