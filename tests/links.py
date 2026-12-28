"""Lists every link in Pages that leads to a file which doesn't exist: links.py FOLDER"""
import pathlib, re, sys, urllib.parse
root = pathlib.Path(sys.argv[1]).resolve()
count = 0
for page in sorted(root.glob("Pages/**/*.md")):
    for address in re.findall(r"\]\(<?([^)>\s]+(?: [^)>\s]+)*)>?\)", page.read_text()):
        if re.match(r"[a-z]+:", address): continue
        count += 1
        file = page.parent / urllib.parse.unquote(address.split("#")[0])
        # macOS ignores capital letters, but another Mac or an agent may not.
        if not file.exists() or file.resolve().name != file.name: print(f"{page.relative_to(root)}: {address}")
print(f"{count} links checked")
