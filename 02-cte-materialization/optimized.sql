-- Optimized: materialize the expensive aggregation into a #temp table once,
-- then reference the temp table for the program-level comparisons.
--
-- clinic_visits is scanned exactly ONCE (during the SELECT INTO).
-- The downstream comparisons hit #patient_visit_stats — ~2,000 rows of
-- pre-aggregated data — instead of re-running the JOIN + GROUP BY.

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

IF OBJECT_ID('tempdb..#patient_visit_stats') IS NOT NULL
    DROP TABLE #patient_visit_stats;

-- Step 1: aggregate once into a temp table.
SELECT
    p.patient_id,
    p.full_name,
    p.program_name,
    COUNT(CASE WHEN v.attended = 1 THEN 1 END) AS attended_count,
    COUNT(CASE WHEN v.attended = 0 THEN 1 END) AS noshow_count,
    MAX(CASE WHEN v.attended = 1 THEN v.visit_date END) AS last_attended_date
INTO #patient_visit_stats
FROM dbo.patients p
LEFT JOIN dbo.clinic_visits v
    ON v.patient_id = p.patient_id
GROUP BY p.patient_id, p.full_name, p.program_name;

-- Optional: index supporting the program_name lookups below.
-- For ~2k rows this barely moves the needle; included to show the pattern
-- of indexed temp tables for cases where the downstream joins benefit.
CREATE INDEX IX_tmp_program ON #patient_visit_stats (program_name);

-- Step 2: same downstream logic as naive.sql, but pulling from the temp
-- table. Each WITH still references the source four times, but the source
-- is now a compact materialized result, not a re-runnable CTE.
WITH program_avg_attended AS (
    SELECT
        program_name,
        AVG(CAST(attended_count AS DECIMAL(10, 2))) AS avg_attended
    FROM #patient_visit_stats
    GROUP BY program_name
),
program_avg_noshow AS (
    SELECT
        program_name,
        AVG(CAST(noshow_count AS DECIMAL(10, 2))) AS avg_noshow
    FROM #patient_visit_stats
    GROUP BY program_name
),
program_max_last AS (
    SELECT
        program_name,
        MAX(last_attended_date) AS max_last_attended
    FROM #patient_visit_stats
    GROUP BY program_name
)
SELECT
    s.patient_id,
    s.full_name,
    s.program_name,
    s.attended_count,
    s.noshow_count,
    s.last_attended_date,
    paa.avg_attended       AS program_avg_attended,
    pan.avg_noshow         AS program_avg_noshow,
    pml.max_last_attended  AS program_max_last_attended
FROM #patient_visit_stats s
LEFT JOIN program_avg_attended paa ON paa.program_name = s.program_name
LEFT JOIN program_avg_noshow   pan ON pan.program_name = s.program_name
LEFT JOIN program_max_last     pml ON pml.program_name = s.program_name
ORDER BY s.program_name, s.patient_id;

DROP TABLE #patient_visit_stats;
