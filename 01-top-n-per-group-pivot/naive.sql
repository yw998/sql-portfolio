-- Naive: rank attended visits once, LEFT JOIN the ranked CTE three times.
-- SQL Server inlines CTE definitions on every reference, so the underlying
-- clinic_visits table is scanned three times. See benchmark.md.

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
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
    FROM dbo.clinic_visits
    WHERE attended = 1
)
SELECT
    p.patient_id,
    p.full_name,
    p.program_name,
    v1.visit_date  AS last_visit_date,
    v1.clinic_name AS last_visit_clinic,
    v1.visit_type  AS last_visit_type,
    v2.visit_date  AS second_last_visit_date,
    v2.clinic_name AS second_last_visit_clinic,
    v2.visit_type  AS second_last_visit_type,
    v3.visit_date  AS third_last_visit_date,
    v3.clinic_name AS third_last_visit_clinic,
    v3.visit_type  AS third_last_visit_type
FROM dbo.patients p
LEFT JOIN ranked_visits v1 ON v1.patient_id = p.patient_id AND v1.rn = 1
LEFT JOIN ranked_visits v2 ON v2.patient_id = p.patient_id AND v2.rn = 2
LEFT JOIN ranked_visits v3 ON v3.patient_id = p.patient_id AND v3.rn = 3
ORDER BY p.patient_id;
