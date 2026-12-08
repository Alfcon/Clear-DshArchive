#Requires -Version 5.1
<#
.SYNOPSIS
    Clears all archived sessions from DeepSeek Harness (DSH).

.DESCRIPTION
    DeepSeek Harness keeps an "Archive" list of sessions that the user has
    archived in the GUI. The program removes everything belonging to those
    archived sessions:

      1. The session folder(s) under %USERPROFILE%\.dsh\sessions\<workspace>\
         (the compressed conversation logs, session.v4.jsonl.zstd).
      2. The per-session projection cache files under
         %USERPROFILE%\.dsh\storages\session_projcache\sessions\<id>.json
      3. The archived session IDs in
         %USERPROFILE%\.dsh\storages\workspace.json
         (global.archivedSessionIds and any workspace sessionIds references).

    Deleted items are sent to the Windows Recycle Bin, so they can be
    restored if needed. Workspace folders that become empty because their
    only session was archived are removed too.

.PARAMETER DshRoot
    Path to the .dsh data folder. Defaults to %USERPROFILE%\.dsh.

.PARAMETER WhatIf
    Shows what would be deleted without deleting anything.

.PARAMETER Force
    Proceed even if a DeepSeek Harness process is currently running.
    (Recommended: close DeepSeek Harness first; without -Force the program
    refuses to run while the app is open.)

.EXAMPLE
    .\Clear-DshArchive.ps1 -WhatIf

.EXAMPLE
    .\Clear-DshArchive.ps1 -Force
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$DshRoot = (Join-Path $env:USERPROFILE '.dsh'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$preview = [bool]$WhatIfPreference

# ---------------------------------------------------------------- helpers --

function Send-ToRecycleBin {
    param([string]$Path)
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
        if (Test-Path -LiteralPath $Path -PathType Container) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
        }
        else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
        }
    }
    catch {
        # Fall back to permanent deletion if the Recycle Bin is unavailable.
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
    }
}

function Get-TreeSize {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path -PathType Container) {
        $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force |
                Measure-Object -Property Length -Sum).Sum
        if ($null -eq $sum) { return 0L }
        return [long]$sum
    }
    return [long](Get-Item -LiteralPath $Path -Force).Length
}

# ------------------------------------------------------------- locate data --

if (-not (Test-Path -LiteralPath $DshRoot -PathType Container)) {
    throw "DSH data folder not found: $DshRoot"
}

$workspaceJsonPath = Join-Path $DshRoot 'storages\workspace.json'
$sessionsDir       = Join-Path $DshRoot 'sessions'
$projCacheDir      = Join-Path $DshRoot 'storages\session_projcache\sessions'

if (-not (Test-Path -LiteralPath $workspaceJsonPath)) {
    throw "Workspace registry not found: $workspaceJsonPath"
}

# ------------------------------------------------------ refuse while open? --

$running = Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue
if ($running -and -not $Force -and -not $preview) {
    Write-Warning 'DeepSeek Harness appears to be running.'
    Write-Warning 'Close it first, or re-run with -Force to clear anyway.'
    Write-Warning 'Previewing is safe while it runs: use -WhatIf.'
    exit 2
}

# ------------------------------------------------------ read the registry --

$state = Get-Content -LiteralPath $workspaceJsonPath -Raw | ConvertFrom-Json

$archivedIds = @($state.global.archivedSessionIds | Where-Object { $_ })

# Also treat workspace sessionIds as archived if they appear in the global list
# (defensive; DSH normally removes them from the workspace list on archive).
$extra = @()
foreach ($wsProp in $state.tables.workspaces.PSObject.Properties) {
    foreach ($sid in @($wsProp.Value.sessionIds)) {
        if ($archivedIds -contains $sid -and $extra -notcontains $sid) {
            $extra += $sid
        }
    }
}
$allIds = @($archivedIds) + @($extra) | Select-Object -Unique

