#!/bin/zsh
# Runs every test, on throwaway copies of the Starmap folder and in the real window. The editor test
# opens each page, changes one word in every block and saves. The reader test follows
# tests/reader.steps with real clicks and keys. ./test.sh --accept stores its answers as expected.
set -eu
cd "${0:A:h}"
blood=${BLOOD:-$(command -v blood || echo ~/.blood/bin/blood)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

$blood test
(cd editor && npm run -s build) & page=$!
$blood build app.main --dev -o "$tmp/wiki"
wait $page
export STARMAP_EDITOR=$PWD/editor/dist

# The reader. cp -c shares the pictures with the original until one of them changes.
cp -Rc "Starmap copy" "$tmp/reader"
cp tests/Gaps.md "$tmp/reader/Pages/"
cp tests/nosy.html "$tmp/reader/Plans/"
echo "not a model" > "$tmp/reader/Models/no-preview.blend"
(cd "$tmp/reader" && find . -type f -exec shasum {} + | sort) > "$tmp/before"
STARMAP_ROOT=$tmp/reader STARMAP_STEPS=$(<tests/reader.steps) "$tmp/wiki" > "$tmp/reader.txt" || { cat "$tmp/reader.txt"; exit 1; }
(cd "$tmp/reader" && find . -type f -exec shasum {} + | sort) | diff "$tmp/before" - || { echo "Reading changed a file"; exit 1; }
if [[ ${1:-} == --accept ]]; then cp "$tmp/reader.txt" tests/reader.expected; fi
diff tests/reader.expected "$tmp/reader.txt" && echo "Reader test passed, no file changed"

# The editor.
cp -Rc "Starmap copy/Pages" "$tmp/Pages"
ln -s "$PWD/Starmap copy/Pictures" "$tmp/Pictures"
STARMAP_ROOT=$tmp STARMAP_SELFTEST=1 "$tmp/wiki" > "$tmp/report.txt" || { cat "$tmp/report.txt"; exit 1; }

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
