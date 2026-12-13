# Starts the demo (Windows): what start.sh does on Linux and macOS. Run by Windows\start.bat
# (double-click, or: Windows\start.bat [warhammer|lut] [--real] in the command prompt).
$ErrorActionPreference = 'Stop'
# the demo folder, where compose.yaml is
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$game = ''
$gameData = 'mock'
foreach ($arg in $args) {
    switch ($arg) {
        { $_ -in 'warhammer', 'lut' } { $game = $arg }
        '--real' { $gameData = 'real' }
        default { Write-Host 'usage: start.bat [warhammer|lut] [--real]'; exit 1 }
    }
}
if (-not $game) {
    Write-Host "Which game?  1) Warhammer   2) L'Ultima Torcia"
    switch ("$(Read-Host '>')") {
        '1' { $game = 'warhammer' }
        '2' { $game = 'lut' }
        default { Write-Host 'Answer 1 or 2'; exit 1 }
    }
    if ($args.Count -eq 0) {
        Write-Host 'Which data?  1) invented (ready to use)   2) real (the files in the data folder)'
        switch ("$(Read-Host '>')") {
            '1' { $gameData = 'mock' }
            '2' { $gameData = 'real' }
            default { Write-Host 'Answer 1 or 2'; exit 1 }
        }
    }
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Host 'Docker is not installed: see https://docs.docker.com/get-docker/'; exit 1
}
docker info *> $null
if ($LASTEXITCODE -ne 0) { Write-Host 'Docker is not running: start Docker Desktop and try again'; exit 1 }
$version = (docker compose version --short 2>$null)
if ($LASTEXITCODE -ne 0) { Write-Host 'Docker Compose is missing: update Docker Desktop'; exit 1 }
$parts = $version.TrimStart('v').Split('.')
if ([int]$parts[0] -lt 2 -or ([int]$parts[0] -eq 2 -and [int]$parts[1] -lt 20)) {
    Write-Host "Docker Compose $version is too old (2.20 or later needed): update Docker Desktop"; exit 1
}

if ($gameData -eq 'real') {
    $zips = @(Get-ChildItem -Path data -Filter *.zip -ErrorAction SilentlyContinue)
    if (-not (Test-Path "data\$game\manifest") -and $zips.Count -eq 0) {
        Write-Host "No real data in the data folder ($root\data)."
        Write-Host "Copy there the files you received (rpg-data-$game.zip and rpg-data-$game-demo.zip),"
        Write-Host 'then start again. Or choose the invented data.'
        exit 1
    }
}

$env:GAME = $game
$env:GAME_DATA = $gameData
$port = if ($env:DEMO_PORT) { $env:DEMO_PORT } else { '8080' }
$url = "http://localhost:$port"

# what is running (another game or mode) stops first; the data stays in its volume
$env:COMPOSE_PROFILES = 'warhammer,lut'
docker compose down --remove-orphans
$env:COMPOSE_PROFILES = $game

$label = if ($gameData -eq 'real') { 'real' } else { 'invented' }
Write-Host "Starting $game with the $label data."
Write-Host 'The first time Docker downloads the images: a few minutes.'
docker compose up --detach --wait
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host 'The demo did not start. What went wrong is at the end of this log:'
    docker compose logs --tail 30
    exit 1
}

Write-Host ''
Write-Host "Ready: $url"
Write-Host 'Accounts: master@demo.local (game master), player@demo.local (player); password demo-password'
Write-Host 'Stop: stop.bat in the Windows folder'
Start-Process $url
