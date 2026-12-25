"""Run offline checks against one complete pilot release. Requires Python 3 and Node 20+."""
from concurrent.futures import ThreadPoolExecutor
from html.parser import HTMLParser
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PILOT = ROOT / 'pilot'
PAGE = PILOT / 'connected-test.html'


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.path = path
        self.inline = []
        self.in_script = False

    def handle_starttag(self, tag, attrs):
        if tag == 'script':
            src = dict(attrs).get('src')
            self.in_script = not src
            if src and not src.startswith(('https:', 'http:', '//')):
                target = self.path.parent / src.split('?')[0]
                if not target.is_file():
                    raise ValueError(f'Missing script {target}')

    def handle_data(self, data):
        if self.in_script:
            self.inline.append(data)

    def handle_endtag(self, tag):
        if tag == 'script':
            self.in_script = False


def check_type(path, source):
    # Also catch a weight buried in a font shorthand or set from JavaScript.
    # Font-face descriptors describe a font file, not the displayed type weight.
    # Family-name headings intentionally use the user-approved bold font via --family-name-weight.
    source = re.sub(r"@font-face\s*\{[^}]*\}", lambda m: re.sub(r"[^\n]", " ", m.group()), source)
    heavy = re.search(r"""(?:font(?:-weight)?\s*:\s*(?:(?:normal|italic)\s+)*|fontWeight\s*=\s*['"]?)(?:bold(?:er)?|[6-9]\d\d|1000)\b""", source, re.I)
    if heavy:
        line = source.count('\n', 0, heavy.start()) + 1
        raise ValueError(f'{path}:{line} heavy type: {heavy.group()}. Use regular or medium.')


def run(job):
    name, args, source = job
    result = subprocess.run(['node', *args], cwd=ROOT, input=source, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    if result.returncode:
        print(f'FAIL {name}\n{result.stdout[:1800]}', file=sys.stderr)
    else:
        print('PASS', name)
    return result.returncode == 0


def main():
    jobs = []
    theme = ROOT / 'temple-share-theme.css'
    check_type(theme, theme.read_text(encoding='utf8'))
    for path in sorted(PILOT.glob('*.html')):
        text = path.read_text(encoding='utf8')
        check_type(path, text)
        page = Page(path)
        page.feed(text)
        page.close()
        for index, script in enumerate(page.inline, 1):
            jobs.append((f'{path.name} script {index}', ['--check', '-'], script))
    for path in [*sorted(PILOT.glob('*.js')), ROOT / 'temple-feedback.js']:
        check_type(path, path.read_text(encoding='utf8'))
        jobs.append((path.name, ['--check', str(path)], None))
    for path in sorted((ROOT / 'scripts').glob('check-*.cjs')):
        target = PILOT / 'auth-link-feedback.js' if path.name == 'check-password-visibility.cjs' else PAGE
        jobs.append((path.name, [str(path), str(target)], None))
    print('PASS pilot typography and local script references')
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = list(pool.map(run, jobs))
    print(f'{sum(results)}/{len(results)} Node checks passed')
    return int(not all(results))


if __name__ == '__main__':
    sys.exit(main())
