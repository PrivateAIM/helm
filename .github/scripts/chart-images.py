#!/usr/bin/env python3
"""List every container image a chart can start, and optionally record the list in Chart.yaml.

    .github/scripts/chart-images.py charts/flame-node --set dataStore.enabled=true
    .github/scripts/chart-images.py charts/flame-node --set dataStore.enabled=true --annotate

Renders the chart with helm template (dependencies must already be in <chart>/charts) with
<chart>/ci/*.yaml and the given --set values (switch on every optional component that brings its
own image), then collects:
  - every "image:" string in the rendered manifests (containers, init containers, test pods, jobs),
  - every env var whose name ends in _IMAGE (images that a component starts itself, e.g. the
    nginx and netstats containers the Pod Orchestrator adds to each analysis).

Image references are normalised to <registry>/<repository>:<tag> (busybox:1.38 ->
docker.io/library/busybox:1.38). An image without a tag, with the tag "latest" or with only a
digest fails the run: a mirror cannot pin it.

--annotate writes the list to the artifacthub.io/images annotation of <chart>/Chart.yaml. The
release workflow runs it right before packaging, so the published chart carries its own image
list. Hubs read that annotation to mirror the images (flame-hub nodeImageSync). The file is
rewritten without comments; do not commit the result.
"""
import argparse
import glob
import os
import re
import subprocess
import sys

import yaml

ANNOTATION = "artifacthub.io/images"
# Same rules as the Docker reference grammar: the first path component is a registry host when
# it contains "." or ":" or is "localhost".
DEFAULT_REGISTRY = "docker.io"


def normalise(ref):
    """Return (registry, repository, tag) for an image reference, or raise ValueError."""
    ref = ref.strip()
    if "@" in ref:
        name, _, _digest = ref.partition("@")
    else:
        name = ref
    tag = ""
    last = name.rsplit("/", 1)[-1]
    if ":" in last:
        name, _, tag = name.rpartition(":")
    parts = name.split("/")
    if len(parts) > 1 and ("." in parts[0] or ":" in parts[0] or parts[0] == "localhost"):
        registry, repository = parts[0], "/".join(parts[1:])
    else:
        registry, repository = DEFAULT_REGISTRY, name
    if registry in ("index.docker.io", "registry-1.docker.io"):
        registry = DEFAULT_REGISTRY
    if registry == DEFAULT_REGISTRY and "/" not in repository:
        repository = "library/" + repository
    if not tag:
        raise ValueError(f"{ref}: no tag (a digest alone cannot be mirrored by tag)")
    if tag == "latest":
        raise ValueError(f"{ref}: the tag 'latest' cannot be pinned")
    return registry, repository, tag


def walk(node, found):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "image" and isinstance(value, str):
                found.add(value)
            elif key == "env" and isinstance(value, list):
                for item in value:
                    if (
                        isinstance(item, dict)
                        and str(item.get("name", "")).endswith("_IMAGE")
                        and isinstance(item.get("value"), str)
                        and item["value"].strip()
                    ):
                        found.add(item["value"])
            walk(value, found)
    elif isinstance(node, list):
        for item in node:
            walk(item, found)


def render(chart, sets):
    args = ["helm", "template", "chart-images", chart, "--namespace", "chart-images"]
    for f in sorted(glob.glob(os.path.join(chart, "ci", "*.yaml"))):
        args += ["-f", f]
    for s in sets:
        args += ["--set", s]
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def collect(chart, sets):
    found = set()
    for doc in yaml.safe_load_all(render(chart, sets)):
        walk(doc, found)
    images, errors = set(), []
    for ref in found:
        try:
            images.add(normalise(ref))
        except ValueError as err:
            errors.append(str(err))
    return sorted(images), errors


def annotate(chart, images):
    path = os.path.join(chart, "Chart.yaml")
    with open(path) as f:
        data = yaml.safe_load(f)
    entries = []
    for registry, repository, tag in images:
        entries.append({"name": repository.rsplit("/", 1)[-1], "image": f"{registry}/{repository}:{tag}"})
    data.setdefault("annotations", {})[ANNOTATION] = yaml.safe_dump(entries, sort_keys=False)
    with open(path, "w") as f:
        yaml.dump(data, f, Dumper=BlockDumper, sort_keys=False)


class BlockDumper(yaml.SafeDumper):
    """Writes multi-line strings (the annotation) as | blocks instead of escaped one-liners."""


BlockDumper.add_representer(
    str,
    lambda dumper, value: dumper.represent_scalar(
        "tag:yaml.org,2002:str", value, style="|" if "\n" in value else None
    ),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("chart", help="chart directory, e.g. charts/flame-node")
    parser.add_argument("--set", action="append", default=[], help="helm --set value (repeatable)")
    parser.add_argument("--annotate", action="store_true", help=f"write the {ANNOTATION} annotation to Chart.yaml")
    opts = parser.parse_args()

    try:
        images, errors = collect(opts.chart, opts.set)
    except subprocess.CalledProcessError as err:
        sys.stderr.write(err.stderr)
        return 1
    for registry, repository, tag in images:
        print(f"{registry}/{repository}:{tag}")
    if errors:
        for err in errors:
            print(f"::error title=Unpinnable image in {opts.chart}::{err}", file=sys.stderr)
        return 1
    if not images:
        print(f"::error::{opts.chart} renders no images", file=sys.stderr)
        return 1
    if opts.annotate:
        annotate(opts.chart, images)
        print(f"Wrote {len(images)} images to {opts.chart}/Chart.yaml ({ANNOTATION})", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
