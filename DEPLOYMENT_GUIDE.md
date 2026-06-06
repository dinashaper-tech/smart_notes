# GCP Smart Notes — End-to-End Deployment Guide

A complete walkthrough to understand and deploy a Python API using all core GCP services.

---

## Architecture Overview

```
Client → Cloud Run (FastAPI) → Firestore       (store notes)
                             → Cloud Storage   (file attachments)
                             → Vertex AI       (summarise with Gemini)
                             → BigQuery        (audit every request)
                             → Secret Manager  (secrets at startup)
```

---

## Prerequisites

Before starting, install and configure:

```bash
# 1. Install Google Cloud CLI
#    https://cloud.google.com/sdk/docs/install

# 2. Log in
gcloud auth login
gcloud auth application-default login

# 3. Create (or select) a GCP project
gcloud projects create smart-notes-demo --name="Smart Notes Demo"
gcloud config set project smart-notes-demo

# 4. Enable billing on the project (required for most APIs)
#    https://console.cloud.google.com/billing
```

---

## Step 1 — Understand the Project Structure

```
smart-notes/
├── app/
│   ├── main.py          ← FastAPI application (all GCP calls happen here)
│   └── requirements.txt ← Python dependencies
├── infra/
│   ├── setup_gcp.sh     ← Creates all GCP resources (run once)
│   └── deploy.sh        ← Builds Docker image and deploys to Cloud Run
├── Dockerfile           ← Container definition for Cloud Run
└── DEPLOYMENT_GUIDE.md  ← This file
```

---

## Step 2 — Create All GCP Resources

Edit `infra/setup_gcp.sh` and set your `PROJECT_ID`, then run it:

```bash
# This script does ALL of the following in one go:
bash infra/setup_gcp.sh
```

What it creates:

| Resource | What it does |
|---|---|
| Firestore database | NoSQL document store for notes |
| GCS bucket | Object storage for file attachments |
| BigQuery dataset + table | Audit log (every API call is recorded) |
| Secret Manager secret | Stores your app secret key |
| Service Account + IAM roles | Least-privilege identity for Cloud Run |
| Artifact Registry repo | Private Docker registry for your image |

---

## Step 3 — Understand Each Service

### 3a. Secret Manager — Secrets at Startup

Cloud Run reads secrets via the Secret Manager API at startup.
**Never** put secrets in env vars or Dockerfiles directly.

```python
# How it works in main.py:
def get_secret(secret_id: str) -> str:
    client = secretmanager.SecretManagerServiceClient()
    name = f"projects/{PROJECT_ID}/secrets/{secret_id}/versions/latest"
    response = client.access_secret_version(name=name)
    return response.payload.data.decode("utf-8")

# Called at app startup:
app_secret_key = get_secret("app-secret-key")
```

Add a new secret via CLI:
```bash
echo -n "my-new-secret-value" | gcloud secrets create my-secret --data-file=-
# Update it later:
echo -n "new-value" | gcloud secrets versions add my-secret --data-file=-
```

---

### 3b. Firestore — Document Storage

Firestore stores JSON-like documents in collections.
Think of it as: `collection/document_id → {field: value}`.

```python
# Write a note:
db.collection("notes").document(note_id).set({
    "title": "My Note",
    "content": "Hello GCP!",
    "author": "alice",
})

# Read it back:
doc = db.collection("notes").document(note_id).get()
data = doc.to_dict()

# Query:
docs = db.collection("notes").order_by("created_at").stream()
```

View your data: https://console.cloud.google.com/firestore

---

### 3c. Google Cloud Storage — File Storage

GCS stores blobs (files) in buckets.

```python
bucket = gcs.bucket("your-bucket-name")
blob = bucket.blob("notes/abc123/attachment.pdf")
blob.upload_from_file(file_object, content_type="application/pdf")

# Public URL:
# https://storage.googleapis.com/your-bucket/notes/abc123/attachment.pdf

# GCS URI (for internal use):
# gs://your-bucket/notes/abc123/attachment.pdf
```

---

### 3d. Vertex AI — AI/ML (Gemini)

Vertex AI gives you access to Google's Gemini models.

