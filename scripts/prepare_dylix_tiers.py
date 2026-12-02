#!/usr/bin/env python3
"""Regenerate the guest tier manifest for the Dylix iSH rootfs.

Reads the Dylix resource pins and writes the manifest the guest-side
helper `dylix-tool-tiers` reads:

    DylixResources/iSH/developer-tools.json   (63 pinned APKs, 18 tools)
    DylixResources/iSH/reverse-tools.json     (16 pinned APKs, radare2+r2ghidra)
    DylixResources/DownloadResources.json     (dylib.cn tar pins + sdk26 pin)

  -> default_mount/usr/local/lib/dylix/tiers.json

Verification performed before writing anything:
  * every package sha256 is 64 lowercase hex chars;
  * the tar sha256 in DownloadResources.json equals the `sha256` field
    of the matching tier JSON (the tar is built from exactly those
    pinned packages — a mismatch means the pin and the manifest
    disagree and the install must not run);
  * the sdk26 pin is carried over verbatim for the SDK lane.

Usage:
    python3 scripts/prepare_dylix_tiers.py [--check]
    --check only verifies pins and exits without writing.

The manifest is data, not code: the guest script never executes
anything from it, and installs are driven host-side by
`DylixToolBatch` with fixed commands. apk signature verification
is always on; `--allow-untrusted` never appears anywhere.
"""

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ISH_RESOURCES = ROOT / "DylixResources" / "iSH"
DOWNLOADS_JSON = ROOT / "DylixResources" / "DownloadResources.json"
OUTPUT = ROOT / "default_mount" / "usr" / "local" / "lib" / "dylix" / "tiers.json"

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


def load_json(path: Path) -> dict:
    with path.open(encoding="utf-8") as fh:
        return json.load(fh)


def check_package_pins(tier_name: str, tier: dict) -> list[str]:
    errors = []
    for pkg in tier.get("packages", []):
        sha = pkg.get("sha256", "")
        if not SHA256_RE.match(sha):
            errors.append(f"{tier_name}: package {pkg.get('name')} has bad sha256 {sha!r}")
        if not isinstance(pkg.get("bytes"), int) or pkg["bytes"] <= 0:
            errors.append(f"{tier_name}: package {pkg.get('name')} has bad bytes {pkg.get('bytes')!r}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify pins only, do not write")
    args = parser.parse_args()

    developer = load_json(ISH_RESOURCES / "developer-tools.json")
    reverse = load_json(ISH_RESOURCES / "reverse-tools.json")
    downloads = load_json(DOWNLOADS_JSON)
    by_id = {entry["id"]: entry for entry in downloads}

    errors: list[str] = []
    errors += check_package_pins("developer-tools", developer)
    errors += check_package_pins("reverse-tools", reverse)

    tiers = []
    for tier_id, tier_json in (("developer-tools", developer), ("reverse-tools", reverse)):
        pinned = by_id.get(tier_id)
        if pinned is None:
            errors.append(f"{tier_id}: missing from DownloadResources.json")
            continue
        if pinned["sha256"] != tier_json.get("sha256"):
            errors.append(
                f"{tier_id}: tar pin mismatch — DownloadResources.json "
                f"{pinned['sha256'][:16]}… != tier JSON {str(tier_json.get('sha256'))[:16]}…"
            )
        # Note: pinned["bytes"] is the tar size, not the package sum
        # (the tar also contains bin/ldid and metadata) — never
        # compare them.
        tiers.append({
            "id": tier_id,
            "title": pinned.get("title", tier_id),
            "file": pinned["file"],
            "bytes": pinned["bytes"],
            "sha256": pinned["sha256"],
            "url": pinned["url"],
            "repository": tier_json.get("repository"),
            "architecture": tier_json.get("architecture", "aarch64"),
            "tools": tier_json.get("tools", []),
            "aliases": tier_json.get("aliases", {}),
            "signatureVerification": tier_json.get("signatureVerification"),
            "packages": [
                {
                    "name": p["name"],
                    "version": p["version"],
                    "file": p["file"],
                    "sha256": p["sha256"],
                    "bytes": p["bytes"],
                    "license": p.get("license", ""),
                }
                for p in tier_json.get("packages", [])
            ],
            "guestTools": tier_json.get("guestTools", {}),
        })

    sdk26 = by_id.get("sdk26")
    if sdk26 is None:
        errors.append("sdk26: missing from DownloadResources.json")
    elif not SHA256_RE.match(sdk26.get("sha256", "")):
        errors.append(f"sdk26: bad sha256 {sdk26.get('sha256')!r}")

    if errors:
        print("prepare_dylix_tiers: verification FAILED", file=sys.stderr)
        for error in errors:
            print(f"  - {error}", file=sys.stderr)
        return 1

    manifest = {
        "format": "dylix-tiers-v1",
        "generated_from": [
            "DylixResources/iSH/developer-tools.json",
            "DylixResources/iSH/reverse-tools.json",
            "DylixResources/DownloadResources.json",
        ],
        "note": (
            "Fixed tiers only. apk signature verification is always on; "
            "never --allow-untrusted. Installs are driven host-side by "
            "DylixToolBatch; this manifest is data for the guest helper "
            "dylix-tool-tiers (list/status only)."
        ),
        "tiers": tiers,
        "sdk26": sdk26,
    }

    if args.check:
        print(
            f"prepare_dylix_tiers: pins OK — "
            f"developer-tools {len(developer['packages'])} pkgs, "
            f"reverse-tools {len(reverse['packages'])} pkgs, sdk26 pin present"
        )
        return 0

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT.open("w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")
    digest = hashlib.sha256(OUTPUT.read_bytes()).hexdigest()
    print(f"prepare_dylix_tiers: wrote {OUTPUT.relative_to(ROOT)} (sha256 {digest[:16]}…)")
    print(
        f"  developer-tools: {len(developer['packages'])} packages, "
        f"{tiers[0]['bytes']} bytes, sha256 {tiers[0]['sha256'][:16]}…"
    )
    print(
        f"  reverse-tools:   {len(reverse['packages'])} packages, "
        f"{tiers[1]['bytes']} bytes, sha256 {tiers[1]['sha256'][:16]}…"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
