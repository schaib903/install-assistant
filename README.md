# Freeware Install Assistant

Cross-platform install assistant for common freeware.
Automatically detects the operating system and installs missing programs via the respective package manager.

Repo: [github.com/schaib903/install-assistant](https://github.com/schaib903/install-assistant) (public)

---

## Files

| File | Platform | Package manager |
|---|---|---|
| `01_install-windows.ps1` | Windows 10/11 | winget |
| `01_install-linux.sh` | Debian / Ubuntu / Mint | apt |
| `00_setup-windows.ps1` | Windows 10/11 | winget |
| `02_update-windows.ps1` | Windows 10/11 | winget |
| `03_move-user-folders-windows.ps1` | Windows 10/11 | – |

---

## Setup Assistant (Windows Bootstrap)

`00_setup-windows.ps1` is a standalone script for bootstrapping a new Windows machine – independent of the freeware installer. It checks and, if needed, installs the **bootstrap set**:
- **winget** (Windows Package Manager) – automatically registered or downloaded from GitHub if missing
- **Git** (via winget)
- **GitHub CLI** (`gh`, via winget) – needed for signing in to GitHub and cloning the repo
- **install-assistant repo** – signs in to GitHub via `gh auth login` (if not already signed in), determines the owner dynamically (`gh api user`), and clones this repo via `gh repo clone` into a subfolder next to the script
- **Claude Code CLI** (via winget)

These components enable access to/download of repositories. As with the freeware installer, it first checks what's already installed – only the missing components are offered for selection (individually, "all", or "none").

Usage:
```powershell
.\00_setup-windows.ps1
```

> **Note:** If PowerShell refuses to run with an execution policy error, see [Execution Policy](#prerequisites) under Prerequisites.

## Updating Programs and PC-Check

`02_update-windows.ps1` keeps only the **catalog programs** from `01_install-windows.ps1` up to date (via `winget upgrade`) – not every winget package on the machine. Programs that aren't installed are skipped; winget itself decides whether an update is needed (already-current programs are reported as "already up to date", not an error).

Usage:
```powershell
.\02_update-windows.ps1
```

At the end of a manual run, the script asks (if not already set up) whether it should run automatically **every day** (10:00 AM, caught up later if the PC was off) via the Windows Task Scheduler, and puts a **"PC-Check"** shortcut on the desktop. Alternatively, use the parameters directly:

```powershell
.\02_update-windows.ps1 -Register     # sets up the daily task + desktop shortcut without asking
.\02_update-windows.ps1 -Check        # PC-Check (German, for end users) - what the desktop shortcut runs
.\02_update-windows.ps1 -Status       # shows whether the task is registered, its last/next run and last result
.\02_update-windows.ps1 -Unregister   # removes the task, the stable copy, status.json and the shortcut
.\02_update-windows.ps1 -Silent       # unattended run without prompts (used by the scheduled task)
```

### PC-Check (desktop shortcut)

Meant for end users without IT knowledge, so its output is **German**. It shows a traffic light per item and an overall verdict:

| Area | Red / yellow when … |
|---|---|
| Programs | updates available, last automatic run older than 3 days or failed, task not set up |
| Windows version | Windows 10, or the Windows 11 version is out of support (dates in `$SupportEnde`) |
| Windows Update | updates pending; last successful install older than 40 / 60 days |
| Reboot | reboot pending, or no reboot for more than 14 days |
| Antivirus | no active antivirus, signatures outdated, Defender real-time protection off |
| Firewall | Windows Firewall off for a network profile (unless a third-party firewall is active) |
| BitLocker | system drive not encrypted (other drives only as info) |
| Disk space | every drive with total / used / free / % free; red below 10 % free |

Afterwards it offers to install program updates right away (by starting the scheduled task – no UAC prompt) and to open Windows Update if Windows updates or a reboot are pending.

The **daily unattended run** writes its result to `%ProgramFiles%\install-assistant\status.json`, runs the same checks and shows a **Windows notification only if something is red** – so the user doesn't have to remember to click the shortcut.

> **Note:** For reliable unattended updates of programs that require elevation, the scheduled task runs with the highest privileges. Setting up the task (`-Register` or the prompt at the end) therefore only works reliably if PowerShell was started as Administrator for that step. This assumes the user is an administrator on the machine (typical for a personal notebook).

> **Note on the stable copy:** `-Register` copies `02_update-windows.ps1` to `%ProgramFiles%\install-assistant\02_update-windows.ps1` and points the scheduled task and the desktop shortcut at that copy, not at the script's original location. That means you can safely delete or move the cloned repo folder afterward. Re-running `-Register` (e.g. after pulling an updated version of this script) refreshes the copy and replaces the old weekly task (and the old copy under `%LOCALAPPDATA%`) from earlier versions. The copy deliberately lives in Program Files: the task runs it with Administrator rights, so it must not be in a folder that normal programs can write to.

> **Note:** If PowerShell refuses to run with an execution policy error, see [Execution Policy](#prerequisites) under Prerequisites.

## Moving User Folders

`03_move-user-folders-windows.ps1` is a standalone script for moving your Windows user folders – Desktop, Documents, Downloads, Pictures, Music, Videos, and Favorites – to another partition. OneDrive, Saved Games, Searches, Contacts, and Links are intentionally excluded (see the note below). Separate from the bootstrap set, since it touches real user data and can be needed/run independently of it. It first shows the available drives with free space, checks whether there's enough space at the target, and warns (with a per-folder yes/no prompt) if a folder is currently backed up via OneDrive or isn't at its standard location (e.g. it was already redirected or migrated before).

> **Note on folder scope:** OneDrive, Saved Games, Searches, Contacts, and Links aren't included. OneDrive is excluded because moving it can conflict with OneDrive's own synchronization; the other four simply aren't relocatable via the same mechanism this script uses (a standard Windows profile has no registry entry for them to redirect).

Usage:
```powershell
.\03_move-user-folders-windows.ps1
```

> **Important:** Moving user folders touches real user data. Before the actual move, the script shows the full plan (old path → new path, required disk space) and requires explicit confirmation.

> **Note:** If PowerShell refuses to run with an execution policy error, see [Execution Policy](#prerequisites) under Prerequisites.

---

## Bootstrap Kit for a New Machine

A fresh Windows install doesn't have Git yet, so the repo can't be cloned there. For exactly this case there's the `bootstrap/` folder with two files that travel together to the new machine (USB drive, network share, cloud storage):

| File | Purpose |
|---|---|
| `bootstrap/00_setup-windows.ps1` | Runs the bootstrap set (winget, Git, GitHub CLI, repo clone, Claude Code CLI) |
| `bootstrap/CLAUDE.md` | Automatically read when `claude` is started in this folder, and instructs Claude Code to fetch this repo via `git clone` |

**Flow on the new machine:**
1. Copy both files from `bootstrap/` into an empty folder
2. Run `.\00_setup-windows.ps1` (installs winget, Git, GitHub CLI, Claude Code CLI, and clones this repo, among other things) – on a fresh Windows install the PowerShell execution policy is usually not yet unlocked, see [Execution Policy](#prerequisites) under Prerequisites
3. Start `claude` in the same folder – it automatically reads the `CLAUDE.md` there and clones this repo into a new subfolder (unless step 2 already cloned it)

> **Maintenance note:** `bootstrap/00_setup-windows.ps1` is a plain copy of the file in the root directory (no symlink, no build step). When you change the main script, update the copy in the `bootstrap/` folder too.

---

## Included Programs

Two profiles: **Office** is always offered; **Developer** only if you answer yes at startup or pass `-Developer` (Windows) / `--developer` (Linux).

| Program | Profile | Windows | Linux |
|---|---|---|---|
| Firefox | Office | ✅ (language auto-matched, see below) | ✅ |
| Google Chrome | Office | ✅ | ✅ |
| Brave Browser | Office | ✅ | ✅ (own apt repo) |
| Notepad++ | Office | ✅ | ❌ (Windows only) |
| VLC | Office | ✅ | ✅ |
| 7-Zip | Office | ✅ | ✅ (p7zip-full) |
| Adobe Acrobat Reader | Office | ✅ | ❌ (no official Linux reader anymore) |
| VS Code | Developer | ✅ | ✅ (Microsoft repo) |
| Git | Developer | ✅ | ✅ |
| Python 3.10–3.13 | Developer | ✅ | ✅ (deadsnakes PPA) |

> **Note on language:** all Windows packages except Firefox are language-neutral and automatically follow your Windows display language. Firefox's winget package is hardcoded to English (en-US); `01_install-windows.ps1` detects a German Windows display language and installs the separate German build (`Mozilla.Firefox.de`) instead — no configuration needed.

---

## Prerequisites

### Windows

- **Windows 10 (1709+) or Windows 11**
- **PowerShell 5.1 or newer** — preinstalled by default
- **winget (Windows Package Manager)** — preinstalled from Windows 11 onward;
  for Windows 10, install manually:
  → [https://aka.ms/getwinget](https://aka.ms/getwinget)
  Or via the Microsoft Store: update *App Installer*
- **Execution Policy** — unlock once if needed:
  ```powershell
  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
  ```

### Linux

- **Debian, Ubuntu, Linux Mint, or Pop!_OS** (or a compatible derivative)
- **bash** — present by default
- **apt / apt-get** — present by default
- **sudo** — the user must have sudo privileges
- **wget or curl** — for the Chrome download (usually present)
- **gpg** — for the VS Code repository (usually present)

---

## Usage

### Windows

Open a terminal (PowerShell) as a normal user and run:

```powershell
.\01_install-windows.ps1              # asks whether to include the developer tools
.\01_install-windows.ps1 -Developer   # includes them without asking
```

> **Note:** The script requests Administrator rights itself at startup (a single UAC prompt) so that individual program installs don't each pop up their own confirmation dialog. If you decline the prompt, the script continues without elevation, and some installs may then show extra prompts of their own.

### Linux

Make the script executable and run it:

```bash
chmod +x 01_install-linux.sh
./01_install-linux.sh               # asks whether to include the developer tools
./01_install-linux.sh --developer   # includes them without asking
```

> **Important (transfer from Windows):** If the file was created on Windows and
> transferred to Linux via USB/FTP, the line endings need to be converted:
> ```bash
> sed -i 's/\r//' 01_install-linux.sh
> # or alternatively:
> dos2unix 01_install-linux.sh
> ```

---

## Flow

```
1. Platform and package manager are detected
2. System information is shown (hostname, OS, RAM, CPU)
   Profile: include the developer tools? (Office is always included)
3. Each program is checked for installation  →  ✅ / ❌
4. Selection: which of the missing programs should be installed?
   (individual numbers, "all", or "none")
5. Python version overview  →  select the desired version (or none) – developer profile only
6. Prompt: install additional freeware that isn't on the
   list? (name + winget ID or apt package name)
7. Summary of all selected programs  →  single confirmation (Y/N)
8. All selected programs are installed
9. Final report: what was installed, what failed
```

---

## Updating with Claude Code

The scripts are structured so that Claude Code can easily read,
understand, and extend them in a targeted way.

### Prerequisite

[Claude Code](https://claude.ai/code) installed and started in the project folder:

```bash
cd /path/to/folder
claude
```

### Recommended Prompts for Updates

#### Adding programs

```
Add the program "Thunderbird" to both scripts.
Windows: winget ID Mozilla.Thunderbird, path: C:\Program Files\Mozilla Thunderbird\thunderbird.exe
Linux: apt package thunderbird, command thunderbird
```

```
Add the following programs to the program list in both scripts:
- LibreOffice (winget: TheDocumentFoundation.LibreOffice / apt: libreoffice)
- GIMP (winget: GIMP.GIMP / apt: gimp)
- KeePassXC (winget: KeePassXCTeam.KeePassXC / apt: keepassxc)
Check installation status for each and install if needed.
```

#### Removing programs

```
Remove Google Chrome from both scripts. The user only wants Firefox offered.
```

#### Updating Python versions

```
Update the Python version list in both scripts.
Remove Python 3.10 (end of life) and add Python 3.14.
winget ID: Python.Python.3.14
apt package: python3.14 (via deadsnakes PPA)
```

#### New feature: program updates

```
Add an optional update feature to both scripts after installation.
Windows: winget upgrade --all --silent
Linux: sudo apt-get upgrade -y
The user should be asked beforehand whether to run updates (Y/N).
```

#### New feature: uninstall

```
Based on 01_install-windows.ps1, create a new script
uninstall-windows.ps1 that can uninstall all listed programs.
The user should be able to individually select which programs to remove.
winget command: winget uninstall --id <ID> --silent
```

#### Adjust language

```
Create a German version of both scripts. All output, prompts, and
messages should be in German. Filenames: install-windows-de.ps1
and install-linux-de.sh. Content and logic stay identical.
```

#### Add logging

```
Add a logging feature to both scripts.
After installation, a log file should be created:
- Windows: install_log_<date>.txt in the same folder
- Linux:   install_log_<date>.txt in the same folder
Content: date/time, hostname, OS, what was installed, what failed.
```

#### Look up a winget ID

```
Look up the correct winget ID for the program "Obsidian" and add it
to the program list in 01_install-windows.ps1.
Also check whether an apt package exists for Ubuntu and add it to 01_install-linux.sh.
```

#### Improve error handling

```
Improve error handling in 01_install-windows.ps1:
if winget fails for a package, automatically start a second
attempt without the --silent flag, so the user can operate the
installer window manually.
```

#### Test the script (dry run)

```
Add a --dry-run parameter to both scripts.
When the script is started with the parameter (e.g. .\01_install-windows.ps1 --dry-run),
only the installation status should be shown, without installing anything.
```

---

## Structure Notes (for Claude Code)

The scripts are deliberately structured linearly so that changes are easy to make:

- **Programs** are defined as an array/list at the start of the script → easy to add/remove
- **Special cases** (Chrome, Brave, VS Code, Python) have their own functions → easy to swap out
- **All visible output** (messages, prompts, comments) is in English and directly in the code → easy to translate. Internal function/variable names (e.g. `Pruefe-Winget`, `$Fehler`, Bash's `ROT`/`GRUEN`) are intentionally still German — a historical carryover from the original scripts, left as-is when the output was translated to keep the diff small. Don't "fix" this without being asked; it's not an oversight.
- **Colors** are defined as variables at the top (Bash) or passed as parameters (PowerShell)
- **Selection instead of all-or-nothing**: the user specifically chooses which of the
  missing programs to install (numbered selection, "all", or
  "none") – matching the existing Python version selection
- **Additional freeware**: at the end, the user is asked whether to install further
  programs that aren't on the fixed list (free-form
  entry of name + winget ID or apt package name)
- Adobe Acrobat Reader is only included in the Windows script, since Adobe no longer
  offers an official reader for Linux

---

## Open Items

Ideas for later, not implemented yet:

1. **Remote monitoring** – the daily run could ping an external service (e.g. healthchecks.io) so the maintainer gets an email when a PC stops reporting or reports a problem. Sends data to a third party, so it needs a decision on what is transmitted.
2. **Evaluate Winget-AutoUpdate (WAU)** – open-source tool (github.com/Romanitho/Winget-AutoUpdate) that does the daily winget update as SYSTEM with notifications and an allow-list. Possible replacement for the program-update part of `02_update-windows.ps1` (the PC-Check would stay).
3. **Linux automatic updates** – enable `unattended-upgrades` optionally from `01_install-linux.sh` instead of writing a separate Linux update script.
4. **TODO: fully secure setup of the daily update** – the current task runs elevated *in the user's context* and resolves `winget` via the user's PATH, so malware already running as that user could hijack the elevated run (see `CLAUDE.md`, `02_update-windows.ps1` architecture point 3). Steps to close this, most effective first:
   1. **Standard user for everyday work** – the person works with a normal account; a separate local admin account is used only for installs/`-Register`. Biggest single gain, independent of this repo (no silent elevation possible for malware at all).
   2. **Run the update task as SYSTEM** instead of the user (`New-ScheduledTaskPrincipal -UserId "SYSTEM" -RunLevel Highest`), calling winget by its protected path (`C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe`, newest version) instead of via PATH. Caveats to test: per-user installs (e.g. VS Code user setup) aren't visible to SYSTEM; winget under SYSTEM is officially "best effort". Alternative: adopt Winget-AutoUpdate (item 2), which already does exactly this.
   3. **Split elevated and non-elevated work** – only `winget upgrade` runs elevated; health check and notification run in a second, non-elevated task in the user's session (the toast only works there anyway once the update task runs as SYSTEM).
   4. **Verify the folder ACL** – `-Status` should check that `C:\Program Files\install-assistant` and the script are not writable by `Users`/`Authenticated Users` and warn otherwise.
   5. **Optional: sign the script** (Authenticode) and use `-ExecutionPolicy AllSigned` in the task instead of `Bypass`, so a modified copy no longer runs at all.

---

## License

Free to use for personal and commercial purposes.