```python
import vertexai
from vertexai.generative_models import GenerativeModel

vertexai.init(project=PROJECT_ID, location="us-central1")
model = GenerativeModel("gemini-1.5-flash")

response = model.generate_content("Summarise this: Hello GCP!")
print(response.text)  # → "A greeting to GCP."
```

Available models: gemini-1.5-flash (fast), gemini-1.5-pro (powerful)

---

### 3e. BigQuery — Audit Logging

BigQuery is a serverless data warehouse. We use it to log every API action.

```python
table_id = "project.dataset.table"
rows = [{
    "event_id": "uuid",
    "action": "CREATE_NOTE",
    "resource_id": "note-id",
    "author": "alice",
    "timestamp": "2024-01-01T00:00:00Z",
    "details": "{}",
}]
bq.insert_rows_json(table_id, rows)
```

Query your audit log:
```sql
-- In the BigQuery console:
SELECT action, author, timestamp
FROM `your-project.audit_dataset.events`
ORDER BY timestamp DESC
LIMIT 100
```

---

### 3f. Cloud Run — Serverless Container Hosting

Cloud Run runs your Docker container. It scales to zero when idle
(you pay nothing when not in use) and scales up automatically.

Key settings in deploy.sh:
```
--allow-unauthenticated   → Public API (remove for private)
--min-instances=0         → Scale to zero (saves cost)
--max-instances=10        → Auto-scale up to 10
--memory=512Mi            → Container memory
--service-account=...     → Identity (has IAM permissions)
```

---

## Step 4 — Build & Deploy

```bash
# From the project root (where Dockerfile is):
bash infra/deploy.sh
```

This will:
1. Authenticate Docker with Artifact Registry
2. Build your Docker image (linux/amd64 for Cloud Run)
3. Push it to Artifact Registry
4. Deploy to Cloud Run with your env vars

---

## Step 5 — Test Your Live API

After deployment you'll see a URL like:
`https://smart-notes-api-abc123-uc.a.run.app`

```bash
# Health check
curl https://YOUR-URL/health

# Create a note
curl -X POST https://YOUR-URL/notes \
  -H "Content-Type: application/json" \
  -d '{"title": "GCP Learning", "content": "I deployed my first Cloud Run app!", "author": "yourname"}'

# List all notes
curl https://YOUR-URL/notes

# Upload an attachment
curl -X POST https://YOUR-URL/notes/NOTE_ID/attachment \
  -F "file=@/path/to/file.pdf"
```

---

## Step 6 — Verify in GCP Console

After running the app, check each service:

| Service | Console URL |
|---|---|
| Cloud Run | https://console.cloud.google.com/run |
| Firestore | https://console.cloud.google.com/firestore |
| Cloud Storage | https://console.cloud.google.com/storage |
| BigQuery | https://console.cloud.google.com/bigquery |
| Secret Manager | https://console.cloud.google.com/security/secret-manager |
| Vertex AI | https://console.cloud.google.com/vertex-ai |

---

## Common Errors & Fixes

| Error | Fix |
|---|---|
| `403 Permission denied` | Check IAM roles in `setup_gcp.sh` were applied correctly |
| `Secret not found` | Run `setup_gcp.sh` first, or check `secret_id` name |
| `Billing not enabled` | Enable billing at console.cloud.google.com/billing |
| `API not enabled` | Re-run the `gcloud services enable` block in `setup_gcp.sh` |
| `Container failed to start` | Check Cloud Run logs: `gcloud run services logs read smart-notes-api` |

---

## Cost Estimate (Small Scale)

| Service | Free Tier | Cost after free tier |
|---|---|---|
| Cloud Run | 2M requests/month | ~$0.40 per million |
| Firestore | 1 GB storage, 50K reads/day | ~$0.06 per 100K reads |
| Cloud Storage | 5 GB | $0.02 per GB |
| BigQuery | 10 GB storage, 1 TB queries | $5 per TB queried |
| Vertex AI (Gemini Flash) | — | ~$0.075 per 1M input tokens |
| Secret Manager | 6 active secrets | $0.06 per 10K accesses |

**For learning: expect $0–$5/month at low usage.**

---

## Next Steps

- Add authentication (Firebase Auth or Cloud IAP)
- Add a CI/CD pipeline (Cloud Build trigger on git push)
- Add Cloud Monitoring alerts
- Use Terraform for infrastructure-as-code
- Add VPC connector for private networking
