"""
Generate the entire toy database used by every pattern in this portfolio.

Writes seed.sql with INSERT statements for all 10 tables, in FK-dependency
order. Seeded with 42 so re-runs are byte-identical.

Usage:
    pip install Faker
    python seed.py
"""
from __future__ import annotations

import random
from datetime import date, timedelta
from pathlib import Path

from faker import Faker

# --- Scale -------------------------------------------------------------------

NUM_PATIENTS = 10_000
NUM_ASSESSORS = 30

# Clinic visits (used by Patterns 1, 2)
VISITS_MIN = 1
VISITS_MAX = 10
ATTENDED_PROB = 0.75

# Assessment events (used by Pattern 3)
ASSESSMENTS_PER_PATIENT_MIN = 4
ASSESSMENTS_PER_PATIENT_MAX = 10
ANSWERS_PER_ASSESSMENT_MIN = 8
ANSWERS_PER_ASSESSMENT_MAX = 14
SIGNED_PROBABILITY = 0.70
PICKLIST_PROBABILITY = 0.60
COMMENT_PROBABILITY = 0.20

BATCH = 1_000  # T-SQL row-constructor limit per INSERT ... VALUES

# --- Static lookup data ------------------------------------------------------

PROGRAMS = [
    "Cardiology", "Diabetes", "Women's Health",
    "Behavioral Health", "Primary Care", "Geriatric Care",
]
CLINICS = [
    "Downtown Clinic", "North Side Health Center", "Riverside Family Clinic",
    "Westgate Medical", "Eastview Community Health", "Lakeside Pavilion",
]
VISIT_TYPES = [
    "Annual Exam", "Follow-up", "Post Visit Assessment",
    "Specialist Referral", "Telehealth", "Walk-in",
]
PRODUCT_LINES = ["Medicaid", "Medicare", "Commercial", "Dual SNP", "ACO REACH"]
TOOL_VERSIONS = ["1.0", "1.1", "2.0", "2.1", "3.0"]

# tool_id 1 is the TFDA — must contain the discharge question, since Pattern 3's
# demo filter looks for it specifically.
ASSESSMENT_TOOLS = [
    "Transitions Facility Discharge Assessment",
    "Comprehensive Care Assessment",
    "Behavioral Health Intake",
    "Cardiology Follow-up",
    "Diabetes Management Review",
    "Women's Health Post Visit",
    "Initial Health Assessment",
    "Geriatric Functional Review",
]

DISCHARGE_QUESTION = "Discharge summary received:"

QUESTIONS_BANK = [
    DISCHARGE_QUESTION,
    "Reason for hospital admission:",
    "Discharge facility name:",
    "Date of last follow-up:",
    "Primary diagnosis:",
    "Secondary diagnosis:",
    "Medications reconciled?",
    "Follow-up appointment scheduled?",
    "Caregiver identified?",
    "Patient understands discharge plan?",
    "Smoking status:",
    "Alcohol use frequency:",
    "Exercise minutes per week:",
    "BMI category:",
    "Blood pressure (systolic):",
    "Blood pressure (diastolic):",
    "PHQ-9 score:",
    "GAD-7 score:",
    "Substance use disorder identified?",
    "Currently in counseling?",
    "Most recent A1C value:",
    "Insulin regimen:",
    "Diet adherence:",
    "Foot check completed?",
    "LDL cholesterol value:",
    "Ejection fraction (%):",
    "Edema present?",
    "Most recent ECG date:",
    "Cardiac medication adherence:",
    "Last menstrual period:",
    "Contraceptive method:",
    "Pregnancy status:",
    "Mammogram up to date?",
    "Pap smear up to date?",
    "Falls in last 6 months:",
    "Activities of daily living score:",
    "Cognitive screening result:",
    "Hearing impairment?",
    "Vision impairment?",
    "Lives alone?",
    "Has working smoke detector?",
    "Food insecurity flag:",
    "Housing instability flag:",
    "Transportation barrier flag:",
    "Health literacy assessment:",
    "Preferred language:",
    "Cultural considerations:",
    "Religious preferences:",
    "Advance directive on file?",
    "Healthcare proxy designated?",
    "Power of attorney designated?",
    "Pain level (0-10):",
    "Sleep hours per night:",
    "Stress level (1-5):",
    "Social support rating:",
    "Employment status:",
    "Income source:",
    "Insurance coverage gap?",
    "Recent ER visits:",
    "Recent hospitalizations:",
]

