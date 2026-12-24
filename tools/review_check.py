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
GRAPHICAL_TIMEOUT = 60

# Host-reviewed policy: test basename -> (approved replay seeds, approved feature flags).
# These scripts support both modes and may capture to their fixed paths in GUI mode.
SCENARIO_TESTS = {
    "rowan_house_cast": ((21,), ("--rowan-house-four",)),
}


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


def test_script(root, name):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        raise ReviewCheckError("Expected a Godot test basename without a path or extension.")
    script = f"tests/{name}.gd"
    path = directory(root, Path("game/tests")) / f"{name}.gd"
    if path.is_symlink() or not path.is_file() or not git(root, "ls-files", "--", f"game/{script}"):
        raise ReviewCheckError(f"Expected a tracked, non-symlink Godot test: {script}")
    return f"res://{script}"


def scenario_options(name, args):
    if name not in SCENARIO_TESTS:
        if args:
            raise ReviewCheckError(f"No scenario options are approved for {name}; ask the host.")
        return False, []

    seeds, feature_flags = SCENARIO_TESTS[name]
    seen = set()
    user_options = []
    for argument in args:
        option, separator, value = argument.partition("=")
        if option in seen:
            raise ReviewCheckError(f"Duplicate scenario option: {option}")
        seen.add(option)
        if option == "--scenario-seed":
            if (not separator or not re.fullmatch(r"0|-?[1-9][0-9]{0,18}", value)
                    or not -(2**63) <= int(value) < 2**63):
                raise ReviewCheckError("Expected --scenario-seed=<signed 64-bit decimal integer>.")
            if int(value) not in seeds:
                raise ReviewCheckError(f"{name} requires an approved scenario seed: {seeds}.")
        elif separator or option not in ("--gui", "--screenshots", *feature_flags):
            raise ReviewCheckError(f"Unsupported scenario option for {name}: {argument!r}")
        if option != "--gui":
            user_options.append(argument)

    if "--scenario-seed" not in seen:
        raise ReviewCheckError(f"{name} requires --scenario-seed with an approved value: {seeds}.")
    graphical = "--gui" in seen
    if "--screenshots" in seen and not graphical:
        raise ReviewCheckError("--screenshots requires --gui.")
    return graphical, user_options


def command(root, args, env):
    if args == ["python"]:
        return [sys.executable, "-B", "-E", "-s", "-m", "unittest", "discover", "-s", "tests", "-v"], None
    graphical = False
    if args == ["import"]:
        options = ["--headless", "--path", "game", "--editor", "--import", "--quit"]
    else:
        if args == ["menu-gui"]:
            name = "main_menu"
            graphical, user_options = True, ["--scenario-seed=21", "--screenshots"]
        elif len(args) >= 2 and args[0] == "godot":
            name = args[1]
            graphical, user_options = scenario_options(name, args[2:])
        else:
            raise ReviewCheckError("Expected import, godot TEST_NAME [approved options], menu-gui, or python.")
        script = test_script(root, name)
        if graphical:
            if not (env.get("DISPLAY") or env.get("WAYLAND_DISPLAY")):
                raise ReviewCheckError("Graphical verification requires an existing display; ask the host.")
            mode = ["--audio-driver", "Dummy", "--single-window"]
        else:
            mode = ["--headless"]
        options = [*mode, "--path", "game", "--script", script]
        if user_options:
            options.extend(["--", *user_options])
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
    return ([str(executable), "--log-file", "user://logs/reviewer.log", *options],
            GRAPHICAL_TIMEOUT if graphical else None)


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
    argv, timeout = command(root, args, env)
    try:
        result = subprocess.run(argv, cwd=root, env=env, check=False, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise ReviewCheckError(
            f"Graphical verification exceeded {timeout}s; inspect the captured output and ask the host."
        ) from exc
    finally:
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
