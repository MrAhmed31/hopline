"""Prepare Hopline's static site for publication at the GitHub Pages root."""

import argparse
from pathlib import Path
import shutil


source = Path(__file__).resolve().parent
repo = source.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("destination", type=Path)
destination = parser.parse_args().destination.resolve()
if destination == repo or repo in destination.parents:
    parser.error("Use an output directory outside the source repository.")

destination.mkdir(parents=True, exist_ok=True)
for name in ("index.html", "style.css", "sitemap.xml"):
    content = (source / name).read_text(encoding="utf-8")
    content = content.replace("../docs/media/", "docs/media/")
    content = content.replace("../assets/fonts/", "assets/fonts/")
    (destination / name).write_text(content, encoding="utf-8")

for path in (
    "assets/fonts/Fraunces.ttf",
    "assets/fonts/SourceSans3.ttf",
    "docs/media/logo.svg",
    "docs/media/og.png",
    "docs/media/phone.png",
    "docs/media/desktop.png",
    "docs/media/frame-01.png",
    "docs/media/frame-02.png",
    "docs/media/frame-03.png",
):
    output = destination / path
    output.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(repo / path, output)

(destination / ".nojekyll").touch()
