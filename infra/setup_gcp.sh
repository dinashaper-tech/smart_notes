#!/usr/bin/env bash
# ============================================================
# GCP Infrastructure Setup for Smart Notes App
# Run this ONCE before deploying your Cloud Run service.
# Usage: bash setup_gcp.sh
# ============================================================
set -euo pipefail

# ── EDIT THESE ────────────────────────────────────────────────
PROJECT_ID="your-project-id"          # <-- replace
REGION="us-central1"
APP_SECRET_KEY="super-secret-key-123" # <-- replace with real secret
# ──────────────────────────────────────────────────────────────

GCS_BUCKET="${PROJECT_ID}-smart-notes"
BQ_DATASET="audit_dataset"
BQ_TABLE="events"
SERVICE_ACCOUNT="smart-notes-sa"

echo "==> Setting project to $PROJECT_ID"
gcloud config set project "$PROJECT_ID"

# ── 1. Enable required APIs ───────────────────────────────────
echo "==> Enabling GCP APIs..."
gcloud services enable \
  run.googleapis.com \
  firestore.googleapis.com \
  storage.googleapis.com \
  bigquery.googleapis.com \
  secretmanager.googleapis.com \
  aiplatform.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com

# ── 2. Firestore ──────────────────────────────────────────────
echo "==> Creating Firestore database (native mode)..."
gcloud firestore databases create --location="$REGION" || echo "(already exists)"

# ── 3. Google Cloud Storage ──────────────────────────────────
echo "==> Creating GCS bucket: gs://$GCS_BUCKET"
gcloud storage buckets create "gs://$GCS_BUCKET" \
  --location="$REGION" \
  --uniform-bucket-level-access || echo "(already exists)"

# ── 4. BigQuery dataset + table ──────────────────────────────
echo "==> Creating BigQuery dataset: $BQ_DATASET"
bq --location="$REGION" mk --dataset "${PROJECT_ID}:${BQ_DATASET}" || echo "(already exists)"

echo "==> Creating BigQuery table: $BQ_TABLE"
bq mk --table \
  "${PROJECT_ID}:${BQ_DATASET}.${BQ_TABLE}" \
  event_id:STRING,action:STRING,resource_id:STRING,author:STRING,timestamp:TIMESTAMP,details:STRING \
  || echo "(already exists)"

# ── 5. Secret Manager ────────────────────────────────────────
echo "==> Storing app-secret-key in Secret Manager..."
echo -n "$APP_SECRET_KEY" | gcloud secrets create app-secret-key \
  --data-file=- --replication-policy="automatic" || \
  echo -n "$APP_SECRET_KEY" | gcloud secrets versions add app-secret-key --data-file=-

# ── 6. Service Account + IAM ─────────────────────────────────
echo "==> Creating service account: $SERVICE_ACCOUNT"
gcloud iam service-accounts create "$SERVICE_ACCOUNT" \
  --display-name="Smart Notes Service Account" || echo "(already exists)"

SA_EMAIL="${SERVICE_ACCOUNT}@${PROJECT_ID}.iam.gserviceaccount.com"

echo "==> Granting IAM roles..."
for ROLE in \
  "roles/datastore.user" \
  "roles/storage.objectAdmin" \
  "roles/bigquery.dataEditor" \
  "roles/bigquery.jobUser" \
  "roles/secretmanager.secretAccessor" \
  "roles/aiplatform.user"; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="$ROLE" --quiet
done

# ── 7. Artifact Registry (Docker repo) ───────────────────────
echo "==> Creating Artifact Registry repo..."
gcloud artifacts repositories create smart-notes \
  --repository-format=docker \
  --location="$REGION" || echo "(already exists)"

echo ""
echo "✅ All GCP resources created!"
echo ""
echo "Next steps:"
echo "  1. Build & push Docker image (see deploy.sh)"
echo "  2. Deploy to Cloud Run (see deploy.sh)"
echo ""
echo "SA_EMAIL=$SA_EMAIL"
echo "GCS_BUCKET=$GCS_BUCKET"
