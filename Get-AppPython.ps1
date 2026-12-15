param([switch]$Windowless)
# Use the same Python installation for the scheduled launcher and the server.
$ErrorActionPreference = 'Stop'
$venv = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
$bundled = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
if (Test-Path -LiteralPath $venv -PathType Leaf) { $python = $venv }
elseif (Test-Path -LiteralPath $bundled -PathType Leaf) { $python = $bundled }
else {
    $python = (Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $python) { throw 'Install Python 3.11 or later, then run Start.cmd again.' }
}
if ($Windowless) {
    $python = Join-Path (Split-Path -Parent $python) 'pythonw.exe'
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) { throw "Windows login startup requires $python" }
}
return $python
