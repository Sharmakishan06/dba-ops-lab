"""Run a local, disposable PostgreSQL maintenance workshop."""
import argparse
import os
from pathlib import Path
import subprocess
import uuid

IMAGE = 'dba-ops-lab:local'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['learn', 'verify'], nargs='?', default='learn')
    parser.add_argument('--refresh', action='store_true', help='Refresh the patch and upgrade images')
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parent)
    if os.environ.get('DOCKER_HOST'):
        parser.error('Unset DOCKER_HOST and use a local Docker context.')
    endpoint = subprocess.check_output(
        ['docker', 'context', 'inspect', '--format', '{{.Endpoints.docker.Host}}'],
        text=True).strip()
    if not endpoint.startswith(('unix:///', 'npipe:////./pipe/')):
        parser.error('Select a local Docker context.')
    build = ['docker', 'build', '-t', IMAGE]
    if args.refresh:
        build.append('--pull')
    subprocess.run([*build, '.'], check=True)
    name = 'ops-practice-' + uuid.uuid4().hex[:12]
    tty = ['-it'] if args.mode == 'learn' else []
    try:
        return subprocess.call(['docker', 'run', '--name', name, '--rm', *tty,
                                '--network', 'none', '--cap-drop', 'ALL',
                                '--security-opt', 'no-new-privileges', '--shm-size', '256m',
                                IMAGE, args.mode])
    finally:
        subprocess.run(['docker', 'rm', '-fv', name], capture_output=True)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except FileNotFoundError:
        raise SystemExit('Install Docker and start the engine first.')
    except subprocess.CalledProcessError as exc:
        raise SystemExit(exc.returncode)
    except KeyboardInterrupt:
        raise SystemExit(130)
