# Comparative deployment study: Boutique API on Linux (Docker Engine) and Windows (Docker Desktop + WSL2)

Course: CSC 505 Advanced Operating Systems, Task 4. Student: Maclean. All measurements were taken on one laptop, one VM at a time.
Raw evidence: `deploy/reports/` (`linux-ubunt.txt`, `windows-win-vm-PASS.txt`, `windows-win-vm-run1-FAIL.txt`, `comparison.md`).

> Items marked **[CONFIRM]** must be checked and filled in by the author before submission. Items marked **Not run** were planned in the
> original experiment design but were not carried out; they are reported as not run and no result is claimed for them.

## 1. Objective

Deploy the same application stack (the Boutique API image from Docker Hub plus PostgreSQL) on two virtual machines with **identical
configuration wherever possible**, verify service health on both, and document every difference and every OS-specific adjustment, using
an ablation approach (change one thing at a time and observe the effect).

## 2. Environment

| | Linux VM | Windows VM |
|---|---|---|
| Operating system | Ubuntu 26.04.1 LTS (Desktop), kernel 7.0.0-48-generic | Windows 11 Pro, build 22000 |
| Docker | Native Docker Engine 29.10.1, Compose 5.8.1 | Docker Desktop 4.103.0 (WSL2 backend), engine 29.10.2, Compose 5.8.1, WSL kernel 6.18.58.1, WSL 3.0.5.0 |
| vCPU | 2 | 2 |
| RAM | 4 GB assigned (3,302 MB reported by the guest) | 4 GB assigned; Docker sees 1,906 MB |
| Disk | **25 GB** (specification: 20 GB) | **60 GB** (specification: 20 GB; see 2.1) |
| Hypervisor | Oracle VirtualBox **[CONFIRM version]**, NAT networking | Oracle VirtualBox, NAT networking, Nested VT-x enabled, paravirtualization provider set to None |
| Image | `meguu22/boutique-api:v1.0.0` | same (digest compared in section 4) |

Physical host: Dell Latitude 7480, Intel Core i5-7300U (2 cores, 4 threads), 8 GB RAM, Windows 11 Pro 22631, spinning hard disk drive (HDD).
The host's Windows hypervisor features (Hyper-V platform, Virtual Machine Platform, Windows Hypervisor Platform and virtualization-based
security / memory integrity) were switched off so that VirtualBox could expose hardware virtualization to the Windows VM (see A3).
Only one VM was run at a time because of the host's 8 GB of RAM.

