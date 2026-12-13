# Keeps the site on the newest "Forever Leveling BiS" addon data. Run by the Windows scheduled task
# "WoW Forever BiS - addon update" (every hour and at logon; see register-addon-task.ps1).
# When the installed addon's version differs from the one in app/flb-items.json it imports the addon
# (import-flb.ps1), rebuilds every list (fetch.ps1) and, if the result is complete, commits and pushes it.
# Otherwise it does nothing (it only reads one file). Log: %LOCALAPPDATA%\WowForeverBis\addon-update.log
param([string]$AddOn = '', [switch]$Force, [switch]$DryRun)
# No -AddOn given: use the World of Warcraft folder on whichever drive it is on
if (-not $AddOn) { $AddOn = Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path $_.Root 'World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $AddOn) { exit 0 } }   # addon (or drive) not there
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$logDir = Join-Path $env:LOCALAPPDATA 'WowForeverBis'; New-Item -ItemType Directory -Force $logDir | Out-Null
$log = Join-Path $logDir 'addon-update.log'
function Write-Log($m) { Add-Content -Path $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $m) -Encoding UTF8 }
function Get-Imported { $t = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'flb-items.json')); [regex]::Match($t, 'Forever Leveling BiS (v[\d.]+)').Groups[1].Value }

$toc = Join-Path $AddOn 'ForeverLevelingBiS.toc'
if (-not (Test-Path $toc)) { exit 0 }                                    # addon (or drive) not there
$installed = ((Get-Content $toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()
if (-not $Force -and $installed -eq (Get-Imported)) { exit 0 }           # nothing new
# the CurseForge app may still be writing the files: wait until they are a few minutes old
$newest = Get-ChildItem $AddOn -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($newest -and $newest.LastWriteTime -gt (Get-Date).AddMinutes(-5)) { exit 0 }

# one run at a time
$lock = Join-Path $logDir 'running.lock'
if ((Test-Path $lock) -and (Get-Item $lock).LastWriteTime -gt (Get-Date).AddHours(-2)) { exit 0 }
Set-Content $lock $PID
try {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
    Set-Location $repo
    $ErrorActionPreference = 'Continue'
    git pull -q --rebase --autostash
    if ($LASTEXITCODE) { Write-Log "git pull failed - will try again next hour"; exit 1 }
    if (-not $Force -and $installed -eq (Get-Imported)) { Write-Log "$installed was already imported"; exit 0 }
    Write-Log "addon $installed found (site has $(Get-Imported)) - importing"

    $oldSpecs = @(([IO.File]::ReadAllText((Join-Path $repo 'data\data.js')) -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '' | ConvertFrom-Json).specs.PSObject.Properties).Count
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'import-flb.ps1') -AddOn $AddOn
    if ($LASTEXITCODE) { Write-Log 'import failed'; git checkout -- app/flb-weights.json app/flb-items.json; exit 1 }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'fetch.ps1') -Quiet
    # compare the site's BiS picks with the new addon's own code (flb-check); a difference means the addon's
    # rules changed and flb-rank.ps1 needs a look - the lists are still published (the new data is still right)
    $chk = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'flb-check\check.ps1') -AddOn $AddOn)
    Write-Log "addon check: $(@($chk)[-1])$(if ($LASTEXITCODE -eq 1) { ' - see ' + (Join-Path $logDir 'addon-check.txt') })"
    $chk | Set-Content -Path (Join-Path $logDir 'addon-check.txt') -Encoding UTF8

    # save only a complete result (same rule as the daily GitHub job)
    $new = [IO.File]::ReadAllText((Join-Path $repo 'data\data.js')) -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '' | ConvertFrom-Json
    $errs = @($new.errors | Where-Object { $_ }); $newSpecs = @($new.specs.PSObject.Properties).Count
    if ($errs.Count -or $newSpecs -lt $oldSpecs) {
        Write-Log "not saved: $newSpecs of $oldSpecs specs, $($errs.Count) problem(s): $($errs -join '; ') - will try again next hour"
        git checkout -- data addon app/flb-weights.json app/flb-items.json; exit 1
    }
    if ($DryRun) { Write-Log "dry run OK: $newSpecs specs, no problems (not saved)"; git checkout -- data addon app/flb-weights.json app/flb-items.json; exit 0 }
    git add data addon app/flb-weights.json app/flb-items.json app/flb-enchants.json
    git commit -q -m "Forever Leveling BiS $installed imported (automatic)"
    git push -q
    if ($LASTEXITCODE) { git pull -q --rebase --autostash; git push -q }
    if ($LASTEXITCODE) { Write-Log 'push failed - the commit is saved locally: run git push'; exit 1 }
    Write-Log "published $installed"
}
finally { Remove-Item $lock -ErrorAction SilentlyContinue }
