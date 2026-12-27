# Linux vs Windows deployment comparison

* Linux report:   `reports\linux-ubunt.txt`
* Windows report: `reports\windows-win-vm-PASS.txt`

## Result: differences that need an explanation

* `config.env_has_crlf`: Must be 0 on both: a CR character inside .env breaks values on Linux.
* `config.env_sha256`: A mismatch with identical text usually means line endings (CRLF vs LF) or a BOM.

## MUST MATCH

| Key | Linux | Windows | Status |
|---|---|---|---|
| `check.create_category` | PASS (HTTP 201) | PASS (HTTP 201) | match |
| `check.delete_category` | PASS (HTTP 204) | PASS (HTTP 204) | match |
| `check.health` | PASS (HTTP 200) | PASS (HTTP 200) | match |
| `check.openapi_json` | PASS (HTTP 200) | PASS (HTTP 200) | match |
| `check.openapi_title` | PASS | PASS | match |
| `check.read_category` | PASS (HTTP 200) | PASS (HTTP 200) | match |
| `check.search` | PASS (HTTP 200) | PASS (HTTP 200) | match |
| `check.swagger_ui` | PASS (HTTP 200) | PASS (HTTP 200) | match |
| `check.unknown_product_404` | PASS (HTTP 404) | PASS (HTTP 404) | match |
| `config.compose_sha256` | 3d2f346a37a5d4dcea1c7dc5bb20778e96e9a51720c4e882f6f605874d01164a | 3d2f346a37a5d4dcea1c7dc5bb20778e96e9a51720c4e882f6f605874d01164a | match |
| `config.env_has_crlf` | 0 | 20 | **DIFFERENT - investigate** |
| `config.env_keys` | API_PORT,BIND_ADDRESS,DOCKERHUB_USER,LOG_LEVEL,OTEL_ENABLED,POSTGRES_DB,POSTGRES_PASSWORD,POSTGRES_USER,TAG | API_PORT,BIND_ADDRESS,DOCKERHUB_USER,LOG_LEVEL,OTEL_ENABLED,POSTGRES_DB,POSTGRES_PASSWORD,POSTGRES_USER,TAG | match |
| `config.env_sha256` | b7343e7a5c5e3a1b0ba9d63e0dc70b3c149cc5f3941c5cd8fa9fadbb7a9f6694 | 3a56f2fdd8ed0be753dbce5dbcc1d2beb287618d8220c8a307e8937aae2da982 | **DIFFERENT - investigate** |
| `config.image_ref` | meguu22/boutique-api:v1.0.0 | meguu22/boutique-api:v1.0.0 | match |
| `container.api.read_only` | true | true | match |
| `container.api.restart_policy` | unless-stopped | unless-stopped | match |
| `container.db.restart_policy` | unless-stopped | unless-stopped | match |
| `image.architecture` | amd64 | amd64 | match |
| `image.id` | sha256:6f3a2e21db670d97197b9d74c1f3cf1f8e8c1802d37c62859f53f5f1d814354a | sha256:6f3a2e21db670d97197b9d74c1f3cf1f8e8c1802d37c62859f53f5f1d814354a | match |
| `image.repo_digest` | meguu22/boutique-api@sha256:6f3a2e21db670d97197b9d74c1f3cf1f8e8c1802d37c62859f53f5f1d814354a | meguu22/boutique-api@sha256:6f3a2e21db670d97197b9d74c1f3cf1f8e8c1802d37c62859f53f5f1d814354a | match |
| `image.user` | 10001:10001 | 10001:10001 | match |
| `verdict` | PASS | PASS | match |

## EXPECTED DIFF

| Key | Linux | Windows | Status |
|---|---|---|---|
| `container.api.health` | healthy | healthy | match |
| `container.api.restart_count` | 0 | 0 | match |
| `container.api.state` | running | running | match |
| `container.db.health` | healthy | healthy | match |
| `container.db.restart_count` | 0 | 0 | match |
| `container.db.state` | running | running | match |
| `deploy.seconds` | 165 | not-measured | DIFFERENT |
| `docker.boot_autostart` | enabled | enabled-at-user-sign-in | DIFFERENT |
| `docker.compose_version` | 5.8.1 | 5.8.1 | match |
| `docker.context` | default | desktop-linux | DIFFERENT |
| `docker.cpus_seen` | 2 | 2 | match |
| `docker.edition` | Docker Engine (native) | Docker Desktop (WSL2 backend) | DIFFERENT |
| `docker.engine_version` | 29.10.1 | 29.10.2 | DIFFERENT |
| `docker.kernel` | 7.0.0-48-generic | 6.18.58.1-microsoft-standard-WSL2 | DIFFERENT |
| `docker.os` | Ubuntu 26.04.1 LTS | Docker Desktop | DIFFERENT |
| `docker.ram_seen_mb` | 3302 | 1906 | DIFFERENT |
| `docker.storage_driver` | overlayfs | overlayfs | match |
| `host.arch` | x86_64 | x86_64 | match |
| `host.cpus` | 2 | 2 | match |
| `host.disk_free_gb` | 16 | 21 | DIFFERENT |
| `host.disk_total_gb` | 25 | 60 | DIFFERENT |
| `host.kernel` | 7.0.0-48-generic | 10.0.22000.0 | DIFFERENT |
| `host.name` | ubunt | win-vm | DIFFERENT |
| `host.os` | Ubuntu 26.04.1 LTS | Microsoft Windows 11 Pro (build 22000) | DIFFERENT |
| `host.ram_available_mb` | 1959 | 837 | DIFFERENT |
| `host.ram_total_mb` | 3302 | 4096 | DIFFERENT |
| `host.virtualization` | oracle | VirtualBox | DIFFERENT |
| `image.size_mb` | 301 | 301 | match |
| `latency.create_category_ms` | 27 | 4403 | DIFFERENT |
| `latency.health_ms` | 13 | 1038 | DIFFERENT |
| `overhead.engine_mem_mb` | 154 | 837 | DIFFERENT |
| `stats.boutique-deploy-api-1` | 69.77MiB / 3.225GiB\|0.24% | 73.95MiB / 1.861GiB\|4.36% | DIFFERENT |
| `stats.boutique-deploy-db-1` | 26.73MiB / 3.225GiB\|15.31% | 36.9MiB / 1.861GiB\|86.97% | DIFFERENT |
| `windows.wsl_version` | (absent) | WSL version: 3.0.5.0 | DIFFERENT |
| `windows.wslconfig_memory` | (absent) | memory=2GB | DIFFERENT |

