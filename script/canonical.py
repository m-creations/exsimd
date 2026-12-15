#!/usr/bin/env python3
# SPDX-FileCopyrightText: © 2026 m-creations GmbH
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Canonicalise FHIR R4 XML and JSON, and report the differences between two
files of the same format, or between every same-named pair in two directories.

  canonical.py a.xml b.xml
  canonical.py a.json b.json
  canonical.py -q test/data/gold/spec/json-to-xml test/data/corpus/spec/xml
"""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from decimal import Decimal, InvalidOperation

FHIR_NS = "{http://hl7.org/fhir}"
XHTML_NS = "{http://www.w3.org/1999/xhtml}"
WS = re.compile(r"\s+")
VERBATIM = ("pre", "textarea")
BLOCK = ("div", "p", "table", "thead", "tbody", "tfoot", "tr", "td", "th",
         "caption", "colgroup", "ul", "ol", "li", "dl", "dt", "dd", "h1", "h2",
         "h3", "h4", "h5", "h6", "blockquote", "hr", "pre", "section", "article",
         "header", "footer", "nav", "aside", "figure", "figcaption", "address",
         "fieldset", "form")

def parse(source, text=False):
    p = ET.XMLParser(target=ET.TreeBuilder(insert_comments=True))
    if text:
        p.feed(source)
        return p.close()
    with open(source, "rb") as f:
        p.feed(f.read())
    return p.close()


def local(tag):
    for ns in (FHIR_NS, XHTML_NS):
        if tag.startswith(ns):
            return tag[len(ns):]
    return tag

def xhtml(e, verbatim=False):
    if not isinstance(e.tag, str):
        return "<!--%s-->" % WS.sub(" ", e.text or "").strip()
    name = local(e.tag)
    verbatim = verbatim or name in VERBATIM
    body = [["t", chars(e.text, verbatim)]]
    for c in e:
        body.append(["e", xhtml(c, verbatim)])
        body.append(["t", chars(c.tail, verbatim)])
    if name in BLOCK and not verbatim:
        for part in body:
            if part[1]:
                if part[0] == "t":
                    part[1] = part[1].lstrip()
                break
        for part in reversed(body):
            if part[1]:
                if part[0] == "t":
                    part[1] = part[1].rstrip()
                break
    attrs = "".join(' %s="%s"' % (local(k), v)
                    for k, v in sorted(e.attrib.items()) if local(k) != "xmlns")
    return "<%s%s>%s</%s>" % (name, attrs, "".join(p[1] for p in body), name)


def chars(s, verbatim):
    if not s:
        return ""
    if verbatim:
        return s
    return "" if not s.strip() else WS.sub(" ", s)

# element  ("E", name, ((attribute, value), ...), (child, ...))
# object   ("O", ((key, value), ...))
# array    ("A", (value, ...))
# scalar   a string, True, False or None

def canon_xml(path):
    return element(parse(path))


def element(e):
    if e.tag == XHTML_NS + "div":
        return ("E", "div", (), (xhtml(e),))
    attrs = tuple(sorted((local(k), v) for k, v in e.attrib.items()
                         if local(k) != "xmlns"))
    return ("E", local(e.tag), attrs,
            tuple(element(c) for c in e if isinstance(c.tag, str)))

def canon_json(path):
    with open(path, encoding="utf-8") as f:
        return value(json.load(f, parse_float=Decimal))


def value(o, key=None):
    if isinstance(o, dict):
        return ("O", tuple((k, value(v, k)) for k, v in sorted(o.items())))
    if isinstance(o, list):
        return ("A", tuple(value(v, key) for v in o))
    if key == "div" and isinstance(o, str):
        return xhtml(parse(o, text=True))
    if isinstance(o, bool) or o is None:
        return o
    if isinstance(o, (int, Decimal)):
        return str(o)
    return o


def canon(path):
    return canon_xml(path) if path.endswith(".xml") else canon_json(path)

def kind_of(x):
    return x[0] if isinstance(x, tuple) else "S"


def names(children):
    return [c[1] if kind_of(c) == "E" else "#text" for c in children]


def diff(a, b, path, out):
    ka, kb = kind_of(a), kind_of(b)
    if ka != kb:
        out.append(("shape", path, brief(a), brief(b)))
    elif ka == "E":
        if a[1] != b[1]:
            out.append(("element-name", path, a[1], b[1]))
            return
        pairs(dict(a[2]), dict(b[2]), path, out, "attribute")
        children(a[3], b[3], path, out)
    elif ka == "O":
        pairs(dict(a[1]), dict(b[1]), path, out, "property")
    elif ka == "A":
        items(a[1], b[1], path, out)
    elif a != b:
        out.append((classify(a, b, path), path, brief(a), brief(b)))


def pairs(a, b, path, out, what):
    for k in sorted(set(a) | set(b)):
        p = "%s/%s" % (path, k)
        if k not in a:
            out.append(("only-right-" + what, p, "", brief(b[k])))
        elif k not in b:
            out.append(("only-left-" + what, p, brief(a[k]), ""))
        else:
            diff(a[k], b[k], p, out)


def group(children, path, out):
    g, seen, last = {}, [], None
    for c in children:
        name = c[1] if kind_of(c) == "E" else "#text"
        if name != last and name in g:
            out.append(("non-contiguous", "%s/%s" % (path, name), name, ""))
        g.setdefault(name, []).append(c)
        if name not in seen:
            seen.append(name)
        last = name
    return seen, g


def children(a, b, path, out):
    sa, ga = group(a, path, out)
    sb, gb = group(b, path, out)
    if sa != sb and sorted(sa) == sorted(sb):
        out.append(("order", path, ",".join(sa), ",".join(sb)))
    for name in sa + [n for n in sb if n not in sa]:
        xa, xb = ga.get(name, []), gb.get(name, [])
        n = max(len(xa), len(xb))
        for i in range(n):
            p = "%s/%s%s" % (path, name, "[%d]" % i if n > 1 else "")
            if i >= len(xa):
                out.append(("only-right", p, "", brief(xb[i])))
            elif i >= len(xb):
                out.append(("only-left", p, brief(xa[i]), ""))
            else:
                diff(xa[i], xb[i], p, out)


def items(a, b, path, out):
    for i in range(max(len(a), len(b))):
        p = "%s[%d]" % (path, i)
        if i >= len(a):
            out.append(("only-right", p, "", brief(b[i])))
        elif i >= len(b):
            out.append(("only-left", p, brief(a[i]), ""))
        else:
            diff(a[i], b[i], p, out)

def classify(a, b, path):
    na, nb = number(a), number(b)
    if na is not None and nb is not None:
        kind = "decimal-format" if na == nb else "number"
    elif isinstance(a, str) and isinstance(b, str) \
            and WS.sub(" ", a.strip()) == WS.sub(" ", b.strip()):
        kind = "whitespace"
    else:
        kind = "text"
    return ("narrative-" + kind) if "/div" in path else kind


def number(s):
    if not isinstance(s, str):
        return None
    try:
        return Decimal(s)
    except (InvalidOperation, ValueError):
        return None


def brief(x, n=64):
    k = kind_of(x)
    if k == "E":
        s = "<%s %s>" % (x[1], ",".join(names(x[3])))
    elif k == "O":
        s = "{%s}" % ",".join(key for key, _ in x[1])
    elif k == "A":
        s = "[%d]" % len(x[1])
    elif isinstance(x, str):
        s = x
    else:
        s = repr(x)
    s = WS.sub(" ", s)
    return s if len(s) <= n else s[:n] + "..."

def pair_up(left, right):
    if not os.path.isdir(left):
        return [(left, right)]
    stems = {}
    for name in os.listdir(right):
        stems[name.rsplit(".", 1)[0]] = os.path.join(right, name)
    return [(os.path.join(left, n), stems[n.rsplit(".", 1)[0]])
            for n in sorted(os.listdir(left)) if n.rsplit(".", 1)[0] in stems]


def main(argv):
    quiet = "-q" in argv
    argv = [a for a in argv if a != "-q"]
    if len(argv) != 2:
        sys.exit("usage: canonical.py [-q] LEFT RIGHT   (two files, or two directories)")
    classes = Counter()
    seen = {}
    files = bad = 0
    for a, b in pair_up(*argv):
        files += 1
        out = []
        ca, cb = canon(a), canon(b)
        diff(ca, cb, "/" + ca[1] if kind_of(ca) == "E" else "", out)
        if out:
            bad += 1
        for row in out:
            classes[row[0]] += 1
            seen.setdefault(row[0], (os.path.basename(a),) + row[1:])
            if not quiet:
                print("%-26s %s %s\n%*s%s | %s"
                      % (row[0], os.path.basename(a), row[1], 27, "", row[2], row[3]))
    print("# %d files compared, %d with differences, %d differences"
          % (files, bad, sum(classes.values())))
    for name, n in classes.most_common():
        f, p, x, y = seen[name]
        print("#   %-26s %5d   %s %s\n#%*s%s | %s" % (name, n, f, p, 33, "", x, y))
    return 1 if classes else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
