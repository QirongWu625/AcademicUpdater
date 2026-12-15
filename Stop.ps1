$ErrorActionPreference = 'Stop'
# Stopping the owning Windows task also stops recovery, until the next start/login.
$task=Get-ScheduledTask -TaskName AcademicUpdater -ErrorAction SilentlyContinue
$legacy=Join-Path $PSScriptRoot 'Start.ps1'
$launcher=Join-Path $PSScriptRoot 'Start-Background.pyw'
if($task -and @($task.Actions | Where-Object {
    $_.Arguments -like ('*'+[WildcardPattern]::Escape($launcher)+'*') -or
    ($_.Arguments -like ('*'+[WildcardPattern]::Escape($legacy)+'*') -and $_.Arguments -like '*-Managed*')
}).Count -gt 0){
    Stop-ScheduledTask -TaskName AcademicUpdater
}
# Legacy tasks and virtual-environment launchers can leave a supervisor child.
$defaultData=[regex]::Escape((Join-Path $PSScriptRoot 'data'))
$defaultSupervisor='\s-I\s+"?'+[regex]::Escape($launcher)+'"?(?:\s+--port 8765 --data-dir "?'+$defaultData+'"?\s*)?$'
Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe'" | Where-Object {
    $_.CommandLine -and $_.CommandLine -match $defaultSupervisor
} | ForEach-Object { Stop-Process -Id $_.ProcessId -ErrorAction SilentlyContinue }
$statePath = Join-Path $PSScriptRoot 'data\server.json'
if (-not (Test-Path -LiteralPath $statePath)) { Write-Output 'AcademicUpdater is not running.'; exit }
$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$appProcess = Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$state.pid)" -ErrorAction SilentlyContinue
$entry = Join-Path $PSScriptRoot 'run.py'
if ($appProcess -and $appProcess.CommandLine.Contains($entry)) {
    Stop-Process -Id ([int]$state.pid)
    Write-Output 'AcademicUpdater stopped. Your database is preserved. / 应用已停止，数据已保留。'
} else { Write-Output 'No matching AcademicUpdater process is running.' }
