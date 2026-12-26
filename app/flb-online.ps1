# Downloads the newest "Forever Leveling BiS" release from its author's own release page on GitHub
# (thunder426/ForeverLevelingBiS-releases: "Release downloads ... for WowUp and manual installs"), the same zip as on
# CurseForge, and unpacks it into -Out. Prints the addon's folder. The addon's data is used with the author's permission.
# -VersionOnly: only prints the newest version (v1.22.0). Keep this file ASCII-only (PowerShell 5.1).
param([string]$Out = '', [switch]$VersionOnly)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$repo = 'thunder426/ForeverLevelingBiS-releases'
$h = @{ 'User-Agent' = 'bis-lists-updater'; Accept = 'application/vnd.github+json' }
if ($env:GH_API_TOKEN) { $h.Authorization = "Bearer $env:GH_API_TOKEN" }     # (GitHub's own job token: only a higher request limit)
$rel = Invoke-RestMethod -UseBasicParsing -TimeoutSec 60 -Headers $h -Uri "https://api.github.com/repos/$repo/releases/latest"
$ver = "$($rel.tag_name)"
if ($ver -notmatch '^v\d+(\.\d+)+$') { throw "unexpected release name '$ver'" }
if ($VersionOnly) { $ver; exit 0 }
if (-not $Out) { throw 'pass -Out <folder>' }
$asset = @($rel.assets | Where-Object { $_.name -match '^ForeverLevelingBiS-v[\d.]+-forever\.zip$' })[0]
if (-not $asset) { throw "release $ver has no addon zip" }
New-Item -ItemType Directory -Force $Out | Out-Null
$zip = Join-Path $Out 'addon.zip'; $dir = Join-Path $Out $ver
Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Headers @{ 'User-Agent' = 'bis-lists-updater' } -Uri $asset.browser_download_url -OutFile $zip
if ($asset.digest -match '^sha256:([0-9a-f]{64})$') { if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $Matches[1]) { throw 'the download does not match its checksum' } }
if (Test-Path $dir) { Remove-Item $dir -Recurse -Force -Confirm:$false }
Expand-Archive -Path $zip -DestinationPath $dir
Remove-Item $zip -Confirm:$false
$addon = Join-Path $dir 'ForeverLevelingBiS'
$toc = Join-Path $addon 'ForeverLevelingBiS.toc'
if (-not (Test-Path $toc)) { throw 'the zip has no ForeverLevelingBiS folder' }
$tv = ((Get-Content $toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()
if ($tv -ne $ver) { throw "release $ver holds addon $tv" }
$addon
