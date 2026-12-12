"""Restore large CSV inputs from the verified gzip files published on GitHub."""

import gzip
import hashlib
import json
from pathlib import Path
import shutil


ROOT = Path(__file__).resolve().parents[1]


def sha256(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def main():
    manifest = ROOT / "upload_manifest.json"
    if not manifest.exists():
        raise SystemExit("Run this script inside the GitHub copy, which includes upload_manifest.json.")
    records = json.loads(manifest.read_text(encoding="utf-8"))["compressed_files"]
    for record in records:
        source = (ROOT / record["published_path"]).resolve()
        target = (ROOT / record["original_path"]).resolve()
        if not source.is_relative_to(ROOT.resolve()) or not target.is_relative_to(ROOT.resolve()):
            raise SystemExit("Invalid path outside the project.")
        if target.exists():
            if sha256(target) != record["original_sha256"]:
                raise SystemExit(f"Existing file differs; left unchanged: {target}")
            print(f"Already restored: {record['original_path']}")
            continue
        if sha256(source) != record["published_sha256"]:
            raise SystemExit(f"Compressed file checksum mismatch: {source}")
        temporary = target.with_suffix(target.suffix + ".restoring")
        try:
            with gzip.open(source, "rb") as compressed, temporary.open("xb") as output:
                shutil.copyfileobj(compressed, output)
            if sha256(temporary) != record["original_sha256"]:
                raise SystemExit(f"Restored file checksum mismatch: {target}")
            temporary.replace(target)
        finally:
            if temporary.exists():
                temporary.unlink()
        print(f"Restored: {record['original_path']}")


if __name__ == "__main__":
    main()
