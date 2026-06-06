#!/usr/bin/env bash
# ============================================================
# setup_cicd.sh — Connect GitHub → Cloud Build → Cloud Run
#
# Run this AFTER setup_gcp.sh
# Usage: bash infra/setup_cicd.sh
# ============================================================
set -euo pipefail

# ── EDIT THESE ────────────────────────────────────────────────
PROJECT_ID="your-project-id"          # <-- replace
REGION="us-central1"
GITHUB_OWNER="your-github-username"   # <-- replace
GITHUB_REPO="smart-notes"             # <-- replace with your repo name
BRANCH_PATTERN="^main$"               # triggers on pushes to 'main'
SERVICE_NAME="smart-notes-api"
# ──────────────────────────────────────────────────────────────

echo "==> Setting project"
gcloud config set project "$PROJECT_ID"

# ── 1. Grant Cloud Build the permissions it needs ────────────
echo "==> Granting Cloud Build IAM roles..."

CLOUDBUILD_SA="${PROJECT_ID}@cloudbuild.gserviceaccount.com"

for ROLE in \
  "roles/run.admin" \
  "roles/iam.serviceAccountUser" \
  "roles/artifactregistry.writer" \
  "roles/storage.admin"; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${CLOUDBUILD_SA}" \
    --role="$ROLE" --quiet
done

echo ""
echo "✅ IAM roles granted to Cloud Build service account"
echo ""

# ── 2. Create the Artifact Registry repo (if not done yet) ───
echo "==> Ensuring Artifact Registry repo exists..."
gcloud artifacts repositories create smart-notes \
  --repository-format=docker \
  --location="$REGION" \
  --description="Smart Notes Docker images" || echo "(already exists)"

# ── 3. Connect GitHub via Console (manual step required) ─────
echo ""
echo "========================================================"
echo "  MANUAL STEP REQUIRED (one-time only)"
echo "========================================================"
echo ""
echo "  Cloud Build must connect to your GitHub account"
echo "  via OAuth before triggers can be created."
echo ""
echo "  1. Open this URL:"
echo "     https://console.cloud.google.com/cloud-build/triggers/connect"
echo ""
echo "  2. Select: GitHub (Cloud Build GitHub App)"
echo "  3. Authenticate with GitHub"
echo "  4. Select repo: $GITHUB_OWNER/$GITHUB_REPO"
echo "  5. Come back and run the next command below"
echo ""
read -p "Press ENTER once you've connected your GitHub repo..."

# ── 4. Create the Cloud Build trigger ────────────────────────
echo ""
echo "==> Creating Cloud Build trigger..."

gcloud builds triggers create github \
  --name="${SERVICE_NAME}-deploy" \
  --repo-name="$GITHUB_REPO" \
  --repo-owner="$GITHUB_OWNER" \
  --branch-pattern="$BRANCH_PATTERN" \
  --build-config="cloudbuild.yaml" \
  --substitutions="_REGION=${REGION},_SERVICE_NAME=${SERVICE_NAME}" \
  --description="Deploy $SERVICE_NAME to Cloud Run on push to main"

echo ""
echo "✅ Cloud Build trigger created!"
echo ""
echo "Every push to 'main' will now:"
echo "  1. Build your Docker image"
echo "  2. Push to Artifact Registry"
echo "  3. Deploy to Cloud Run automatically"
echo ""
echo "View triggers: https://console.cloud.google.com/cloud-build/triggers"
echo "View builds:   https://console.cloud.google.com/cloud-build/builds"
