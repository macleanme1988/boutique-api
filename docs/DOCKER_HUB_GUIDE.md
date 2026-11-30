# Containerize and publish to Docker Hub: step-by-step evidence guide

Do this on your own laptop with Docker Desktop and **PowerShell**. About 40 minutes.
Take screenshots with **Windows + Shift + S**. Replace `YOURUSER` everywhere with your **Docker Hub username** (lower-case).

| Evidence required | Where it comes from |
|---|---|
| Dockerfile and docker-compose files | Part 1 |
| Docker Scout scan report | Part 4 |
| Docker Hub repository URL | Part 5 and 6 |
| Image tags and version history | Part 6 and 7 |
| README documentation on Docker Hub | Part 6 |

---

## Part 0: Prepare

1. **Create a free Docker Hub account** at <https://hub.docker.com> (Sign up). Remember your username.
2. Open **Docker Desktop** and **Sign in** with that account (top right). Wait for *Engine running*.
3. Install the new project files. Download `boutique-api-docker.zip` from the chat, then:
   ```powershell
   cd C:\Users\Supremo\boutique-api
   Remove-Item "$env:USERPROFILE\unzipped" -Recurse -Force -ErrorAction SilentlyContinue
   Expand-Archive -Path "$env:USERPROFILE\Downloads\boutique-api-docker.zip" -DestinationPath "$env:USERPROFILE\unzipped" -Force
   Copy-Item -Path "$env:USERPROFILE\unzipped\boutique-api\*" -Destination . -Recurse -Force
   Test-Path docs\DOCKER_HUB_GUIDE.md
   ```
   You need `True`. (Your own `observability` screenshots are kept. Files with the same name are overwritten, new ones added.)
4. Log in to Docker Hub from PowerShell:
   ```powershell
   docker login
   ```
   Follow the browser prompt (or enter your username and password / access token). You should see `Login Succeeded`.

---

## Part 1: Dockerfile and compose files (evidence 1)

Open each file in VS Code and take a screenshot:

| File | What it shows |
|---|---|
| `Dockerfile` | Multi-stage build (`builder` and `runtime`), non-root user (`USER 10001`), `HEALTHCHECK`, labels |
| `.dockerignore` | Secrets, tests and docs kept out of the image |
| `docker-compose.yml` | API, database and the observability services; security options (`cap_drop`, `read_only`) |
| `docker-compose.hub.yml` | Runs the **published** image from Docker Hub |

Tip for the report: point out the numbered features: *multi-stage* (two `FROM` lines), *non-root* (`USER`), *HEALTHCHECK*, *.dockerignore*.

---

## Part 2: Build and test locally

1. Build:
   ```powershell
   docker build --build-arg VERSION=v1.0.0 -t boutique-api:test .
   ```
   `-t` gives the image a name:tag. The final `.` means "use this folder". The first build takes a few minutes.
2. See the size:
   ```powershell
   docker images boutique-api
   ```
3. Prove it is **not root** (expected `uid=10001`):
   ```powershell
   docker run --rm --entrypoint id boutique-api:test
   ```
   **Screenshot 2a.**
4. Prove the labels are set:
   ```powershell
   docker inspect boutique-api:test --format "{{json .Config.Labels}}"
   ```
5. Prove the **HEALTHCHECK** works. Start the stack and wait about 40 seconds:
   ```powershell
   docker compose up --build -d
   docker compose ps
   ```
   The `api` row should say `Up ... (healthy)`. **Screenshot 2b.** You can also ask directly:
   ```powershell
   docker inspect boutique-api-api-1 --format "{{.State.Health.Status}}"
   ```
   It prints `healthy`.
6. Open <http://localhost:8000/docs> to confirm the API works, then stop:
   ```powershell
   docker compose down
   ```

---

## Part 3: Create the public repository on Docker Hub

1. Go to <https://hub.docker.com> and click **Repositories -> Create repository**.
2. **Name:** `boutique-api`. **Description:** `Boutique Web API: FastAPI + PostgreSQL with OpenTelemetry`. **Visibility: Public**.
3. Click **Create**. Your repository URL is:
   ```
   https://hub.docker.com/r/YOURUSER/boutique-api
   ```

---

## Part 4: Tag, scan with Docker Scout, then publish

### 4A. Build the release image with semantic version tags
```powershell
docker build --pull --build-arg VERSION=v1.0.0 -t YOURUSER/boutique-api:v1.0.0 -t YOURUSER/boutique-api:latest .
```
Two tags point to the same image: `v1.0.0` (fixed, never changes) and `latest` (moves with each release).
Check: `docker images YOURUSER/boutique-api`. **Screenshot 4a.**

### 4B. Docker Scout vulnerability scan (before publishing)
```powershell
docker scout quickview YOURUSER/boutique-api:v1.0.0
```
This prints a summary table of Critical / High / Medium / Low vulnerabilities for your image and its base image. **Screenshot 4b.**

```powershell
docker scout cves YOURUSER/boutique-api:v1.0.0
```
This lists each vulnerability (package, CVE id, severity, fixed version). Scroll to the summary at the end. **Screenshot 4c.**

Save the full report as a file (this is your **scan report** evidence):
```powershell
New-Item -ItemType Directory -Force docs\scout | Out-Null
docker scout cves YOURUSER/boutique-api:v1.0.0 --format markdown --output docs\scout\cves-v1.0.0.md
docker scout quickview YOURUSER/boutique-api:v1.0.0 | Out-File docs\scout\quickview-v1.0.0.txt
```
Open `docs\scout\cves-v1.0.0.md` and screenshot it too.

