#!/usr/bin/env python3
"""Build the pilot pages from a clean Temple Share checkout into a new directory."""

import argparse
import json
import re
from pathlib import Path
from urllib.parse import urlsplit


def replace_one(source, old, new):
    if source.count(old) != 1:
        raise ValueError(f"Prototype source changed near {old!r}")
    return source.replace(old, new, 1)


def remove_one(source, pattern):
    revised, count = re.subn(pattern, "", source, flags=re.MULTILINE)
    if count != 1:
        raise ValueError(f"Expected one match for {pattern!r}")
    return revised


def pilot_page(source, base_url, *, shared_backend=False):
    source = remove_one(source, r'<button id="signup"[^>]*>Create account</button>')
    source = remove_one(source, r"^\$\('signup'\)\.onclick=.*\n")
    source = replace_one(source, "const redirect='https://jtg9j58497-png.github.io/temple-share/';",
                         f"const redirect={json.dumps(base_url)};")
    source = replace_one(source, '<script src="./auth-link-feedback.js?v=2"></script>',
                       '<script src="./pilot-config.js"></script><script src="./auth-link-feedback.js?v=2"></script>')
    source = replace_one(source, 'href="./temple-share-theme.css"', 'href="../temple-share-theme.css"')
    source = replace_one(source, 'src="./temple-share-logo.png"', 'src="../temple-share-logo.png"')
    if shared_backend:
        source, count = re.subn(
            r"^const \[backendUrl, backendKey\] = \['[^']+', '[^']+'\];$",
            "const [backendUrl, backendKey] = [pilotConfig.url, pilotConfig.key];",
            source, flags=re.MULTILINE,
        )
        if count != 1:
            raise ValueError("Expected one prototype backend configuration")
        return source
    source = remove_one(source, r"^const db=createTempleShareClient\('[^']+','[^']+'\);\n")
    return replace_one(source, f"const redirect={json.dumps(base_url)};",
                       f"const redirect={json.dumps(base_url)};\n"
                       "const db=createTempleShareClient(pilotConfig.url, pilotConfig.key);")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-ref", required=True)
    parser.add_argument("--publishable-key", required=True)
    parser.add_argument("--base-url", required=True, help="HTTPS directory for the deployed pilot pages")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-z0-9]{20}", args.project_ref) or args.project_ref in {
        "mxlwzrbqsvrujdyonjxb", "axvkltijjggvntehkgrr"
    }:
        parser.error("Use a separate Supabase project for the pilot.")
    if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", args.publishable_key):
        parser.error("Supply a Supabase publishable key.")
    base_url = args.base_url.rstrip("/") + "/"
    url = urlsplit(base_url)
    if (url.scheme != "https" or not url.hostname or url.username or url.password
            or url.query or url.fragment or not re.fullmatch(r"https://[A-Za-z0-9.:/_-]+/", base_url)):
        parser.error("Use an HTTPS directory URL without credentials, a query, or a fragment.")

    root = Path(__file__).resolve().parents[1]
    connected = pilot_page((root / "connected-test.html").read_text(encoding="utf-8"), base_url, shared_backend=True)
    connected = replace_one(connected, "Temple Share — Connected Test", "Temple Share — Fictional Pilot")
    connected = replace_one(
        connected,
        'Connected test only. Use fictional names and PDF cards. <a href="./">Original prototype</a>',
        "Invite-only pilot. Use fictional names and PDF cards only.",
    )
    connected = replace_one(connected, "Fictional names and PDF cards only in this prototype.",
                            "Use fictional family names and PDF cards only for this pilot.")
    connected = replace_one(connected, "Fictional FamilySearch and PDF card tests only. No real names or cards.",
                            "Use fictional family names and PDF cards only for this pilot.")
    connected = replace_one(
        connected,
        "Create a Temple Share account. In <strong>Settings</strong>",
        "Sign in with the pilot account your organizer gave you. In <strong>Settings</strong>",
    )
    connected = replace_one(
        connected,
        "<p>Sign in with your Temple Share account. Temple Share operates independently of FamilySearch.</p>",
        "<p>Sign in with your assigned pilot account. If you need help signing in, contact the pilot organizer.</p>"
        "<p>Temple Share operates independently of FamilySearch.</p>",
    )
    auth = pilot_page((root / "auth-test.html").read_text(encoding="utf-8"), base_url)
    auth = replace_one(auth, "Temple Share — Authentication Test", "Temple Share — Account Access")
    auth = replace_one(auth, '<p><strong>Authentication test only.</strong> Use fictional profile information '
                       'and an email inbox you control. No ordinance information.</p>',
                       '<p>Sign in with your assigned pilot account. If you need help signing in, contact the pilot organizer.</p>')
    auth = replace_one(auth, '<a href="./">Return to existing prototype</a>',
                       '<a href="./connected-test.html">Return to Temple Share</a>')
    config = {"url": f"https://{args.project_ref}.supabase.co", "key": args.publishable_key}
    pages = {
        "connected-test.html": connected.replace("Test status", "Status"),
        "auth-test.html": auth.replace("Test status", "Status").replace("Signed out. Ready to test.", "Signed out."),
        "auth-link-feedback.js": (root / "auth-link-feedback.js").read_text(encoding="utf-8"),
        "accept-invite.html": (root / "scripts" / "pilot" / "accept-invite.html").read_text(encoding="utf-8"),
        "pilot-config.js": f"const pilotConfig = {json.dumps(config)};\n",
    }
    args.output.mkdir(parents=True, exist_ok=False)
    for name, source in pages.items():
        (args.output / name).write_text(source, encoding="utf-8")


if __name__ == "__main__":
    main()
