#!/usr/bin/env bash
# SPDX-License-Identifier: CC0-1.0
# SPDX-FileCopyrightText: 2026 Standard for Public Code Authors, https://www.standardforpubliccode.org/AUTHORS

# Convert the assembled Jekyll print page, keeping navigation inside the EPUB.
set -euo pipefail
html=${1:?usage: script/epub.sh path/to/standard-print.html output.epub}
output=${2:?missing output.epub}

bundle exec ruby - "$html" <<'RUBY' | pandoc --from=html --to=epub3 --resource-path="$(dirname "$html")" -o "$output"
require "nokogiri"
require "uri"

book = Nokogiri::HTML5(File.read(ARGV.fetch(0), encoding: "UTF-8"))
site = URI::HTTPS.build(host: File.read("CNAME").strip, path: "/")
chapters = {}
anchors = {}
sections = book.css("article[id]")

sections.each do |section|
  chapter = section["id"]
  heading = section.at_css("h1") or abort "No heading for EPUB chapter #{chapter}"
  section.remove_attribute("id")
  # The same named headings occur in many criteria. Keep their targets distinct.
  ids = {}
  section.css("[id]").each do |element|
    original = element["id"]
    element["id"] = ids[original] = "#{chapter}--#{original}"
  end
  # Pandoc drops article IDs but carries a heading ID into the chapter it
  # introduces. Keep any existing heading target as an inline alias.
  if heading["id"]
    # Heading content also appears in the EPUB navigation document, where an
    # empty span is invalid. Keep the label with its original content.
    label = book.create_element("span", id: heading["id"])
    label.add_child(heading.children)
    heading.add_child(label)
  end
  heading["id"] = chapter
  anchors[section] = ids
  chapters[section["data-epub-page"]] = [chapter, ids] if section["data-epub-page"]
end

sections.each do |section|
  section.css("a[href]").each do |link|
    href = link["href"]
    if href.start_with?("#")
      id = anchors.fetch(section)[href.delete_prefix("#")]
      link["href"] = "##{id}" if id
      next
    end
    ref = URI.parse(href)
    next if ref.scheme || ref.host || href.empty?
    # For a page omitted from the book, retain the published site destination.
    url = URI.join(site, section["data-epub-page"] || "/", href)
    chapter, ids = chapters[url.path]
    id = chapter && (url.fragment ? ids[url.fragment] : chapter)
    link["href"] = (id && !url.query) ? "##{id}" : url.to_s
  end
end

# Root-relative illustrations are files in the generated site, not in /assets
# on the machine running Pandoc.
book.css('img[src^="/assets/"]').each { |img| img["src"] = img["src"].delete_prefix("/") }
puts book.to_html
RUBY
