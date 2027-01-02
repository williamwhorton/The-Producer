"""Opt-in Linux integration fixture: python3 -m unittest discover -s tests -p review_check_godot.py -v."""

import io
import os
from pathlib import Path
import shutil
import subprocess
import tarfile

from test_review_check import ReviewFixture
from tools import orchestrate, review_check


class GodotReviewChecks(ReviewFixture):
    def setUp(self):
        super().setUp()
        self.review = self.root / f"{self.repo.name}-review-223-fixture"
        source = Path(__file__).resolve().parents[1]
        # Snapshot the real, committed game without registering a fixture in the live repo.
        archive = subprocess.check_output(["git", "archive", "HEAD", "game"], cwd=source)
        with tarfile.open(fileobj=io.BytesIO(archive)) as files:
            files.extractall(self.repo, filter="data")
        self.checkout()
        self.assertFalse((self.review / "game/.godot").exists())

    def stage_and_import(self):
        review_check.prepare(self.repo, self.review, self.sha)
        result = self.invoke("import")
        self.assert_godot_passed(result)
        imports = self.review / "game/.godot/imported"
        self.assertEqual(len(list(imports.glob("test_*.ctex"))), 2)
        profile = self.review / review_check.STAGING
        self.assertTrue(list((profile / "config/godot").glob("editor_settings*.tres")))
        self.assertTrue((profile / "cache/godot").is_dir())

    def assert_godot_passed(self, result):
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertNotRegex(result.stdout, r"(?m)^(SCRIPT ERROR|ERROR):")
        self.assert_clean_and_contained()

    def test_headless_import_portraits_and_user_logs(self):
        # Probe the original commands in a separate checkout with fake host directories.
        # The sentinels show where this pinned Godot build actually writes without routing.
        baseline = self.root / "original"
        review_check.git(self.repo, "worktree", "add", "--detach", str(baseline), self.sha)
        for argv in (["--editor", "--import", "--quit"], ["--script", "res://tests/main_menu.gd"]):
            result = subprocess.run(
                ["godot", "--headless", "--path", "game", *argv], cwd=baseline,
                env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, timeout=120, check=False,
            )
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertNotRegex(result.stdout, r"(?m)^(SCRIPT ERROR|ERROR):")
        external = set(self.sentinel_contents()) - set(self.before)
        for name in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            self.assertTrue(any(path.parts[:2] == (name, "godot") for path in external))
        print("Original Godot wrote to:", sorted({"/".join(p.parts[:2]) for p in external}), flush=True)
        print("Original user:// log files:", sorted(str(p) for p in external if p.suffix == ".log"),
              flush=True)

        # Use a new outside sentinel for the bounded commands.
        self.set_sentinels("confined-outside")
        self.stage_and_import()
        result = self.invoke("godot", "main_menu")
        self.assert_godot_passed(result)
        self.assertIn("PASS:", result.stdout)
        logs = self.review / review_check.STAGING / "data/godot/app_userdata/The Producer/logs"
        self.assertTrue((logs / "reviewer.log").is_file())
        print("Confined import, portrait regression and user://logs verified; outside sentinels unchanged.",
              flush=True)
        state = self.root / f".{self.repo.name}-agent-runs/issue-223/state.json"
        state.parent.mkdir(parents=True)
        orchestrate.write_state(state, issue=223, review_worktree=str(self.review), head_sha=self.sha)
        self.assertEqual(orchestrate.cleanup_worktrees(self.repo, issue=223), (1, []))
        self.assertFalse(self.review.exists())
        self.assertTrue(baseline.is_dir())
        self.assertTrue(state.is_file())
        self.assertEqual(self.sentinel_contents(), self.before)

    def display_command(self, screen="1280x800x24", *, x11=False):
        display = os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")
        if x11:
            display = os.environ.get("DISPLAY")
        prefix = []
        env = self.env.copy()
        if not display:
            if not shutil.which("xvfb-run"):
                self.skipTest("No graphical display or xvfb-run")
            # Xvfb is display infrastructure; only the Godot child is under review.
            prefix = ["xvfb-run", "-a", "-s", f"-screen 0 {screen}"]
        elif os.environ.get("DISPLAY"):
            env["XAUTHORITY"] = os.environ.get("XAUTHORITY", str(Path.home() / ".Xauthority"))
        if prefix:
            env["TMPDIR"] = str(self.review / review_check.STAGING / "tmp")
        return prefix, env

    def test_rendered_menu_when_display_available(self):
        self.stage_and_import()
        prefix, env = self.display_command()
        result = self.invoke("menu-gui", prefix=prefix, env=env)
        self.assert_godot_passed(result)
        self.assertIn("PASS:", result.stdout)
        captures = sorted(path.name for path in (self.review / "game/.godot").glob("issue-205-*.png"))
        self.assertTrue(captures)
        print("Graphical menu regression captured:", captures, flush=True)

    def test_headless_and_rendered_cast_variants(self):
        self.stage_and_import()
        for count, flags in ((2, []), (4, ["--rowan-house-four"])):
            args = ["godot", "rowan_house_cast", "--scenario-seed=21", *flags]
            result = self.invoke(*args)
            self.assert_godot_passed(result)
            self.assertIn(f"PASS: Rowan House {count}-person", result.stdout)
            print(f"{self.sha} {' '.join(args)}: exit {result.returncode}; "
                  f"PASS: Rowan House {count}-person", flush=True)

        prefix, env = self.display_command()
        for count, flags in ((2, []), (4, ["--rowan-house-four"])):
            args = ["godot", "rowan_house_cast", "--scenario-seed=21", *flags, "--gui", "--screenshots"]
            result = self.invoke(*args, prefix=prefix, env=env)
            self.assert_godot_passed(result)
            self.assertIn(f"PASS: Rowan House {count}-person", result.stdout)
            captures = self.review / "game/.godot"
            for label in ("dossier-0", "shared-cell", "after-exit"):
                self.assertTrue((captures / f"issue-168-{count}-{label}.png").is_file())
            print(f"{self.sha} {' '.join(args)}: exit {result.returncode}; "
                  f"PASS: Rowan House {count}-person; game/.godot/issue-168-{count}-*.png",
                  flush=True)

    def test_seeded_natural_floorboards(self):
        self.stage_and_import()
        args = ("godot", "natural_floorboards", "--scenario-seed=21")
        result = self.invoke(*args)
        self.assert_godot_passed(result)
        self.assertIn("PASS: authored natural boards", result.stdout)
        self.assertIn("Replay log:", result.stdout)
        print(f"{self.sha} {' '.join(args)}: exit {result.returncode}\n{result.stdout}", flush=True)

    def test_rendered_preparation_resources_at_both_resolutions(self):
        self.stage_and_import()
        prefix, env = self.display_command("1920x1080x24", x11=True)
        for name, marker, labels in (
            ("initial_preparation_resources", "281", ("installed", "retained", "nightly")),
            ("nightly_resources", "282", ("same-cell-draft", "same-cell-committed", "reset-draft")),
        ):
            for size in ("1248x768", "1600x900"):
                with self.subTest(name=name, size=size):
                    args = ("godot", name, "--scenario-seed=21", "--gui",
                            f"--resolution={size}", "--screenshots")
                    result = self.invoke(*args, prefix=prefix, env=env)
                    self.assert_godot_passed(result)
                    self.assertIn("PASS:", result.stdout)
                    self.assertIn("Replay log:", result.stdout)
                    for label in labels:
                        relative = f"game/.godot/issue-{marker}-{size}-{label}.png"
                        self.assertTrue((self.review / relative).is_file(), relative)
                        self.assertIn(f"Replay screenshot: {relative}", result.stdout)
                    print(f"{self.sha} {' '.join(args)}: exit {result.returncode}\n{result.stdout}",
                          flush=True)
