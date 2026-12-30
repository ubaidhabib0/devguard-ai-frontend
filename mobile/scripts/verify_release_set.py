"""Verify all downloaded development artifacts from one successful CI run."""
import argparse
import json
import os
from pathlib import Path
from package_candidate import ROOT, STATUS, TARGETS, verify, version


def verify_set(root, artifacts, index):
    expected = {f"devguard-{target}-development" for target in TARGETS}
    if set(path.name for path in artifacts.iterdir()) != expected:
        raise ValueError("Expected exactly the five platform artifacts")
    packages = []
    for target in sorted(TARGETS):
        artifact = f"devguard-{target}-development"
        folder = artifacts / artifact
        if folder.is_symlink() or not folder.is_dir():
            raise ValueError(f"Not a valid artifact directory: {artifact}")
        manifest = verify(root, target, folder)
        packages.extend({"target": target, "artifact": artifact, **entry} for entry in manifest["packages"])
    release, number = version(root)
    index.write_text(json.dumps({"version": release, "build_number": number,
                                 "commit": os.environ.get("GITHUB_SHA", "local"),
                                 "distribution_status": STATUS,
                                 "packages": packages}, indent=2) + "\n", encoding="utf-8")
    print(f"Verified {len(packages)} packages across five platforms; development index written")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifacts", type=Path)
    parser.add_argument("index", type=Path)
    args = parser.parse_args()
    verify_set(ROOT, args.artifacts, args.index)
