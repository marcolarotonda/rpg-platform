# Starts the demo over from scratch (Windows): what reset.sh does on Linux and macOS. Run by
# windows\reset.bat (double-click, or: windows\reset.bat [mock|real|all] [--yes] in the command prompt).
$ErrorActionPreference = 'Stop'
# the demo folder, where compose.yaml is
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)

# the Compose project of compose.yaml (name: rpg-demo): its volumes are <project>_<volume>
$project = 'rpg-demo'

$what = ''
$yes = $false
foreach ($arg in $args) {
    switch ($arg) {
        { $_ -in 'mock', 'real', 'all' } { $what = $arg }
        '--yes' { $yes = $true }
        default { Write-Host 'usage: reset.bat [mock|real|all] [--yes]'; exit 1 }
    }
}
if (-not $what) {
    Write-Host 'What do you want to start over?'
    Write-Host '  1) the invented data   2) the real data   3) everything'
    switch ("$(Read-Host '>')") {
        '1' { $what = 'mock' }
        '2' { $what = 'real' }
        '3' { $what = 'all' }
        default { Write-Host 'Answer 1, 2 or 3'; exit 1 }
    }
}

switch ($what) {
    'mock' { $volumes = @("${project}_pgdata-mock"); $desc = 'the characters and changes made with the invented data' }
    'real' { $volumes = @("${project}_pgdata-real"); $desc = 'the characters and changes made with the real data' }
    'all' { $volumes = @("${project}_pgdata-mock", "${project}_pgdata-real", "${project}_jwt-keys"); $desc = 'everything done in the demo, with both kinds of data' }
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Write-Host 'Docker is not installed'; exit 1 }
docker info *> $null
if ($LASTEXITCODE -ne 0) { Write-Host 'Docker is not running: start Docker Desktop and try again'; exit 1 }

if (-not $yes) {
    Write-Host "This deletes $desc, for both games. It cannot be undone."
    if ((Read-Host 'Type yes to continue') -ne 'yes') { Write-Host 'Nothing deleted.'; exit 0 }
}

# the volumes can be deleted only with the demo stopped (any value: only to read compose.yaml)
$env:GAME = 'warhammer'
$env:GAME_DATA = 'mock'
$env:COMPOSE_PROFILES = 'warhammer,lut'
docker compose down --remove-orphans

foreach ($v in $volumes) {
    docker volume inspect $v *> $null
    if ($LASTEXITCODE -eq 0) {
        docker volume rm $v | Out-Null
        Write-Host "Deleted: $v"
    }
}
Write-Host 'Done: the next start begins from scratch.'
