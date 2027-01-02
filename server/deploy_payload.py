#!/usr/bin/env python3
"""Remote promotion helper. Execute only inside a private same-filesystem stage.

This helper does not install packages, configure nginx or certificates, or run as
root on the primary server. A verified, complete IPA is published first and
the verified manifest is atomically replaced last.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import tarfile
from pathlib import Path

IPA_NAME = re.compile(r"GlassMusic-[0-9]+-v[0-9]+(?:\.[0-9]+)*-unsigned\.ipa")
STAGE_NAME = re.compile(r"\.ci-(ipa|site)-[A-Za-z0-9]+")


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def checked_stage(directory, stage, mode):
    directory = Path(directory).resolve(strict=True)
    stage = Path(stage)
    if (stage.is_symlink() or not stage.is_dir()
            or stage.resolve().parent != directory
            or not STAGE_NAME.fullmatch(stage.name)
            or not stage.name.startswith(".ci-" + mode + "-")):
        raise ValueError("invalid staging directory")
    return directory, stage.resolve()


def checked_file(path, expected):
    if not path.is_file() or path.is_symlink() or sha256(path) != expected:
        raise ValueError("SHA256 mismatch or missing regular file: " + path.name)


def flush_file(path):
    # Flush bytes before the final rename; stage files must also be world-readable.
    os.chmod(str(path), 0o644)
    with path.open("r+b") as stream:
        os.fsync(stream.fileno())


def promote_ipa(directory, stage, ipa_name, ipa_sha, manifest_sha, base_url, version, build):
    if not IPA_NAME.fullmatch(ipa_name):
        raise ValueError("invalid IPA name")
    ipa = stage / ipa_name
    manifest = stage / "update.json"
    checked_file(ipa, ipa_sha)
    checked_file(manifest, manifest_sha)
    data = json.loads(manifest.read_text(encoding="utf-8"))
    if (data.get("ipa_name") != ipa_name or data.get("ipa_url") != base_url + "/" + ipa_name
            or data.get("version") != version or data.get("build") != build):
        raise ValueError("manifest does not describe the staged IPA")
    current = directory / "update.json"
    destination = directory / ipa_name
    if current.is_symlink() or destination.is_symlink():
        raise ValueError("unexpected symlink in published path")
    if current.exists():
        previous = json.loads(current.read_text(encoding="utf-8"))
        if int(previous["build"]) > build:
            raise ValueError("refusing to replace a newer manifest")
    if destination.exists():
        # A retry with identical bytes is safe; never replace the content behind
        # an already published URL with different bytes.
        checked_file(destination, ipa_sha)
    else:
        flush_file(ipa)
        os.replace(str(ipa), str(destination))
    flush_file(manifest)
    os.replace(str(manifest), str(current))
    checked_file(destination, ipa_sha)
    checked_file(current, manifest_sha)


def unpack_site(archive, unpacked):
    unpacked.mkdir()
    with tarfile.open(str(archive), "r:gz") as bundle:
        for member in bundle.getmembers():
            parts = member.name.split("/")
            permitted = (member.name in ("index.html", "manifest.webmanifest")
                         or (parts[0] == "assets" and all(part not in ("", ".", "..") for part in parts)))
            if not permitted or not (member.isfile() or member.isdir()):
                raise ValueError("unexpected archive path/type: " + member.name)
            target = unpacked.joinpath(*parts)
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
                os.chmod(str(target), 0o755)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with bundle.extractfile(member) as source, target.open("wb") as output:
                    shutil.copyfileobj(source, output)
                os.chmod(str(target), 0o644)
    if not (unpacked / "index.html").is_file() or not (unpacked / "manifest.webmanifest").is_file() or not (unpacked / "assets").is_dir():
        raise ValueError("incomplete static site archive")


def promote_site(directory, stage, archive_sha):
    archive = stage / "site.tar.gz"
    checked_file(archive, archive_sha)
    unpacked = stage / "unpacked"
    unpack_site(archive, unpacked)
    # Preserve unrelated existing files inside assets; the only destinations
    # written are assets/, manifest.webmanifest, and index.html. Never glassmusic/.
    incoming_assets = unpacked / "assets"
    destination_assets = directory / "assets"
    expected = {str(path.relative_to(unpacked)): sha256(path)
                for path in unpacked.rglob("*") if path.is_file()}
    if destination_assets.is_symlink():
        raise ValueError("unexpected assets symlink")
    if destination_assets.exists():
        if not destination_assets.is_dir():
            raise ValueError("assets is not a directory")
        for old in destination_assets.rglob("*"):
            if old.is_symlink():
                raise ValueError("unexpected symlink in existing assets")
            target = incoming_assets / old.relative_to(destination_assets)
            if old.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                os.chmod(str(target), 0o755)
            elif old.is_file() and not target.exists():
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(str(old), str(target))
                os.chmod(str(target), 0o644)
    for item in unpacked.rglob("*"):
        if item.is_dir():
            os.chmod(str(item), 0o755)
    previous_assets = stage / "previous-assets"
    backups = {}
    replaced_files = []
    replaced_assets = False
    try:
        for name in ("manifest.webmanifest", "index.html"):
            target = directory / name
            if target.is_symlink() or (target.exists() and not target.is_file()):
                raise ValueError("unexpected static destination: " + name)
            if target.exists():
                backup = stage / ("previous-" + name)
                shutil.copyfile(str(target), str(backup))
                os.chmod(str(backup), 0o644)
                backups[name] = backup
        if destination_assets.exists():
            os.replace(str(destination_assets), str(previous_assets))
        os.replace(str(incoming_assets), str(destination_assets))
        replaced_assets = True
        # Index is served last; its referenced assets and manifest are ready.
        for name in ("manifest.webmanifest", "index.html"):
            os.replace(str(unpacked / name), str(directory / name))
            replaced_files.append(name)
        for path, digest in expected.items():
            checked_file(directory / path, digest)
    except Exception:
        for name in reversed(replaced_files):
            target = directory / name
            if name in backups:
                os.replace(str(backups[name]), str(target))
            else:
                target.unlink()
        if replaced_assets:
            os.replace(str(destination_assets), str(incoming_assets))
        if previous_assets.exists():
            os.replace(str(previous_assets), str(destination_assets))
        raise


def main():
    import fcntl  # Linux servers: serialize promotion even across distinct tags/runs.
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("ipa", "site"))
    parser.add_argument("directory")
    parser.add_argument("stage")
    parser.add_argument("filename")
    parser.add_argument("sha")
    parser.add_argument("--manifest-sha")
    parser.add_argument("--base-url")
    parser.add_argument("--version")
    parser.add_argument("--build", type=int)
    args = parser.parse_args()
    directory, stage = checked_stage(args.directory, args.stage, args.mode)
    lock_path = directory / (".ci-" + args.mode + ".lock")
    descriptor = os.open(str(lock_path), os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o660)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX)
        if args.mode == "ipa":
            promote_ipa(directory, stage, args.filename, args.sha, args.manifest_sha,
                        args.base_url, args.version, args.build)
        else:
            promote_site(directory, stage, args.sha)
    finally:
        os.close(descriptor)
    print("Verified and promoted " + args.mode + " at " + str(directory))


if __name__ == "__main__":
    main()
