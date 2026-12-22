"""Start disposable training environments and prepare the interactive shell."""
from pathlib import Path
import os
import re
import secrets
import subprocess as sp
import time

ROOT = Path(__file__).resolve().parent
IMAGES = {'postgres': 'dba-ops-lab:local', 'mysql': 'dba-ops-lab-mysql:local',
          'oracle': 'dba-ops-lab-oracle:local'}


def lessons(engine):
    path = ROOT / ('lab.sh' if engine == 'postgres' else f'lessons/{engine}.sh')
    raw = path.read_text(encoding='utf8')
    steps = []
    last = 0
    for m in re.finditer(r"^exercise '([^']+)' '([^']+)' <<'STEP'\n(.*?)\nSTEP$", raw, re.M | re.S):
        env = '\n'.join(x for x in raw[last:m.start()].splitlines() if x.startswith('export '))
        steps.append(dict(title=m[1], goal=m[2], code=m[3], env=env))
        last = m.end()
    return steps


BOOKS = {e: lessons(e) for e in IMAGES}


def script(engine):
    steps = BOOKS[engine]
    text = """umask 077
export HOME=/tmp/workshop
mkdir -p "$HOME"
cd "$HOME"
export TERM=xterm-256color
PS1='\\[\\e[1;36m\\]\\u@%s\\[\\e[0m\\]:\\w$ '
stage=1
""" % engine
    for i, item in enumerate(steps, 1):
        text += f"""cat > "$HOME/.step{i}" <<'END_LAB'
{item['code']}
END_LAB
"""
    text += 'prepare() {\ncase "$stage" in\n'
    for i, step in enumerate(steps, 1):
        if step['env']:
            text += f"{i}) {step['env']} ;;\n"
    text += """esac
}
next() {
  if [[ ! -f "$HOME/.step$stage" ]]; then echo 'Workshop complete.'; return; fi
  if (cd "$HOME" && bash -euo pipefail ".step$stage"); then
    echo "PASS  Exercise $stage"
    printf '\\033]777;%d\\007' "$stage"
    stage=$((stage+1))
    prepare
  else
    echo "Exercise $stage failed. Inspect the output or reset the sandbox."
    return 1
  fi
}
prepare
echo 'Linux shell ready. Type dba-tools for commands or next for the guided exercise.'
"""
    return text


def docker(*args, **opts):
    return sp.run(['docker', *args], capture_output=True, text=True, check=True, **opts).stdout.strip()


def local():
    if os.getenv('DOCKER_HOST') or not docker('context','inspect','--format','{{.Endpoints.docker.Host}}').startswith(('unix:///','npipe:////./pipe/')):
        raise RuntimeError('Choose a local Docker context and unset DOCKER_HOST.')


class Box:
    def __init__(self, engine):
        self.engine = engine
        self.name = 'ops-web-' + secrets.token_hex(8)
        self.cid = self.network = None

    def start(self):
        local()
        e = self.engine
        recipe = 'Dockerfile' if e == 'postgres' else f'Dockerfile.{e}'
        docker('build', '-f', recipe, '-t', IMAGES[e], '.', cwd=ROOT)
        if e == 'oracle':
            self.network = docker('network','create','--internal',self.name)
        args = ['run','--rm','-d','--network',self.network or 'none','--shm-size=1g',
                '--name',self.name,'--security-opt','no-new-privileges']
        env = os.environ.copy()
        if e == 'postgres':
            args += ['--cap-drop','ALL','--entrypoint','sleep',IMAGES[e],'infinity']
        elif e == 'mysql':
            args += ['--user','mysql','-e','MYSQL_ALLOW_EMPTY_PASSWORD=yes',IMAGES[e],'--skip-networking']
        else:
            env['ORACLE_PASSWORD'] = 'Ops7'+secrets.token_hex(12)
            args += ['-e','ORACLE_PASSWORD',IMAGES[e]]
        self.cid = docker(*args, env=env)
        if e != 'postgres':
            mark = 'DATABASE IS READY TO USE' if e == 'oracle' else 'MySQL init process done'
            for _ in range(480):
                if mark in docker('logs',self.cid):
                    if e == 'oracle' or sp.run(['docker','exec',self.cid,'mysqladmin','-uroot','ping'],capture_output=True).returncode == 0:
                        break
                time.sleep(1)
            else:
                raise RuntimeError('Database readiness timeout.')
        docker('exec','-i',self.cid,'bash','-c','umask 077; cat >/tmp/opsrc', input=script(e))

    def close(self):
        if self.cid:
            sp.run(['docker','rm','-fv',self.cid],capture_output=True)
            self.cid = None

        if self.network:
            sp.run(['docker','network','rm',self.network],capture_output=True)
            self.network = None

    def verify(self):
        try:
            self.start()
            cmd = 'source /tmp/opsrc; for i in {1..%d}; do next || exit 1; done' % len(BOOKS[self.engine])
            sp.run(['docker','exec',self.cid,'bash','-c',cmd],check=True)
        finally:
            self.close()


if __name__ == '__main__':
    import sys
    for engine in sys.argv[1:] or IMAGES:
        Box(engine).verify()
