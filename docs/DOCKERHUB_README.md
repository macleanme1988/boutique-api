# Boutique Web API

A RESTful API for a boutique shop: **product catalogue, orders, inventory and search**.
Built with **Python 3.13, FastAPI, SQLAlchemy 2 and PostgreSQL**, with full OpenAPI / Swagger documentation and optional **OpenTelemetry** instrumentation (metrics, traces, logs).

* Source code: <https://github.com/macleanme1988/boutique-api>
* Image: `YOUR-DOCKERHUB-USERNAME/boutique-api`

## Tags

| Tag | Meaning |
|---|---|
| `latest` | The most recent stable release |
| `vMAJOR.MINOR.PATCH` (for example `v1.0.0`) | An immutable release. Pin one of these in production. |

Versions follow [Semantic Versioning](https://semver.org): **MAJOR** = breaking API change, **MINOR** = new backwards-compatible feature, **PATCH** = bug or security fix.

## Quick start (API + database)

The API needs a PostgreSQL database. The easiest way is Docker Compose. Save this as `docker-compose.yml`:

```yaml
services:
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: boutique
      POSTGRES_PASSWORD: change-me
      POSTGRES_DB: boutique
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U boutique -d boutique"]
      interval: 5s
      retries: 10

  api:
    image: YOUR-DOCKERHUB-USERNAME/boutique-api:v1.0.0
    depends_on:
      db:
        condition: service_healthy
    environment:
      DATABASE_URL: postgresql+psycopg://boutique:change-me@db:5432/boutique
    ports:
      - "8000:8000"

volumes:
  pgdata:
```

```bash
docker compose up -d
```

Then open:

* Swagger UI: <http://localhost:8000/docs>
* ReDoc: <http://localhost:8000/redoc>
* OpenAPI spec: <http://localhost:8000/openapi.json>
* Health check: <http://localhost:8000/health>

Or, with just the image and an existing PostgreSQL server:

```bash
docker run -d -p 8000:8000 \
  -e DATABASE_URL=postgresql+psycopg://USER:PASSWORD@HOST:5432/DBNAME \
  YOUR-DOCKERHUB-USERNAME/boutique-api:v1.0.0
```

## Configuration (environment variables)

| Variable | Default | Purpose |
|---|---|---|
| `DATABASE_URL` | `postgresql+psycopg://boutique:boutique@localhost:5432/boutique` | SQLAlchemy connection string |
| `OTEL_ENABLED` | `false` | Set to `true` to export traces, metrics and logs with OpenTelemetry |
| `OTEL_SERVICE_NAME` | `boutique-api` | Service name shown in Grafana, Tempo and Loki |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | none | Address of an OpenTelemetry Collector, for example `http://otel-collector:4317` |
| `LOG_LEVEL` | `INFO` | Application log level |

## Endpoints

| Resource | Methods |
|---|---|
| `/categories` | `GET`, `POST`; `/categories/{id}`: `GET`, `PUT`, `DELETE` |
| `/products` | `GET`, `POST`; `/products/{id}`: `GET`, `PUT`, `DELETE`; `/products/{id}/stock`: `POST` |
| `/orders` | `GET`, `POST`; `/orders/{id}`: `GET`, `PUT`, `DELETE` |
| `/search?q=` | `GET` |
| `/health` | `GET` (also checks the database) |

## Container security

* **Multi-stage build**: build tools and the pip cache stay out of the final image.
* **Runs as a non-root user** (`uid 10001`, no login shell).
* **Built-in `HEALTHCHECK`** on `/health`. `docker ps` shows `healthy` or `unhealthy`.
* **Small base image**: `python:3.13-slim`. A `.dockerignore` keeps secrets (`.env`), tests and docs out of the image.
* **Vulnerability scanned with Docker Scout before every release**. Releases are blocked if a CRITICAL vulnerability is found.
* Recommended run options: `--read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges`.
* Never put real passwords in the image or in version control. Pass them as environment variables or secrets.

Check the scan yourself:

```bash
docker scout quickview YOUR-DOCKERHUB-USERNAME/boutique-api:v1.0.0
docker scout cves YOUR-DOCKERHUB-USERNAME/boutique-api:v1.0.0
```

## Observability

With `OTEL_ENABLED=true` the API sends OpenTelemetry data to a Collector. The GitHub repository contains the complete stack
(Collector, Prometheus, Tempo, Loki and a Grafana dashboard with trace-to-log correlation): run `docker compose up --build -d` there.
Every response includes an `X-Trace-Id` header, and log lines contain the same trace id.

## Support

Open an issue on the GitHub repository.
