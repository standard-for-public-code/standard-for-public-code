#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
# SPDX-FileCopyrightText: 2026 Standard for Public Code Authors, https://www.standardforpubliccode.org/AUTHORS

# Follow local links in the actual package rather than assuming Pandoc kept the
# input HTML IDs. Run after the Jekyll build used by test-without-link-check.sh.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cat > "$tmp/fixture.html" <<'HTML'
<!DOCTYPE html><html lang="en"><head><title>Fixture</title></head><body>
<article id="contents"><h1>Contents</h1><a class="table-of-contents" href="#section-two">Go to two</a></article>
<article id="section-one" data-epub-page="/one.html"><h1>One</h1>
<h2 id="shared">Details one</h2><a href="#shared">Within one</a>
<a href="two.html#shared">Two details</a><a href="two.html#original-title">Original title</a><a href="/two.html">Second chapter</a>
<a href="/outside.html?mode=1#notes">Website only</a><a href="mailto:editor@example.invalid">External</a></article>
<article id="section-two" data-epub-page="/two.html"><h1 id="original-title"><em>Two</em></h1><h2 id="shared">Details two</h2></article>
</body></html>
HTML
script/epub.sh "$tmp/fixture.html" "$tmp/fixture.epub"
script/epub.sh "${1:-_site/standard-print.html}" "$tmp/standard.epub"
python3 - "$tmp/fixture.epub" "$tmp/standard.epub" <<'PY'
from collections import Counter
from pathlib import Path
import posixpath
import sys
from urllib.parse import unquote, urlsplit
from xml.etree import ElementTree as ET
from zipfile import ZipFile

site = "https://" + Path("CNAME").read_text().strip()
for book in sys.argv[1:]:
    with ZipFile(book) as archive:
        members = set(archive.namelist())
        pages = {name: ET.fromstring(archive.read(name)) for name in members
                 if name.endswith(".xhtml")}
    ids = {}
    chapter_headings = set()
    for name, page in pages.items():
        ids[name] = Counter(el.get("id") for el in page.iter() if el.get("id"))
        assert all(count == 1 for count in ids[name].values()), name
        chapter_headings.update((name, section.get("id")) for section in page.findall(".//{*}section")
                                if section.get("id") and section.find("{*}h1") is not None)
        for heading in page.findall(".//{*}h1"):
            chapter_headings.update((name, el.get("id")) for el in heading.iter() if el.get("id"))
        for label in page.findall(".//{*}nav//{*}span"):
            assert "".join(label.itertext()).strip(), (name, "empty navigation label")

    links = {}
    toc = 0
    for name, page in pages.items():
        for el in page.iter():
            tag = el.tag.rsplit("}", 1)[-1]
            href = el.get("href") if tag == "a" else el.get("src") if tag == "img" else None
            if not href:
                continue
            label = "".join(el.itertext()).strip()
            ref = urlsplit(href)
            links[label] = href
            if ref.scheme or ref.netloc:
                continue
            path = posixpath.normpath(posixpath.join(posixpath.dirname(name), unquote(ref.path))) if ref.path else name
            assert path in members, (name, href)
            if ref.fragment:
                assert ids.get(path, {}).get(unquote(ref.fragment)) == 1, (name, href)
            if "table-of-contents" in el.get("class", "").split():
                assert (path, unquote(ref.fragment)) in chapter_headings, (name, href)
                toc += 1
    assert toc > 0, "No visible contents links checked"
    if Path(book).name == "fixture.epub":
        for label, fragment in [("Within one", "section-one--shared"), ("Two details", "section-two--shared"),
                                ("Second chapter", "section-two"), ("Go to two", "section-two"),
                                ("Original title", "section-two--original-title")]:
            assert urlsplit(links[label]).fragment == fragment, (label, links[label])
        assert links["Website only"] == site + "/outside.html?mode=1#notes"
        assert links["External"] == "mailto:editor@example.invalid"
    print(f"{Path(book).name}: {toc} contents links and all packaged links and images resolve")
PY
