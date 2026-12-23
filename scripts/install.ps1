# Lints, tests, then copies the addon into the game's AddOns folder so it can be
# tried with /reload. Nothing is installed if a check fails.
# Usage:  powershell -File scripts/install.ps1 [-AddOnsPath <path>]
param(
    [string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$name = "OneMoreRun"

if (-not (Test-Path $AddOnsPath)) { throw "AddOns folder not found: $AddOnsPath" }

Push-Location $repo
try {
    & luacheck . --no-color -q
    if ($LASTEXITCODE -ne 0) { throw "luacheck failed; nothing was installed." }
    & busted
    if ($LASTEXITCODE -ne 0) { throw "busted failed; nothing was installed." }
} finally { Pop-Location }

$dest = Join-Path $AddOnsPath $name
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $repo "$name.toc"), (Join-Path $repo "Bindings.xml"), (Join-Path $repo "LICENSE") $dest
Copy-Item (Join-Path $repo "src") $dest -Recurse
# Only the addon's own sounds: media/examples and media/drafts hold other people's audio.
New-Item -ItemType Directory -Force (Join-Path $dest "media") | Out-Null
Copy-Item (Join-Path $repo "media\*.mp3") (Join-Path $dest "media")
Copy-Item (Join-Path $repo "media\*.tga") (Join-Path $dest "media")

# Forever reads the AddOns folder again on /reload, so new files and a new addon
# load without a restart (tried with the farm kit's new files and bindings).
Write-Host "Installed to $dest - type /reload in game."
