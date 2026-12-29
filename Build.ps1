param([string]$UTDir)
$ErrorActionPreference = 'Stop'
if (!$UTDir) { $UTDir = (Read-Host 'UT99 installation folder (contains System)').Trim('" ') }
$sys = Join-Path $UTDir System
if (!(Test-Path "$sys\ucc.exe")) { throw 'System\ucc.exe is missing' }
$src = Join-Path $UTDir VixBot
if (Test-Path $src) { throw 'Move the existing UT99\VixBot source folder aside first. Extract this project outside UT99.' }
$id = [guid]::NewGuid().ToString('N')
$ini = "MakeVix$id.ini"
$old = "$sys\VixBot.u.$id.bak"
$lines = Get-Content "$sys\Default.ini"
if (!($lines -match '^EditPackages=Botpack\s*$')) { throw 'Cannot find Botpack in Default.ini' }
$lines | ForEach-Object {
    $_
    if ($_ -match '^EditPackages=Botpack\s*$') { 'EditPackages=VixBot' }
} | Set-Content "$sys\$ini" -Encoding Default
Push-Location $sys
try {
    Copy-Item "$PSScriptRoot\VixBot" $src -Recurse
    if (Test-Path VixBot.u) { Move-Item VixBot.u $old }
    & .\ucc.exe make "ini=$ini" -nohomedir | Tee-Object "$PSScriptRoot\build.log"
    if ($LASTEXITCODE -ne 0 -or !(Test-Path VixBot.u)) { throw 'UCC failed' }
    Copy-Item "$PSScriptRoot\System\VixBot.int" . -Force
    New-Item "$PSScriptRoot\dist\System" -ItemType Directory -Force | Out-Null
    Copy-Item VixBot.u,VixBot.int "$PSScriptRoot\dist\System" -Force
    Write-Host 'Installed. Select VIX - Adaptive Duelist under Mutators.'
} catch {
    if (Test-Path $old) { Move-Item $old "$sys\VixBot.u" -Force }
    throw
} finally {
    Remove-Item $ini -ErrorAction SilentlyContinue
    Remove-Item "$src\Classes\VixArena.uc" -ErrorAction SilentlyContinue
    foreach ($dir in @("$src\Classes",$src)) {
        if ((Test-Path $dir) -and !(Get-ChildItem $dir -Force)) { Remove-Item $dir }
    }
    Pop-Location
}