Recommended fixes from Scout (optional, good for the report):
```powershell
docker scout recommendations YOURUSER/boutique-api:v1.0.0
```

**Release gate:** do not publish if there is a CRITICAL vulnerability:
```powershell
docker scout cves YOURUSER/boutique-api:v1.0.0 --only-severity critical --exit-code
echo $LASTEXITCODE
```
`0` means no critical issues, so you can publish. If it is not `0`, see *Troubleshooting* below.
Whatever the scan finds (even Medium/Low issues in the Debian base), **describe it honestly** in your report: what was found, the severity, and your plan (for example "rebuild with `--pull` for newer base image patches").

> **Shortcut:** `.\scripts\release.ps1 -User YOURUSER -Version v1.0.0` does build, scan, reports, the critical gate and push in one go. Do the manual commands above at least once so you can explain each step.

### 4C. Push to Docker Hub
```powershell
docker push YOURUSER/boutique-api:v1.0.0
docker push YOURUSER/boutique-api:latest
```
The second push is quick because the layers are already uploaded. **Screenshot 4d** of the successful push output.

---

## Part 5: Repository URL (evidence 3)

Open `https://hub.docker.com/r/YOURUSER/boutique-api` in your browser. **Screenshot** the page with the address bar visible (it shows the URL and **Public**).

---

## Part 6: Tags and README on Docker Hub (evidence 4 and 5)

### Tags
On your repository page click the **Tags** tab. You should see `v1.0.0` and `latest` with their pushed time, size and digest. **Screenshot.**
If a *Docker Scout* / vulnerabilities column appears, take a screenshot of it too. Clicking a tag may open the Scout analysis.

### README (the "Overview")
1. On your repository page open **General** (or **Overview**) and click **Add overview** / **Edit** (pencil).
2. Open `docs\DOCKERHUB_README.md` in VS Code. Use **Ctrl+H** to replace `YOUR-DOCKERHUB-USERNAME` with your username (all occurrences). Select all (**Ctrl+A**), copy (**Ctrl+C**).
3. Paste into the Docker Hub text box and click **Update**.
4. Refresh the page. **Screenshot** the rendered README (take 2 or 3 screenshots as you scroll).

---

## Part 7: Version history (evidence 4)

Show that you can release a new version without breaking the old one. A small real change is enough:

1. Edit `app\main.py`: change `version="1.0.0"` to `version="1.0.1"` and save.
2. Rebuild, scan and publish as `v1.0.1` (this moves `latest` and keeps `v1.0.0`):
   ```powershell
   docker build --pull --build-arg VERSION=v1.0.1 -t YOURUSER/boutique-api:v1.0.1 -t YOURUSER/boutique-api:latest .
   docker scout cves YOURUSER/boutique-api:v1.0.1 --only-severity critical --exit-code
   docker push YOURUSER/boutique-api:v1.0.1
   docker push YOURUSER/boutique-api:latest
   ```
3. Refresh the **Tags** tab. **Screenshot:** it now shows `v1.0.1`, `v1.0.0` and `latest`, with different push times. That is your version history.

---

## Part 8: Prove the published image works for anyone

This pulls the image from Docker Hub, not from your laptop's build:

```powershell
docker compose down
docker rmi YOURUSER/boutique-api:v1.0.0 YOURUSER/boutique-api:v1.0.1 YOURUSER/boutique-api:latest
$env:DOCKERHUB_USER = "YOURUSER"
$env:TAG = "v1.0.0"
docker compose -f docker-compose.hub.yml up -d
docker compose -f docker-compose.hub.yml ps
```
The `Pulling` messages prove it came from Docker Hub. Open <http://localhost:8000/docs>. **Screenshot** the terminal and the Swagger page.
Clean up: `docker compose -f docker-compose.hub.yml down`

---

## Part 9: Save your evidence to GitHub

```powershell
git add Dockerfile .dockerignore docker-compose.yml docker-compose.hub.yml scripts docs README.md app
git commit -m "Containerize API: multi-stage Dockerfile, Scout reports, Docker Hub release"
git push
```
(Put your screenshots in a folder inside the project first, for example `docs\docker-evidence`, then `git add docs`.)

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `docker scout` is not a command | Update Docker Desktop (Settings -> Software updates) and make sure you are signed in. |
| `denied: requested access to the resource is denied` on push | Run `docker login`, and make sure the image name starts with **your exact Docker Hub username** (`docker images` to check). |
| `repository does not exist` | Create the repository first (Part 3), or check the spelling of `YOURUSER`. |
| Scout reports a CRITICAL vulnerability | Rebuild with `--pull` to get a patched base image. Run `docker scout recommendations IMAGE` for the suggested base image. If a CRITICAL issue has no fix yet, document it and the mitigation, and decide whether to release. |
| `api` shows `unhealthy` | `docker compose logs api --tail 30` and send me the output. |
| API crashes with a "read-only file system" error | In `docker-compose.yml` (and `docker-compose.hub.yml`) delete the `read_only: true` and `tmpfs:` lines, then run `docker compose up -d` again, and tell me. |
| Port 8000 already in use | `docker compose down`, then try again. |
