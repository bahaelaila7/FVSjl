#!/usr/bin/env python3
"""Write the A-Z list of docs/guide/KEYWORDS.md from the entries in docs/guide/keywords/*.md.

    python3 tools/gen_keyword_index.py            write it
    python3 tools/gen_keyword_index.py --check    exit 1 if it is out of date
"""
import glob, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "guide")
BEGIN, END = "<!-- A-Z: written by tools/gen_keyword_index.py -->", "<!-- end of A-Z -->"
SKIP = {"END", "COMMENT"}


def slug(h):
    h = re.sub(r"[`*]", "", h.strip())
    h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", h)
    return re.sub(r"\s", "-", re.sub(r"[^\w\- ]", "", h.lower()))


def short(text, width=105):
    """The first sentence, without links and bold, cut at a word."""
    t = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", re.sub(r"\s*\([^)]*\b[a-z0-9]+\.f\b[^)]*\)", "", text)).replace("**", "").replace("\\|", "/").replace("|", "/")
    t = re.sub(r"\s+", " ", t).strip()
    t = re.split(r"(?<=[a-z0-9)`\"])[.;:] (?=[A-Z`(])|\. *$", t)[0].strip()
    if len(t) > width:
        t = t[:width].rsplit(" ", 1)[0].rstrip(",;:(—- ") + " …"
    if t.count("`") % 2:
        t = t.replace("`", "")
    return t[:1].upper() + t[1:]


def entries():
    out = []
    for path in sorted(glob.glob(os.path.join(ROOT, "keywords", "*.md"))):
        page, title = os.path.basename(path)[:-3], None
        block, anchor, count, code, lines = "", "", {}, False, open(path).read().split("\n")
        for i, l in enumerate(lines):
            if l.startswith("```"):
                code = not code
            if code:
                continue
            if l.startswith("# ") and title is None:
                title = l[2:]
            m = re.match(r"(#{2,6}) (.*)", l)
            if m:
                g = slug(m[2]); k = count.get(g, 0); count[g] = k + 1
                anchor = g if k == 0 else f"{g}-{k}"
                ks = re.findall(r"\b[A-Z][A-Z0-9_]{1,}\b", re.sub(r"\([^)]*\)", "", m[2])) if len(m[1]) == 4 else []
                if ks:
                    text = ""
                    for b in lines[i + 1:i + 6]:
                        w = re.match(r"\*\*What (?:it does|they do|it is):\*\*\s*(.*)", b)
                        if w:
                            j = i + 1 + lines[i + 1:i + 6].index(b)
                            text = " ".join([w[1]] + [x for x in lines[j + 1:j + 4] if x and not x.startswith(("**", "-", "|", "```", "#"))])
                            break
                    text = re.sub(r"^`?" + ks[0] + r"`? (is|does|makes|sets|scales)", lambda q: q[1], text)
                    out += [(k, page, title, anchor, short(text)) for k in ks]
            elif l.startswith("| `"):
                c = re.split(r"(?<!\\)\|", l)
                text = re.sub(r"^\([0-9–, ()-]+\)\s*", "", c[-2].strip()) if len(c) > 3 else ""
                out += [(k, page, title, anchor, short(text)) for k in re.findall(r"`([A-Z][A-Z0-9_]*)`", c[1])]
    seen, uniq = set(), []
    for e in out:
        if e[0] in SKIP or (e[0], e[1], e[3]) in seen or not re.search("[A-Z]{2}", e[0]):
            continue
        seen.add((e[0], e[1], e[3])); uniq.append(e)
    return sorted(uniq, key=lambda e: (e[0], e[1]))


def table():
    out, letter, es = [], "", entries()
    letters = sorted({e[0][0] for e in es})
    out.append(" · ".join(f"[{c}](#{c.lower()})" for c in letters) + "\n")
    for k, page, title, anchor, text in es:
        if k[0] != letter:
            letter = k[0]
            out.append(f"\n### {letter}\n\n| Keyword | Topic | What it does |\n|---|---|---|")
        out.append(f"| [`{k}`](keywords/{page}.md#{anchor}) | {title} | {text} |")
    return "\n".join(out) + "\n"


p = os.path.join(ROOT, "KEYWORDS.md")
s = open(p).read()
a, b = s.index(BEGIN) + len(BEGIN), s.index(END)
new = s[:a] + "\n\n" + table() + "\n" + s[b:]
if "--check" in sys.argv:
    sys.exit(0 if new == s else "the A-Z list of docs/guide/KEYWORDS.md is out of date: run tools/gen_keyword_index.py")
open(p, "w").write(new)
print(len(entries()), "entries")
