#!/usr/bin/env python3
"""Check that relative Markdown links and backticked paths in ICM routing files resolve.

Usage: python3 -I _tools/links.py [root]
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent if len(sys.argv) < 2 else Path(sys.argv[1]).resolve()
LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
CODE_PATH = re.compile(r"`([^`\n]+)`")

# Files that are routing contracts whose backticked paths should resolve.
ROUTING_FILES = [
    REPO / "AGENTS.md",
    REPO / "docs" / "repository.md",
    REPO / "docs" / "CONTEXT.md",
    REPO / "docs" / "workflow.md",
    REPO / "docs" / "component-requests.md",
    REPO / "docs" / "manual-testing.md",
]


def link_targets(text: str):
    for match in LINK.finditer(text):
        target = match.group(1).strip()
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        target = target.split("#", 1)[0]
        if target:
            yield target


def code_targets(text: str):
    for match in CODE_PATH.finditer(text):
        raw = match.group(1).strip()
        if not raw or " " in raw or raw.startswith(("just ", "python", "~/", "/", ".", "git ")):
            continue
        if any(ch in raw for ch in "=:<>*[]{}()|$"):
            continue
        yield raw


def main() -> int:
    failures = 0
    for file in ROUTING_FILES:
        if not file.exists():
            continue
        text = file.read_text(encoding="utf-8")
        for target in link_targets(text):
            resolved = (file.parent / target).resolve()
            if not resolved.exists():
                print(f"FAIL {file.relative_to(REPO)}: link -> {target} missing")
                failures += 1
        for target in code_targets(text):
            if "/" not in target:
                continue
            if not (file.parent / target).exists() and not (REPO / target).exists():
                print(f"FAIL {file.relative_to(REPO)}: path `{target}` missing")
                failures += 1
    if failures:
        print(f"{failures} missing target(s)")
        return 1
    print(f"ok: routing links and paths resolve ({len(ROUTING_FILES)} files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
