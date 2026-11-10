param([switch]$NoBrowser,[switch]$Managed,[int]$Port=8765,[string]$DataDirectory='',[switch]$NoScheduler)
$ErrorActionPreference = 'Stop'
$appRoot = $PSScriptRoot
$appData = if($DataDirectory){$DataDirectory}else{Join-Path $appRoot 'data'}
New-Item -ItemType Directory -Force -Path $appData | Out-Null
$bundledPython = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
if (Test-Path -LiteralPath $bundledPython) { $appPython = $bundledPython }
else {
    $pythonCommand = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pythonCommand) { throw 'Install Python 3.11 or later, then run Start.cmd again.' }
    $appPython = $pythonCommand.Source
}
$appURL = 'http://127.0.0.1:'+$Port
$entry = Join-Path $appRoot 'run.py'
$arguments = '"'+$entry+'" --port '+$Port+' --data-dir "'+$appData+'"'
if($NoScheduler){$arguments+=' --no-scheduler'}
function Test-AppHealth {
    try { return (Invoke-RestMethod -Uri "$appURL/api/health" -TimeoutSec 2).app -eq 'AcademicUpdater' } catch { return $false }
}
function Write-Lifecycle([string]$message) {
    Add-Content -LiteralPath (Join-Path $appData 'lifecycle.log') -Value ((Get-Date).ToString('o')+' '+$message) -Encoding UTF8
}
if($Managed){
    # The Windows task owns this supervisor for the entire service lifetime.
    # It must not exit immediately after spawning the child process.
    $lockPath=Join-Path $appData 'supervisor.lock'
    try{$supervisorLock=[System.IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')}catch{exit 0}
    $delay=5
    try{
        Write-Lifecycle ('supervisor_started pid='+$PID)
        while($true){
            if(Test-AppHealth){Start-Sleep -Seconds 5;continue}
            foreach($log in @('server.log','server-error.log')){
                $logPath=Join-Path $appData $log
                if((Test-Path -LiteralPath $logPath) -and (Get-Item -LiteralPath $logPath).Length -gt 0){
                    Copy-Item -LiteralPath $logPath -Destination ($logPath+'.previous') -Force
                }
            }
            $started=Get-Date
            $child=Start-Process -FilePath $appPython -ArgumentList $arguments -WorkingDirectory $appRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $appData 'server.log') -RedirectStandardError (Join-Path $appData 'server-error.log') -PassThru
            Write-Lifecycle ('server_started pid='+$child.Id)
            $null=$child.Handle;$child.WaitForExit();$child.Refresh()
            $exitCode=$child.ExitCode
            if(((Get-Date)-$started).TotalMinutes -ge 5){$delay=5}
            Write-Lifecycle ('server_exited pid='+$child.Id+' code='+$exitCode+' restart_seconds='+$delay)
            $child.Dispose()
            Start-Sleep -Seconds $delay
            $delay=[Math]::Min(300,$delay*2)
        }
    }finally{
        Write-Lifecycle ('supervisor_stopped pid='+$PID)
        $supervisorLock.Dispose()
    }
    exit
}
$running=Test-AppHealth
if(-not $running){
    $task=Get-ScheduledTask -TaskName AcademicUpdater -ErrorAction SilentlyContinue
    $script=Join-Path $appRoot 'Start.ps1'
    $ours=$task -and @($task.Actions | Where-Object {$_.Arguments -like ('*'+$script+'*') -and $_.Arguments -like '*-Managed*'}).Count -gt 0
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
