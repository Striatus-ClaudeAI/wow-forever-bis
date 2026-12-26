# The GitHub job behind .github/workflows/flb-update.yml: takes the unpacked addon (-AddOn), imports it, rebuilds every list
# and runs the same two checks as addon-update.ps1 on the PC. It writes nothing to the repository: the workflow's publish
# job does, and only when this says so in -Result:
#   ok <version>|<BiS changes>     every check passed: publish
#   held <version> + the reasons   a check failed: the published lists stay, the version is noted in app/flb-held.txt
#   retry <why>                    a guide or Wowhead could not be read: tried again at the next run
param([Parameter(Mandatory)][string]$AddOn, [Parameter(Mandatory)][string]$Result)
$app = $PSScriptRoot; Set-Location (Split-Path $app -Parent)
function Invoke-Step([string]$script, [string[]]$a) { & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $app $script) @a }
function Write-Result([string[]]$l) { [IO.File]::WriteAllLines($Result, $l, (New-Object Text.UTF8Encoding($false))); $l; exit 0 }
$ver = ((Get-Content (Join-Path $AddOn 'ForeverLevelingBiS.toc') | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()

Invoke-Step 'import-flb.ps1' @('-AddOn', $AddOn) | Out-Host
if ($LASTEXITCODE) { Write-Result @("held $ver", '  - the addon could not be imported (its files changed): see the run''s log') }
# the addon's own picks first: it needs no website
$chk = @(Invoke-Step 'flb-check\check.ps1' @('-AddOn', $AddOn)); $chkCode = $LASTEXITCODE; $chk | Out-Host
$why = @()
switch ($chkCode) {
    0 { }
    1 { $why += "the site's picks differ from the addon's own: $(@($chk)[-1])" }
    4 { $why += "the addon has new files the site does not know: $(@($chk | Where-Object { "$_" -like 'NEW FILE*' } | ForEach-Object { ("$_" -replace '^NEW FILE in the addon: ', '') -replace ' - may be.*$', '' }) -join ', ')" }
    default { $why += "the check against the addon could not run: $(@($chk)[-1])" }
}
if ($why.Count) { Write-Result (@("held $ver") + @($why | ForEach-Object { "  - $_" })) }
Invoke-Step 'fetch.ps1' @('-Quiet') | Out-Host
if ($LASTEXITCODE) { Write-Result @("retry fetching the lists failed") }
$lists = @(Invoke-Step 'check-data.ps1' @()); $code = $LASTEXITCODE; $lists | Out-Host
if ($code -eq 5) { Write-Result @('retry a guide or Wowhead could not be read') }
if ($code -notin 0, 3) { Write-Result (@("held $ver", '  - the lists have problems:') + @($lists | Where-Object { "$_" -match '^  \S' } | Select-Object -First 12)) }
$n = "$(@($lists | Where-Object { "$_" -like 'BiS changes:*' })[0])" -replace '^BiS changes:\s*', '' -replace '\s*\(.*$', ''
Write-Result @("ok $ver|$n")
