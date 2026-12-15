param([switch]$Disable)
$ErrorActionPreference='Stop'
$taskName='AcademicUpdater'
$script=Join-Path $PSScriptRoot 'Start.ps1'
$launcher=Join-Path $PSScriptRoot 'Start-Background.pyw'
$existing=Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if($existing -and -not @($existing.Actions | Where-Object {
    $_.Arguments -like ('*'+[WildcardPattern]::Escape($script)+'*') -or
    $_.Arguments -like ('*'+[WildcardPattern]::Escape($launcher)+'*')
}).Count){throw 'A different AcademicUpdater installation owns this task.'}
if($Disable){
    if($existing){Disable-ScheduledTask -TaskName $taskName | Out-Null}
}else{
    $taskUser=[System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    # A console executable can open Windows Terminal before -WindowStyle Hidden takes effect.
    $pythonw = & (Join-Path $PSScriptRoot 'Get-AppPython.ps1') -Windowless
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { throw "Missing launcher: $launcher" }
    $arguments = '-I "'+$launcher+'"'
    $action=New-ScheduledTaskAction -Execute $pythonw -Argument $arguments -WorkingDirectory $PSScriptRoot
    $trigger=New-ScheduledTaskTrigger -AtLogOn -User $taskUser
    $principal=New-ScheduledTaskPrincipal -UserId $taskUser -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Run AcademicUpdater after sign-in, supervise the server and recover unexpected exits.' -Force | Out-Null
}
# Remove the old duplicate login launcher only if it belongs to this installation.
$runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$legacy=(Get-ItemProperty -LiteralPath $runKey -Name $taskName -ErrorAction SilentlyContinue).$taskName
if($legacy -and $legacy.Contains($script)){Remove-ItemProperty -LiteralPath $runKey -Name $taskName}
Write-Output $(if($Disable){'Login startup disabled.'}else{'Managed login startup enabled.'})
