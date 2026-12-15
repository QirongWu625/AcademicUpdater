"""Windows login supervisor. Task Scheduler owns this process until it exits."""
import argparse
import datetime
import http.client
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import traceback

ROOT = Path(__file__).resolve().parent


def healthy(port):
    connection = http.client.HTTPConnection('127.0.0.1', port, timeout=2)
    try:
        connection.request('GET', '/api/health')
        response = connection.getresponse()
        return response.status == 200 and json.load(response).get('app') == 'AcademicUpdater'
    except (OSError, http.client.HTTPException, ValueError, AttributeError):
        return False
    finally:
        connection.close()


def supervise(data, port, no_scheduler):
    def record(message):
        with (data / 'lifecycle.log').open('a', encoding='utf-8') as log:
            print(datetime.datetime.now().astimezone().isoformat(), message, file=log)

    pythonw = Path(sys.executable).with_name('pythonw.exe')
    command = [pythonw, ROOT / 'run.py', '--port', str(port), '--data-dir', data]
    if no_scheduler:
        command.append('--no-scheduler')
    out, err = data / 'server.log', data / 'server-error.log'
    delay = 5
    record(f'supervisor_started pid={os.getpid()}')
    while True:
        if healthy(port):
            time.sleep(5)
            continue
        for path in (out, err):
            if path.exists() and path.stat().st_size:
                shutil.copyfile(path, path.with_suffix('.log.previous'))
        started = time.monotonic()
        with out.open('wb') as stdout, err.open('wb') as stderr:
            with subprocess.Popen(command, cwd=ROOT, stdin=subprocess.DEVNULL,
                                  stdout=stdout, stderr=stderr,
                                  creationflags=subprocess.CREATE_NO_WINDOW) as child:
                record(f'server_started pid={child.pid}')
                code = child.wait()
        if time.monotonic() - started >= 300:
            delay = 5
        record(f'server_exited pid={child.pid} code={code} restart_seconds={delay}')
        time.sleep(delay)
        delay = min(300, delay * 2)


def main():
    import msvcrt

    parser = argparse.ArgumentParser()
    parser.add_argument('--port', type=int, default=8765)
    parser.add_argument('--data-dir', type=Path, default=ROOT / 'data')
    parser.add_argument('--no-scheduler', action='store_true')
    args = parser.parse_args()
    data = args.data_dir.resolve()
    data.mkdir(parents=True, exist_ok=True)
    try:
        with (data / 'supervisor.lock').open('a+b') as lock:
            lock.seek(0)
            try:
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            except OSError:
                return  # Another supervisor already owns this data directory.
            supervise(data, args.port, args.no_scheduler)
    except Exception:
        with (data / 'supervisor-error.log').open('a', encoding='utf-8') as log:
            traceback.print_exc(file=log)
        sys.exit(1)


if __name__ == '__main__':
    main()
