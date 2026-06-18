<div align="center">

# JumpCloud LAPS for Windows

**Local Administrator Password Solution for Windows — rotates the local admin password and stores it securely in the JumpCloud device record.**

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)](https://learn.microsoft.com/powershell/)
[![Platform](https://img.shields.io/badge/platform-Windows-0078D6?logo=windows&logoColor=white)](#prerequisites)
[![JumpCloud](https://img.shields.io/badge/JumpCloud-API-000000)](https://jumpcloud.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Maintenance](https://img.shields.io/badge/maintained-yes-brightgreen.svg)](#overview)

</div>

> 🍎 **Looking for the macOS version?** See
> [jumpcloud-laps-macos](https://github.com/rahultestingjc/jumpcloud-laps-macos).

---

## Overview

A **LAPS** (Local Administrator Password Solution) for Windows that uses **JumpCloud device
custom attributes as the password vault** — a self-hosted replacement for tools like VaultOne.

On each run the script ensures a managed local admin account exists, rotates its password to a
strong random value, and syncs that password to the device's JumpCloud record. If the sync
fails, it **rolls back** to the previous password (or surfaces a recovery password) so a device
is never left with a password that isn't vaulted.

> **Why it matters:** every Windows device ends up with a unique, regularly rotated local admin
> password, centrally retrievable from JumpCloud — no shared static admin password across the
> fleet.

---

## Table of Contents

- [Highlights](#highlights)
- [At a glance](#at-a-glance)
- [How it works](#how-it-works)
- [Repository structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Deployment](#deployment)
- [Configuration](#configuration)
- [Security notes](#security-notes)
- [License](#license)

---

## Highlights

- 🔑 **Unique, rotated admin password per device** — strong 12-char random password (guaranteed
  mix of upper/lower/digit/symbol) every run.
- 🗄️ **JumpCloud as the vault** — stored in the device's custom attributes, retrievable by admins.
- ↩️ **Safe rollback** — if the JumpCloud sync fails, restores the previous password; if there
  was none, prints the recovery password so access is never lost.
- 🧮 **Attribute-safe writes** — preserves any existing device attributes and updates only the
  LAPS entry.
- ⚡ **Lean and transient-safe** — fails fast if the device can't be fetched, and retries the
  sync once to ride out transient API errors.

---

## At a glance

| Script | Platform | What it does |
|--------|----------|--------------|
| [`JC-LAPS.ps1`](scripts/JC-LAPS.ps1) | Windows (PowerShell) | Rotates the local admin password and syncs it to the JumpCloud device record, with rollback on failure |

---

## How it works

```mermaid
flowchart TD
    A[Run via JumpCloud Command] --> B[Ensure local admin exists + in Administrators]
    B --> C[Fetch device from JumpCloud]
    C --> D{Fetch ok?}
    D -- No --> X[Fail fast]
    D -- Yes --> E[Read previous password from attributes]
    E --> F[Rotate local password - retry until set]
    F --> G[Build attributes array - preserve others]
    G --> H[PUT to JumpCloud - 1 retry + verify written]
    H -- ok --> M[Success]
    H -- fail --> R[Rollback to previous, or print recovery password]
```

---

## Repository structure

```
jumpcloud-laps-windows/
├── README.md
├── LICENSE
├── .gitignore
├── .gitattributes
└── scripts/
    └── JC-LAPS.ps1
```

---

## Prerequisites

- A Windows device **managed by JumpCloud** (enrolled agent).
- A JumpCloud **API key** with permission to read and update systems
  (`GET`/`PUT /systems/{id}`), since the password is stored in the device's custom attributes.
- The script runs with **administrative / SYSTEM** rights (it creates/manages a local admin
  account).

---

## Deployment

Dispatch from JumpCloud as a **Command** (run as `System`) targeting Windows devices.

1. In the JumpCloud Admin Console, create a new **Command** → **Windows** → select the
   **PowerShell** checkbox.
2. Paste the contents of [`JC-LAPS.ps1`](scripts/JC-LAPS.ps1).
3. Provide the configuration values (see [Configuration](#configuration)).
4. Run it on a schedule (e.g. recurring) or on demand to rotate and re-vault the password.

---

## Configuration

These placeholders at the top of the script are substituted by JumpCloud at dispatch time:

```powershell
$JC_ApiKey   = {{Apikey}}
$JC_SystemId = {{device.id}}
```

- **`{{Apikey}}`** — JumpCloud **Automation Variable** (admin-created); the real key is injected
  at dispatch time and never stored in source.
- **`{{device.id}}`** — **built-in** command variable, resolved automatically.
- **`$LocalAdmin`** — the managed admin account name (default `admin`); the JumpCloud attribute
  storing the password uses this same name.

> ⚠️ **Never commit a real API key.** Use a JumpCloud **Automation Variable** so the key is
> injected only at dispatch time.

> 🌍 **EU-region tenants:** if your JumpCloud org is in the EU region, change `$BaseUrl` in the
> script from `https://console.jumpcloud.com/api` to `https://console.eu.jumpcloud.com/api`.

---

## Security notes

- The rotated password is stored as a JumpCloud **device custom attribute**. Restrict which
  admins/roles can read device attributes accordingly — that is your vault access control.
- On rollback/recovery the script prints the password to the command output (visible in
  JumpCloud command results) as a deliberate last-resort recovery aid. Treat command output as
  sensitive and limit who can view it.
- Use an API key scoped to the **least privilege** needed (systems read/update).

---

## License

Released under the [MIT License](LICENSE).

---

<div align="center">

Built to keep JumpCloud-managed Windows devices secure with unique, rotating admin passwords. 🔐

</div>
