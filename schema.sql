-- ============================================================
-- The database. A toy healthcare schema used by every pattern
-- in this portfolio.
-- ============================================================
-- Dialect: SQL Server (T-SQL). Idempotent — drops in reverse-FK
-- order, then recreates. Safe to re-run any time.
--
-- Generic healthcare nouns only. Not modeled on any real
-- production system, even renamed. The shape (member roster +
-- clinical events + assessment EAV) is a common care-management
-- design, expressed at toy scale.
--
-- Three conceptual tiers:
--   * Roster      — patients, intakes, assessors
--   * Definitions — assessment_tools, questions, tool_questions, picklist_answers
--   * Events      — clinic_visits, assessments, assessment_answers
-- ============================================================

-- ---- Drop in reverse-FK order -----------------------------------------------
IF OBJECT_ID('dbo.assessment_answers', 'U') IS NOT NULL DROP TABLE dbo.assessment_answers;
IF OBJECT_ID('dbo.picklist_answers',   'U') IS NOT NULL DROP TABLE dbo.picklist_answers;
IF OBJECT_ID('dbo.tool_questions',     'U') IS NOT NULL DROP TABLE dbo.tool_questions;
IF OBJECT_ID('dbo.assessments',        'U') IS NOT NULL DROP TABLE dbo.assessments;
IF OBJECT_ID('dbo.questions',          'U') IS NOT NULL DROP TABLE dbo.questions;
IF OBJECT_ID('dbo.assessment_tools',   'U') IS NOT NULL DROP TABLE dbo.assessment_tools;
IF OBJECT_ID('dbo.assessors',          'U') IS NOT NULL DROP TABLE dbo.assessors;
IF OBJECT_ID('dbo.intakes',            'U') IS NOT NULL DROP TABLE dbo.intakes;
IF OBJECT_ID('dbo.clinic_visits',      'U') IS NOT NULL DROP TABLE dbo.clinic_visits;
IF OBJECT_ID('dbo.patients',           'U') IS NOT NULL DROP TABLE dbo.patients;

-- ---- Roster -----------------------------------------------------------------
CREATE TABLE dbo.patients (
    patient_id    INT           NOT NULL PRIMARY KEY,
    full_name     NVARCHAR(100) NOT NULL,
    enrolled_date DATE          NOT NULL,
    program_name  NVARCHAR(50)  NOT NULL        -- e.g. 'Cardiology', 'Diabetes', 'Women''s Health'
);

CREATE TABLE dbo.intakes (
    intake_id        INT           NOT NULL PRIMARY KEY,
    patient_id       INT           NOT NULL REFERENCES dbo.patients(patient_id),
    enrollment_date  DATE          NOT NULL,
    product_line     NVARCHAR(50)  NOT NULL     -- e.g. 'Medicaid', 'Medicare', 'Dual SNP'
);

CREATE TABLE dbo.assessors (
    assessor_id  INT           NOT NULL PRIMARY KEY,
    full_name    NVARCHAR(100) NOT NULL
);

-- ---- Clinical events --------------------------------------------------------
CREATE TABLE dbo.clinic_visits (
    visit_id    INT           IDENTITY(1,1) PRIMARY KEY,
    patient_id  INT           NOT NULL REFERENCES dbo.patients(patient_id),
    visit_date  DATE          NOT NULL,
    clinic_name NVARCHAR(80)  NOT NULL,
    visit_type  NVARCHAR(50)  NOT NULL,         -- e.g. 'Annual Exam', 'Follow-up'
    attended    BIT           NOT NULL          -- 1 = attended, 0 = no-show / cancelled
);

CREATE INDEX IX_visits_patient_date
    ON dbo.clinic_visits (patient_id, visit_date DESC)
    INCLUDE (clinic_name, visit_type, attended);

-- ---- Assessment definitions -------------------------------------------------
CREATE TABLE dbo.assessment_tools (
    tool_id    INT           NOT NULL PRIMARY KEY,
    tool_name  NVARCHAR(100) NOT NULL,
    version    NVARCHAR(20)  NOT NULL
);

CREATE TABLE dbo.questions (
    question_id    INT           NOT NULL PRIMARY KEY,
    question_text  NVARCHAR(200) NOT NULL
);

CREATE TABLE dbo.tool_questions (                -- which questions belong to which tool
    tool_id          INT NOT NULL REFERENCES dbo.assessment_tools(tool_id),
    question_id      INT NOT NULL REFERENCES dbo.questions(question_id),
    question_number  INT NOT NULL,
    PRIMARY KEY (tool_id, question_id)
);

CREATE TABLE dbo.picklist_answers (              -- structured answer options per question
    picklist_answer_id INT           NOT NULL PRIMARY KEY,
    question_id        INT           NOT NULL REFERENCES dbo.questions(question_id),
    answer_text        NVARCHAR(200) NOT NULL
);

-- ---- Assessment events (EAV) ------------------------------------------------
CREATE TABLE dbo.assessments (
    assessment_id      INT       NOT NULL PRIMARY KEY,
    patient_id         INT       NOT NULL REFERENCES dbo.patients(patient_id),
    intake_id          INT       NOT NULL REFERENCES dbo.intakes(intake_id),
    tool_id            INT       NOT NULL REFERENCES dbo.assessment_tools(tool_id),
    assessor_id        INT       NOT NULL REFERENCES dbo.assessors(assessor_id),
    assessment_date    DATE      NOT NULL,
    admin_signed_date  DATETIME  NULL            -- NULL = unsigned (excluded by most queries)
);

CREATE INDEX IX_assessments_signed_tool
    ON dbo.assessments (admin_signed_date, tool_id)
    INCLUDE (assessment_date, patient_id);

CREATE TABLE dbo.assessment_answers (            -- one row per (assessment, question) — the EAV
    record_id          INT           IDENTITY(1,1) PRIMARY KEY,
    assessment_id      INT           NOT NULL REFERENCES dbo.assessments(assessment_id),
    question_id        INT           NOT NULL REFERENCES dbo.questions(question_id),
    picklist_answer_id INT           NULL REFERENCES dbo.picklist_answers(picklist_answer_id),
    freeform           NVARCHAR(500) NULL,       -- fallback when picklist_answer_id IS NULL
    comment            NVARCHAR(500) NULL
);

CREATE INDEX IX_aa_assessment_question
    ON dbo.assessment_answers (assessment_id, question_id);
