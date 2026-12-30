#!/usr/bin/env python3
"""Check repository links and prevent known local-only files entering a public build."""
from pathlib import Path, PurePosixPath
import posixpath
import re
import subprocess
import sys
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parent.parent
TRACKED = set(subprocess.check_output(
    ["git", "ls-files", "-z"], cwd=ROOT
).decode("utf-8").rstrip("\0").split("\0"))
PRIVATE = re.compile(
    r"(^|/)(Local\.xcconfig(?!\.example$).*|\.env(?:\..*)?|habits-v1\.json|"
    r"low-hrv-state\.plist|export(?:_cda)?\.xml|xcuserdata|apple_health_export|"
    r"[^/]+\.(?:mobileprovision|provisionprofile|p8|p12|pfx|key|pem|cer|ipa|"
    r"app|appex|xcresult|xcarchive|keychain-db|sqlite[^/]*|ips|crash))(/|$)", re.I
)
LINK = re.compile(r"""\]\(<?([^\s)>]+)|\b(?:href|src)=[\"']([^\"']+)""")
errors = []
links = 0
for name in sorted(TRACKED):
    if PRIVATE.search(name):
        errors.append(f"{name} is local-only")
    if not name.endswith((".md", ".html")) and name != "llms.txt":
        continue
    path = ROOT / name
    if not path.is_file():
        errors.append(f"{name} is missing")
        continue
    for line, text in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        for item in LINK.finditer(text):
            url = item.group(1) or item.group(2)
            if name == "llms.txt":
                url = url.removeprefix("https://raw.githubusercontent.com/Easyli1120/Clamwatch/main/")
            ref = urlsplit(url)
            if ref.scheme or ref.netloc or not ref.path:
                continue
            target = posixpath.normpath(posixpath.join(str(PurePosixPath(name).parent), unquote(ref.path)))
            links += 1
            if target not in TRACKED and not any(p.startswith(target + "/") for p in TRACKED):
                errors.append(f"{name} line {line} links to an untracked path: {target}")
if errors:
    sys.exit("\n".join(errors))
print(f"Checked {links} relative paths and {len(TRACKED)} tracked file names.")
