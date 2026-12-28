"""Fills a copy of the Starmap folder up to 100 pages and 500 pictures: big.py FOLDER

The new pictures share their space on the disk with the ones they are copied from."""
import itertools, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
pages = sorted((root / "Pages").rglob("*.md"))
pictures = sorted(p for top in ("Pictures", "Reference") for p in (root / top).rglob("*") if p.suffix in (".png", ".jpg"))
made = []
for i, p in zip(range(500 - len(pictures)), itertools.cycle(pictures)):
    to = root / f"Pictures/Set {i % 12 + 1}/{i:03d} {p.name}"
    to.parent.mkdir(exist_ok=True)
    made.append((p, to))
for to in {to.parent for _, to in made}:
    # One cp for each folder would lose the new names, so there is one for each picture, a few at a time.
    running = [subprocess.Popen(["cp", "-c", p, t]) for p, t in made if t.parent == to]
    if any([r.wait() for r in running]): sys.exit("copying failed")
longest = max(pages, key=lambda p: p.stat().st_size)
for i in range(100 - len(pages)):
    text = (longest if i % 5 == 0 else pages[i % len(pages)]).read_text().rstrip() + "\n"
    for k in range(3):
        picture = str(made[(i * 3 + k) % len(made)][1].relative_to(root)).replace(" ", "%20")
        text += f"\n![Picture {k + 1}](../../{picture})\n"
    to = root / f"Pages/{['Ships', 'Technology', 'Places', 'People', 'History'][i % 5]}/Page {i:03d}.md"
    to.parent.mkdir(exist_ok=True)
    to.write_text(text)