### 2.1 Documented deviations from the specification
The task asks for 2 vCPU, 4 GB RAM and 20 GB SSD on both. 2 vCPU and 4 GB were used on both. A 20 GB disk is not possible for the Windows VM because
Microsoft lists **64 GB or more** of storage, 4 GB RAM and TPM 2.0 as Windows 11 requirements
([Windows 11 requirements](https://learn.microsoft.com/windows/whats-new/windows-11-requirements)); a dynamically expanding 60 GB virtual disk was used, and the installation completed on it.
Docker's documentation also lists 8 GB system RAM as a Docker Desktop prerequisite
([Docker Desktop on Windows](https://docs.docker.com/desktop/setup/install/windows-install.md)); the 4 GB Windows VM is therefore below the vendor's
recommendation, and its effect is visible in the measurements of section 7 and in A6.

Other deviations: the Linux VM disk was 25 GB, not 20 GB; both VMs used VirtualBox NAT networking instead of a bridged or internal network;
the VMs ran one at a time on a laptop with a hard disk drive, so the SSD in the specification was not available; the Windows deployment
needed a Windows-only health-check override file (A17) to reach PASS.

## 3. Method: what is identical

| Artefact | How it is kept identical | Proof |
|---|---|---|
| Docker image | Both pull `meguu22/boutique-api:v1.0.0` from Docker Hub | `image.repo_digest` equal in both reports (`sha256:6f3a2e21db670d97197b9d74c1f3cf1f8e8c1802d37c62859f53f5f1d814354a`) |
| `.env` | Generated on Linux by `deploy.sh`; recreated on Windows from `.env.example` with only `POSTGRES_PASSWORD` replaced (typed from the Linux value, because the VM clipboard was not available) | The file hashed after converting CRLF to LF is identical on both machines (comparison printed `True`). The raw hash differs (`config.env_sha256`) because of line endings (see A10, E1) |
| Compose file | `deploy/docker-compose.yml`, never edited per OS | `config.compose_sha256` equal (`3d2f346a...1164a`) |
| Service checks | Same 9 HTTP checks in `verify.sh` and `verify.ps1`, same report format | `check.*` rows in `reports/comparison.md` |
| Line endings | `.gitattributes` forces LF in the repository | **Not identical in practice:** the Windows `.env` was written with Windows line endings (`config.env_has_crlf=20` vs 0 on Linux). Docker Compose still parsed it correctly |

The Windows PASS used one extra file that Linux did not need: `docker-compose.windows.yml`, an override that only lengthens the API
health check (A17). The shared compose file and its hash were not changed.

## 4. Results: service health

Output of `python compare_reports.py reports/linux-ubunt.txt reports/windows-win-vm-PASS.txt` (full table in `reports/comparison.md`).

| Check | Linux | Windows |
|---|---|---|
| Image digest identical | `sha256:6f3a2e21...354a` | `sha256:6f3a2e21...354a` (match) |
| `.env` and compose hashes identical | compose: match. `.env`: raw hash differs because of CRLF; the CRLF-normalised content is identical | |
| `db` and `api` containers `healthy` | healthy / healthy | healthy / healthy (after the override in A17) |
| `/health`, `/docs`, `/openapi.json` return 200 | PASS | PASS |
| Create, read, delete category (201/200/204); unknown product 404; search 200 | PASS | PASS |
| Verdict | **PASS** | **PASS** (after the steps below) |

### 4.1 History of the Windows deployment (what it took to reach PASS)

| Step | What happened | Cause and fix |
|---|---|---|
| Windows 11 install in VirtualBox | Installer froze repeatedly | Likely cause: Windows' own hypervisor (virtualization-based security was Running on the host) was active under VirtualBox. After the host hypervisor features were turned off (A3), the installation completed |
| Docker Desktop start | "Nested virtualization is not available" | VirtualBox had Nested VT-x disabled. Enabled with `VBoxManage modifyvm "win-vm" --nested-hw-virt on` and paravirtualization set to None; Docker Desktop then started |
| First `docker pull` / `deploy.ps1` | `lookup registry-1.docker.io: no such host` | The VM's DNS server timed out and returned only IPv6 records. Public DNS (8.8.8.8, 1.1.1.1) was set on the VM adapter (A16). One image pull also failed once with `unexpected EOF` (dropped connection) and succeeded on retry |
| First full deploy | `db` unhealthy after 336 s | Likely cause: first-time PostgreSQL initialisation and `fsync` on a virtual disk backed by an HDD were very slow (checkpoint 14.7 s; later crash recovery with fsync stalls of 10 to 20 s) (A18) |
| Deploy run 1 (`windows-win-vm-run1-FAIL.txt`) | Deploy 288 s; 7 of 9 checks PASS; `openapi_json` and `openapi_title` FAIL (timeout, "got 0"); `/health` took 13,549 ms; database showed 161% CPU | CPU starvation in the nested VM |
| Deploy run 2 | API still `unhealthy` after the 150 s wait; deploy took 693 s | Same cause |
| `verify.ps1` on the settled system | 9 of 9 HTTP checks PASS, but `container.api.health=unhealthy` so verdict FAIL (`failed_checks=1`); `/health` 3,702 ms | The image's built-in health check has a 5 s timeout; probes took 4 to 19 s (`Health check exceeded timeout (5s)`, FailingStreak 4) (A17) |
| `verify.ps1` after the health-check override | **PASS**, `failed_checks=0`; `/health` 1,038 ms, create category 4,403 ms | Override file `docker-compose.windows.yml` (timeout 30 s, start period 120 s) |

## 5. Deployment differences and OS-specific adjustments (ablation table A)

Rows marked *Docs* are supported by the cited documentation. Rows marked *Observed* come from this project's reports and logs.

| # | Aspect | Linux (Docker Engine) | Windows (Docker Desktop + WSL2) | Adjustment made | Evidence |
|---|---|---|---|---|---|
| A1 | Engine architecture | `dockerd` runs directly in the VM; containers use the VM's own kernel | Engine runs inside a WSL2 utility VM, nested in the Windows VM (kernel `6.18.58.1-microsoft-standard-WSL2`) | None possible; overhead is measured | Observed: `docker.kernel`, `overhead.engine_mem_mb` 154 MB vs 837 MB |
| A2 | Installation | `linux/install-docker.sh` (official apt repository), no reboot | WSL2 installed with `wsl --install`; `winget` was not available in this Windows build, so the Docker Desktop installer was downloaded manually (per-user install, WSL 2 backend); reboot; licence accepted in the GUI | Manual download instead of `winget` | Observed |
| A3 | Nested virtualization | Not needed | Needed so Docker Desktop can start its WSL2 VM. Docker Desktop reported "Nested virtualization is not available" until Nested VT-x was enabled in VirtualBox. The host's own Windows hypervisor was switched off as well; the Windows install had frozen repeatedly while it was active | `VBoxManage modifyvm "win-vm" --nested-hw-virt on` and `--paravirt-provider none` (two changes made together, so the effect of each alone was not separated); host: `bcdedit /set hypervisorlaunchtype off`, Virtual Machine Platform and Hypervisor Platform disabled, memory integrity off | Observed: error screenshot, `msinfo32` before and after |
| A4 | Windows edition | n/a | Docker Desktop is not supported on Windows Server; the WSL2 backend needs Windows 10/11 | Windows 11 Pro used | Docs |
| A5 | Disk size | 25 GB used | At least 64 GB is the Windows 11 requirement; 60 GB virtual disk used | See 2.1 | Observed: `host.disk_total_gb` 25 vs 60 |
| A6 | Memory the engine can use | Docker sees about 3.3 GB of the 4 GB VM | WSL2 default is 50% of Windows memory (documented). Docker reported 1.86 GiB before any `.wslconfig` existed; with an explicit `memory=2GB` it reports 1,906 MB, the same value | `%USERPROFILE%\.wslconfig` with `memory=2GB`, `processors=2`. A 3 GB variant was **not run** | Observed: `docker.ram_seen_mb` 3302 vs 1906 |
| A7 | Start at boot | systemd starts Docker at boot (`docker.boot_autostart=enabled`) | Docker Desktop starts when the user **signs in** (`enabled-at-user-sign-in`); after a VM reboot `docker ps` first failed with "cannot connect to ... dockerDesktopLinuxEngine" until Docker Desktop finished starting, then the containers came back by themselves because of `restart: unless-stopped` | None | Observed (Windows); Linux reboot test **Not run** |
| A8 | Privileges | User added to the `docker` group (root-equivalent) | PowerShell was run as Administrator for the install and the checks | Administrator PowerShell | Docs |
| A9 | Shell and tooling | bash, `curl`, `sha256sum` | PowerShell 5.1, `Invoke-WebRequest`, `Get-FileHash` | Two scripts with the same logic and report keys | Scripts |
| A10 | Line endings | LF; `config.env_has_crlf=0` | `.env` written by PowerShell/Notepad has CRLF (`config.env_has_crlf=20`); raw SHA-256 differs from Linux; the CRLF-normalised hash is identical. Compose still parsed the file correctly | Compare the normalised hash for the identity proof | Observed: `comparison.md`; E1 |
| A11 | `host.docker.internal` | Not defined by Docker Engine | Defined by Docker Desktop | `extra_hosts: host.docker.internal:host-gateway` in the shared compose file | Docs; E2 **Not run** |
| A12 | Network exposure | Published port reachable via Docker's iptables rules | Published through Docker Desktop's port forwarding (`0.0.0.0:8000->8000/tcp` was shown by `docker ps`) | `BIND_ADDRESS` in `.env` | Observed inside each VM only; access from the laptop and firewall tests **Not run** (E5) |
| A13 | Database storage | Named volume | Named volume inside the WSL2 disk | Named volume `pgdata` on both | E6 **Not run** |
| A14 | Licensing | Ubuntu and Docker Engine are free | Windows 11 Pro; activation status **[CONFIRM: activated / not activated (an "Activate Windows" watermark was visible)]**; Docker Desktop in the Personal plan | n/a | Observed |
| A15 | Log growth on a small disk | json-file with rotation | same | `logging.options max-size 10m, max-file 3` in the shared compose file | compose file |
| A16 | DNS | VM's DNS worked | The VM's DNS server timed out and returned only IPv6 records and timed out for the IPv4 lookup; `docker pull` failed with `no such host` | Public DNS 8.8.8.8 and 1.1.1.1 set on the VM's Ethernet adapter; afterwards `nslookup` returned IPv4 addresses and pulls succeeded | Observed: `nslookup` before and after |
| A17 | Health-check timeout | The image's built-in check (5 s timeout) passed | The same check exceeded 5 s repeatedly (probe durations 4 to 19 s), so Docker marked the healthy API as `unhealthy` and `verify.ps1` failed | Windows-only override file `docker-compose.windows.yml` (probe timeout 30 s, interval 60 s, start period 120 s); the shared compose file is unchanged | Observed: `docker inspect ... .State.Health` log |
| A18 | Storage speed | Fast enough; `/health` 13 ms | The VM's virtual disk sits on a spinning HDD; PostgreSQL showed `fsync` stalls of 10 to 20 s and a 14.7 s shutdown checkpoint; Task Manager shows the disk type as HDD | None; documented as a limitation | Observed: `docker logs boutique-deploy-db-1` |
| A19 | CPU and memory contention | Low: `api` 0.24%, `db` 15.3% at sampling | High: Task Manager showed 77% CPU with spikes to 100% and 78% memory use (3.1 of 4.0 GB); `db` 87% (161% in run 1). Only 837 MB RAM free after deployment | Closed other applications (a browser was open in the VM); waited for the system to settle before testing | Observed: `stats.*`, Task Manager screenshot |
| A20 | PowerShell execution policy | not applicable | Scripts were blocked until `Set-ExecutionPolicy -Scope Process Bypass` was run, and this setting only lasts for the current window | Run it in each new PowerShell window | Observed |
| A21 | Docker Desktop "Resource Saver" | not applicable | Docker Desktop displayed "Resource Saver mode", which pauses the engine when idle, so the first command after idle time is slow | Should be disabled for benchmarks; its effect was not measured | Observed (status bar) |

## 6. Ablation experiments (table B)

Method for every experiment: (1) make sure the baseline stack is healthy (`verify` = PASS), (2) change **one** thing, (3) record what happens on **both** VMs,
(4) restore the baseline and confirm PASS again. Only the observations that were actually made are reported; the others are marked **Not run**.

### E1. Line endings (adjustment A10) — partly observed
The CRLF difference occurred naturally, so it was observed without a forced change.

| | Observed on Linux | Observed on Windows |
|---|---|---|
| `.env` line endings (`config.env_has_crlf`) | 0 | 20 |
| Raw `.env` SHA-256 | `b7343e7a...f6694` | `3a56f2fd...da982` (different) |
| Hash after converting CRLF to LF | identical (comparison printed `True`) | identical |
| Did Compose still load the values? | yes | yes: both containers started and all service checks passed |
| Forced CRLF on `deploy.sh`; BOM test | **Not run** | **Not run** |

Conclusion: CRLF changes the hash, so a plain hash cannot prove two files are the same across the two systems; the line endings must be normalised first. Docker Compose tolerated CRLF in `.env` on Windows.

### E2. Without `extra_hosts` (adjustment A11) — **Not run**
### E3. Start at boot (adjustment A7) — partly observed

| | Linux | Windows |
|---|---|---|
| Containers back after reboot | **Not run** | Yes, but only after Docker Desktop started at sign-in; right after sign-in `docker ps` failed to connect to the engine pipe, a few minutes later both containers showed `health: starting` |

### E4. WSL2 memory limit (adjustment A6, Windows only) — partly observed

| Key | Linux | Windows without `.wslconfig` | Windows with `memory=2GB` |
|---|---|---|---|
| Memory seen by Docker | 3,302 MB | 1.86 GiB (about 1,906 MB) | 1,906 MB |
| `host.ram_available_mb` | 1,959 | not recorded | 837 |
| `overhead.engine_mem_mb` | 154 | not recorded | 837 |
| `deploy.seconds` | 165 | not recorded | 288 (run 1, failed) / 693 (run 2, failed) |

The default and the explicit 2 GB limit gave the same value on this 4 GB VM. A larger limit (3 GB) was **Not run**, because the VM had only 4 GB in total.

### E5. Network exposure and firewall (adjustment A12) — **Not run**
The API was reached only from inside each VM (`http://localhost:8000/docs`). Access from the laptop and firewall rules were not tested.

### E6. Database storage: named volume vs bind mount (adjustment A13) — **Not run**
Both deployments used the named volume `pgdata`.

## 7. Measurements (table C)

From the `EXPECTED DIFF` table of `reports/comparison.md` (single measurements, taken once the stack had settled).

| Measure | Linux | Windows |
|---|---|---|
| Deployment time (`deploy.seconds`) | 165 s | 288 s (run 1, with 2 failed checks); 693 s (run 2, API unhealthy); the PASS run used `verify.ps1` only, so not measured |
| RAM visible to Docker (`docker.ram_seen_mb`) | 3,302 MB | 1,906 MB |
| RAM free after deployment (`host.ram_available_mb`) | 1,959 MB | 837 MB |
| Engine overhead (`overhead.engine_mem_mb`) | 154 MB | 837 MB |
| `api` memory / CPU | 69.77 MiB, 0.24% | 73.95 MiB, 4.36% |
| `db` memory / CPU | 26.73 MiB, 15.31% | 36.9 MiB, 86.97% |
| `/health` latency (`latency.health_ms`) | 13 ms | 1,038 ms (13,549 ms in run 1) |
| Create-category latency | 27 ms | 4,403 ms (11,866 ms in run 1) |
| Image size (`image.size_mb`) | 301 MB | 301 MB |

These are single requests on a freshly started stack, not benchmarks; proper percentiles are measured in Tasks 5 and 6.

## 8. Conclusions

The image, the compose file and the environment variables were identical on both VMs: the image digest and the compose hash match exactly, and the `.env`
content is identical once CRLF line endings are normalised (the raw hash differs because the Windows file has CRLF). All nine service checks passed on both systems, so the
application behaves the same way on native Docker Engine and on Docker Desktop with WSL2. The differences that could not be avoided are the engine architecture
(the Windows containers run inside a WSL2 VM nested inside the Windows VM), the start-at-sign-in behaviour of Docker Desktop, the 50% default memory limit of WSL2,
and the larger disk required by Windows 11. The experiments confirmed several adjustments: nested virtualization had to be enabled and the host's own hypervisor
disabled, public DNS had to be set on the Windows VM, and the API health check needed a longer timeout on Windows. Several planned experiments (E2, E5, E6,
the Linux side of E3, the 3 GB variant of E4) were not run and are therefore not claimed. The resource cost of the Windows stack on a 4 GB VM is much higher:
the engine used about 837 MB against 154 MB, only 837 MB of RAM remained free against 1,959 MB, `/health` took about 1,000 ms against 13 ms, and
the first deployment took between 288 s and 693 s against 165 s, with a deployment that needed several corrections to reach PASS.

## 9. Threats to validity
* The Windows engine runs inside a WSL2 VM that itself runs inside a VirtualBox VM (nested virtualization) on a 2-core laptop, so timings are far higher than on bare-metal Windows.
* The VMs sit on a hard disk drive; database start-up and `fsync` times would be lower on the SSD assumed by the specification.
* Single runs on one laptop; latencies are single requests on a just-started stack and include cold-start effects.
* The Windows PASS depended on a Windows-only health-check override; the base compose file and the image were unchanged.
* The two VMs ran one at a time, but Windows may have received less real CPU time because other applications were running on the host and in the VM.
* The `.env` for Windows was recreated by hand from `.env.example`, not copied byte for byte; the CRLF-normalised hash was used to show the content is identical.
* Windows 11 build 22000 in the VM differs from the host's build 22631; activation status is **[CONFIRM]**.
* The disk sizes differ from the specification and from each other by design (section 2.1).
