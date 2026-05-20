-- Naive: one expensive CTE (patient_visit_stats) referenced four times via
-- chained downstream CTEs. SQL Server inlines CTE definitions on every
-- reference, so the JOIN + GROUP BY against clinic_visits runs four times.
-- STATISTICS IO will show clinic_visits scanned 4×, patients scanned 4×.
--
-- The query itself is a realistic comparison: for each patient, show their
-- attended/no-show counts and last visit, alongside the program-level
-- averages and most-recent attended visit for their cohort.

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

WITH patient_visit_stats AS (
    SELECT
        p.patient_id,
        p.full_name,
        p.program_name,
        COUNT(CASE WHEN v.attended = 1 THEN 1 END) AS attended_count,
        COUNT(CASE WHEN v.attended = 0 THEN 1 END) AS noshow_count,
        MAX(CASE WHEN v.attended = 1 THEN v.visit_date END) AS last_attended_date
    FROM dbo.patients p
    LEFT JOIN dbo.clinic_visits v
        ON v.patient_id = p.patient_id
    GROUP BY p.patient_id, p.full_name, p.program_name
),
program_avg_attended AS (              -- reference #2 to patient_visit_stats
    SELECT
        program_name,
        AVG(CAST(attended_count AS DECIMAL(10, 2))) AS avg_attended
    FROM patient_visit_stats
    GROUP BY program_name
),
program_avg_noshow AS (                -- reference #3
    SELECT
        program_name,
        AVG(CAST(noshow_count AS DECIMAL(10, 2))) AS avg_noshow
    FROM patient_visit_stats
    GROUP BY program_name
),
program_max_last AS (                  -- reference #4
    SELECT
        program_name,
        MAX(last_attended_date) AS max_last_attended
    FROM patient_visit_stats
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
FROM patient_visit_stats s             -- reference #1
LEFT JOIN program_avg_attended paa ON paa.program_name = s.program_name
LEFT JOIN program_avg_noshow   pan ON pan.program_name = s.program_name
LEFT JOIN program_max_last     pml ON pml.program_name = s.program_name
ORDER BY s.program_name, s.patient_id;
