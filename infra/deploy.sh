#!/usr/bin/env bash
# ============================================================
# Build Docker image, push to Artifact Registry,
# and deploy to Cloud Run.
# Run from the project ROOT (where Dockerfile lives).
# Usage: bash infra/deploy.sh
# ============================================================
set -euo pipefail

# ── EDIT THESE ────────────────────────────────────────────────
PROJECT_ID="your-project-id"    # <-- replace
REGION="us-central1"
GCS_BUCKET="${PROJECT_ID}-smart-notes"
# ──────────────────────────────────────────────────────────────

SERVICE_ACCOUNT="smart-notes-sa@${PROJECT_ID}.iam.gserviceaccount.com"
IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/smart-notes/api:latest"
SERVICE_NAME="smart-notes-api"

# ── Step 1: Authenticate Docker with Artifact Registry ───────
echo "==> Configuring Docker auth..."
gcloud auth configure-docker "${REGION}-docker.pkg.dev" --quiet

# ── Step 2: Build image ───────────────────────────────────────
echo "==> Building Docker image: $IMAGE"
docker build --platform linux/amd64 -t "$IMAGE" .

# ── Step 3: Push to Artifact Registry ────────────────────────
echo "==> Pushing image..."
docker push "$IMAGE"

# ── Step 4: Deploy to Cloud Run ──────────────────────────────
echo "==> Deploying to Cloud Run..."
gcloud run deploy "$SERVICE_NAME" \
  --image="$IMAGE" \
  --platform=managed \
  --region="$REGION" \
  --service-account="$SERVICE_ACCOUNT" \
  --allow-unauthenticated \
  --set-env-vars="GCP_PROJECT_ID=${PROJECT_ID},GCP_REGION=${REGION},GCS_BUCKET_NAME=${GCS_BUCKET}" \
  --memory=512Mi \
  --cpu=1 \
  --min-instances=0 \
  --max-instances=10 \
  --timeout=60

echo ""
echo "✅ Deployment complete!"
echo ""
SERVICE_URL=$(gcloud run services describe "$SERVICE_NAME" \
  --region="$REGION" --format='value(status.url)')
echo "🌐 Service URL: $SERVICE_URL"
echo ""
echo "Test it:"
echo "  curl $SERVICE_URL/health"
echo "  curl -X POST $SERVICE_URL/notes \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"title\":\"My first note\",\"content\":\"GCP is awesome!\",\"author\":\"you\"}'"
