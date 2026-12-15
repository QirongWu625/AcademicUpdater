import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from academic_updater.startup import task_state


class StartupTests(unittest.TestCase):
    def xml(self,arguments,enabled='true'):
        return '<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Settings><Enabled>'+enabled+'</Enabled></Settings><Actions><Exec><Arguments>'+arguments+'</Arguments></Exec></Actions></Task>'

    def test_managed_task_is_enabled_and_owned_by_this_installation(self):
        self.assertEqual(task_state(self.xml('-File "C:\\App\\Start.ps1" -Managed -NoBrowser'),'c:\\app\\Start.ps1'),{'supported':True,'enabled':True,'managed':True})

    def test_disabled_task_is_not_reported_as_enabled(self):
        self.assertFalse(task_state(self.xml('-File "C:\\App\\Start.ps1" -Managed','false'),'C:\\App\\Start.ps1')['enabled'])

    def test_other_installation_is_not_claimed(self):
        self.assertIsNone(task_state(self.xml('-File "C:\\Other\\Start.ps1" -Managed'),'C:\\App\\Start.ps1'))

    def test_legacy_startup_distinguished_from_supervision(self):
        state=task_state(self.xml('-File "C:\\App\\Start.ps1" -NoBrowser'),'C:\\App\\Start.ps1')
        self.assertTrue(state['enabled']);self.assertFalse(state['managed'])

    def test_windowless_task_belongs_to_its_installation_only(self):
        xml = self.xml(r'-I "C:\My App\Start-Background.pyw"')
        self.assertTrue(task_state(xml, r'c:\my app\Start.ps1')['managed'])
        self.assertIsNone(task_state(xml, r'C:\Other\Start.ps1'))

    @unittest.skipUnless(os.name == 'nt', 'Windows Task Scheduler')
    def test_windowless_login_action_supervises_and_retries_without_console(self):
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(prefix='Academic Updater ') as directory:
            app = Path(directory)
            for name in ('Configure-Startup.ps1', 'Start-Background.pyw', 'Get-AppPython.ps1'):
                shutil.copyfile(root / name, app / name)
            # Use the test interpreter. Capture the action before task registration.
            script = app / 'Start.ps1'
            (app / 'run.py').write_text(
                'import ctypes, sys\n'
                'print(ctypes.windll.kernel32.GetConsoleCP(), flush=True)\n'
                'sys.exit(17)\n', encoding='ascii')
            capture = """
                $env:USERPROFILE = $PWD.Path
                $env:PATH = (Split-Path $env:TEST_PYTHON) + ';' + $env:PATH
                function Get-ScheduledTask {}
                function Register-ScheduledTask { throw 'Unexpected task registration' }
                function New-ScheduledTaskAction {
                    param($Execute, $Argument, $WorkingDirectory)
                    $PSBoundParameters | ConvertTo-Json -Compress
                    exit 0
                }
                .\\Configure-Startup.ps1
            """
            result = subprocess.run(
                ['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', capture],
                env={**os.environ, 'TEST_PYTHON': sys.executable}, cwd=app,
                capture_output=True, text=True, check=True, timeout=20)
            action = json.loads(result.stdout)
            self.assertEqual(Path(action['Execute']), Path(sys.executable).with_name('pythonw.exe'))
            self.assertEqual(Path(action['WorkingDirectory']), app)
            state = task_state(self.xml(action['Argument']), script)
            self.assertTrue(state['managed'] and state['enabled'])
            self.assertEqual(action['Argument'], f'-I "{app / "Start-Background.pyw"}"')
            # Keep this test independent of a running installation on port 8765.
            with socket.socket() as sock:
                sock.bind(('127.0.0.1', 0))
                port = sock.getsockname()[1]
            data = app / 'data'
            lifecycle = data / 'lifecycle.log'
            with subprocess.Popen(f'"{action["Execute"]}" {action["Argument"]} --port {port}',
                                  cwd=app) as proc:
                try:
                    deadline = time.monotonic() + 20
                    while time.monotonic() < deadline:
                        if lifecycle.exists() and 'code=17 restart_seconds=10' in lifecycle.read_text():
                            break
                        self.assertIsNone(proc.poll())
                        time.sleep(0.1)
                    else:
                        self.fail('The server did not restart after its first exit')
                    self.assertIn('code=17 restart_seconds=5', lifecycle.read_text())
                    for name in ('server.log.previous', 'server.log'):
                        self.assertEqual((data / name).read_bytes().strip(), b'0')
                finally:
                    proc.terminate()


if __name__=='__main__':unittest.main()