PICKLIST_OPTIONS = {
    DISCHARGE_QUESTION: ["Yes", "No", "Pending"],
    "Medications reconciled?": ["Yes", "No", "Partial"],
    "Follow-up appointment scheduled?": ["Yes", "No"],
    "Caregiver identified?": ["Yes", "No", "Patient declined"],
    "Patient understands discharge plan?": ["Yes", "No", "Partial"],
    "Smoking status:": ["Never", "Former", "Current - light", "Current - heavy"],
    "Alcohol use frequency:": ["Never", "Monthly", "Weekly", "Daily"],
    "BMI category:": ["Underweight", "Normal", "Overweight", "Obese"],
    "Substance use disorder identified?": ["Yes", "No"],
    "Currently in counseling?": ["Yes", "No"],
    "Diet adherence:": ["Poor", "Fair", "Good", "Excellent"],
    "Foot check completed?": ["Yes", "No"],
    "Edema present?": ["Yes", "No"],
    "Cardiac medication adherence:": ["Poor", "Fair", "Good"],
    "Mammogram up to date?": ["Yes", "No", "Not applicable"],
    "Pap smear up to date?": ["Yes", "No", "Not applicable"],
    "Cognitive screening result:": ["Normal", "Mild impairment", "Moderate impairment", "Severe impairment"],
    "Hearing impairment?": ["None", "Mild", "Moderate", "Severe"],
    "Vision impairment?": ["None", "Mild", "Moderate", "Severe"],
    "Lives alone?": ["Yes", "No"],
    "Has working smoke detector?": ["Yes", "No", "Unknown"],
    "Food insecurity flag:": ["Yes", "No"],
    "Housing instability flag:": ["Yes", "No"],
    "Transportation barrier flag:": ["Yes", "No"],
    "Insurance coverage gap?": ["Yes", "No"],
    "Advance directive on file?": ["Yes", "No"],
    "Healthcare proxy designated?": ["Yes", "No"],
    "Power of attorney designated?": ["Yes", "No"],
}

OUTPUT = Path(__file__).with_name("seed.sql")

fake = Faker()
Faker.seed(42)
random.seed(42)


# --- Helpers -----------------------------------------------------------------

def sql(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "1" if v else "0"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, date):
        return f"'{v.isoformat()}'"
    s = str(v).replace("'", "''")
    return f"'{s}'"


def write_inserts(f, table, columns, rows):
    if not rows:
        return
    cols = ", ".join(columns)
    for i in range(0, len(rows), BATCH):
        chunk = rows[i : i + BATCH]
        f.write(f"INSERT INTO dbo.{table} ({cols}) VALUES\n")
        f.write(",\n".join("  (" + ", ".join(sql(v) for v in row) + ")" for row in chunk))
        f.write(";\n\n")


# --- Generation --------------------------------------------------------------

