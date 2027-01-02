#!/usr/bin/env python3
"""Runner-only deployment: strictly pinned SSH, staged upload, public verification."""
import argparse
import base64
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

from deploy_payload import IPA_NAME, sha256
from publish_update import read_ipa_info

PRIMARY = ("47.243.53.7", "glassmusic-deploy",
           "SHA256:fb0ZtFCa7mNcrqpr4xkgx7RxDQnNthAchPIhjy3vMQU",
           "https://glassmusic.xin/glassmusic")
MIRROR = ("8.163.69.242", "root",
          "SHA256:KpqN1cQc2aRbVPuZrcUZ60dIc7DlWckes9on4y6Vs1I",
          "http://8.163.69.242/glassmusic")
UPDATE_DIR = "/var/www/glassmusic/glassmusic"
SITE_DIR = "/var/www/glassmusic"
HELPER = Path(__file__).with_name("deploy_payload.py")


def run(args, capture=False):
    result = subprocess.run(args, check=True, text=True,
                            stdout=subprocess.PIPE if capture else None, timeout=180)
    return result.stdout if capture else result


def pinned_key(host, fingerprint, scan):
    matches = set()
    for line in scan.splitlines():
        parts = line.split()
        if len(parts) != 3 or parts[0] != host or parts[1] != "ssh-ed25519":
            continue
        key = base64.b64decode(parts[2], validate=True)
        actual = "SHA256:" + base64.b64encode(hashlib.sha256(key).digest()).decode().rstrip("=")
        if actual != fingerprint:
            raise ValueError("SSH host fingerprint mismatch for " + host)
        matches.add(line)
    if len(matches) != 1:
        raise ValueError("No unique pinned ED25519 host key for " + host)
    return matches.pop() + "\n"


class Deployment:
    def __init__(self, config, temp, key):
        self.host, user, fp, self.base_url = config
        self.target = user + "@" + self.host
        known_hosts = temp / ("known_hosts-" + self.host)
        scan = run(["ssh-keyscan", "-T", "15", "-t", "ed25519", self.host], capture=True)
        known_hosts.write_text(pinned_key(self.host, fp, scan), encoding="utf-8")
        self.options = ["-F", "/dev/null", "-i", str(key), "-o", "BatchMode=yes",
                        "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=yes",
                        "-o", "UserKnownHostsFile=" + str(known_hosts),
                        "-o", "GlobalKnownHostsFile=/dev/null",
                        "-o", "HostKeyAlgorithms=ssh-ed25519", "-o", "UpdateHostKeys=no",
                        "-o", "ConnectTimeout=30", "-o", "ServerAliveInterval=15",
                        "-o", "ServerAliveCountMax=3"]
        print("Verified pinned host key for " + self.target, flush=True)

    def remote(self, args, capture=False):
        command = " ".join(shlex.quote(str(value)) for value in args)
        return run(["ssh", *self.options, self.target, command], capture)

    def upload(self, files, stage):
        run(["scp", *self.options, *(str(file) for file in files), self.target + ":" + stage + "/"])

    def stage(self, directory, mode):
        path = self.remote(["mktemp", "-d", directory + "/.ci-" + mode + "-XXXXXX"], capture=True).strip()
        if not re.fullmatch(re.escape(directory) + r"/\.ci-" + mode + r"-[A-Za-z0-9]+", path):
            raise ValueError("Unexpected remote stage path")
        return path

    def clean(self, stage, directory, mode):
        # A static asset directory moved from root ownership can be retained for
        # rollback: the restricted account cannot safely remove those files.
        self.remote(["python3", "-c", r"""
from pathlib import Path
import re, shutil, sys
p = Path(sys.argv[1])
root = Path(sys.argv[2]).resolve()
mode = sys.argv[3]
if p.is_symlink() or p.resolve().parent != root or not re.fullmatch(r'\.ci-' + mode + r'-[A-Za-z0-9]+', p.name):
    raise ValueError('refusing unsafe stage cleanup')
if (p / 'previous-assets').exists():
    print('Static assets rollback copy retained at ' + str(p / 'previous-assets'))
else:
    shutil.rmtree(str(p))
""", stage, directory, mode])

    def promote(self, directory, mode, filename, digest, files, extra):
        stage = self.stage(directory, mode)
        try:
            self.upload([HELPER, *files], stage)
            self.remote(["python3", stage + "/" + HELPER.name, mode, directory, stage,
                         filename, digest, *extra])
        finally:
            try:
                self.clean(stage, directory, mode)
            except (OSError, ValueError, subprocess.SubprocessError):
                print("WARNING: stage cleanup failed for " + self.target + " at " + stage, file=sys.stderr)


