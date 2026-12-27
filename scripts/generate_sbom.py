#!/usr/bin/env python3
"""Generate a deterministic CycloneDX SBOM from locked Flutter and Gradle data.

The script has no third-party Python dependency. It treats pubspec.lock as the
source of truth for hosted Dart packages and a Gradle releaseRuntimeClasspath
report as the source of truth for packaged Android/Maven components.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path
from urllib.parse import quote

LOCK_PACKAGE = re.compile(r"^  ([A-Za-z0-9_.+-]+):\s*$")
LOCK_FIELD = re.compile(r"^    (dependency|source|version):\s*(.+?)\s*$")
LOCK_HASH = re.compile(r"^      sha256:\s*(.+?)\s*$")
MAVEN_COORDINATE = re.compile(
    r"(?:\+---|\\---)\s+([^:\s]+):([^:\s]+):([^\s(]+)"
)
RESOLVED_VERSION = re.compile(r"\s->\s([^\s(]+)")
PROJECT_NAME = re.compile(r"^name:\s*([A-Za-z0-9_.+-]+)\s*$")
PROJECT_VERSION = re.compile(r"^version:\s*([^\s#]+)\s*$")


def scalar(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def parse_project(pubspec: Path) -> tuple[str, str]:
    name = "esmairo_v"
    version = "0.0.0"
    for line in pubspec.read_text(encoding="utf-8").splitlines():
        if match := PROJECT_NAME.match(line):
            name = match.group(1)
        elif match := PROJECT_VERSION.match(line):
            version = scalar(match.group(1))
    return name, version


def parse_pub_lock(path: Path) -> list[dict[str, str]]:
    packages: list[dict[str, str]] = []
    current: dict[str, str] | None = None
    for line in path.read_text(encoding="utf-8").splitlines():
        if match := LOCK_PACKAGE.match(line):
            if current is not None:
                packages.append(current)
            current = {"name": match.group(1)}
            continue
        if current is None:
            continue
        if match := LOCK_FIELD.match(line):
            current[match.group(1)] = scalar(match.group(2))
        elif match := LOCK_HASH.match(line):
            current["sha256"] = scalar(match.group(1))
    if current is not None:
        packages.append(current)

    hosted = [
        package
        for package in packages
        if package.get("source") == "hosted"
        and package.get("version")
        and package.get("sha256")
    ]
    if not hosted:
        raise ValueError(f"No hosted packages were parsed from {path}")
    return hosted


def parse_gradle_report(path: Path) -> list[tuple[str, str, str]]:
    coordinates: set[tuple[str, str, str]] = set()
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        match = MAVEN_COORDINATE.search(line)
        if match is None:
            continue
        group, artifact, version = match.groups()
        tail = line[match.end() :]
        if resolved := RESOLVED_VERSION.search(tail):
            version = resolved.group(1)
        version = version.rstrip("* ")
        if group != "project" and version:
            coordinates.add((group, artifact, version))
    if not coordinates:
        raise ValueError(f"No Maven components were parsed from {path}")
    return sorted(coordinates)


def pub_component(package: dict[str, str]) -> dict[str, object]:
    name = package["name"]
    version = package["version"]
    purl = f"pkg:pub/{quote(name, safe='')}@{quote(version, safe='')}"
    return {
        "type": "library",
        "bom-ref": purl,
        "name": name,
        "version": version,
        "scope": "optional" if "dev" in package.get("dependency", "") else "required",
        "hashes": [{"alg": "SHA-256", "content": package["sha256"]}],
        "purl": purl,
        "properties": [
            {"name": "esmairo:ecosystem", "value": "pub"},
            {
                "name": "esmairo:dependency-kind",
                "value": package.get("dependency", "unknown"),
            },
        ],
    }


def maven_component(group: str, artifact: str, version: str) -> dict[str, object]:
    namespace = quote(group, safe=".")
    purl = (
        f"pkg:maven/{namespace}/{quote(artifact, safe='')}@"
        f"{quote(version, safe='')}"
    )
    return {
        "type": "library",
        "bom-ref": purl,
        "group": group,
        "name": artifact,
        "version": version,
        "scope": "required",
        "purl": purl,
        "properties": [{"name": "esmairo:ecosystem", "value": "maven"}],
    }


def generate(args: argparse.Namespace) -> dict[str, object]:
    pub_lock = args.pub_lock.resolve()
    pubspec = args.pubspec.resolve() if args.pubspec else pub_lock.with_name("pubspec.yaml")
    project_name, project_version = parse_project(pubspec)
    components = [pub_component(package) for package in parse_pub_lock(pub_lock)]

    flutter_purl = f"pkg:generic/flutter@{quote(args.flutter_version, safe='')}"
    components.append(
        {
            "type": "framework",
            "bom-ref": flutter_purl,
            "name": "Flutter",
            "version": args.flutter_version,
            "scope": "required",
            "purl": flutter_purl,
            "properties": [{"name": "esmairo:ecosystem", "value": "flutter-sdk"}],
        }
    )
    if args.gradle_report:
        components.extend(
            maven_component(group, artifact, version)
            for group, artifact, version in parse_gradle_report(args.gradle_report.resolve())
        )

    deduplicated = {str(component["bom-ref"]): component for component in components}
    components = [deduplicated[key] for key in sorted(deduplicated)]
    root_purl = (
        f"pkg:generic/{quote(project_name, safe='')}@"
        f"{quote(project_version, safe='')}"
    )
    fingerprint = hashlib.sha256(
        "\n".join(str(component["bom-ref"]) for component in components).encode()
    ).hexdigest()
    serial = uuid.uuid5(uuid.NAMESPACE_URL, f"{root_purl}:{fingerprint}")
    return {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "serialNumber": f"urn:uuid:{serial}",
        "version": 1,
        "metadata": {
            "tools": {
                "components": [
                    {
                        "type": "application",
                        "name": "ESMAIRO V deterministic SBOM generator",
                        "version": "1",
                    }
                ]
            },
            "component": {
                "type": "application",
                "bom-ref": root_purl,
                "name": "ESMAIRO V",
                "version": project_version,
                "purl": root_purl,
            },
            "properties": [
                {
                    "name": "esmairo:evidence-boundary",
                    "value": (
                        "Locked pub packages and Android release runtime classpath"
                        if args.gradle_report
                        else "Locked pub packages only"
                    ),
                }
            ],
        },
        "components": components,
        "dependencies": [
            {
                "ref": root_purl,
                "dependsOn": [str(component["bom-ref"]) for component in components],
            }
        ],
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pub-lock", type=Path, required=True)
    parser.add_argument("--pubspec", type=Path)
    parser.add_argument("--gradle-report", type=Path)
    parser.add_argument("--flutter-version", default="3.24.5")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        document = generate(args)
    except (OSError, ValueError) as error:
        print(f"SBOM generation failed: {error}", file=sys.stderr)
        return 1
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(document, ensure_ascii=False, indent=2, sort_keys=False) + "\n",
        encoding="utf-8",
    )
    print(f"Wrote {len(document['components'])} components to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
