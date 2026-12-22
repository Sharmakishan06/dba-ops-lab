"""Run a separate browser test server. Requires Playwright and Chrome."""
import argparse
import signal
import subprocess
import sys
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


def terminal_text(page):
    return page.locator("#terminal").inner_text()[-250:]


def verify(page, engine, total):
    page.locator('#' + engine).click()
    page.locator('#power').click()
    page.wait_for_timeout(2000)
    print(engine, page.locator("#status").inner_text(),terminal_text(page),flush=True)
    expect(page.locator('#status')).to_contain_text('Connected', timeout=900000)
    terminal = page.locator('#terminal')
    expect(terminal).to_contain_text('Linux shell ready')
    terminal.click()
    page.keyboard.type('echo OPS-$((120+3))')
    page.keyboard.press('Enter')
    expect(terminal).to_contain_text('OPS-123')
    page.keyboard.type('dba-check')
    page.keyboard.press('Enter')
    expect(terminal).to_contain_text('104 checks passed, 0 failed', timeout=30000)
    print(engine, '104 Linux checks passed', flush=True)
    expect(page.locator('#steps button')).to_have_count(total)
    page.locator('#commands').click()
    expect(page.locator('#code')).to_contain_text('id')
    page.locator('#close').click()
    for step in range(1, total + 1):
        page.locator('#run').click()
        expect(page.locator('#count')).to_have_text(f'{step} / {total}', timeout=60000)
        if engine == 'postgres' and step == 10:
            for evidence in ('03: missing', '02: 10000 rows, rejected',
                             '01: 10000 rows, fingerprint verified',
                             'Recovered 01 in rescue_orders'):
                expect(terminal).to_contain_text(evidence)
            page.keyboard.type(
                "psql -XAtd rescue_orders -c \"SELECT 'clean=' || count(*) "
                "FROM events WHERE payload=repeat(md5(id::text),8)\""
            )
            page.keyboard.press('Enter')
            expect(terminal).to_contain_text('clean=10000')
        print(engine, step, 'passed', flush=True)
    page.locator('#power').click()
    page.wait_for_timeout(2000)
    print(engine, page.locator("#status").inner_text(),terminal_text(page),flush=True)
    expect(page.locator('#status')).to_have_text('Stopped', timeout=60000)


if __name__ == '__main__':
    counts = {'postgres': 15, 'mysql': 9, 'oracle': 9}
    parser = argparse.ArgumentParser()
    parser.add_argument('engine', choices=counts, nargs='?')
    engine = parser.parse_args().engine
    server = subprocess.Popen([sys.executable, 'serve.py', '--no-open'],
                              cwd=Path(__file__).resolve().parent,
                              stdout=subprocess.PIPE, text=True)
    try:
        url = server.stdout.readline().strip()
        with sync_playwright() as pw, pw.chromium.launch(channel='chrome') as browser:
            page = browser.new_page(viewport={'width': 1440, 'height': 925})
            page.on('dialog', lambda dialog: dialog.accept())
            page.goto(url)
            for name in [engine] if engine else counts:
                verify(page, name, counts[name])
    finally:
        if server.poll() is None:
            server.send_signal(signal.SIGINT)
            server.wait()
