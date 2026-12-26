# The PC's fallback for GitHub's own online update (.github/workflows/flb-update.yml, app/flb-ci.ps1), which needs no PC.
# Keeps the site on the newest "Forever Leveling BiS" addon data. Run by the Windows scheduled task
# "WoW Forever BiS - addon update" (every hour and at logon; see register-addon-task.ps1).
# When the installed addon's version differs from the one in app/flb-items.json it imports the addon
# (import-flb.ps1), rebuilds every list (fetch.ps1) and publishes them only when every check passes:
#   1. the lists are complete (check-data.ps1): every spec, faction, tier and slot, every item with a source
#   2. the site's picks are the addon's own (flb-check\check.ps1: the addon's real code run outside the game,
#      with every file of it that can change a score), and the addon has no file the site does not know yet
# Otherwise the update is HELD: the old lists stay live, the new ones are put back, and logs\held.txt says why.
# A held version is not tried again every hour; once it is fixed (or looked at), run this with -Force, or
# with -Accept to publish it despite differences the FLB check found. Afterwards it checks the live site has them.
# Log and reports in the project's logs folder (not published): addon-update.log, addon-check.txt (FLB check),
# lists-check.txt (completeness and the BiS changes), held.txt.
param([string]$AddOn = '', [switch]$Force, [switch]$DryRun, [switch]$Accept)
# No -AddOn given: use the World of Warcraft folder on whichever drive it is on
if (-not $AddOn) { $AddOn = Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path $_.Root 'World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $AddOn) { exit 0 } }   # addon (or drive) not there
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
# in the project, not %LOCALAPPDATA%: the scheduled task and Claude (whose AppData is its own copy) both see it
$logDir = Join-Path $repo 'logs'; New-Item -ItemType Directory -Force $logDir | Out-Null
$log = Join-Path $logDir 'addon-update.log'; $heldFile = Join-Path $logDir 'held.txt'
function Write-Log($m) { Add-Content -Path $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $m) -Encoding UTF8 }
function Get-Imported { $t = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'flb-items.json')); [regex]::Match($t, 'Forever Leveling BiS (v[\d.]+)').Groups[1].Value }
function Undo-Lists { git checkout -q -- data addon app/flb-weights.json app/flb-items.json app/flb-enchants.json }
function Invoke-Step([string]$script, [string[]]$a) { & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot $script) @a }

$toc = Join-Path $AddOn 'ForeverLevelingBiS.toc'
if (-not (Test-Path $toc)) { exit 0 }                                    # addon (or drive) not there
$installed = ((Get-Content $toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()
if (-not ($Force -or $Accept) -and $installed -eq (Get-Imported)) { exit 0 }           # nothing new
if (-not ($Force -or $Accept) -and (Test-Path $heldFile) -and (Get-Content $heldFile -TotalCount 1) -eq "held $installed") { exit 0 }   # held: waits for a look
# GitHub looks for new versions online by itself (.github/workflows/flb-update.yml, every 3 hours): this PC only steps in for a
# version the author's release page does not have, or when that page cannot be read
if (-not ($Force -or $Accept)) {
    $online = ''; try { $online = "$(& (Join-Path $PSScriptRoot 'flb-online.ps1') -VersionOnly)" } catch { }
    if ($online -match '^v[\d.]+$' -and [version]$online.Substring(1) -ge [version]$installed.Substring(1)) { exit 0 }
}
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
    if (-not ($Force -or $Accept) -and $installed -eq (Get-Imported)) { Write-Log "$installed was already imported"; exit 0 }
    $was = Get-Imported
    Write-Log "addon $installed found (site has $was) - importing"

    Invoke-Step 'import-flb.ps1' @('-AddOn', $AddOn)
    if ($LASTEXITCODE) { Write-Log 'import failed - will try again next hour'; Undo-Lists; exit 1 }
    Invoke-Step 'fetch.ps1' @('-Quiet')
    $why = @()
    # 1. complete lists, and what changed (against the published ones)
    $lists = @(Invoke-Step 'check-data.ps1' @('-Report', (Join-Path $logDir 'lists-check.txt'))); $listsCode = $LASTEXITCODE
    $changes = "$(@($lists | Where-Object { "$_" -like 'BiS changes:*' })[0])" -replace '^BiS changes:\s*', '' -replace '\s*\(.*$', ''
    if ($listsCode -eq 1) { $why += "the lists are not complete (logs\lists-check.txt)" }
    # 2. the addon's own picks
    $chk = @(Invoke-Step 'flb-check\check.ps1' @('-AddOn', $AddOn)); $chkCode = $LASTEXITCODE
    $chk | Set-Content -Path (Join-Path $logDir 'addon-check.txt') -Encoding UTF8
    $chkLast = "$(@($chk)[-1])"
    switch ($chkCode) {
        0 { }
        1 { if (-not $Accept) { $why += "the site's picks differ from the addon's own ($chkLast; logs\addon-check.txt)" } }
        4 { $why += "the addon has new files the site does not read yet ($(@($chk | Where-Object { "$_" -like 'NEW FILE*' }).Count); logs\addon-check.txt)" }
        default { $why += "the FLB check could not run: $chkLast" }
    }
    Write-Log "lists check: $(if ($listsCode -eq 1) { 'PROBLEMS' } else { 'complete' }), $changes BiS change(s); FLB check: $chkLast"

    if ($listsCode -eq 5) { Undo-Lists; Write-Log "not saved: a guide or Wowhead could not be read - will try again next hour"; exit 1 }
    if ($why.Count) {
        Undo-Lists
        @("held $installed", "$(Get-Date -Format 'yyyy-MM-dd HH:mm')  Forever Leveling BiS $installed was NOT published (the site stays on $was):") + @($why | ForEach-Object { "  - $_" }) +
            @('', 'Once fixed or looked at: powershell -File app\addon-update.ps1 -Force   (or -Accept to publish despite the FLB check)') | Set-Content -Path $heldFile -Encoding UTF8
        Write-Log "HELD $installed - $($why -join '; ')"
        exit 1
    }
    if ($DryRun) { Write-Log "dry run OK: every check passed, $changes BiS change(s) (not saved)"; Undo-Lists; exit 0 }
    git add data addon app/flb-weights.json app/flb-items.json app/flb-enchants.json
    git commit -q -m "Forever Leveling BiS $installed imported (automatic, every check passed: $changes BiS changes)"
    git push -q
    if ($LASTEXITCODE) { git pull -q --rebase --autostash; git push -q }
    if ($LASTEXITCODE) { Write-Log 'push failed - the commit is saved locally: run git push'; exit 1 }
    Remove-Item $heldFile -ErrorAction SilentlyContinue
    Write-Log "published $installed"
    # the live site has it? (GitHub Pages builds in a minute or two)
    $stamp = [regex]::Match([IO.File]::ReadAllText((Join-Path $repo 'data\data.js')), '"fetchedAt":"[^"]*"').Value
    $live = $false
    for ($i = 0; $i -lt 20 -and -not $live; $i++) {
        Start-Sleep 30
        try { $live = (Invoke-WebRequest -UseBasicParsing "https://striatus-claudeai.github.io/wow-forever-bis/data/data.js?$(Get-Random)").Content.Contains($stamp) } catch { }
    }
    Write-Log $(if ($live) { "live on the site" } else { "NOT live on the site after 10 minutes - check the Pages build on GitHub" })
}
catch { Write-Log "FAILED: $($_.Exception.Message) - nothing published"; Undo-Lists; exit 1 }
finally { Remove-Item $lock -ErrorAction SilentlyContinue }
