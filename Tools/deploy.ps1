<#
    deploy.ps1 - Copy this LibCompass checkout into a consumer addon's
    Libs\LibCompass-1.0 in the Forever AddOns folder (what the packager's
    externals would put there, for in-game testing of a dev copy).

    Copies only what runs in game: LibCompass-1.0.xml, every file it loads,
    LICENSE and the six textures. Refuses to copy a checkout missing any of
    them (a missing texture draws nothing, with no error), removes files the
    library no longer ships, and prints the commit so an in-game check can be
    tied to it.

    Consumers call it from their own deploy:
        pwsh ..\LibCompass\Tools\deploy.ps1 -Addon NodeRadar
        pwsh ..\LibCompass\Tools\deploy.ps1 -Addon GlassPearls -AddOnsPath "D:\...\_forever_\Interface\AddOns"
#>

param(
    [Parameter(Mandatory)][string]$Addon,
    [string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
    [string]$Lua = "C:\Program Files (x86)\Lua\5.1\lua.exe"
)

$ErrorActionPreference = "Stop"
$LibRoot = Split-Path -Parent $PSScriptRoot

# The textures LibCompass.lua names (tests/test_media.lua keeps this list honest).
$Textures = @("CompassShadow", "CompassLens", "CompassRim", "CompassArc", "CompassArrow", "CompassPill")

# --- Preflight: everything the XML loads, LICENSE, every texture.
$xmlPath = Join-Path $LibRoot "LibCompass-1.0.xml"
if (-not (Test-Path -LiteralPath $xmlPath)) { Write-Error "LibCompass-1.0.xml not found in $LibRoot"; exit 1 }
$xml = (Get-Content -LiteralPath $xmlPath -Raw) -replace '(?s)<!--.*?-->', ''
$scripts = @([regex]::Matches($xml, '<Script\s+file="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
if ($scripts.Count -eq 0) { Write-Error "LibCompass-1.0.xml lists no Script files"; exit 1 }
$files = @("LibCompass-1.0.xml", "LICENSE") + $scripts + ($Textures | ForEach-Object { "Media\$_.tga" })
$missing = @($files | Where-Object { -not (Test-Path -LiteralPath (Join-Path $LibRoot $_)) })
if ($missing.Count -gt 0) { Write-Error ("LibCompass checkout is incomplete, missing: " + ($missing -join ", ")); exit 1 }
$extra = @(Get-ChildItem -LiteralPath (Join-Path $LibRoot "Media") -Filter "*.tga" |
    Where-Object { $Textures -notcontains $_.BaseName } | ForEach-Object { $_.Name })
if ($extra.Count -gt 0) { Write-Error ("Media\ holds textures the code doesn't name: " + ($extra -join ", ")); exit 1 }

$luac = Join-Path (Split-Path -Parent $Lua) "luac.exe"
if (Test-Path -LiteralPath $luac) {
    Push-Location $LibRoot
    try {
        & $luac -p @scripts
        if ($LASTEXITCODE -ne 0) { Write-Error "luac -p failed on the LibCompass checkout"; exit 1 }
        Remove-Item -LiteralPath "luac.out" -ErrorAction SilentlyContinue
    } finally { Pop-Location }
} else {
    Write-Host "  luac -p SKIPPED (no $luac)" -ForegroundColor Yellow
}

$commit = "unknown"
try {
    $commit = (git -C $LibRoot rev-parse --short HEAD).Trim()
    if (git -C $LibRoot status --porcelain) { $commit += " (with uncommitted changes)" }
} catch { }

# --- Copy.
if (-not (Test-Path -LiteralPath $AddOnsPath)) { Write-Error "AddOns path not found: $AddOnsPath"; exit 1 }
# Absolute, so the stale-file sweep below compares like with like (with a
# relative path it matches nothing and deletes every file just copied).
$AddOnsPath = (Resolve-Path -LiteralPath $AddOnsPath).ProviderPath
$dest = Join-Path $AddOnsPath "$Addon\Libs\LibCompass-1.0"
Write-Host "Deploying LibCompass $commit -> $dest" -ForegroundColor Cyan
foreach ($f in $files) {
    $target = Join-Path $dest $f
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $LibRoot $f) -Destination $target -Force
}
# A file the library no longer ships must not linger where the client finds it.
$keep = $files | ForEach-Object { (Join-Path $dest $_).ToLowerInvariant() }
Get-ChildItem -LiteralPath $dest -File -Recurse | Where-Object { $keep -notcontains $_.FullName.ToLowerInvariant() } |
    ForEach-Object {
        Write-Host "  removing stale $($_.FullName.Substring($dest.Length + 1))" -ForegroundColor DarkYellow
        Remove-Item -LiteralPath $_.FullName -Force
    }
Write-Host "  $($scripts.Count + 2) files + $($Textures.Count) textures. In game: /reload"
