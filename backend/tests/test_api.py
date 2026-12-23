import pytest
from fastapi.testclient import TestClient
from main import app, entries

client = TestClient(app)

@pytest.fixture(autouse=True)
def clean(monkeypatch):
    entries.clear()
    monkeypatch.delenv("ANTHROPIC_API_KEY", raising=False)

def add(symptom, severity=5):
    return client.post("/entries", json={"symptom": symptom, "day": "2026-12-20", "severity": severity})

def test_save_list_delete():
    entry_id = add("Headache").json()["entry"]["id"]
    assert len(client.get("/entries").json()) == 1
    assert client.delete(f"/entries/{entry_id}").status_code == 200
    assert client.get("/entries").json() == []

def test_urgent_flag():
    assert add("Chest pain").json()["urgent"] is True
    assert add("Headache").json()["urgent"] is False

def test_rejects_bad_severity():
    assert add("Cough", 11).status_code == 422

def test_summary_errors():
    assert client.post("/summary").status_code == 400
    add("Cough")
    assert client.post("/summary").status_code == 503
