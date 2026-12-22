import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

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
        result = self.invoke("python", cwd=other)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Stale or foreign", result.stdout)
        review_check.git(self.review, "-c", "user.name=Fixture", "-c",
                         "user.email=fixture@example.invalid", "commit", "--allow-empty", "-m", "Stale")
        result = self.invoke("python")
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
