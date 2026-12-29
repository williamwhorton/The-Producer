"""Opt-in inventory check for the playable Godot project."""

import json
from pathlib import Path, PurePosixPath
import subprocess
import unittest
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs/asset-manifest.json"
KINDS = {"project-generated", "project-authored", "engine-built-in", "external"}
REQUIRED_TEXT = ("id", "kind", "use", "source", "author", "license", "redistribution",
                 "attribution", "unknowns")
ASSET_SUFFIXES = set("""
    .svg .svgz .png .jpg .jpeg .webp .bmp .tga .dds .ktx .exr .hdr .ico .icns
    .ttf .otf .woff .woff2 .fnt .font
    .wav .ogg .mp3 .opus .flac .aiff .mid .midi .ogv
    .gltf .glb .blend .fbx .obj .mtl .dae .mesh .tres .res
""".split())


class AssetManifestTest(unittest.TestCase):
    def assert_local_file(self, value):
        path = ROOT / value.split("#", 1)[0]
        self.assertTrue(
            path.resolve().is_relative_to(ROOT) and path.is_file(),
            f"Missing or out-of-repository file: {value}",
        )

    def test_player_project_inventory(self):
        entries = json.loads(MANIFEST.read_text(encoding="utf-8"))
        self.assertIsInstance(entries, list)
        self.assertTrue(entries, "Manifest has no entries")
        seen_ids = set()
        listed_files = set()
        for entry in entries:
            with self.subTest(entry=entry.get("id", "<missing id>")):
                for key in REQUIRED_TEXT:
                    value = entry.get(key)
                    self.assertTrue(isinstance(value, str) and value.strip(), f"Missing {key}")
                self.assertIn(entry["kind"], KINDS)
                self.assertNotIn(entry["id"], seen_ids, "Duplicate manifest ID")
                seen_ids.add(entry["id"])

                evidence = entry.get("evidence")
                self.assertTrue(isinstance(evidence, list) and evidence, "Missing evidence")
                for reference in evidence:
                    self.assertTrue(isinstance(reference, str) and reference.strip(), "Blank evidence")
                    if "://" in reference:
                        url = urlsplit(reference)
                        self.assertTrue(
                            url.scheme == "https" and url.hostname,
                            f"Invalid evidence URL: {reference}",
                        )
                    else:
                        self.assert_local_file(reference)

                files = entry.get("files", [])
                self.assertIsInstance(files, list)
                for file in files:
                    self.assertTrue(file.startswith("game/"), f"Expected a game asset: {file}")
                    self.assert_local_file(file)
                    self.assertNotIn(file, listed_files, f"Duplicate asset file: {file}")
                    listed_files.add(file)

        paths = subprocess.check_output(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "game/"],
            cwd=ROOT,
        ).decode("utf-8").split("\0")
        candidates = set()
        for name in filter(None, paths):
            path = PurePosixPath(name)
            if path.parts[1] in {"tests", ".godot"}:
                continue
            if path.suffix == ".import":
                candidates.add(str(path.with_suffix("")))
            elif path.suffix.lower() in ASSET_SUFFIXES:
                candidates.add(name)

        self.assertEqual(
            candidates - listed_files, set(),
            "Add missing asset paths to the manifest's files lists",
        )
