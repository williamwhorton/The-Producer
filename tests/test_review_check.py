import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

from tools import review_check


class ReviewFixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.repo = self.root / "host"
        self.review = self.root / "review"
        self.repo.mkdir()
        review_check.git(self.repo, "init", "--initial-branch=main")
        (self.repo / ".gitignore").write_text(".godot/\n__pycache__/\n")
        self.set_sentinels("outside")

    def set_sentinels(self, name):
        self.env = os.environ.copy()
        self.sentinel = self.root / name
        self.sentinel.mkdir()
        for key in ("HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME",
                    "XDG_STATE_HOME", "TMPDIR", "TMP", "TEMP", "MESA_SHADER_CACHE_DIR"):
            folder = self.sentinel / key
            folder.mkdir()
            (folder / "sentinel").write_text(key)
            self.env[key] = str(folder)
        self.before = self.sentinel_contents()

    def sentinel_contents(self):
        return {path.relative_to(self.sentinel): path.read_bytes() if path.is_file() else None
                for path in self.sentinel.rglob("*")}

    def checkout(self):
        review_check.git(self.repo, "add", ".")
        review_check.git(self.repo, "-c", "user.name=Fixture", "-c",
                         "user.email=fixture@example.invalid", "commit", "-m", "Fixture")
        self.sha = review_check.git(self.repo, "rev-parse", "HEAD")
        review_check.git(self.repo, "worktree", "add", "--detach", str(self.review), self.sha)

    def invoke(self, *args, cwd=None, prefix=(), env=None):
        return subprocess.run(
            [*prefix, sys.executable, "-I", "-B", str(review_check.LAUNCHER), *args],
            cwd=cwd or self.review, env=env or self.env, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120, check=False,
        )

    def assert_clean_and_contained(self):
        self.assertEqual(review_check.git(self.review, "status", "--porcelain"), "")
        self.assertEqual(review_check.git(self.review, "rev-parse", "HEAD"), self.sha)
        self.assertEqual(self.sentinel_contents(), self.before)


