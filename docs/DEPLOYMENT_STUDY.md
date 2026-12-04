# Comparative deployment study: Boutique API on Linux (Docker Engine) and Windows (Docker Desktop + WSL2)

> **How to use this file.** Sections 1 to 3 describe the design and are ready. Sections marked **[RECORD]** are for the numbers and observations
> you collect on your own VMs. Anything written as *Expected* is a hypothesis taken from documentation or common experience; **replace it with
> what you actually observed**, and say so honestly if the result differs. Never leave an expectation in the final text as if it were a result.

## 1. Objective

Deploy the same application stack (the Boutique API image from Docker Hub plus PostgreSQL) on two virtual machines with **identical
configuration wherever possible**, verify service health on both, and document every difference and every OS-specific adjustment, using
an ablation approach (change one thing at a time and observe the effect).

## 2. Environment

| | Linux VM | Windows VM |
|---|---|---|
| Operating system | Ubuntu Server 24.04 LTS **[RECORD exact version]** | Windows 11 Pro/Enterprise **[RECORD edition and build]** |
| Docker | Native Docker Engine + Compose plugin | Docker Desktop, WSL2 backend |
| vCPU | 2 | 2 |
| RAM | 4 GB | 4 GB |
| Disk | **20 GB** (as specified) | **64 GB** *(deviation: Windows 11 requires at least 64 GB; see 2.1)* |
| Hypervisor | **[RECORD: Hyper-V / VMware ...]** | same, with nested virtualization enabled |
| Image | `meguu22/boutique-api:v1.0.0` | same (digest compared in section 4) |

