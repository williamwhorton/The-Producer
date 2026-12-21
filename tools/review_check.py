#!/usr/bin/env python3
"""Stage and run bounded Reviewer checks on Linux; output routing, not a sandbox."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


STAGING = Path(".godot/reviewer")
LAUNCHER = STAGING / "review_check.py"
GODOT_VERSION = "4.7.2.stable.official.ed1daf0bf"
COMMAND = f"python3 -I -B {LAUNCHER}"


class ReviewCheckError(RuntimeError):
    pass


def git(root, *args):
    return subprocess.check_output(
        ["git", "--no-optional-locks", *args], cwd=root, text=True, timeout=30
    ).strip()


def identity(root):
    if root != root.resolve(strict=True) or git(root, "rev-parse", "--show-toplevel") != str(root):
        raise ReviewCheckError("Expected the canonical Git worktree root.")
    common_dir = git(root, "rev-parse", "--path-format=absolute", "--git-common-dir")
    git_dir = git(root, "rev-parse", "--absolute-git-dir")
    if common_dir == git_dir or git(root, "branch", "--show-current"):
        raise ReviewCheckError("Expected a linked detached review worktree.")
    return {"root": str(root), "common_dir": common_dir, "git_dir": git_dir,
            "head": git(root, "rev-parse", "HEAD")}


def directory(root, relative):
    """Reject redirected path components before creating or using a directory."""
    path = root
    for component in relative.parts:
        path /= component
        if path.is_symlink() or (path.exists() and not path.is_dir()):
            raise ReviewCheckError(f"Expected a real directory: {path}")
    return path


def check_tree(path):
    if not path.exists():
        return
    # An existing redirected descendant could be opened by Godot, Python or a driver.
    for entry in path.rglob("*"):
        if entry.is_symlink() or (not entry.is_dir() and
                                 (not entry.is_file() or entry.stat().st_nlink != 1)):
            raise ReviewCheckError(f"Unexpected entry in verification path: {entry}")


def verify_outputs(root):
    for relative in (STAGING.parent, Path("game/.godot")):
        path = directory(root, relative)
        if git(root, "ls-files", "--", str(relative)):
            raise ReviewCheckError(f"Verification output path contains tracked files: {relative}")
        if not git(root, "check-ignore", "--", f"{relative}/"):
            raise ReviewCheckError(f"Verification output path must be ignored: {relative}")
        check_tree(path)
    if git(root, "status", "--porcelain", "--untracked-files=all"):
        raise ReviewCheckError("Review checkout has changed files.")


def prepare(source, root, sha):
    """Host-only staging from the chosen runner, never from the reviewed checkout."""
    context = identity(root)
    if context["head"] != sha or context["common_dir"] != git(
            source, "rev-parse", "--path-format=absolute", "--git-common-dir"):
        raise ReviewCheckError("Review checkout differs from the assigned repository or HEAD.")
    verify_outputs(root)
    staging = root / STAGING
    staging.mkdir(mode=0o700, parents=True, exist_ok=False)
    shutil.copyfile(Path(__file__).resolve(), root / LAUNCHER)
    (staging / "context.json").write_text(json.dumps(context), encoding="utf-8")


def test_environment(root):
    env = os.environ.copy()
    if env.get("DISPLAY") and not env.get("XAUTHORITY") and env.get("HOME"):
        env["XAUTHORITY"] = str(Path(env["HOME"]) / ".Xauthority")
    for key, name in {
        "HOME": "home", "XDG_DATA_HOME": "data", "XDG_CONFIG_HOME": "config",
        "XDG_CACHE_HOME": "cache", "XDG_STATE_HOME": "state", "TMPDIR": "tmp",
        "MESA_SHADER_CACHE_DIR": "cache",
    }.items():
        path = directory(root, STAGING / name)
        path.mkdir(mode=0o700, exist_ok=True)
        env[key] = str(path)
    env.update(TMP=env["TMPDIR"], TEMP=env["TMPDIR"], PYTHONDONTWRITEBYTECODE="1")
    return env


def command(root, args, env):
    if args == ["python"]:
        return [sys.executable, "-B", "-E", "-s", "-m", "unittest", "discover", "-s", "tests", "-v"]
    if args == ["import"]:
        options = ["--headless", "--path", "game", "--editor", "--import", "--quit"]
    elif args == ["menu-gui"]:
        if not (env.get("DISPLAY") or env.get("WAYLAND_DISPLAY")):
            raise ReviewCheckError("The graphical menu check requires an existing display.")
        options = ["--path", "game", "--audio-driver", "Dummy", "--single-window",
                   "--script", "res://tests/main_menu.gd", "--", "--scenario-seed=21", "--screenshots"]
    elif len(args) == 2 and args[0] == "godot" and re.fullmatch(r"[a-z][a-z0-9_]*", args[1]):
        script = f"tests/{args[1]}.gd"
        if not (root / "game" / script).is_file() or not git(root, "ls-files", "--", f"game/{script}"):
            raise ReviewCheckError(f"Expected a tracked game test: {script}")
        options = ["--headless", "--path", "game", "--script", f"res://{script}"]
    else:
        raise ReviewCheckError("Expected import, godot TEST_NAME, menu-gui, or python.")
    executable = shutil.which("godot")
    if executable is None:
        raise ReviewCheckError("Godot is missing from PATH.")
    executable = Path(executable).resolve(strict=True)
    for marker in ("._sc_", "_sc_"):
        entry = executable.with_name(marker)
        if entry.exists() or entry.is_symlink():
            raise ReviewCheckError(f"Godot self-contained mode would override XDG paths: {entry}")
    version = subprocess.check_output([str(executable), "--version"], env=env, text=True, timeout=30)
    if version.strip() != GODOT_VERSION:
        raise ReviewCheckError(f"Expected Godot {GODOT_VERSION}, found {version.strip()}.")
    return [str(executable), "--log-file", "user://logs/reviewer.log", *options]


def run(root, args):
    if Path(__file__).absolute() != root / LAUNCHER:
        raise ReviewCheckError("Use the host-staged launcher from the assigned review root.")
    before = identity(root)
    verify_outputs(root)
    context = json.loads((root / STAGING / "context.json").read_text(encoding="utf-8"))
    if context != before:
        raise ReviewCheckError("Stale or foreign review context.")
    if args != ["python"]:
        check_tree(directory(root, Path("game")))
    env = test_environment(root)
    argv = command(root, args, env)
    result = subprocess.run(argv, cwd=root, env=env, check=False)
    if identity(root) != before:
        raise ReviewCheckError("Review HEAD or worktree changed during verification.")
    verify_outputs(root)
    return result.returncode


if __name__ == "__main__":
    try:
        if sys.argv[1:2] == ["prepare"] and len(sys.argv) == 4:
            source = Path(__file__).resolve().parent
            if source.name != "tools":
                raise ReviewCheckError("Only the host runner can stage the launcher.")
            prepare(source.parent, Path(sys.argv[2]), sys.argv[3])
        else:
            sys.exit(run(Path.cwd(), sys.argv[1:]))
    except (ReviewCheckError, OSError, ValueError, subprocess.SubprocessError) as exc:
        sys.exit(f"Reviewer check blocked: {exc}")
