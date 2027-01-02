import base64
import hashlib
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path

from deploy import PRIMARY, MIRROR, pinned_key
from deploy_payload import checked_stage, promote_ipa, promote_site, sha256


class DeployTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.directory = Path(self.tmp.name)
        self.stage = self.directory / ".ci-ipa-test123"
        self.stage.mkdir()
        self.file = "GlassMusic-154-v0.1.18-unsigned.ipa"
        self.base = PRIMARY[3]
        self.ipa = self.stage / self.file
        self.ipa.write_bytes(b"synthetic IPA payload")
        self.manifest = self.stage / "update.json"
        self.manifest.write_text(json.dumps({"version": "0.1.18", "build": 154,
                                            "ipa_name": self.file, "ipa_url": self.base + "/" + self.file}),
                                 encoding="utf-8")
        self.ipa_sha = sha256(self.ipa)
        self.manifest_sha = sha256(self.manifest)

    def promote(self):
        promote_ipa(self.directory, self.stage, self.file, self.ipa_sha, self.manifest_sha,
                    self.base, "0.1.18", 154)

    def test_verified_ipa_promotion(self):
        self.promote()
        self.assertEqual(sha256(self.directory / self.file), self.ipa_sha)
        self.assertEqual(sha256(self.directory / "update.json"), self.manifest_sha)

    def test_invalid_ipa_keeps_previous_manifest(self):
        old = self.directory / "update.json"
        old.write_text('{"build":153}', encoding="utf-8")
        self.ipa.write_bytes(b"truncated")
        with self.assertRaises(ValueError):
            self.promote()
        self.assertEqual(old.read_text(encoding="utf-8"), '{"build":153}')
        self.assertFalse((self.directory / self.file).exists())

    def test_manifest_hash_mismatch(self):
        self.manifest.write_text("tampered", encoding="utf-8")
        with self.assertRaises(ValueError):
            self.promote()
        self.assertFalse((self.directory / self.file).exists())

    def test_refuses_older_build(self):
        old = self.directory / "update.json"
        old.write_text('{"build":155}', encoding="utf-8")
        with self.assertRaises(ValueError):
            self.promote()
        self.assertEqual(old.read_text(encoding="utf-8"), '{"build":155}')

    def test_idempotent_same_filename_only_for_identical_payload(self):
        target = self.directory / self.file
        target.write_bytes(b"older bytes with same name")
        with self.assertRaises(ValueError):
            self.promote()
        target.write_bytes(self.ipa.read_bytes())
        self.promote()
        self.assertEqual(sha256(target), self.ipa_sha)

    def test_rejects_wrong_manifest_url_even_with_valid_hash(self):
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        data["ipa_url"] = MIRROR[3] + "/" + self.file
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        self.manifest_sha = sha256(self.manifest)
        with self.assertRaises(ValueError):
            self.promote()

    def test_rejects_staging_escape(self):
        checked_stage(self.directory, self.stage, "ipa")
        with self.assertRaises(ValueError):
            checked_stage(self.directory, self.stage, "site")

    def test_host_key_fingerprint_pin(self):
        data = b"test host public key"
        encoded = base64.b64encode(data).decode()
        fingerprint = "SHA256:" + base64.b64encode(hashlib.sha256(data).digest()).decode().rstrip("=")
        host = PRIMARY[0]
        good = host + " ssh-ed25519 " + encoded
        self.assertEqual(pinned_key(host, fingerprint, good), good + "\n")
        with self.assertRaises(ValueError):
            pinned_key(host, PRIMARY[2], good)
        with self.assertRaises(ValueError):
            pinned_key(host, fingerprint, "")

    def make_site(self, entries):
        stage = self.directory / ".ci-site-test123"
        stage.mkdir()
        archive = stage / "site.tar.gz"
        with tarfile.open(archive, "w:gz") as bundle:
            for name, contents in entries.items():
                info = tarfile.TarInfo(name)
                info.size = len(contents)
                bundle.addfile(info, io.BytesIO(contents))
        return stage, archive

    def test_site_only_changes_allowed_paths_and_preserves_legacy_assets(self):
        updates = self.directory / "glassmusic"
        updates.mkdir()
        (updates / "update.json").write_bytes(b"untouched updater manifest")
        assets = self.directory / "assets"
        assets.mkdir()
        (assets / "legacy.png").write_bytes(b"keep")
        (self.directory / "index.html").write_bytes(b"old")
        stage, archive = self.make_site({"index.html": b"new", "manifest.webmanifest": b"{}",
                                         "assets/demo.png": b"asset"})
        promote_site(self.directory, stage, sha256(archive))
        self.assertEqual((updates / "update.json").read_bytes(), b"untouched updater manifest")
        self.assertEqual((assets / "legacy.png").read_bytes(), b"keep")
        self.assertEqual((assets / "demo.png").read_bytes(), b"asset")
        self.assertEqual((self.directory / "index.html").read_bytes(), b"new")

    def test_reject_site_archive_path_traversal(self):
        stage, archive = self.make_site({"index.html": b"new", "manifest.webmanifest": b"{}",
                                         "assets/../glassmusic/update.json": b"bad"})
        with self.assertRaises(ValueError):
            promote_site(self.directory, stage, sha256(archive))
        self.assertFalse((self.directory / "glassmusic").exists())


if __name__ == "__main__":
    unittest.main()
