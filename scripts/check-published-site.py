#!/usr/bin/env python3
"""Compare Temple Share's published test pages and local scripts with a Git commit."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from html.parser import HTMLParser
from pathlib import PurePosixPath
import subprocess
from urllib.error import URLError
from urllib.parse import urljoin, urlsplit
from urllib.request import urlopen


PAGES = (
    "index.html",
    "connected-test.html",
    "auth-test.html",
    "integrated-test.html",
    "pilot/connected-test.html",
    "pilot/auth-test.html",
    "pilot/accept-invite.html",
)
PAGES_URL = "https://jtg9j58497-png.github.io/temple-share/"


class Scripts(HTMLParser):
    def __init__(self):
        super().__init__()
        self.local = []

    def handle_starttag(self, tag, attrs):
        src = dict(attrs).get("src")
        if tag != "script" or not src:
            return
        location = urlsplit(src)
        if location.scheme or location.netloc:
            return
        path = PurePosixPath(location.path)
        if not location.path or path.is_absolute() or ".." in path.parts:
            raise ValueError(f"Unexpected local script path {location.path!r}")
        self.local.append((src, path))


def read_git(*args):
    return subprocess.check_output(["git", *args])


def compare(asset):
    label, url, expected = asset
    try:
        with urlopen(url, timeout=15) as response:
            actual = response.read()
    except (URLError, TimeoutError) as error:
        return label, f"could not fetch ({error})"
    if actual != expected:
        return label, "published file differs from Git"
    return label, ""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", default="origin/main", help="Git version to compare (default origin/main)")
    parser.add_argument("--base-url", default=PAGES_URL, help="Published site or local rehearsal URL")
    args = parser.parse_args()
    base = args.base_url.rstrip("/") + "/"
    parsed = urlsplit(base)
    if parsed.scheme not in ("http", "https") or not parsed.hostname or parsed.query or parsed.fragment:
        parser.error("Provide an HTTP(S) directory URL without a query or fragment.")

    try:
        commit = read_git("rev-parse", "--verify", "--end-of-options", args.ref + "^{commit}").decode().strip()
        assets = {}
        for name in PAGES:
            page_url = urljoin(base, name)
            page = read_git("show", f"{commit}:{name}")
            assets[page_url] = (name, page_url, page)
            scripts = Scripts()
            scripts.feed(page.decode("utf-8"))
            for src, script in scripts.local:
                script_url = urljoin(page_url, src)
                if script_url not in assets:
                    path = PurePosixPath(name).parent / script
                    label = str(path)
                    if urlsplit(src).query:
                        label += "?" + urlsplit(src).query
                    assets[script_url] = (label, script_url, read_git("show", f"{commit}:{path}"))
    except (subprocess.CalledProcessError, ValueError) as error:
        parser.exit(2, f"Could not load the release from Git: {error}\n")

    print(f"Checking {len(assets)} published files against {commit[:12]}")
    with ThreadPoolExecutor(max_workers=6) as workers:
        results = list(workers.map(compare, assets.values()))
    for label, problem in results:
        print(f"{'FAIL' if problem else 'PASS'} {label}" + (f" ({problem})" if problem else ""))
    return int(any(problem for _, problem in results))


if __name__ == "__main__":
    raise SystemExit(main())
