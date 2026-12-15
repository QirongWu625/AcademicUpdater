param([switch]$NoBrowser,[switch]$Managed,[int]$Port=8765,[string]$DataDirectory='',[switch]$NoScheduler)
$ErrorActionPreference = 'Stop'
$appRoot = $PSScriptRoot
$appData = if($DataDirectory){$DataDirectory}else{Join-Path $appRoot 'data'}
New-Item -ItemType Directory -Force -Path $appData | Out-Null
$appPython = & (Join-Path $appRoot 'Get-AppPython.ps1')
$appURL = 'http://127.0.0.1:'+$Port
$entry = Join-Path $appRoot 'run.py'
$arguments = '"'+$entry+'" --port '+$Port+' --data-dir "'+$appData+'"'
if($NoScheduler){$arguments+=' --no-scheduler'}
function Test-AppHealth {
    try { return (Invoke-RestMethod -Uri "$appURL/api/health" -TimeoutSec 2).app -eq 'AcademicUpdater' } catch { return $false }
}
$background=Join-Path $appRoot 'Start-Background.pyw'
if($Managed){
    # Older scheduled tasks still invoke Start.ps1 until login startup is re-enabled.
    $options=@('--port', $Port, '--data-dir', $appData)
    if($NoScheduler){$options+='--no-scheduler'}
    & $appPython -I $background @options
    exit $LASTEXITCODE
}
$running=Test-AppHealth
if(-not $running){
    $task=Get-ScheduledTask -TaskName AcademicUpdater -ErrorAction SilentlyContinue
    $script=Join-Path $appRoot 'Start.ps1'
    $ours=$task -and @($task.Actions | Where-Object {
        $_.Arguments -like ('*'+[WildcardPattern]::Escape($background)+'*') -or
        ($_.Arguments -like ('*'+[WildcardPattern]::Escape($script)+'*') -and $_.Arguments -like '*-Managed*')
    }).Count -gt 0
    if($ours -and $task.State -ne 'Disabled' -and $Port -eq 8765 -and -not $DataDirectory -and -not $NoScheduler){
        Start-ScheduledTask -TaskName AcademicUpdater
    }else{
        Start-Process -FilePath $appPython -ArgumentList $arguments -WorkingDirectory $appRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $appData 'server.log') -RedirectStandardError (Join-Path $appData 'server-error.log') | Out-Null
    }
    for($attempt=0;$attempt -lt 60;$attempt++){
        Start-Sleep -Milliseconds 300
        if(Test-AppHealth){$running=$true;break}
    }
}
if(-not $running){throw 'AcademicUpdater did not start. See data/server-error.log and data/lifecycle.log.'}
if(-not $NoBrowser){Start-Process $appURL}
Write-Output "AcademicUpdater is running at $appURL"
