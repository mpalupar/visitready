import json
import os
import uuid
from datetime import date
from pathlib import Path
from typing import Optional

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

app = FastAPI(title="VisitReady API")
# Open CORS is for local development only.
app.add_middleware(
    CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"]
)

DATA_FILE = Path(__file__).parent / "entries.json"

# MongoDB is used when MONGODB_URI is set. Otherwise entries persist locally in entries.json.
entries: dict[str, dict] = {}
db = None
if os.getenv("MONGODB_URI"):
    from pymongo import MongoClient

    db = MongoClient(os.environ["MONGODB_URI"])["visitready"]["entries"]
elif DATA_FILE.exists():
    try:
        loaded = json.loads(DATA_FILE.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            entries = loaded
        elif isinstance(loaded, list):
            entries = {str(item["id"]): item for item in loaded if "id" in item}
    except Exception:
        entries = {}


def save_local() -> None:
    if db is None:
        DATA_FILE.write_text(json.dumps(entries, indent=2), encoding="utf-8")


# A short demo list, not a medical triage tool. It cannot catch every emergency.
URGENT = [
    "chest pain",
    "trouble breathing",
    "can't breathe",
    "cannot breathe",
    "shortness of breath",
    "fainted",
    "severe bleeding",
    "face drooping",
    "slurred speech",
    "suicid",
]


def is_urgent(symptom: str, notes: str = "") -> bool:
    text = f"{symptom} {notes}".lower()
    return any(keyword in text for keyword in URGENT)


class Entry(BaseModel):
    symptom: str = Field(min_length=1, max_length=100)
    day: date
    severity: int = Field(ge=1, le=10)
    notes: str = Field(default="", max_length=500)


class SummaryRequest(BaseModel):
    extra_questions: list[str] = Field(default_factory=list)


def get_all_entries() -> list[dict]:
    if db is None:
        items = list(entries.values())
    else:
        items = list(db.find({}, {"_id": 0}))
    return sorted(items, key=lambda x: (x.get("day", ""), x.get("symptom", "")))


@app.get("/entries")
def list_entries():
    return get_all_entries()


@app.post("/entries")
def add_entry(entry: Entry):
    data = entry.model_dump(mode="json")
    item = {
        "id": str(uuid.uuid4()),
        **data,
        "urgent": is_urgent(data["symptom"], data["notes"]),
    }
    if db is None:
        entries[item["id"]] = item
        save_local()
    else:
        db.insert_one(dict(item))
    return item


@app.put("/entries/{entry_id}")
def update_entry(entry_id: str, entry: Entry):
    data = entry.model_dump(mode="json")
    item = {
        "id": entry_id,
        **data,
        "urgent": is_urgent(data["symptom"], data["notes"]),
    }
    if db is None:
        if entry_id not in entries:
            raise HTTPException(status_code=404, detail="Entry not found")
        entries[entry_id] = item
        save_local()
    else:
        res = db.replace_one({"id": entry_id}, item)
        if res.matched_count == 0:
            raise HTTPException(status_code=404, detail="Entry not found")
    return item


@app.delete("/entries/{entry_id}")
def delete_entry(entry_id: str):
    if db is None:
        if entry_id not in entries:
            raise HTTPException(status_code=404, detail="Entry not found")
        del entries[entry_id]
        save_local()
    else:
        res = db.delete_one({"id": entry_id})
        if res.deleted_count == 0:
            raise HTTPException(status_code=404, detail="Entry not found")
    return {"deleted": entry_id}


def build_fallback_summary(items: list[dict], extra_questions: list[str]) -> str:
    if not items:
        return "No symptoms have been logged yet."
    lines = ["VisitReady Symptom Summary (Not medical advice)", ""]
    lines.append("Logged symptoms (oldest to newest):")
    for e in items:
        note = f" — {e['notes']}" if e.get("notes") else ""
        flag = " [URGENT]" if e.get("urgent") else ""
        lines.append(f"- {e['day']}: {e['symptom']} ({e['severity']}/10){flag}{note}")

    avg = sum(e["severity"] for e in items) / len(items)
    peak = max(e["severity"] for e in items)
    lines.extend(["", f"Total entries: {len(items)} | Average severity: {avg:.1f}/10 | Peak: {peak}/10"])

    if any(e.get("urgent") for e in items):
        lines.append("")
        lines.append(
            "Note: One or more entries matched an urgent keyword. If you are experiencing an emergency, call your local emergency number now."
        )

    if extra_questions:
        lines.extend(["", "Questions to ask at the visit:"])
        for q in extra_questions:
            q_clean = q.strip()
            if q_clean:
                lines.append(f"- {q_clean}")
    return "\n".join(lines)


def try_gemini_summary(prompt: str) -> Optional[str]:
    api_key = os.getenv("GEMINI_API_KEY")
    if not api_key:
        return None
    try:
        from google import genai

        client = genai.Client(api_key=api_key)
        resp = client.models.generate_content(
            model="gemini-2.5-flash",
            contents=prompt,
        )
        return resp.text.strip() if resp and resp.text else None
    except Exception:
        return None


def try_anthropic_summary(prompt: str) -> Optional[str]:
    api_key = os.getenv("ANTHROPIC_API_KEY")
    if not api_key:
        return None
    try:
        import anthropic

        client = anthropic.Anthropic(api_key=api_key)
        msg = client.messages.create(
            model="claude-3-5-sonnet-latest",
            max_tokens=500,
            messages=[{"role": "user", "content": prompt}],
        )
        return msg.content[0].text.strip() if msg.content else None
    except Exception:
        return None


@app.post("/summary")
def summarize(req: SummaryRequest = SummaryRequest()):
    items = get_all_entries()
    if not items:
        return {"summary": "No symptoms have been logged yet.", "source": "fallback"}

    questions_block = ""
    if req.extra_questions:
        cleaned = [q.strip() for q in req.extra_questions if q.strip()]
        if cleaned:
            questions_block = "\nInclude these questions for the doctor:\n" + "\n".join(
                f"- {q}" for q in cleaned
            )

    prompt = (
        "You are helping a patient prepare for a doctor's visit. "
        "Write a clear, concise, factual summary of their logged symptoms below. "
        "Do NOT diagnose or give medical advice. Keep it under 200 words and easy to scan."
        f"\n\nEntries:\n{json.dumps(items, indent=2)}"
        f"{questions_block}"
    )

    ai_text = try_gemini_summary(prompt)
    if ai_text:
        return {"summary": ai_text, "source": "gemini"}

    ai_text = try_anthropic_summary(prompt)
    if ai_text:
        return {"summary": ai_text, "source": "anthropic"}

    return {
        "summary": build_fallback_summary(items, req.extra_questions),
        "source": "fallback",
    }
