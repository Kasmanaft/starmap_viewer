#!/bin/zsh
# Runs every test. The editor test opens each page in the real window, changes one word in every
# block, and saves to a throwaway copy of the pages.
set -eu
cd "${0:A:h}"
blood=${BLOOD:-$(command -v blood || echo ~/.blood/bin/blood)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

$blood test
(cd editor && npm run -s build)
$blood build app.main --dev -o "$tmp/wiki"
cp -R "Starmap copy/Pages" "$tmp/Pages"
ln -s "$PWD/Starmap copy/Pictures" "$tmp/Pictures"
STARMAP_ROOT=$tmp STARMAP_EDITOR=$PWD/editor/dist STARMAP_SELFTEST=1 "$tmp/wiki" > "$tmp/report.txt" || { cat "$tmp/report.txt"; exit 1; }

python3 -I - "$tmp" <<'PY'
import json, subprocess, sys
tmp = sys.argv[1]
text = open(f"{tmp}/report.txt").read()
report, _ = json.JSONDecoder().raw_decode(text[text.index("{"):])
bad = list(report["failed"])
for name, p in report["pages"].items():
    want = {"untouchedIsIdentical": True, "undoIsIdentical": True, "deletedOnly": True, "addedLines": 2}
    if name != "Messy": want |= {"saved": 0, "savedTwice": 1}
    bad += [f"{name}: {k} is {p.get(k)}" for k, v in want.items() if p.get(k) != v]
bad += [f"{m['page']}: {m['lines']} lines changed in a {m['type']}" for m in report["more"] if m["page"] != "Messy"]
diff = subprocess.run(["diff", "-r", "Starmap copy/Pages", f"{tmp}/Pages"], capture_output=True, text=True).stdout
lines = sum(l.startswith("> ") for l in diff.split("\n"))
files = len(report["pages"]) - 1
if diff.count("diff -r") != files or lines != files: bad.append(f"diff shows {lines} changed lines in {diff.count('diff -r')} files, not one in each of {files}")
print(f"{report['edits']} edits, {report['oneLine']} changed exactly one line")
print("\n".join(bad) if bad else "Editor test passed")
sys.exit(bool(bad))
PY
