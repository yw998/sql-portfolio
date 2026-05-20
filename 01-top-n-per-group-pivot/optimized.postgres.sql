-- Postgres equivalent of optimized.sql.
-- Uses the FILTER (WHERE ...) aggregate clause for cleaner syntax than
-- MAX(CASE WHEN ...). Semantics are identical; the FILTER form is the
-- ANSI-standard way to do per-aggregate row filtering.
--
-- Note on Postgres CTEs: since v12, Postgres inlines CTEs by default
-- (unless you specify WITH ... AS MATERIALIZED). So the *naive* 3-join
-- anti-pattern applies in Postgres too — multi-referencing a ranked CTE
-- causes the same wasted scans. This optimized form is the same fix.
--
-- Schema differences vs. the T-SQL version:
--   * BIT  -> BOOLEAN  (so the filter is `attended = true`, not `= 1`)
--   * `dbo.` schema prefix dropped (Postgres default schema is `public`)
--   * NVARCHAR -> TEXT or VARCHAR (Postgres has no NVARCHAR)

WITH ranked_visits AS (
    SELECT
        patient_id,
        visit_date,
        clinic_name,
        visit_type,
        ROW_NUMBER() OVER (
            PARTITION BY patient_id
            ORDER BY visit_date DESC
        ) AS rn
    FROM clinic_visits
    WHERE attended = true
)
SELECT
    p.patient_id,
    p.full_name,
    p.program_name,
    MAX(v.visit_date)  FILTER (WHERE v.rn = 1) AS last_visit_date,
    MAX(v.clinic_name) FILTER (WHERE v.rn = 1) AS last_visit_clinic,
    MAX(v.visit_type)  FILTER (WHERE v.rn = 1) AS last_visit_type,
    MAX(v.visit_date)  FILTER (WHERE v.rn = 2) AS second_last_visit_date,
    MAX(v.clinic_name) FILTER (WHERE v.rn = 2) AS second_last_visit_clinic,
    MAX(v.visit_type)  FILTER (WHERE v.rn = 2) AS second_last_visit_type,
    MAX(v.visit_date)  FILTER (WHERE v.rn = 3) AS third_last_visit_date,
    MAX(v.clinic_name) FILTER (WHERE v.rn = 3) AS third_last_visit_clinic,
    MAX(v.visit_type)  FILTER (WHERE v.rn = 3) AS third_last_visit_type
FROM patients p
LEFT JOIN ranked_visits v
    ON  v.patient_id = p.patient_id
    AND v.rn <= 3
GROUP BY p.patient_id, p.full_name, p.program_name
ORDER BY p.patient_id;
