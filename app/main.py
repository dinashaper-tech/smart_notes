"""
Smart Notes API — GCP Learning App
Services used: Cloud Run, Vertex AI, Firestore, GCS, BigQuery, Secret Manager
"""
import os
import uuid
from datetime import datetime, timezone

from fastapi import FastAPI, HTTPException, UploadFile, File
from pydantic import BaseModel
from contextlib import asynccontextmanager

# GCP clients
from google.cloud import firestore, storage, bigquery, secretmanager
import vertexai
from vertexai.generative_models import GenerativeModel


# ─── Startup: load secrets & init clients ────────────────────────────────────

def get_secret(secret_id: str) -> str:
    """Fetch a secret value from Secret Manager."""
    client = secretmanager.SecretManagerServiceClient()
    project_id = os.environ["GCP_PROJECT_ID"]
    name = f"projects/{project_id}/secrets/{secret_id}/versions/latest"
    response = client.access_secret_version(name=name)
    return response.payload.data.decode("utf-8")


# Global clients (initialised at startup)
db: firestore.Client = None
gcs: storage.Client = None
bq: bigquery.Client = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Initialise GCP clients once at startup."""
    global db, gcs, bq

    project_id = os.environ["GCP_PROJECT_ID"]

    # Fetch secrets from Secret Manager
    app_secret_key = get_secret("app-secret-key")   # example usage
    print(f"Secret loaded: app_secret_key={'*' * len(app_secret_key)}")

    # Initialise clients
    db  = firestore.Client(project=project_id)
    gcs = storage.Client(project=project_id)
    bq  = bigquery.Client(project=project_id)

    # Initialise Vertex AI
    vertexai.init(project=project_id, location=os.environ.get("GCP_REGION", "us-central1"))

    print("All GCP clients initialised ✓")
    yield  # app runs here
    print("Shutting down")


app = FastAPI(title="Smart Notes API", lifespan=lifespan)


# ─── Models ──────────────────────────────────────────────────────────────────

class NoteCreate(BaseModel):
    title: str
    content: str
    author: str


class NoteResponse(BaseModel):
    id: str
    title: str
    content: str
    author: str
    created_at: str
    summary: str | None = None


# ─── Helpers ─────────────────────────────────────────────────────────────────

def log_audit_event(action: str, resource_id: str, author: str, details: dict):
    """Write an audit row to BigQuery."""
    table_id = f"{os.environ['GCP_PROJECT_ID']}.audit_dataset.events"
    rows = [{
        "event_id":    str(uuid.uuid4()),
        "action":      action,
        "resource_id": resource_id,
        "author":      author,
        "timestamp":   datetime.now(timezone.utc).isoformat(),
        "details":     str(details),
    }]
    errors = bq.insert_rows_json(table_id, rows)
    if errors:
        print(f"BigQuery insert errors: {errors}")


def summarise_with_vertex(text: str) -> str:
    """Call Vertex AI Gemini to summarise note content."""
    model = GenerativeModel("gemini-1.5-flash")
    response = model.generate_content(
        f"Summarise this note in one sentence:\n\n{text}"
    )
    return response.text.strip()


# ─── Routes ──────────────────────────────────────────────────────────────────

@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/notes", response_model=NoteResponse, status_code=201)
def create_note(note: NoteCreate):
    """Create a note → save to Firestore → log to BigQuery."""
    note_id = str(uuid.uuid4())

    # 1. Summarise with Vertex AI
    summary = summarise_with_vertex(note.content)

    # 2. Save to Firestore
    doc_data = {
        "title":      note.title,
        "content":    note.content,
        "author":     note.author,
        "summary":    summary,
        "created_at": datetime.now(timezone.utc).isoformat(),
    }
    db.collection("notes").document(note_id).set(doc_data)

    # 3. Audit log → BigQuery
    log_audit_event("CREATE_NOTE", note_id, note.author, {"title": note.title})

    return NoteResponse(id=note_id, **doc_data)


@app.get("/notes/{note_id}", response_model=NoteResponse)
def get_note(note_id: str):
    """Retrieve a single note from Firestore."""
    doc = db.collection("notes").document(note_id).get()
    if not doc.exists:
        raise HTTPException(status_code=404, detail="Note not found")

    data = doc.to_dict()
    log_audit_event("GET_NOTE", note_id, data.get("author", "unknown"), {})
    return NoteResponse(id=note_id, **data)


@app.get("/notes", response_model=list[NoteResponse])
def list_notes():
    """List all notes from Firestore."""
    docs = db.collection("notes").order_by("created_at", direction="DESCENDING").stream()
    return [NoteResponse(id=d.id, **d.to_dict()) for d in docs]


@app.post("/notes/{note_id}/attachment")
async def upload_attachment(note_id: str, file: UploadFile = File(...)):
    """Upload a file attachment to GCS."""
    bucket_name = os.environ["GCS_BUCKET_NAME"]
    bucket = gcs.bucket(bucket_name)

    blob_name = f"notes/{note_id}/{file.filename}"
    blob = bucket.blob(blob_name)
    blob.upload_from_file(file.file, content_type=file.content_type)

    gcs_uri = f"gs://{bucket_name}/{blob_name}"
    # Update Firestore with attachment reference
    db.collection("notes").document(note_id).update({"attachment": gcs_uri})

    log_audit_event("UPLOAD_ATTACHMENT", note_id, "system", {"file": file.filename})

    return {"gcs_uri": gcs_uri, "message": "Uploaded successfully"}
