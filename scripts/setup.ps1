# Fresh Windows box -> working emulator. Idempotent; rerun any time.
#   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $env:LOCALAPPDATA 's1c31-tools'
$renodeVer = '1.17.0'
$renodeDir = Join-Path $tools "renode\renode_$renodeVer-portable"

function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
        [Environment]::GetEnvironmentVariable('Path', 'User')
}

# The Store "python" alias resolves but is not an interpreter.
function Has($cmd) {
    $c = Get-Command $cmd -ErrorAction SilentlyContinue
    $c -and $c.Source -notlike '*\WindowsApps\*'
}

$pkgs = [ordered]@{
    'php'               = 'PHP.PHP.NTS.8.4'
    'git'               = 'Git.Git'
    'arm-none-eabi-gcc' = 'Arm.GnuArmEmbeddedToolchain'
    'make'              = 'ezwinports.make'
    'python'            = 'Python.Python.3.12'
}
Refresh-Path
foreach ($cmd in $pkgs.Keys) {
    if (Has $cmd) { continue }
    Write-Host "== winget $($pkgs[$cmd])"
    winget install --id $pkgs[$cmd] -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    Refresh-Path
}
# The Arm installer does not always touch PATH.
if (-not (Has 'arm-none-eabi-gcc')) {
    $gcc = Get-ChildItem "${env:ProgramFiles(x86)}\Arm GNU Toolchain arm-none-eabi", "$env:ProgramFiles\Arm GNU Toolchain arm-none-eabi" `
        -Recurse -Filter arm-none-eabi-gcc.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gcc) { throw 'arm-none-eabi-gcc not found after install' }
    $bin = $gcc.DirectoryName
    [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path', 'User') + ";$bin", 'User')
    Refresh-Path
}

if (-not (Test-Path "$renodeDir\renode.exe")) {
    Write-Host "== Renode $renodeVer portable"
    $zip = Join-Path $env:TEMP "renode-$renodeVer.windows-portable.zip"
    $tmp = Join-Path $tools 'renode\_x'
    curl.exe -L --fail -o $zip "https://github.com/renode/renode/releases/download/v$renodeVer/renode-$renodeVer.windows-portable.zip"
    if ($LASTEXITCODE) { throw 'Renode download failed' }
    Expand-Archive -Force $zip $tmp
    Move-Item (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName $renodeDir
    Remove-Item $tmp, $zip -Recurse -Force
}

Write-Host '== renode-test Python deps'
python -m pip install --user --disable-pip-version-check -q -r "$renodeDir\tests\requirements.txt"
if ($LASTEXITCODE) { throw 'pip install failed' }

Write-Host '== fw'
make -C (Join-Path $root 'fw')
if ($LASTEXITCODE) { throw 'fw build failed' }

# Writes %LOCALAPPDATA%\s1c31-tools\runtime\s1c31w74.repl with an absolute
# path to the peripheral script. renode scripts/run.resc and renode-test load
# that file. platform/s1c31w74.repl keeps a placeholder so no local path is
# committed.
Write-Host '== runtime artifacts'
$php = Join-Path $env:TEMP 's1c31_sync.php'
Set-Content -Encoding ASCII $php @'
<?php
require $argv[1] . '/web/lib/Renode.php';
$r = new Renode();
(new ReflectionMethod($r, 'syncArtifacts'))->invoke($r);
echo $r->runtime, PHP_EOL;
'@
php $php $root
if ($LASTEXITCODE) { throw 'runtime sync failed' }
Remove-Item $php

$props = Join-Path $root 'local.properties'
if (-not (Test-Path $props)) { Copy-Item (Join-Path $root 'local.properties.example') $props }
$dir = (Get-Content -Encoding UTF8 $props | Where-Object { $_ -match '^corium\.dir=' }) -replace '^corium\.dir=', '' -replace '\\\\', '\'
if ($dir -and -not (Test-Path $dir)) { Write-Warning "corium.dir does not exist: $dir" }

Write-Host "`nOK. php -S 127.0.0.1:8765 -t web   ->  http://127.0.0.1:8765"
