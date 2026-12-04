# Deploy the Boutique API on a Linux VM and a Windows VM: step-by-step evidence guide

You will create **two virtual machines**, deploy the **same image, same `.env`, same Compose file** on both, prove both are healthy,
and write the comparative / ablation study (`docs/DEPLOYMENT_STUDY.md`). Take screenshots with **Windows + Shift + S**.

| Evidence required | Where you get it |
|---|---|
| VM specifications | Part 3 (hypervisor settings + commands inside each VM) |
| Deployment scripts | `deploy/linux/*.sh`, `deploy/windows/*.ps1`, `deploy/docker-compose.yml` (Part 8) |
| Screenshots of successful deployments | Parts 4 and 5 |
| Service health verification | Parts 4, 5 and 6 (`verify` reports + `compare_reports.py`) |
| Ablation study of all differences and OS-specific adjustments | Part 7 + `docs/DEPLOYMENT_STUDY.md` |

## What the files do

```
deploy/
  docker-compose.yml        ONE file for both machines (db + api, published image from Docker Hub)
  .env.example              copy to .env; the SAME .env goes on both VMs
  linux/install-docker.sh   installs native Docker Engine + Compose (Ubuntu)
  linux/deploy.sh           pull image, start stack, wait for healthy, run verify
  linux/verify.sh           health checks + environment report  -> reports/linux-<host>.txt
  windows/install-docker.ps1  enables WSL2 and installs Docker Desktop (run as Administrator)
  windows/deploy.ps1        same steps as deploy.sh
  windows/verify.ps1        same checks and SAME report format -> reports/windows-<host>.txt
  windows/wslconfig.example optional WSL2 memory tuning (used in an ablation experiment)
  compare_reports.py        compares the two reports -> reports/comparison.md
```

> **Tested here:** the scripts' logic was run against the real API (Linux script directly; Windows script under PowerShell 7 with the Windows-only
> commands replaced by stand-ins), the comparison tool, and all syntax checks. **Not tested:** real Docker installs, WSL2, Docker Desktop and the
> hypervisors, because this environment has no Docker engine and no Windows. If a step fails on your VM, paste the error and I will fix it.

---

## Part 0: Push the new files to GitHub first (so the VMs can download them)

On your laptop, in `C:\Users\Supremo\boutique-api` (the zip `boutique-api-deployment.zip` contains only the new and changed files, so copying it over the project is safe):
```powershell
Expand-Archive -Path "$env:USERPROFILE\Downloads\boutique-api-deployment.zip" -DestinationPath "$env:USERPROFILE\unzipped-deploy" -Force
Copy-Item -Path "$env:USERPROFILE\unzipped-deploy\boutique-api\*" -Destination . -Recurse -Force
```
Then:
```powershell
git add -A
git commit -m "Add Linux/Windows deployment scripts and study"
git pull origin main --rebase
git push
```
Git may print messages about converting line endings (LF/CRLF) because of the new `.gitattributes`: that is expected and harmless.
Check on GitHub that the `deploy` folder exists. (Your real `.env` is never uploaded: it is in `.gitignore`.)

---

## Part 1: Check your laptop

Open PowerShell on your laptop:
```powershell
Get-ComputerInfo | Select-Object WindowsProductName, CsTotalPhysicalMemory, CsNumberOfLogicalProcessors
systeminfo | Select-String "Hyper-V Requirements" -Context 0,4
```
* **RAM:** two VMs of 4 GB each need about 8 GB plus Windows itself. With **16 GB or more** you can run both at once. With **8 GB** run them **one at a time** (finish Linux, shut it down, then do Windows).
* **Edition:** *Pro / Enterprise / Education* can use **Hyper-V** (built in, recommended). *Home* cannot: use **VMware Workstation** (free for personal use; check the current licence).
* **Virtualization** must be enabled in the BIOS/UEFI (the `systeminfo` lines should say "Yes", or "A hypervisor has been detected").

