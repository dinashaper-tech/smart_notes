# ── Build stage ────────────────────────────────────────────────────────────
FROM python:3.12-slim AS builder

WORKDIR /app
COPY app/requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ── Runtime stage ──────────────────────────────────────────────────────────
FROM python:3.12-slim

# Non-root user (security best practice for Cloud Run)
RUN adduser --disabled-password --gecos "" appuser

WORKDIR /app
COPY --from=builder /install /usr/local
COPY app/ .

USER appuser

# Cloud Run always uses PORT env var (default 8080)
ENV PORT=8080
EXPOSE 8080

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080"]
