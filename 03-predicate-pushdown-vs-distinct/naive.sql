-- Naive: kitchen-sink CTE selects 14+ columns from 9 joined tables, then
-- SELECT DISTINCT over the wide row. Outer query applies the narrow,
-- selective filters (specific tool, date range, specific question text).
--
-- Mirrors a 9-table EAV-style assessment CTE I worked with in production —
-- same kitchen-sink shape, generic toy schema and data only.
--
-- Why this is slow:
--   * DISTINCT over a 14-column wide row needs a sort or hash aggregate
--     across all 9-way joined rows. Massive memory grant; tempdb spill risk.
--   * The optimizer can't push the narrow filters through the DISTINCT
--     because dropping rows changes the result's row identity.
--   * Joins to tables whose only contribution is an unused column (patients,
--     intakes, assessors, tool_questions) are pure cost.

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

WITH qa AS (
    SELECT DISTINCT
        a.patient_id,
        p.full_name        AS patient_name,
        p.program_name,
        i.product_line,
        i.enrollment_date,
        a.assessment_id    AS record_id,
        a.assessment_date,
        t.tool_id,
        t.tool_name,
        t.version          AS tool_version,
        q.question_id,
        q.question_text,
        tq.question_number,
        ISNULL(pa.answer_text, aa.freeform) AS answer,
        aa.comment,
        ar.assessor_id,
        ar.full_name       AS assessor_name
    FROM dbo.assessments a
    INNER JOIN dbo.assessment_answers aa
        ON a.assessment_id = aa.assessment_id
    INNER JOIN dbo.questions q
        ON aa.question_id = q.question_id
    LEFT OUTER JOIN dbo.picklist_answers pa
        ON aa.picklist_answer_id = pa.picklist_answer_id
       AND q.question_id        = pa.question_id
    INNER JOIN dbo.patients p
        ON a.patient_id = p.patient_id
    INNER JOIN dbo.intakes i
        ON p.patient_id = i.patient_id
       AND a.intake_id  = i.intake_id
    INNER JOIN dbo.assessors ar
        ON a.assessor_id = ar.assessor_id
    INNER JOIN dbo.assessment_tools t
        ON a.tool_id = t.tool_id
    LEFT OUTER JOIN dbo.tool_questions tq
        ON aa.question_id = tq.question_id
       AND a.tool_id      = tq.tool_id
    WHERE a.admin_signed_date IS NOT NULL
)
SELECT DISTINCT answer
FROM qa
WHERE (qa.tool_name = 'Transitions Facility Discharge Assessment'
       OR qa.tool_name LIKE '%TFDA%')
  AND qa.assessment_date BETWEEN '2025-01-01' AND '2025-12-31'
  AND qa.patient_id <> 1
  AND qa.question_text = 'Discharge summary received:';
