-- Postgres equivalent of optimized.sql.
-- Differences:
--   * COALESCE instead of ISNULL
--   * No `dbo.` schema prefix
--   * NVARCHAR -> TEXT in the schema (here, no change in the query body)
-- Postgres has the same predicate-pushdown limitation through DISTINCT as
-- SQL Server, so the same rewrite applies.

SELECT DISTINCT
    COALESCE(pa.answer_text, aa.freeform) AS answer
FROM assessments a
INNER JOIN assessment_tools t
    ON a.tool_id = t.tool_id
   AND (t.tool_name = 'Transitions Facility Discharge Assessment'
        OR t.tool_name LIKE '%TFDA%')
INNER JOIN assessment_answers aa
    ON a.assessment_id = aa.assessment_id
INNER JOIN questions q
    ON aa.question_id = q.question_id
   AND q.question_text = 'Discharge summary received:'
LEFT OUTER JOIN picklist_answers pa
    ON aa.picklist_answer_id = pa.picklist_answer_id
   AND q.question_id        = pa.question_id
WHERE a.admin_signed_date IS NOT NULL
  AND a.assessment_date BETWEEN '2025-01-01' AND '2025-12-31'
  AND a.patient_id <> 1;