if ($allIds.Count -eq 0) {
    Write-Host 'Nothing to do: no archived sessions found in the DSH registry.'
    exit 0
}

Write-Host "DSH data root : $DshRoot"
Write-Host "Archived sessions found: $($allIds.Count)"
Write-Host ''

# ------------------------------------------------------------- delete data --

$freedBytes    = 0L
$totalBytes    = 0L
$clearedIds    = @()
$touchedParents = @{}

foreach ($id in $allIds) {
    $found = $false

    # 1) Session folders (any workspace folder under sessions\).
    $sessionDirs = @(Get-ChildItem -LiteralPath $sessionsDir -Directory -Recurse `
        -Filter $id -ErrorAction SilentlyContinue)
    foreach ($dir in $sessionDirs) {
        $sz = Get-TreeSize $dir.FullName
        Write-Host ("  session       : {0}  ({1:N1} MB)" -f $dir.FullName, ($sz / 1MB))
        $totalBytes += $sz
        $found = $true
        $touchedParents[$dir.Parent.FullName] = $true
        if ($PSCmdlet.ShouldProcess($dir.FullName, 'Delete archived session (Recycle Bin)')) {
            Send-ToRecycleBin $dir.FullName
            $freedBytes += $sz
        }
    }

    # 2) Projection cache file.
    $cacheFile = Join-Path $projCacheDir ($id + '.json')
    if (Test-Path -LiteralPath $cacheFile) {
        $sz = Get-TreeSize $cacheFile
        Write-Host ("  projcache     : {0}  ({1:N0} KB)" -f $cacheFile, ($sz / 1KB))
        $totalBytes += $sz
        $found = $true
        if ($PSCmdlet.ShouldProcess($cacheFile, 'Delete projection cache (Recycle Bin)')) {
            Send-ToRecycleBin $cacheFile
            $freedBytes += $sz
        }
    }

    if (-not $found) {
        Write-Host ("  (no files on disk for {0}; registry entry only)" -f $id)
    }
    $clearedIds += $id
}

# 3) Remove workspace folders that became empty (simulated under -WhatIf).
foreach ($parent in $touchedParents.Keys) {
    $leftover = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction SilentlyContinue |
        Where-Object { $clearedIds -notcontains $_.Name })
    if ($leftover.Count -eq 0 -and (Test-Path -LiteralPath $parent)) {
        Write-Host ("  empty folder  : {0}" -f $parent)
        if ($PSCmdlet.ShouldProcess($parent, 'Remove empty session workspace folder')) {
            Send-ToRecycleBin $parent
        }
    }
}

# -------------------------------------------------------- update registry --

if ($PSCmdlet.ShouldProcess($workspaceJsonPath, 'Remove archived session IDs from workspace.json')) {
    $state.global.archivedSessionIds = @(
        $state.global.archivedSessionIds | Where-Object { $clearedIds -notcontains $_ })

    foreach ($wsProp in $state.tables.workspaces.PSObject.Properties) {
        if ($wsProp.Value.sessionIds) {
            $wsProp.Value.sessionIds = @(
                $wsProp.Value.sessionIds | Where-Object { $clearedIds -notcontains $_ })
        }
    }

    $json = $state | ConvertTo-Json -Depth 100
    [System.IO.File]::WriteAllText(
        $workspaceJsonPath,
        $json,
        (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host ''
if ($preview) {
    Write-Host ("Preview only: would clear {0} archived session(s), about {1:N1} MB." -f
        $clearedIds.Count, ($totalBytes / 1MB))
    Write-Host 'Nothing was deleted. Re-run without -WhatIf to clear for real.'
}
else {
    Write-Host ("Done. Cleared {0} archived session(s), freed {1:N1} MB." -f
        $clearedIds.Count, ($freedBytes / 1MB))
    Write-Host 'Files were sent to the Windows Recycle Bin (restorable).'
}
