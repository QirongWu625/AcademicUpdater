"""Current-user Windows service supervision and login startup."""
import os
import subprocess
import threading
import time
import xml.etree.ElementTree as ET
from pathlib import Path, PureWindowsPath
from .network import AppError

KEY=r'Software\Microsoft\Windows\CurrentVersion\Run'
NAME='AcademicUpdater'
_cache=None
_cache_at=0
_guard=threading.Lock()


def command():
    script=Path(__file__).resolve().parents[1]/'Start.ps1'
    return subprocess.list2cmdline(['powershell.exe','-NoProfile','-WindowStyle','Hidden','-File',str(script),'-NoBrowser'])


def task_state(xml,script):
    ns={'t':'http://schemas.microsoft.com/windows/2004/02/mit/task'}
    root=ET.fromstring(xml)
    arguments=[x.text or '' for x in root.findall('t:Actions/t:Exec/t:Arguments',ns)]
    launcher=PureWindowsPath(script).with_name('Start-Background.pyw')
    windowless=any(str(launcher).casefold() in a.casefold() for a in arguments)
    owned=windowless or any(str(script).casefold() in a.casefold() for a in arguments)
    if not owned:return None
    enabled=root.findtext('t:Settings/t:Enabled','true',ns).lower()!='false'
    managed=windowless or any('-managed' in a.casefold() for a in arguments)
    return {'supported':True,'enabled':enabled,'managed':managed}


def _read_status():
    script=Path(__file__).resolve().parents[1]/'Start.ps1'
    try:
        result=subprocess.run(['schtasks.exe','/Query','/TN',NAME,'/XML'],capture_output=True,text=True,errors='replace',timeout=8,creationflags=subprocess.CREATE_NO_WINDOW)
        if result.returncode==0:
            info=task_state(result.stdout,script)
            if info is not None:return info
    except (OSError,subprocess.TimeoutExpired,ET.ParseError):pass
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,KEY) as key:value,_=winreg.QueryValueEx(key,NAME)
        return {'supported':True,'enabled':value==command()}
    except FileNotFoundError:return {'supported':True,'enabled':False}


def status():
    global _cache,_cache_at
    if os.name!='nt':return {'supported':False,'enabled':False}
    with _guard:
        if _cache is None or time.monotonic()-_cache_at>30:
            _cache=_read_status();_cache_at=time.monotonic()
        return dict(_cache)


def configure(enabled):
    global _cache
    if os.name!='nt':raise AppError('startup_unavailable')
    script=Path(__file__).resolve().parents[1]/'Configure-Startup.ps1'
    args=['powershell.exe','-NoProfile','-NonInteractive','-WindowStyle','Hidden','-File',str(script)]
    if not enabled:args.append('-Disable')
    try:
        result=subprocess.run(args,capture_output=True,timeout=30,creationflags=subprocess.CREATE_NO_WINDOW)
        if result.returncode:raise AppError('startup_configuration_failed','Windows could not update the startup task.')
    except (OSError,subprocess.TimeoutExpired) as exc:raise AppError('startup_configuration_failed','Windows startup configuration did not complete.') from exc
    with _guard:_cache=None
    return status()