> **Important spec deviation: the Windows VM disk.** Microsoft's Windows 11 requirements list **64 GB or more** of storage, 4 GB RAM and TPM 2.0
> ([Windows 11 requirements](https://learn.microsoft.com/windows/whats-new/windows-11-requirements)), and Docker Desktop's own prerequisite list says 8 GB of
> RAM ([Docker Desktop on Windows](https://docs.docker.com/desktop/setup/install/windows-install.md)). A **20 GB** Windows disk is not possible, so use
> **2 vCPU, 4 GB RAM and a 64 GB** (dynamically expanding, so it uses less real space on your laptop) disk for Windows, and keep **20 GB** for Linux.
> Write this down in the study as a documented deviation, not a failure. Also, Docker Desktop is **not supported on Windows Server**; use Windows 11 Pro/Enterprise/Education.

---

## Part 2: Create the two VMs

### Option A: Hyper-V (Windows Pro/Enterprise/Education)
1. Enable Hyper-V (PowerShell **as Administrator**), then restart:
   ```powershell
   Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
   ```
2. Download the ISOs: **Ubuntu Server 24.04 LTS** from <https://ubuntu.com/download/server> and **Windows 11 Enterprise (evaluation, 90 days)** from the Microsoft Evaluation Center <https://www.microsoft.com/evalcenter/>.
3. Open **Hyper-V Manager -> New -> Virtual Machine** and use:

| Setting | Linux VM `linux-docker` | Windows VM `win-docker` |
|---|---|---|
| Generation | 2 (turn **Secure Boot** template to *Microsoft UEFI Certificate Authority* for Ubuntu) | 2 |
| Memory | **4096 MB**, untick *Use Dynamic Memory* | **4096 MB**, untick *Use Dynamic Memory* |
| Processors (Settings -> Processor) | **2** virtual processors | **2** virtual processors |
| Virtual hard disk | **20 GB** | **64 GB** |
| Network | *Default Switch* | *Default Switch* |
| Extra | none | Settings -> Security -> tick **Enable Trusted Platform Module** |

4. **Nested virtualization for the Windows VM** (needed so WSL2 can run inside it). With the VM **turned off**, on your laptop in an **Administrator** PowerShell:
   ```powershell
   Set-VMProcessor -VMName "win-docker" -ExposeVirtualizationExtensions $true
   Get-VMProcessor -VMName "win-docker" | Select-Object VMName, ExposeVirtualizationExtensions
   ```
   The second command should show `True`. **Screenshot** it (this is part of the VM specification evidence).
5. Install the operating systems from the ISOs (Ubuntu: accept the defaults and tick *Install OpenSSH server*; Windows: pick **Windows 11 Enterprise**). Create a user and remember the password.

### Option B: VMware Workstation (any Windows edition)
Create two VMs with the same sizes. For the Windows VM open **Settings -> Processors** and tick **Virtualize Intel VT-x/EPT or AMD-V/RVI**. Give it a 64 GB disk.

### Option C: cloud VMs
Possible, but the Windows VM needs a size that supports nested virtualization and Docker Desktop is only licensed/supported in VMs under specific conditions. If you go this way, tell me and I will adapt the guide.

---

## Part 3: Record the VM specifications (evidence 1)

**Hypervisor view (on the laptop):** screenshot each VM's *Settings* summary (memory, processors, disk size), and the `Get-VM` output:
```powershell
Get-VM | Select-Object Name, ProcessorCount, @{n="MemoryGB";e={$_.MemoryStartup/1GB}}, State
Get-VMHardDiskDrive -VMName "linux-docker","win-docker" | Select-Object VMName, Path
```

**Inside the Linux VM:**
```bash
lsb_release -a; uname -r; lscpu | grep -E "^CPU\(s\)|Model name|Hypervisor"; free -h; df -h /
```
**Inside the Windows VM (PowerShell):**
```powershell
Get-ComputerInfo | Select-Object WindowsProductName, OsVersion, CsNumberOfLogicalProcessors, CsTotalPhysicalMemory
Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" | Select-Object Size, FreeSpace
```
Screenshot each. (Linux tip: if `df -h /` shows only about 10 GB on a 20 GB disk, the Ubuntu installer left half of the disk unused: run `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`.)

---

## Part 4: Linux VM deployment (evidence 2 and 3)

Find the VM's IP address (useful to open Swagger from your laptop): `ip -4 addr show | grep inet`.

1. Get the project and install Docker Engine:
   ```bash
   sudo apt-get update && sudo apt-get install -y git
   git clone https://github.com/macleanme1988/boutique-api.git
   cd boutique-api
   bash deploy/linux/install-docker.sh
   ```
   Log out and back in, then check `docker run --rm hello-world`. **Screenshot** the `docker --version` / `docker compose version` lines and `hello-world`.
2. Deploy:
   ```bash
   cd ~/boutique-api/deploy
   bash linux/deploy.sh
   ```
   This creates `.env` with a random password (**keep this same file for Windows**), pulls `meguu22/boutique-api:v1.0.0`, starts the stack, waits for *healthy*, and prints the verification report ending in `verdict=PASS`. **Screenshots:** the whole deploy output, and `docker compose ps` showing both services `healthy`.
3. Open Swagger. Inside the VM: `curl -s localhost:8000/health`. From your laptop browser: `http://<vm-ip>:8000/docs`. **Screenshot** (if the page does not load and `ufw` is on: `sudo ufw allow 8000/tcp`).
4. Keep the report: `deploy/reports/linux-<host>.txt`. Export `.env` for Windows as one safe line (avoids line-ending and encoding problems):
   ```bash
   base64 -w0 .env; echo
   ```
   Copy that line (do **not** share it publicly: it contains the database password).

---

## Part 5: Windows VM deployment (evidence 2 and 3)

1. Get the project (inside the Windows VM, PowerShell):
   ```powershell
   cd $HOME
   Invoke-WebRequest -Uri https://github.com/macleanme1988/boutique-api/archive/refs/heads/main.zip -OutFile boutique.zip
   Expand-Archive boutique.zip -DestinationPath . -Force
   Rename-Item boutique-api-main boutique-api
   cd boutique-api\deploy
   ```
   (If your repository is private, install Git for Windows and use `git clone`, or copy the zip into the VM.)
2. Put the **same `.env`** here (paste your base64 line between the quotes):
   ```powershell
   [IO.File]::WriteAllBytes("$PWD\.env", [Convert]::FromBase64String("PASTE-THE-LONG-LINE-HERE"))
   Get-FileHash .env -Algorithm SHA256
   ```
   The hash must equal Linux's `sha256sum .env`. **Screenshot both hashes**: this proves identical configuration.
3. Install WSL2 and Docker Desktop. Open PowerShell **as Administrator** in `...\boutique-api\deploy`:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\windows\install-docker.ps1
   ```
   Restart Windows if asked, run the script again if it says so, then start **Docker Desktop** from the Start menu, accept the agreement (you may skip signing in) and wait for *Engine running*.
   Docker Desktop -> Settings -> General: tick **Use the WSL 2 based engine** and **Start Docker Desktop when you sign in**. **Screenshot** that settings page and `docker --version`.
4. Deploy (normal PowerShell, in `deploy`):
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\windows\deploy.ps1
   ```
   **Screenshots:** the deploy output ending in `verdict=PASS`, `docker compose ps` (healthy), and `http://localhost:8000/docs` in the VM's browser.
5. Run `.\windows\verify.ps1` once more **as Administrator** if you want the WSL memory figure to be exact; keep `deploy\reports\windows-<host>.txt`.

---

## Part 6: Compare the two deployments (evidence 4)

Copy `windows-<host>.txt` to the Linux VM (or both reports to your laptop). Any method works: e.g. on Windows `Get-Content reports\windows-*.txt`, copy, and on Linux save as `reports/windows-<host>.txt`. Then:
```bash
cd ~/boutique-api/deploy
python3 compare_reports.py reports/linux-*.txt reports/windows-*.txt
```
It prints and saves `reports/comparison.md`. The first block says either **configuration and image are IDENTICAL; all service checks pass on both**, or lists what differs. **Screenshot** the top of the result and the *MUST MATCH* table (same `image.repo_digest`, same `.env` and compose hashes, all checks PASS).

---

## Part 7: The ablation study

Open `docs/DEPLOYMENT_STUDY.md`. It contains the differences already documented, and **six experiments** (E1 to E6). For each one: change one thing, observe, record the result, then restore the setting. The study explains what to type and what to record; **only write what you actually observed**.

---

## Part 8: Save the evidence

Create `docs/deployment-evidence/linux`, `docs/deployment-evidence/windows`, put your screenshots and the two report files there, then:
```powershell
git add -A
git commit -m "Add Linux/Windows deployment evidence and comparative study"
git pull origin main --rebase
git push
```

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Hyper-V cannot start the Windows VM / WSL2 says virtualization is not enabled | Shut the VM down and run the `Set-VMProcessor ... -ExposeVirtualizationExtensions $true` command again (Part 2, step 4). Make sure dynamic memory is off. |
| `install-docker.ps1`: "no hypervisor detected" | Same as above. |
| Docker Desktop is slow or crashes on 4 GB | Expected: Docker lists 8 GB as the prerequisite. Try `windows\wslconfig.example` (this is ablation experiment E4), or give the VM 6 GB and document it. |
| `bash\r: No such file` / `$'\r': command not found` on Linux | A script has Windows line endings (see E1). Fix: `sed -i 's/\r$//' file`. |
| `permission denied` talking to Docker on Linux | Log out and back in so the `docker` group applies, or run `newgrp docker`. |
| Port 8000 not reachable from the laptop | Linux: `sudo ufw allow 8000/tcp`. Windows: see E5. |
| `verify` reports `FAIL` | Run `docker compose --env-file .env logs --tail 50` and send me the output. |
