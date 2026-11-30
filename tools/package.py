"""Builds the release files into dist/:

    python3 tools/package.py

  RaidScribe-v<N>.zip   the addon folder, ready to unpack into Interface/AddOns (both clients: each reads its own .toc)
  LogForge-v<N>.html    the converter, one offline file

<N> is the addon's "## Version" from RaidScribe.toc. LogForge.html is rebuilt first so it matches the sources.
"""
import pathlib
import re
import shutil
import subprocess
import sys
import zipfile

root = pathlib.Path(__file__).resolve().parent.parent
addon = root / "RaidScribe"
dist = root / "dist"


def main():
    version = re.search(r"^## Version: *(\S+)", (addon / "RaidScribe.toc").read_text(), re.M).group(1)
    for toc in addon.glob("*.toc"):
        v = re.search(r"^## Version: *(\S+)", toc.read_text(), re.M)
        if not v or v.group(1) != version:
            sys.exit(f"{toc.name}: version differs from RaidScribe.toc ({version})")
    subprocess.run([sys.executable, str(root / "tools" / "build_logforge.py")], check=True)
    dist.mkdir(exist_ok=True)

    zpath = dist / f"RaidScribe-v{version}.zip"
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
        for f in sorted(addon.iterdir()):
            if f.suffix in (".lua", ".toc"):
                z.write(f, f"RaidScribe/{f.name}")
        z.write(root / "LICENSE", "RaidScribe/LICENSE")
    html = dist / f"LogForge-v{version}.html"
    shutil.copyfile(root / "LogForge" / "LogForge.html", html)
    for p in (zpath, html):
        print(f"{p.relative_to(root)}  {p.stat().st_size // 1024} KiB")


if __name__ == "__main__":
    main()