### 2.1 Documented deviation from the specification
The task asks for 2 vCPU, 4 GB RAM and 20 GB SSD on both. 2 vCPU and 4 GB are used on both. A 20 GB disk is not possible for the Windows VM because
Microsoft lists **64 GB or more** of storage, 4 GB RAM and TPM 2.0 as Windows 11 requirements
([Windows 11 requirements](https://learn.microsoft.com/windows/whats-new/windows-11-requirements)); a dynamically expanding 64 GB virtual disk was used.
Docker's documentation also lists 8 GB system RAM as a Docker Desktop prerequisite
([Docker Desktop on Windows](https://docs.docker.com/desktop/setup/install/windows-install.md)); the 4 GB Windows VM is therefore below the vendor's
recommendation, and its effect is measured in experiment E4.

## 3. Method: what is identical

| Artefact | How it is kept identical | Proof |
|---|---|---|
| Docker image | Both pull `meguu22/boutique-api:v1.0.0` from Docker Hub | `image.repo_digest` equal in both reports |
| `.env` | Created once on Linux, transferred byte-for-byte (base64) | `config.env_sha256` equal |
| Compose file | `deploy/docker-compose.yml`, never edited per OS | `config.compose_sha256` equal |
| Service checks | Same 9 HTTP checks in `verify.sh` and `verify.ps1`, same report format | `check.*` rows in `reports/comparison.md` |
| Line endings | `.gitattributes` forces LF; the Windows script writes `.env` as UTF-8 without BOM | `config.env_has_crlf=0` on both |

## 4. Results: service health [RECORD]

Paste the result of `python3 compare_reports.py reports/linux-*.txt reports/windows-*.txt` (the top block and the MUST MATCH table), and the screenshots.

| Check | Linux | Windows |
|---|---|---|
| Image digest identical | **[RECORD]** | |
| `.env` and compose hashes identical | **[RECORD]** | |
| `db` and `api` containers `healthy` | **[RECORD]** | **[RECORD]** |
| `/health`, `/docs`, `/openapi.json` return 200 | **[RECORD]** | **[RECORD]** |
| Create, read, delete category (201/200/204); unknown product 404; search 200 | **[RECORD]** | **[RECORD]** |
| Verdict | **[RECORD PASS/FAIL]** | **[RECORD PASS/FAIL]** |

## 5. Deployment differences and OS-specific adjustments (ablation table A)

Rows marked *Docs* are supported by the cited documentation. Rows marked *Measure* are quantified by the report key in the last column.

| # | Aspect | Linux (Docker Engine) | Windows (Docker Desktop + WSL2) | Adjustment made | Evidence |
|---|---|---|---|---|---|
| A1 | Engine architecture | `dockerd` runs directly in the VM; containers use the VM's own kernel | Engine runs inside a WSL2 utility VM, nested in the Windows VM (kernel string contains `microsoft-standard-WSL2`) | None possible; overhead is measured | Measure: `docker.kernel`, `overhead.engine_mem_mb` |
| A2 | Installation | `linux/install-docker.sh` (official apt repository), no reboot | `windows/install-docker.ps1`: WSL2 + winget Docker Desktop; reboot; licence accepted once in the GUI | Two scripts with the same outcome | Scripts |
| A3 | Nested virtualization | Not needed | Must be enabled on the host hypervisor for the Windows VM (`Set-VMProcessor -ExposeVirtualizationExtensions $true` on Hyper-V). Docker says nested virtualization "requires enabling nested virtualization on the hypervisor first" and is supported for Docker Business customers | Enabled on the host | Docs; hypervisor screenshot |
| A4 | Windows edition | n/a | Docker Desktop is not supported on Windows Server; WSL2 backend needs Windows 10/11 Pro, Enterprise or Education | Windows 11 used | Docs |
| A5 | Disk size | 20 GB is enough | At least 64 GB (Windows 11 requirement) | Windows disk raised to 64 GB | Docs; `host.disk_total_gb` |
| A6 | Memory the engine can use | Docker sees all VM RAM | WSL2 default is **50% of Windows memory** (documented), so about 2 GB of a 4 GB VM | Optional `windows/wslconfig.example`, tested in E4 | Docs; Measure: `docker.ram_seen_mb` |
| A7 | Start at boot | systemd starts Docker at boot; `restart: unless-stopped` brings containers back | Docker Desktop starts when a user **signs in**, not at boot | "Start Docker Desktop when you sign in" ticked; compared in E3 | Measure: `docker.boot_autostart` |
| A8 | Privileges | User added to the `docker` group (root-equivalent) | Normal user; admin only for installation; `docker-users` group is not required for Linux containers with WSL2 | `usermod -aG docker`; Administrator PowerShell for install | Docs |
| A9 | Shell and tooling | bash, `curl`, `sha256sum` | PowerShell 5.1/7, `Invoke-WebRequest`, `Get-FileHash` | Two scripts, same logic and same report keys | Scripts |
| A10 | Line endings | LF | Git on Windows may produce CRLF; `.env` written by some editors gets a BOM | `.gitattributes` (LF); `deploy.ps1` writes `.env` as UTF-8 without BOM; `verify` reports `config.env_has_crlf` | E1 |
| A11 | `host.docker.internal` | Not defined by Docker Engine | Defined by Docker Desktop | `extra_hosts: host.docker.internal:host-gateway` in the shared compose file | E2 |
| A12 | Network exposure | Published port reachable on the VM's IP via Docker's iptables rules | Published through Docker Desktop's port forwarding and Windows Defender Firewall | `BIND_ADDRESS` in `.env`; firewall rule if needed | E5 |
| A13 | Database storage | Named volume (and bind mounts work) | Named volume lives in the WSL2 disk; bind mounts of Windows folders go through a translation layer | Named volume `pgdata` on both | E6 |
| A14 | Licensing | Free (Ubuntu, Docker Engine) | Windows 11 Enterprise evaluation is time-limited (90 days); Docker Desktop has its own subscription terms | **[RECORD which licence/edition you used]** | n/a |
| A15 | Log growth on a small disk | json-file with rotation | same | `logging.options max-size 10m, max-file 3` in the shared compose file | compose file |

## 6. Ablation experiments (table B) [RECORD]

Method for every experiment: (1) make sure the baseline stack is healthy (`verify` = PASS), (2) change **one** thing, (3) record what happens on **both** VMs,
(4) restore the baseline and confirm PASS again. Commands run from the `deploy` folder. `$VMIP` is the VM's IP address.

### E1. Line endings (adjustment A10)
*Expected:* CRLF breaks bash scripts on Linux and changes the file hash on both, so the "identical file" proof fails.

Linux:
```bash
cp linux/deploy.sh /tmp/d.sh && sed -i 's/$/\r/' /tmp/d.sh && bash /tmp/d.sh        # record the error message
cp .env /tmp/crlf.env && sed -i 's/$/\r/' /tmp/crlf.env
sha256sum .env /tmp/crlf.env                                                      # record: do the hashes differ?
docker compose --env-file /tmp/crlf.env config | grep -E "POSTGRES_DB|image:"     # record: any stray characters in the values?
```
Windows:
```powershell
$crlf = (Get-Content .env -Raw) -replace "`r?`n","`r`n"
[IO.File]::WriteAllText("$PWD\crlf.env", $crlf)
Get-FileHash .env, crlf.env -Algorithm SHA256                                     # record: do the hashes differ?
Get-Content .env | Set-Content bom.env -Encoding UTF8                             # on Windows PowerShell 5.1 this writes a BOM
Get-FileHash .env, bom.env -Algorithm SHA256
docker compose --env-file bom.env config | Select-String "image:"                 # record: did the first variable still load?
Remove-Item crlf.env, bom.env
```
| | Observed on Linux | Observed on Windows |
|---|---|---|
| **[RECORD]** | | |

### E2. Without `extra_hosts` (adjustment A11)
*Expected:* on Linux `host.docker.internal` does not resolve inside the container; on Docker Desktop it resolves without the setting.

Linux:
```bash
grep -v -e extra_hosts -e host.docker.internal docker-compose.yml > docker-compose.e2.yml
docker compose -f docker-compose.e2.yml --env-file .env up -d
docker compose -f docker-compose.e2.yml --env-file .env exec api getent hosts host.docker.internal   # record: output or no output
```
Windows:
```powershell
Get-Content docker-compose.yml | Where-Object { $_ -notmatch 'extra_hosts|host\.docker\.internal' } | Set-Content docker-compose.e2.yml -Encoding Ascii
docker compose -f docker-compose.e2.yml --env-file .env up -d
docker compose -f docker-compose.e2.yml --env-file .env exec api getent hosts host.docker.internal
```
Restore on both: `docker compose --env-file .env up -d` then delete `docker-compose.e2.yml`.

| | Observed on Linux | Observed on Windows |
|---|---|---|
| **[RECORD]** | | |

### E3. Start at boot (adjustment A7)
*Expected:* Linux brings the stack back by itself after a reboot; Windows only after a user signs in and Docker Desktop starts.

On each VM: reboot, **do not sign in on Windows**, and from your laptop poll `curl http://$VMIP:8000/health` (PowerShell: `Invoke-WebRequest http://$VMIP:8000/health -UseBasicParsing`).
Record: does it answer before sign-in? How many seconds after the reboot command is `/health` 200? Then sign in on Windows and record the time again.

| | Linux | Windows (before sign-in) | Windows (after sign-in) |
|---|---|---|---|
| **[RECORD seconds or "never"]** | | | |

### E4. WSL2 memory limit (adjustment A6, Windows only)
*Expected:* without `.wslconfig` the engine sees about half of the 4 GB (about 2 GB); with `memory=3GB` it sees about 3 GB, at the cost of less free memory for Windows.

1. Baseline: run `.\windows\verify.ps1`; record `docker.ram_seen_mb`, `host.ram_available_mb`, `overhead.engine_mem_mb`, `deploy.seconds`.
2. `Copy-Item windows\wslconfig.example $env:USERPROFILE\.wslconfig`, then `wsl --shutdown`, restart Docker Desktop, `.\windows\deploy.ps1`.
3. Record the same four keys. (Linux comparison values come from the Linux report.)

| Key | Linux | Windows without `.wslconfig` | Windows with `.wslconfig` |
|---|---|---|---|
| `docker.ram_seen_mb` | **[RECORD]** | | |
| `host.ram_available_mb` | | | |
| `overhead.engine_mem_mb` | | | |
| `deploy.seconds` | | | |

### E5. Network exposure and firewall (adjustment A12)
*Expected:* with `BIND_ADDRESS=0.0.0.0` the API answers from the laptop; with `127.0.0.1` it does not, on both. On Linux, `ufw` rules may **not** block a Docker-published port because Docker adds its own iptables rules. Whether the Windows firewall blocks it is to be observed.

From the laptop (PowerShell): `Test-NetConnection $VMIP -Port 8000` (record `TcpTestSucceeded`).
1. Baseline (`BIND_ADDRESS=0.0.0.0`, firewall at defaults).
2. Linux only: `sudo ufw allow OpenSSH && sudo ufw --force enable && sudo ufw deny 8000/tcp` and test again. Undo with `sudo ufw disable`.
3. Both: set `BIND_ADDRESS=127.0.0.1` in `.env`, `docker compose --env-file .env up -d`, test again, then restore `0.0.0.0`.
4. Windows, if step 1 failed: `New-NetFirewallRule -DisplayName "Boutique API 8000" -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow`, test again.

| Test from laptop | Linux | Windows |
|---|---|---|
| Baseline | **[RECORD]** | |
| Firewall deny (Linux) / default profile (Windows) | | |
| `BIND_ADDRESS=127.0.0.1` | | |
| After firewall rule (Windows) | n/a | |

### E6. Database storage: named volume vs bind mount (adjustment A13)
*Expected:* the named volume works on both; a bind mount of a Windows folder may fail for PostgreSQL on Windows (permission changes not supported), while it works on Linux. This is a hypothesis to be observed.

Stop the baseline first (`docker compose --env-file .env down`; this keeps the named volume).
Linux:
```bash
sed 's#- pgdata:/var/lib/postgresql/data#- ./pgdata:/var/lib/postgresql/data#' docker-compose.yml > docker-compose.e6.yml
docker compose -p e6test -f docker-compose.e6.yml --env-file .env up -d
sleep 20; docker compose -p e6test -f docker-compose.e6.yml --env-file .env ps
docker compose -p e6test -f docker-compose.e6.yml --env-file .env logs db --tail 15      # record the key lines
docker compose -p e6test -f docker-compose.e6.yml --env-file .env down -v; sudo rm -rf pgdata docker-compose.e6.yml
```
Windows:
```powershell
(Get-Content docker-compose.yml) -replace '- pgdata:/var/lib/postgresql/data','- ./pgdata:/var/lib/postgresql/data' | Set-Content docker-compose.e6.yml -Encoding Ascii
docker compose -p e6test -f docker-compose.e6.yml --env-file .env up -d
Start-Sleep 20; docker compose -p e6test -f docker-compose.e6.yml --env-file .env ps
docker compose -p e6test -f docker-compose.e6.yml --env-file .env logs db --tail 15
docker compose -p e6test -f docker-compose.e6.yml --env-file .env down -v; Remove-Item pgdata -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item docker-compose.e6.yml
```
Restore: `docker compose --env-file .env up -d`, then `verify` must be PASS.

| | Linux | Windows |
|---|---|---|
| `db` state / health | **[RECORD]** | |
| Key log line | | |

## 7. Measurements (table C) [RECORD]

Copy from the two reports (the EXPECTED DIFF table in `reports/comparison.md`).

| Measure | Linux | Windows |
|---|---|---|
| Deployment time (`deploy.seconds`) | | |
| RAM visible to Docker (`docker.ram_seen_mb`) | | |
| RAM free after deployment (`host.ram_available_mb`) | | |
| Engine overhead (`overhead.engine_mem_mb`) | | |
| `api` / `db` memory (`stats.*`) | | |
| `/health` latency (`latency.health_ms`) | | |
| Image size (`image.size_mb`) | | |

## 8. Conclusions [RECORD]

Write 5 to 8 sentences covering: (1) whether the image, `.env` and compose file were identical (hash evidence); (2) whether all service checks passed on both;
(3) which differences were unavoidable (engine architecture, boot behaviour, memory limit, disk size) and which adjustments each needed (table A);
(4) which experiments confirmed an adjustment was necessary and which showed it was not needed (E1 to E6, using **your** observations);
(5) the resource cost of the Windows stack on a 4 GB VM versus Linux.

## 9. Threats to validity
* The Windows engine runs inside a WSL2 VM that itself runs inside a VM (nested virtualization), so timings are higher than on bare-metal Windows.
* Single runs on one laptop: record the date, host specifications and hypervisor; repeat a measurement if it looks like an outlier.
* The two VMs may have received different amounts of real CPU time from the host if they ran at the same time.
* Windows used an evaluation/Enterprise or Pro edition and Linux used Ubuntu; other editions or distributions may behave differently.
* The disk size differs by design (section 2.1).
