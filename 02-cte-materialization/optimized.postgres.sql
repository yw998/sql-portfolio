-- Postgres equivalent of optimized.sql.
--
-- Postgres has a built-in MATERIALIZED hint on CTEs (since v12). Adding it
-- tells the planner: "compute this CTE once, store the result, reuse it for
-- every reference." Without the hint, modern Postgres inlines CTEs on every
-- reference — same anti-pattern as SQL Server.
--
-- This is cleaner than the T-SQL #temp dance: one statement, no DROP, no
-- index decision, planner picks the best access path against the materialized
-- result automatically.
--
-- Schema differences vs. T-SQL: BIT -> BOOLEAN (`attended = true`),
-- no `dbo.` schema prefix.

WITH patient_visit_stats AS MATERIALIZED (
    SELECT
        p.patient_id,
        p.full_name,
        p.program_name,
        COUNT(*) FILTER (WHERE v.attended = true)  AS attended_count,
        COUNT(*) FILTER (WHERE v.attended = false) AS noshow_count,
        MAX(v.visit_date) FILTER (WHERE v.attended = true) AS last_attended_date
    FROM patients p
    LEFT JOIN clinic_visits v
        ON v.patient_id = p.patient_id
    GROUP BY p.patient_id, p.full_name, p.program_name
),
program_avg_attended AS (
    SELECT program_name, AVG(attended_count::numeric) AS avg_attended
    FROM patient_visit_stats
    GROUP BY program_name
),
program_avg_noshow AS (
    SELECT program_name, AVG(noshow_count::numeric) AS avg_noshow
    FROM patient_visit_stats
    GROUP BY program_name
),
program_max_last AS (
    SELECT program_name, MAX(last_attended_date) AS max_last_attended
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
FROM patient_visit_stats s
LEFT JOIN program_avg_attended paa ON paa.program_name = s.program_name
LEFT JOIN program_avg_noshow   pan ON pan.program_name = s.program_name
LEFT JOIN program_max_last     pml ON pml.program_name = s.program_name
ORDER BY s.program_name, s.patient_id;
