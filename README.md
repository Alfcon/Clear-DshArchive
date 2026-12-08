# Clear-DshArchive

Clears the **archived sessions** stored by **DeepSeek Harness (DSH)** on Windows.

When you archive a session in the DSH GUI, the session is hidden from the normal
list — but its files stay on disk. This program removes everything belonging to
those archived sessions, in one go, and empties the Archive list.

- Deleted files go to the **Windows Recycle Bin** (restorable).
- Works with both `powershell.exe` (5.1) and `pwsh` (7+).
- Nothing outside `%USERPROFILE%\.dsh` is touched.

---

## What "Archive" data exists on disk

DSH keeps all of its data in `%USERPROFILE%\.dsh`. Archived sessions leave
these artifacts behind:

| Artifact | Location |
| --- | --- |
| Session logs (compressed `.zstd` conversation files) | `.dsh\sessions\<workspace-folder>\<session-id>\` |
| Per-session projection cache | `.dsh\storages\session_projcache\sessions\<session-id>.json` |
| Archive list (source of truth for the GUI) | `.dsh\storages\workspace.json` → `global.archivedSessionIds` |

## Files in this folder

| File | Purpose |
| --- | --- |
| `Clear-DshArchive.ps1` | The program. Does all the work. |
| `Clear-DshArchive.cmd` | Double-click launcher; forwards arguments to the `.ps1`. |

---

## Requirements

- Windows 10/11
- PowerShell 5.1 or newer
- No administrator rights needed

---

## Usage

Open PowerShell in this folder and run:

```powershell
# 1. Preview — safe to run while DeepSeek Harness is open
.\Clear-DshArchive.cmd -WhatIf

# 2. Clear for real (close DeepSeek Harness first)
.\Clear-DshArchive.cmd

# 3. Clear for real even while DeepSeek Harness is running
.\Clear-DshArchive.cmd -Force
```

Or simply **double-click `Clear-DshArchive.cmd`** in File Explorer.

> **PowerShell tip:** the `.\` prefix is required for scripts in the current
> folder. `Clear-DshArchive.cmd` without `.\` gives
> *"The term ... is not recognized"*.

### Running the script directly

```powershell
.\Clear-DshArchive.ps1 -WhatIf
.\Clear-DshArchive.ps1 -Force
```

## Parameters

| Parameter | Description |
| --- | --- |
| `-DshRoot <path>` | DSH data folder to use. Default: `%USERPROFILE%\.dsh`. |
| `-WhatIf` | Preview only: lists what would be deleted; deletes nothing. |
| `-Force` | Proceed even while `DeepSeek Harness.exe` is running. |

---

## What the program does

1. Reads `storages\workspace.json` and collects every archived session ID.
2. Deletes each archived session's folder under `sessions\` (any workspace).
3. Deletes each archived session's record in `storages\session_projcache\sessions\`.
4. Removes the IDs from `global.archivedSessionIds` (and from any workspace
   `sessionIds` list that still references them) in `workspace.json`.
5. Removes workspace folders that became empty because their only session was
   archived.

All deletions are sent to the **Recycle Bin**. If the Recycle Bin is
unavailable, the program permanently deletes instead.

## Safety behavior

- **Running-app guard:** if a `DeepSeek Harness` process is detected, the
  program refuses to delete and exits with code `2` — unless you pass `-Force`
  (delete anyway) or `-WhatIf` (preview only). Close DSH first when possible,
  so the app cannot rewrite `workspace.json` from memory afterwards.
- **Idempotent:** with no archived sessions it prints *"Nothing to do"* and
  exits with code `0`.
- **Preview is accurate:** `-WhatIf` shows the same targets a real run would
  delete, including workspace folders that would become empty.

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Cleared successfully, nothing to do, or preview finished. |
| `2` | DeepSeek Harness is running; re-run with `-Force` or close it. |

---

## Verify the result

```powershell
# 1. Archive list should be empty
(Get-Content "$env:USERPROFILE\.dsh\storages\workspace.json" -Raw |
    ConvertFrom-Json).global.archivedSessionIds.Count   # expect 0

# 2. Deleted session folders are gone from the Recycle Bin / disk
Get-ChildItem "$env:USERPROFILE\.dsh\sessions"
```

If you cleared while DeepSeek Harness was open and the Archive list in the GUI
still shows entries, restart the app — the file on disk is already clean.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `The term 'Clear-DshArchive.cmd' is not recognized` | Use `.\Clear-DshArchive.cmd` (dot-slash prefix). |
| `running scripts is disabled on this system` | The `.cmd` launcher already uses `-ExecutionPolicy Bypass`. For direct `.ps1` runs: `Set-ExecutionPolicy -Scope Process Bypass`. |
| `Nothing to do: no archived sessions found` | Your archive list is already empty. |
| `DeepSeek Harness appears to be running` | Close the app, or use `.\Clear-DshArchive.cmd -Force`. |
| Files missing from Recycle Bin | A permanent delete fallback may have run; data is not recoverable. |

## License

MIT — see [LICENSE](LICENSE).