def build_data():
    today = date.today()
    end_2025 = date(2025, 12, 31)

    # ===== Roster =============================================================
    patients = []
    for pid in range(1, NUM_PATIENTS + 1):
        full_name = fake.name()
        enrolled = fake.date_between(start_date="-10y", end_date="-6m")
        program = random.choice(PROGRAMS)
        patients.append((pid, full_name, enrolled, program))

    intakes = []
    intake_by_patient: dict[int, list[int]] = {}
    next_intake_id = 1
    for pid in range(1, NUM_PATIENTS + 1):
        n_intakes = random.choices([1, 2, 3], weights=[6, 3, 1], k=1)[0]
        intake_by_patient[pid] = []
        for _ in range(n_intakes):
            enrolled_date = fake.date_between(start_date="-5y", end_date="-3m")
            product_line = random.choice(PRODUCT_LINES)
            intakes.append((next_intake_id, pid, enrolled_date, product_line))
            intake_by_patient[pid].append(next_intake_id)
            next_intake_id += 1

    assessors = [(aid, fake.name()) for aid in range(1, NUM_ASSESSORS + 1)]

    # ===== Clinical events (Patterns 1, 2) ====================================
    clinic_visits = []
    for pid in range(1, NUM_PATIENTS + 1):
        num_visits = random.randint(VISITS_MIN, VISITS_MAX)
        base = fake.date_between(start_date="-5y", end_date="-1y")
        for i in range(num_visits):
            offset_days = 90 * i + random.randint(-30, 30)
            visit_date = base + timedelta(days=offset_days)
            if visit_date > today:
                continue
            clinic = random.choice(CLINICS)
            visit_type = random.choice(VISIT_TYPES)
            attended = 1 if random.random() < ATTENDED_PROB else 0
            clinic_visits.append((pid, visit_date, clinic, visit_type, attended))

    # ===== Assessment definitions =============================================
    tools = [
        (tid, name, random.choice(TOOL_VERSIONS))
        for tid, name in enumerate(ASSESSMENT_TOOLS, start=1)
    ]

    questions = [(qid, text) for qid, text in enumerate(QUESTIONS_BANK, start=1)]
    discharge_qid = next(qid for qid, text in questions if text == DISCHARGE_QUESTION)

    tool_questions = []
    questions_by_tool: dict[int, list[int]] = {}
    all_qids = [q[0] for q in questions]
    for tool_id, _, _ in tools:
        n = random.randint(10, 20)
        qset = set(random.sample(all_qids, n))
        if tool_id == 1:                            # TFDA must include the discharge question
            qset.add(discharge_qid)
        questions_by_tool[tool_id] = sorted(qset)
        for question_number, qid in enumerate(sorted(qset), start=1):
            tool_questions.append((tool_id, qid, question_number))

    picklist_answers = []
    picklist_by_question: dict[int, list[int]] = {}
    next_pa_id = 1
    for qid, text in questions:
        if text in PICKLIST_OPTIONS:
            picklist_by_question[qid] = []
            for opt in PICKLIST_OPTIONS[text]:
                picklist_answers.append((next_pa_id, qid, opt))
                picklist_by_question[qid].append(next_pa_id)
                next_pa_id += 1

    # ===== Assessment events (Pattern 3) ======================================
    assessments = []
    next_aid = 1
    for pid in range(1, NUM_PATIENTS + 1):
        n_assessments = random.randint(ASSESSMENTS_PER_PATIENT_MIN, ASSESSMENTS_PER_PATIENT_MAX)
        intake_ids = intake_by_patient[pid]
        for _ in range(n_assessments):
            intake_id = random.choice(intake_ids)
            tool_id = random.randint(1, len(tools))
            assessor_id = random.randint(1, NUM_ASSESSORS)
            # Spread 2023-01-01..2025-12-31 so 2025 filters are selective.
            adate = date(2023, 1, 1) + timedelta(days=random.randint(0, 365 * 3 - 1))
            if random.random() < SIGNED_PROBABILITY:
                signed = fake.date_time_between(start_date=adate, end_date=end_2025)
            else:
                signed = None
            assessments.append((next_aid, pid, intake_id, tool_id, assessor_id, adate, signed))
            next_aid += 1

    assessment_answers = []
    for aid, pid, intake_id, tool_id, assessor_id, adate, signed in assessments:
        tool_qids = questions_by_tool[tool_id]
        n_answers = min(
            random.randint(ANSWERS_PER_ASSESSMENT_MIN, ANSWERS_PER_ASSESSMENT_MAX),
            len(tool_qids),
        )
        chosen = random.sample(tool_qids, n_answers)
        for qid in chosen:
            if qid in picklist_by_question and random.random() < PICKLIST_PROBABILITY:
                pa_id = random.choice(picklist_by_question[qid])
                freeform = None
            else:
                pa_id = None
                freeform = fake.sentence(nb_words=4).rstrip(".")[:200]
            if random.random() < COMMENT_PROBABILITY:
                comment = fake.sentence(nb_words=6).rstrip(".")[:200]
            else:
                comment = None
            assessment_answers.append((aid, qid, pa_id, freeform, comment))

    return {
        "patients":           patients,
        "clinic_visits":      clinic_visits,
        "intakes":            intakes,
        "assessors":          assessors,
        "assessment_tools":   tools,
        "questions":          questions,
        "tool_questions":     tool_questions,
        "picklist_answers":   picklist_answers,
        "assessments":        assessments,
        "assessment_answers": assessment_answers,
    }


COLUMN_LISTS = {
    "patients":           ["patient_id", "full_name", "enrolled_date", "program_name"],
    "clinic_visits":      ["patient_id", "visit_date", "clinic_name", "visit_type", "attended"],
    "intakes":            ["intake_id", "patient_id", "enrollment_date", "product_line"],
    "assessors":          ["assessor_id", "full_name"],
    "assessment_tools":   ["tool_id", "tool_name", "version"],
    "questions":          ["question_id", "question_text"],
    "tool_questions":     ["tool_id", "question_id", "question_number"],
    "picklist_answers":   ["picklist_answer_id", "question_id", "answer_text"],
    "assessments":        ["assessment_id", "patient_id", "intake_id", "tool_id",
                           "assessor_id", "assessment_date", "admin_signed_date"],
    "assessment_answers": ["assessment_id", "question_id", "picklist_answer_id",
                           "freeform", "comment"],
}

# FK-dependency order
INSERT_ORDER = [
    "patients",
    "intakes",
    "assessors",
    "clinic_visits",
    "assessment_tools",
    "questions",
    "tool_questions",
    "picklist_answers",
    "assessments",
    "assessment_answers",
]


def main():
    data = build_data()
    with OUTPUT.open("w", encoding="utf-8") as f:
        f.write("-- AUTOGENERATED by seed.py. Do not edit by hand.\n")
        f.write("SET NOCOUNT ON;\n\n")
        for table in reversed(INSERT_ORDER):
            f.write(f"DELETE FROM dbo.{table};\n")
        f.write("\n")
        for table in INSERT_ORDER:
            rows = data[table]
            f.write(f"-- {table} ({len(rows)} rows)\n")
            write_inserts(f, table, COLUMN_LISTS[table], rows)
    print(f"Wrote {OUTPUT}")
    print(", ".join(f"{t}={len(data[t])}" for t in INSERT_ORDER))


if __name__ == "__main__":
    main()
