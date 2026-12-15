#!/usr/bin/env python3

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

"""The Connect IQ Store beta is built from manifest.beta.xml and beta.jungle,
copies of manifest.xml and monkey.jungle that differ only where the beta has
to: its own app id, the jungle naming its manifest, and the products. The beta
may list more products than the release, so owners of a watch that isn't
supported yet can try it; it must list every product the release does. A
permission, language or version change landing in one copy and not the other
would ship a beta that isn't the app being released, so this fails on any
other difference.

The manifests are compared as parsed XML (element names, attributes, text,
children in order), so reformatting or comments never trip it. The jungles are
compared line by line, ignoring comments and blank lines. Both app ids are
fixed: the Store binds each listing to its id for good, so a regenerated id is
a failure too.
"""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IQ = "{http://www.garmin.com/xml/connectiq}"
APP_IDS = {
    "manifest.xml": "23d14a01a1de4e348cd7cb553693df4b",
    "manifest.beta.xml": "f28667a20dfe4bc0bdde02e5b9ee159b",
}
JUNGLES = {"monkey.jungle": "manifest.xml", "beta.jungle": "manifest.beta.xml"}


def application(name):
    app = ET.parse(ROOT / name).getroot().find(f"{IQ}application")
    if app is None:
        raise SystemExit(f"{name}: no iq:application element")
    return app


def shape(el, path):
    """Every element as (path, attributes, text), in document order."""
    yield path, dict(sorted(el.attrib.items())), (el.text or "").strip()
    seen = {}
    for child in el:
        tag = child.tag.replace(IQ, "iq:")
        seen[tag] = seen.get(tag, 0) + 1
        yield from shape(child, f"{path}/{tag}[{seen[tag]}]")


def jungle_lines(name):
    lines = []
    for raw in (ROOT / name).read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            lines.append(" ".join(line.split()))
    return lines


def main():
    problems = []

    apps = {name: application(name) for name in APP_IDS}
    for name, want in APP_IDS.items():
        got = apps[name].get("id")
        if got != want:
            problems.append(f"{name}: app id is {got}, must stay {want}")
    products = {n: [p.get("id") for p in apps[n].iter(f"{IQ}product")] for n in APP_IDS}
    if not products["manifest.xml"]:
        problems.append("manifest.xml lists no product")
    for product in products["manifest.xml"]:
        if product not in products["manifest.beta.xml"]:
            problems.append(f"manifest.xml lists product {product}, manifest.beta.xml doesn't")
    # Past that, the products are left out of the comparison.
    prod, beta = ([p for p in shape(apps[n], "iq:application") if "/iq:products[1]/" not in p[0]] for n in APP_IDS)
    # Only the application's own id may differ: products and permissions are
    # identified by their id attribute alone, so those ids are compared.
    for p in prod + beta:
        if p[0] == "iq:application":
            p[1].pop("id", None)
    if prod != beta:
        prod_d, beta_d = dict((p, (a, t)) for p, a, t in prod), dict((p, (a, t)) for p, a, t in beta)
        for path in sorted(set(prod_d) | set(beta_d)):
            if prod_d.get(path) != beta_d.get(path):
                problems.append(f"manifests differ at {path}: manifest.xml {prod_d.get(path)}, "
                                f"manifest.beta.xml {beta_d.get(path)}")

    lines = {}
    for name, manifest in JUNGLES.items():
        want = f"project.manifest = {manifest}"
        all_lines = jungle_lines(name)
        if all_lines.count(want) != 1:
            problems.append(f"{name}: must name its manifest exactly once as '{want}'")
        lines[name] = [line for line in all_lines if not line.startswith("project.manifest")]
    prod_j, beta_j = (lines[n] for n in JUNGLES)
    for line in prod_j:
        if line not in beta_j:
            problems.append(f"monkey.jungle has '{line}', beta.jungle doesn't")
    for line in beta_j:
        if line not in prod_j:
            problems.append(f"beta.jungle has '{line}', monkey.jungle doesn't")
    if not problems and prod_j != beta_j:
        problems.append("monkey.jungle and beta.jungle have the same settings in a different order")

    for problem in problems:
        print(f"FAIL: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
