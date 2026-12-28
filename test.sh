#!/bin/zsh
# Runs every test, on throwaway copies of the Starmap folder and in the real window. The editor test
# opens each page, changes one word in every block and saves. The other tests follow the steps in
# tests/ with real clicks and keys. ./test.sh --accept stores their answers as expected. ./test.sh
# reader (or editing, formatting, quotes, organizing, scratchpad, finding, finishing, speed) runs only that one after the
# rule tests. Don't use the Mac meanwhile, because the clicks and keys need the window in front.
set -eu
cd "${0:A:h}"
blood=${BLOOD:-$(command -v blood || echo ~/.blood/bin/blood)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"; defaults delete starmap-wiki-test-$$ 2>/dev/null; rm -f ~/Library/Preferences/starmap-wiki-test-$$.plist' EXIT

$blood test
(cd editor && npm run -s build) & page=$!
$blood build app.main --dev -o "$tmp/wiki"
wait $page
export STARMAP_EDITOR=$PWD/editor/dist

accept= only=
for a in "$@"; do if [[ $a == --accept ]]; then accept=$a; else only=$a; fi; done
wanted() { [[ -z $only || $only == $1 ]] }
copy() {
    # cp -c shares the pictures with the original until one of them changes.
    cp -Rc "Test copy" "$tmp/$1"
    export STARMAP_ROOT=$tmp/$1 STARMAP_BACKUPS=$tmp/$1-backups
}
# Follows the steps in a file and compares the answers. The time and the day are different every time.
follow() {
    STARMAP_STEPS=$(<tests/$1.steps) "$tmp/wiki" > "$tmp/$1.raw" || { cat "$tmp/$1.raw"; exit 1; }
    sed -E "s/$(date +%F)/TODAY/g; s/Use (Light|Dark) Appearance/Use the Other Appearance/; s/ [0-9]{2}\\.[0-9]{2}\\.[0-9]{2}( [0-9]+)?\\.md/ TIME.md/g" "$tmp/$1.raw" > "$tmp/$1.txt"
    if [[ $accept == --accept ]]; then cp "$tmp/$1.txt" tests/$1.expected; fi
    diff tests/$1.expected "$tmp/$1.txt"
}

# The editor test needs neither the mouse nor the keyboard, so it runs beside the others.
copy selftest
STARMAP_SELFTEST=1 "$tmp/wiki" > "$tmp/report.txt" 2> "$tmp/selftest.err" & selftest=$!
sleep 1.5

if wanted reader; then
copy reader
cp tests/Gaps.md "$STARMAP_ROOT/Pages/"
cp tests/nosy.html "$STARMAP_ROOT/Plans/"
echo "not a model" > "$STARMAP_ROOT/Models/no-preview.blend"
sums() { (cd "$STARMAP_ROOT" && find . -type f -exec shasum {} + | sort) }
sums > "$tmp/before"
follow reader
sums | diff "$tmp/before" - || { echo "Reading changed a file"; exit 1; }
[[ ! -e $STARMAP_BACKUPS ]] || { echo "Reading made a backup"; exit 1; }
echo "Reader test passed, no file changed"
fi

if wanted editing; then
copy editing
export GATES="$STARMAP_ROOT/Pages/Technology/Star gates.md" ORIGINAL="$PWD/Test copy/Pages/Technology/Star gates.md"
follow editing
# The app quit while a question about a page was still open. "Keep Mine" was the answer.
grep -q "takes a moment" "$STARMAP_ROOT/Pages/Asteroid.md" || { echo "Quitting lost what was typed"; exit 1; }
grep -q "Last words" "$STARMAP_ROOT/Pages/Home.md" || { echo "Quitting did not save"; exit 1; }
grep -rq "Agent 20" "$STARMAP_BACKUPS" || { echo "Quitting lost the other version"; exit 1; }
echo "Editing test passed"
fi

export TESTS=$PWD/tests ORIGINAL="$PWD/Test copy"
if wanted formatting; then
copy formatting
follow formatting
echo "Formatting test passed"
fi

if wanted quotes; then
copy quotes
follow quotes
echo "Quotes test passed"
fi

if wanted organizing; then
copy organizing
export STARMAP_TRASH=$tmp/trash
mkdir "$STARMAP_TRASH"
follow organizing
echo "Organizing test passed"
fi

if wanted scratchpad; then
copy scratchpad
follow scratchpad
# The app quit from the scratchpad, right after typing.
grep -q "before quitting" "$tmp/Scratchpad.md" || { echo "Quitting lost what was typed"; exit 1; }
echo "Scratchpad test passed"
fi

if wanted finding; then
copy finding
export STARMAP_SETTINGS=starmap-wiki-test-$$ MARK=$tmp/mark
touch "$MARK"
follow finding
# The text size and the appearance are still the same after the app opens again.
follow remembering
defaults delete $STARMAP_SETTINGS
unset STARMAP_SETTINGS
echo "Finding test passed"
fi

if wanted finishing; then
copy finishing
export STARMAP_SETTINGS=starmap-wiki-test-$$
follow finishing
# The window, the page and the place in it are the same after the app opens again.
follow reopening
defaults delete $STARMAP_SETTINGS
unset STARMAP_SETTINGS
echo "Finishing test passed"
fi

if wanted speed; then
copy speed
python3 -I tests/big.py "$STARMAP_ROOT"
for lib in /opt/homebrew/opt/llvm@20/lib/libLLVM.dylib(N); do export BLOOD_LIBLLVM=$lib; done
$blood build app.main -o "$tmp/fast"
STARMAP_STEPS=$(<tests/speed.steps) "$tmp/fast" > "$tmp/speed.txt" 2>&1
# Each line ends with the time and the limit, in milliseconds.
tr -d '"' < "$tmp/speed.txt" | sed 's/\\n/\n/g' | awk '/ [0-9]+ [0-9]+$/ { n++; slow += $(NF-1) > $NF; print } END { exit slow || n != 9 }' || { echo "Too slow"; cat "$tmp/speed.txt"; exit 1; }
echo "Speed test passed"
fi

wait $selftest || { cat "$tmp/report.txt" "$tmp/selftest.err"; exit 1; }
python3 -I - "$tmp" <<'PY'
import json, subprocess, sys
tmp = sys.argv[1]
text = open(f"{tmp}/report.txt").read()
report, _ = json.JSONDecoder().raw_decode(text[text.index("{"):])
bad = list(report["failed"])
for name, p in report["pages"].items():
    want = {"editable": True, "untouchedIsIdentical": True}
    if name == "Empty": want |= {"typed": "First words\n"}
    else: want |= {"undoIsIdentical": True, "deletedOnly": True, "addedLines": 2, "kept": True, "follows": True, "followsBack": True}
    if not p["special"]: want |= {"saved": 0, "savedTwice": 1}
    bad += [f"{name}: {k} is {p.get(k)}" for k, v in want.items() if p.get(k) != v]
special = {name for name, p in report["pages"].items() if p["special"]}
bad += [f"{m['page']}: {m['lines']} lines changed in a {m['type']}" for m in report["more"] if m["page"] not in special]
diff = subprocess.run(["diff", "-r", "Test copy/Pages", f"{tmp}/selftest/Pages"], capture_output=True, text=True).stdout
lines = sum(l.startswith("> ") for l in diff.split("\n"))
files = len(report["pages"]) - len(special)
if diff.count("diff -r") != files or lines != files: bad.append(f"diff shows {lines} changed lines in {diff.count('diff -r')} files, not one in each of {files}")
print(f"{report['edits']} edits, {report['oneLine']} changed exactly one line")
print("\n".join(bad) if bad else "Editor test passed")
sys.exit(bool(bad))
PY
