# syntax=docker/dockerfile:1
# ---------------------------------------------------------------------------
# Boutique API image: multi-stage, non-root, with a health check.
#   Stage 1 (builder): installs the Python dependencies into a virtual environment.
#   Stage 2 (runtime): copies ONLY that environment and the app code. No pip cache,
#                      no build tools, so the image is smaller and has less to attack.
# ---------------------------------------------------------------------------

ARG PYTHON_VERSION=3.13

# ----- Stage 1: build the dependencies -------------------------------------
FROM python:${PYTHON_VERSION}-slim AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

WORKDIR /build
COPY requirements.txt .
RUN pip install -r requirements.txt

# ----- Stage 2: the small runtime image ------------------------------------
FROM python:${PYTHON_VERSION}-slim AS runtime

# Build-time arguments, filled in by the release script (see scripts/release.ps1).
ARG VERSION=dev
ARG VCS_REF=unknown
ARG BUILD_DATE=unknown

# Standard OCI labels: shown by `docker inspect` and used by Docker Hub / Scout.
LABEL org.opencontainers.image.title="boutique-api" \
      org.opencontainers.image.description="Boutique Web API: FastAPI + PostgreSQL, instrumented with OpenTelemetry" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.source="https://github.com/macleanme1988/boutique-api"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    APP_VERSION=${VERSION}

# Unprivileged user with no login shell and a fixed id (works with Kubernetes "runAsNonRoot").
RUN groupadd --system --gid 10001 appgroup \
 && useradd --system --uid 10001 --gid appgroup --no-create-home --shell /usr/sbin/nologin appuser

# Copy the prepared dependencies, then the application code (owned by root, read-only to appuser).
COPY --from=builder /opt/venv /opt/venv
WORKDIR /srv
COPY app ./app

USER 10001:10001
EXPOSE 8000

# Docker marks the container "healthy" only if /health answers 200 (which also checks the database).
# Uses Python because the slim image has no curl.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD ["python", "-c", "import sys, urllib.request; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=4).status == 200 else 1)"]

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
