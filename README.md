# VisitReady starter

A symptom log that makes a summary for a doctor visit. It is not medical advice.

## Back end
    cd backend
    pip install -r requirements.txt
    export ANTHROPIC_API_KEY=your_key   # Windows PowerShell: $env:ANTHROPIC_API_KEY="your_key"
    uvicorn main:app --reload

Test it at http://localhost:8000/docs

## Front end
    cd app
    flutter create .
    flutter pub add http
    flutter run -d chrome

If `flutter create` replaces lib/main.dart, copy this project's version back.

## Limits
- Without `MONGODB_URI` set, entries are lost when the server restarts.
- No login: use made-up data only and run locally.
- The urgent-word list is a demo and misses many emergencies.
- Edits to the summary are not saved.

## Tests
    cd backend
    pip install pytest httpx
    python -m pytest