def verify_public(base_url, filename, manifest, digest, temp):
    # Fetch bytes, not just an HTTP 200 or the first few manifest lines.
    with urllib.request.urlopen(base_url + "/update.json", timeout=45) as response:
        actual_manifest = response.read()
    if actual_manifest != manifest.read_bytes():
        raise ValueError("public manifest mismatch: " + base_url)
    output = temp / "public-verification.ipa"
    with urllib.request.urlopen(base_url + "/" + filename, timeout=90) as response, output.open("wb") as stream:
        shutil.copyfileobj(response, stream)
    if sha256(output) != digest:
        raise ValueError("public IPA SHA256 mismatch: " + base_url)
    output.unlink()
    print("Verified public manifest and full IPA SHA256 for " + base_url, flush=True)


def deploy_ipa(args, temp, key):
    ipa = Path(args.ipa).resolve(strict=True)
    if not IPA_NAME.fullmatch(ipa.name):
        raise ValueError("Unexpected IPA filename")
    version, build = read_ipa_info(ipa)
    if version != args.version or build != args.build or ipa.name != "GlassMusic-{}-v{}-unsigned.ipa".format(build, version):
        raise ValueError("IPA metadata does not match the CI build")
    digest = sha256(ipa)
    print("IPA SHA256: " + digest, flush=True)
    stage = temp / "manifest"
    stage.mkdir()
    notes = Path(args.notes_file).read_text(encoding="utf-8").strip()
    manifest = stage / "update.json"
    # Pin both hosts before making any deployment, then verify primary first.
    targets = [Deployment(cfg, temp, key) for cfg in (PRIMARY, MIRROR)]
    for target in targets:
        payload = {"version": version, "build": build, "name": "GlassMusicv" + version,
                   "ipa_url": target.base_url + "/" + ipa.name, "ipa_name": ipa.name, "notes": notes}
        manifest.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        manifest_sha = sha256(manifest)
        target.promote(UPDATE_DIR, "ipa", ipa.name, digest, [ipa, manifest],
                       ["--manifest-sha", manifest_sha, "--base-url", target.base_url,
                        "--version", version, "--build", str(build)])
        verify_public(target.base_url, ipa.name, manifest, digest, temp)


def deploy_site(temp, key):
    site = Path("site").resolve(strict=True)
    archive = temp / "site.tar.gz"
    # Exactly these static paths; do not ship other files or modify nginx.
    with tarfile.open(archive, "w:gz") as bundle:
        for name in ("index.html", "manifest.webmanifest", "assets"):
            bundle.add(str(site / name), arcname=name)
    primary = Deployment(PRIMARY, temp, key)
    primary.promote(SITE_DIR, "site", archive.name, sha256(archive), [archive], [])
    print("Static files verified remotely. Public website remains paused; no nginx or certificate changes.")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    ipa = sub.add_parser("ipa")
    ipa.add_argument("--ipa", required=True)
    ipa.add_argument("--version", required=True)
    ipa.add_argument("--build", required=True, type=int)
    ipa.add_argument("--notes-file", required=True)
    sub.add_parser("site")
    args = parser.parse_args()
    secret = os.environ.get("SSH_KEY")
    if not secret:
        raise ValueError("GLASSMUSIC_SSH_KEY is required")
    # Do not log the key or store it in the repository.
    with tempfile.TemporaryDirectory(prefix="glassmusic-deploy-") as tmp:
        temp = Path(tmp)
        key = temp / "ssh-key"
        key.write_text(secret.rstrip("\n") + "\n", encoding="utf-8")
        key.chmod(0o600)
        if args.mode == "ipa":
            deploy_ipa(args, temp, key)
        else:
            deploy_site(temp, key)


if __name__ == "__main__":
    main()
