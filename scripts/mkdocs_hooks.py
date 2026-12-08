# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""MkDocs hook: two adjustments made while the site is built.  The Markdown
sources stay as they are, so the pages still read correctly on GitHub.

1. A link that leaves docs/ goes to the file on GitHub.  On GitHub a link
   such as `../../rtl/core/s1_alu.sv` opens the file; on the site there is no
   rtl/ directory, so the same link would be broken.
2. A figure becomes a link to itself, so a click shows it at full size.
"""
from __future__ import annotations

import os
import posixpath
import re

LINK = re.compile(r'(\]\()([^)\s]+)((?:\s+"[^"]*")?\))')
FENCE = re.compile(r"(?ms)^```.*?^```\s*$")
FIGURE = re.compile(r'(?m)^(!\[[^\]]*\]\(([^)\s]+\.svg)\))[ \t]*$')
BRANCH = "main"


def on_page_markdown(markdown, page, config, files):
    repo = config["repo_url"].rstrip("/")
    root = os.path.dirname(config["config_file_path"])
    here = posixpath.join("docs", posixpath.dirname(page.file.src_uri))

    def fix(m):
        url = m.group(2)
        if re.match(r"[a-z][a-z0-9+.-]*:|#|/", url):
            return m.group(0)                       # absolute, or an anchor on this page
        path, sep, frag = url.partition("#")
        target = posixpath.normpath(posixpath.join(here, path))
        if target.startswith(".."):
            return m.group(0)                       # outside the repository: not ours
        if target == "docs" or target.startswith("docs/"):
            # Inside the site.  Some links leave docs/ and come back
            # (../../docs/guidelines/X.md, right on GitHub); give MkDocs the
            # direct path.
            direct = posixpath.relpath(target, here)
            return f"{m.group(1)}{direct}{sep}{frag}{m.group(3)}"
        kind = "tree" if os.path.isdir(os.path.join(root, target)) else "blob"
        return f"{m.group(1)}{repo}/{kind}/{BRANCH}/{target}{sep}{frag}{m.group(3)}"

    def text(part):
        return FIGURE.sub(r"[\1](\2)", LINK.sub(fix, part))

    # Leave code blocks alone: `](` inside one is not a link.
    out, last = [], 0
    for block in FENCE.finditer(markdown):
        out.append(text(markdown[last:block.start()]))
        out.append(block.group(0))
        last = block.end()
    out.append(text(markdown[last:]))
    return "".join(out)
