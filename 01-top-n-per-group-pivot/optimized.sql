-- Optimized: rank attended visits once, GROUP BY patient,
-- conditional-MAX per (rn, column) pair. One scan of clinic_visits.
-- Mirrors a top-N-per-group pivot pattern from a healthcare reporting
-- query I worked on in production — generic toy schema and data only.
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
    MAX(CASE WHEN v.rn = 1 THEN v.visit_date  END) AS last_visit_date,
    MAX(CASE WHEN v.rn = 1 THEN v.clinic_name END) AS last_visit_clinic,
    MAX(CASE WHEN v.rn = 1 THEN v.visit_type  END) AS last_visit_type,
    MAX(CASE WHEN v.rn = 2 THEN v.visit_date  END) AS second_last_visit_date,
    MAX(CASE WHEN v.rn = 2 THEN v.clinic_name END) AS second_last_visit_clinic,
    MAX(CASE WHEN v.rn = 2 THEN v.visit_type  END) AS second_last_visit_type,
    MAX(CASE WHEN v.rn = 3 THEN v.visit_date  END) AS third_last_visit_date,
    MAX(CASE WHEN v.rn = 3 THEN v.clinic_name END) AS third_last_visit_clinic,
    MAX(CASE WHEN v.rn = 3 THEN v.visit_type  END) AS third_last_visit_type
FROM dbo.patients p
LEFT JOIN ranked_visits v
    ON  v.patient_id = p.patient_id
    AND v.rn <= 3
GROUP BY p.patient_id, p.full_name, p.program_name
ORDER BY p.patient_id;
