"""Loopback-only browser bridge to one disposable Docker TTY."""
import base64
import fcntl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import pty
import secrets
import select
import struct
import subprocess
import termios
import threading
import webbrowser
from workshop import BOOKS, Box, ROOT, local

WEB = ROOT / 'web'
ASSETS = {'/':'index.html','/ui.js':'ui.js','/ui.css':'ui.css',
          '/term.js':'xterm/lib/xterm.js','/term.css':'xterm/css/xterm.css',
          '/fit.js':'addon-fit/lib/addon-fit.js'}


class Session:
    def __init__(self):
        self.lock = threading.Lock()
        self.box = self.fd = self.process = None
        self.token = None

    def stop(self):
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None
        if self.box:
            self.box.close()
            self.box = None
        if self.process:
            if self.process.poll() is None:
                self.process.terminate()
            self.process.wait()
            self.process = None
        self.token = None

    def resize(self, data):
        cols, rows = int(data['cols']), int(data['rows'])
        if not (2 <= cols <= 500 and 1 <= rows <= 250):
            raise ValueError('Invalid terminal size')
        fcntl.ioctl(self.fd,termios.TIOCSWINSZ,struct.pack('HHHH',rows,cols,0,0))

    def handle(self, path, data):
        if path == '/books':
            return BOOKS
        with self.lock:
            if path == '/start':
                if data.get('engine') not in BOOKS:
                    raise ValueError('Unknown engine')
                if self.box:
                    raise ValueError('A sandbox is running. Stop it first.')
                self.box = Box(data['engine'])
                try:
                    self.box.start()
                    self.fd, slave = pty.openpty()
                    try:
                        self.resize(data)
                        self.process = subprocess.Popen(
                            ['docker','exec','-it',self.box.cid,'bash','--rcfile','/tmp/opsrc','-i'],
                            stdin=slave,stdout=slave,stderr=slave,start_new_session=True)
                    finally:
                        os.close(slave)
                    self.token = secrets.token_hex(16)
                    return {'token': self.token}
                except BaseException:
                    self.stop()
                    raise
            if path == '/stop':
                self.stop()
                return {}
            if not self.token or data.get('token') != self.token:
                raise ValueError('Session ended.')
            if self.process.poll() is not None:
                self.stop()
                raise ValueError('Shell closed. Start another sandbox.')
            if path == '/resize':
                self.resize(data)
            elif path == '/write':
                buf = data['input'].encode()
                while buf:
                    if not select.select([], [self.fd], [], 1)[1]:
                        raise ValueError('Terminal busy.')
                    buf = buf[os.write(self.fd,buf[:512]):]
            elif path == '/read':
                chunk = os.read(self.fd,32768) if select.select([self.fd],[],[],0)[0] else b''
                return {'out':base64.b64encode(chunk).decode()}
            else:
                raise ValueError('Unknown request')
            return {}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body, mime='application/json'):
        self.send_response(status)
        self.send_header('Content-Type',mime)
        self.send_header('Content-Length',str(len(body)))
        self.send_header('Cache-Control','no-store')
        self.send_header('Referrer-Policy','no-referrer')
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Content-Security-Policy',"default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.headers.get('Host') != host or self.path not in ASSETS:
            return self.reply(404,b'{}')
        file = WEB / ASSETS[self.path]
        self.reply(200,file.read_bytes(),{'.js':'text/javascript','.html':'text/html; charset=utf-8','.css':'text/css'}[file.suffix])

    def do_POST(self):
        if (self.headers.get('Host') != host or self.headers.get('Origin') != 'http://'+host
                or not secrets.compare_digest(self.headers.get('X-Key','').encode(),key.encode())):
            return self.reply(403,b'{"error":"Open the complete private URL from your terminal."}')
        try:
            n = int(self.headers['Content-Length'])
            if not 0 < n <= 65536:
                raise ValueError('Invalid input size')
            result = session.handle(self.path,json.loads(self.rfile.read(n)))
        except Exception as exc:
            msg = exc.stderr[-400:] if isinstance(exc,subprocess.CalledProcessError) and exc.stderr else str(exc)
            return self.reply(400,json.dumps({'error':msg}).encode())
        self.reply(200,json.dumps(result).encode())


if __name__ == '__main__':
    local()
    session = Session()
    key = secrets.token_urlsafe(32)
    with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
        host = '127.0.0.1:'+str(server.server_port)
        url = 'http://'+host+'/#'+key
        print(url,flush=True)
        try:
            if '--no-open' not in __import__('sys').argv:
                webbrowser.open(url)
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            with session.lock:
                session.stop()