class ReviewCheckTests(ReviewFixture):
    def test_real_python_child_routes_temp_files_and_suppresses_bytecode(self):
        tests = self.repo / "tests"
        tests.mkdir()
        (tests / "test_probe.py").write_text(
            "import os\nfrom pathlib import Path\nimport tempfile\nimport unittest\n"
            "class Probe(unittest.TestCase):\n"
            "    def test_paths(self):\n"
            "        stage = Path.cwd() / '.godot/reviewer'\n"
            "        with tempfile.TemporaryDirectory() as scratch:\n"
            "            self.assertEqual(Path(scratch).parent, stage / 'tmp')\n"
            "            (Path(scratch) / 'probe').write_text('temporary output')\n"
            "        for key, name in [('HOME', 'home'), ('XDG_DATA_HOME', 'data'),\n"
            "                          ('XDG_CONFIG_HOME', 'config'), ('XDG_CACHE_HOME', 'cache'),\n"
            "                          ('XDG_STATE_HOME', 'state')]:\n"
            "            self.assertEqual(Path(os.environ[key]), stage / name)\n"
            "            (stage / name / 'probe').write_text(key)\n"
        )
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        result = self.invoke("python")
        self.assertEqual(result.returncode, 0, result.stdout)
        for name in ("home", "data", "config", "cache", "state"):
            self.assertTrue((self.review / review_check.STAGING / name / "probe").is_file())
        self.assertFalse(list(self.review.rglob("*.pyc")))
        self.assert_clean_and_contained()

    def test_rejects_invalid_paths_before_launch(self):
        self.checkout()
        cache = self.review / ".godot"
        cache.symlink_to(self.sentinel, target_is_directory=True)
        with self.assertRaisesRegex(review_check.ReviewCheckError, "real directory"):
            review_check.prepare(self.repo, self.review, self.sha)
        cache.unlink()
        with self.assertRaisesRegex(review_check.ReviewCheckError, "repository or HEAD"):
            review_check.prepare(self.repo, self.review, "f" * 40)
        with self.assertRaisesRegex(review_check.ReviewCheckError, "linked detached"):
            review_check.prepare(self.repo, self.repo, self.sha)
        review_check.prepare(self.repo, self.review, self.sha)
        (self.review / review_check.STAGING / "data").symlink_to(self.sentinel, target_is_directory=True)
        result = self.invoke("python")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unexpected entry", result.stdout)
        self.assert_clean_and_contained()

    def test_stale_and_foreign_context_rejected(self):
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        other = self.root / "other"
        review_check.git(self.repo, "worktree", "add", "--detach", str(other), self.sha)
        shutil.copytree(self.review / ".godot", other / ".godot")
        replay = ("godot", "rowan_house_cast", "--scenario-seed=21", "--rowan-house-four")
        result = self.invoke(*replay, cwd=other)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Stale or foreign", result.stdout)
        review_check.git(self.review, "-c", "user.name=Fixture", "-c",
                         "user.email=fixture@example.invalid", "commit", "--allow-empty", "-m", "Stale")
        result = self.invoke(*replay)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Stale or foreign", result.stdout)
        self.assertEqual(self.sentinel_contents(), self.before)

    def test_rejects_passthrough_options_and_foreign_test_names(self):
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        for args in (("python", "-c", "print(1)"), ("import", "--path", "/tmp"),
                     ("godot", "../outside"), ("godot", "untracked")):
            with self.subTest(args=args):
                result = self.invoke(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Reviewer check blocked:", result.stdout)
        self.assert_clean_and_contained()

    def test_scenario_options_preserve_only_validated_user_arguments(self):
        name = "rowan_house_cast"
        seed = "--scenario-seed=21"
        four = "--rowan-house-four"
        self.assertEqual(review_check.scenario_options(name, [seed]), (False, None, [seed]))
        self.assertEqual(review_check.scenario_options(name, [seed, four]), (False, None, [seed, four]))
        self.assertEqual(review_check.scenario_options(name, [seed, "--gui", four, "--screenshots"]),
                         (True, None, [seed, four, "--screenshots"]))
        self.assertEqual(review_check.scenario_options("main_menu", []), (False, None, []))

    def test_resource_replays_accept_only_the_approved_matrix(self):
        seed = "--scenario-seed=21"
        for name in ("nightly_resources", "initial_preparation_resources"):
            self.assertEqual(review_check.scenario_options(name, []), (False, None, []))
            self.assertEqual(review_check.scenario_options(name, [seed]), (False, None, [seed]))
            for size in ("1248x768", "1600x900"):
                with self.subTest(name=name, size=size):
                    self.assertEqual(review_check.scenario_options(
                        name, [seed, "--gui", f"--resolution={size}", "--screenshots"]),
                        (True, size, [seed, "--screenshots"]))

    def test_staged_launcher_refuses_unsupported_replay_operations(self):
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        seed = "--scenario-seed=21"
        size = "--resolution=1600x900"
        gui = [seed, "--gui", "--screenshots"]
        for name, options, reason in (
            ("nightly_resources", [seed, size], "requires --gui"),
            ("nightly_resources", gui, "requires --resolution"),
            ("nightly_resources", [seed, "--gui", size], "requires --resolution and --screenshots"),
            ("nightly_resources", [*gui, "--resolution=1920x1080"], "Expected --resolution"),
            ("nightly_resources", [*gui, size, size], "Duplicate"),
            ("nightly_resources", [*gui, size, "--record-evidence"], "Unsupported"),
            ("initial_preparation_resources", [*gui, size, "--screenshots=/tmp/output"], "Duplicate"),
            ("initial_preparation_resources", [seed, "--rowan-house-four"], "Unsupported"),
            ("rowan_house_cast", [*gui, size], "Unsupported"),
            ("natural_floorboards", [], "requires --scenario-seed"),
            ("natural_floorboards", [seed, "--gui"], "Unsupported"),
            ("natural_floorboards", ["--scenario-seed=22"], "approved scenario seed"),
        ):
            with self.subTest(name=name, options=options):
                result = self.invoke("godot", name, *options)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn(reason, result.stdout)
        self.assert_clean_and_contained()

    def test_replay_requires_fresh_outputs_and_rejects_logged_errors(self):
        replay = ("nightly_resources", "1248x768")
        log = self.repo / "log"
        image = self.repo / "capture.png"
        captures = [image]
        log.write_text("PASS: finite nightly stock\n")
        image.write_bytes(b"stale capture")
        previous = {path: review_check.file_stamp(path) for path in (log, image)}
        log.write_text("PASS: finite nightly stock (new run)\n")
        with self.assertRaisesRegex(review_check.ReviewCheckError, "fresh output: capture.png"):
            review_check.verify_replay(self.repo, replay, log, captures, previous)
        image.write_bytes(b"not the requested PNG size")
        with self.assertRaisesRegex(review_check.ReviewCheckError, "screenshot format or size"):
            review_check.verify_replay(self.repo, replay, log, captures, previous)
        log.write_text("PASS: finite nightly stock\nSCRIPT ERROR: regression\n")
        with self.assertRaisesRegex(review_check.ReviewCheckError, "Godot reported errors"):
            review_check.verify_replay(self.repo, replay, log, captures, previous)
        log.write_text("Godot exited early without running the assertions.\n")
        with self.assertRaisesRegex(review_check.ReviewCheckError, "Missing expected replay PASS"):
            review_check.verify_replay(self.repo, replay, log, captures, previous)

    def test_staged_replay_refuses_redirected_capture(self):
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        captures = self.review / "game/.godot"
        captures.mkdir(parents=True)
        image = captures / "issue-282-1600x900-same-cell-draft.png"
        image.hardlink_to(self.sentinel / "HOME/sentinel")
        result = self.invoke("godot", "nightly_resources", "--scenario-seed=21",
                             "--gui", "--resolution=1600x900", "--screenshots")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"Unexpected entry in verification path: {image}", result.stdout)
        self.assert_clean_and_contained()

    def test_staged_launcher_rejects_invalid_scenario_requests(self):
        folder = self.repo / "game/tests"
        folder.mkdir(parents=True)
        (folder / "rowan_house_cast.gd").write_text("extends SceneTree\n")
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        env = {key: value for key, value in self.env.items()
               if key not in ("DISPLAY", "WAYLAND_DISPLAY")}
        seed = "--scenario-seed=21"
        for options, message in (
            ([], "requires --scenario-seed"),
            (["--scenario-seed", "21"], "signed 64-bit"),
            (["--scenario-seed=+21"], "signed 64-bit"),
            (["--scenario-seed=021"], "signed 64-bit"),
            (["--scenario-seed=21.0"], "signed 64-bit"),
            (["--scenario-seed=9223372036854775808"], "signed 64-bit"),
            (["--scenario-seed=-9223372036854775809"], "signed 64-bit"),
            (["--scenario-seed=-9223372036854775808"], "approved scenario seed"),
            (["--scenario-seed=22"], "approved scenario seed"),
            ([seed, "--scenario-seed=22"], "Duplicate"),
            ([seed, "--rowan-house-four", "--rowan-house-four"], "Duplicate"),
            ([seed, "--gui", "--gui"], "Duplicate"),
            ([seed, "--rowan-house-four=false"], "Unsupported"),
            ([seed, "--screenshots"], "requires --gui"),
            ([seed, "--gui"], "requires an existing display"),
            ([seed, "--headless"], "Unsupported"),
            ([seed, "--quit-after=1"], "Unsupported"),
            ([seed, "--script=/tmp/foreign.gd"], "Unsupported"),
            ([seed, "--log-file=/tmp/external.log"], "Unsupported"),
            ([seed, "; touch /tmp/external"], "Unsupported"),
            ([seed, "--", "--screenshots"], "Unsupported"),
        ):
            with self.subTest(options=options):
                result = self.invoke("godot", "rowan_house_cast", *options, env=env)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn(message, result.stdout)
        result = self.invoke("godot", "main_menu", seed)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("No scenario options are approved", result.stdout)
        self.assert_clean_and_contained()

    def test_tracked_symlink_cannot_select_a_script(self):
        folder = self.repo / "game/tests"
        folder.mkdir(parents=True)
        (folder / "rowan_house_cast.gd").symlink_to(self.sentinel / "HOME/sentinel")
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)
        for args in (("godot", "rowan_house_cast", "--scenario-seed=21"), ("menu-gui",)):
            with self.subTest(args=args):
                result = self.invoke(*args)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("Unexpected entry", result.stdout)
        self.assert_clean_and_contained()

    def test_graphical_timeout_fails_and_rechecks_worktree(self):
        folder = self.repo / "game/tests"
        folder.mkdir(parents=True)
        (folder / "rowan_house_cast.gd").write_text("extends SceneTree\n")
        self.checkout()
        review_check.prepare(self.repo, self.review, self.sha)

        def time_out(argv, **kwargs):
            self.assertEqual(kwargs["timeout"], review_check.REPLAY_TIMEOUT)
            self.assertEqual(kwargs["cwd"], self.review)
            self.assertEqual(argv, [
                str(Path(sys.executable).resolve()), "--log-file", "user://logs/reviewer.log",
                "--audio-driver", "Dummy", "--single-window", "--path", "game",
                "--script", "res://tests/rowan_house_cast.gd", "--",
                "--scenario-seed=21", "--rowan-house-four", "--screenshots",
            ])
            raise subprocess.TimeoutExpired(argv, kwargs["timeout"])

        # Retain real Git checks; mock only the engine/version lookup and child.
        def version_or_git(argv, **kwargs):
            return (review_check.GODOT_VERSION if argv[-1] == "--version"
                    else subprocess.check_output(argv, **kwargs))

        engine = Mock(wraps=subprocess)
        engine.check_output.side_effect = version_or_git
        engine.run.side_effect = time_out
        engine.TimeoutExpired = subprocess.TimeoutExpired

        with patch.object(review_check, "__file__", self.review / review_check.LAUNCHER), \
             patch.dict(os.environ, {"DISPLAY": ":1"}), \
             patch.object(review_check.shutil, "which", return_value=sys.executable), \
             patch.object(review_check, "verify_outputs", wraps=review_check.verify_outputs) as verify, \
             patch.object(review_check, "subprocess", engine):
            with self.assertRaisesRegex(review_check.ReviewCheckError, "exceeded 60s"):
                review_check.run(self.review, [
                    "godot", "rowan_house_cast", "--scenario-seed=21", "--rowan-house-four",
                    "--gui", "--screenshots",
                ])
        self.assertEqual(verify.call_count, 2)
        self.assert_clean_and_contained()
