-- Optimized: push the narrow filters into the join predicates, and drop the
-- joins whose only contribution was an unused column.
--
-- Joins dropped vs. naive.sql:
--   * patients       — patient_id <> 1 satisfied by assessments.patient_id
--   * intakes        — no downstream filter, no needed column
--   * assessors      — no downstream filter, no needed column
--   * tool_questions — no downstream filter, no needed column
--
-- DISTINCT is now over a single column (the answer string) instead of 14+.
-- Memory grant drops from "wide row × all joined results" to "narrow string
-- × selective subset".

SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT DISTINCT
    ISNULL(pa.answer_text, aa.freeform) AS answer
FROM dbo.assessments a
INNER JOIN dbo.assessment_tools t
    ON a.tool_id = t.tool_id
   AND (t.tool_name = 'Transitions Facility Discharge Assessment'
        OR t.tool_name LIKE '%TFDA%')
INNER JOIN dbo.assessment_answers aa
    ON a.assessment_id = aa.assessment_id
INNER JOIN dbo.questions q
    ON aa.question_id = q.question_id
   AND q.question_text = 'Discharge summary received:'
LEFT OUTER JOIN dbo.picklist_answers pa
    ON aa.picklist_answer_id = pa.picklist_answer_id
   AND q.question_id        = pa.question_id
WHERE a.admin_signed_date IS NOT NULL
  AND a.assessment_date BETWEEN '2025-01-01' AND '2025-12-31'
  AND a.patient_id <> 1;
