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
REPLAY_TIMEOUT = 60
GODOT_LOG = "logs/reviewer.log"

# Host-reviewed policy, staged independently of the candidate checkout.
SCENARIO_TESTS = {
    "rowan_house_cast": ((21,), ("--rowan-house-four",)),
    "initial_preparation_resources": ((21,), ()),
    "nightly_resources": ((21,), ()),
    "natural_floorboards": ((21,), ()),
}
RESOURCE_CAPTURES = {
    "initial_preparation_resources": (281, ("targeting", "installed", "paused", "retained", "nightly")),
    "nightly_resources": (282, ("same-cell-draft", "same-cell-committed", "multi-action",
                                "reset-targeting", "reset-draft")),
}
REPLAY_PASS = {
    "initial_preparation_resources": "PASS: installed and retained allocations",
    "nightly_resources": "PASS: finite nightly stock",
    "natural_floorboards": "PASS: authored natural boards",
}
RESOLUTIONS = ("1248x768", "1600x900")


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
    # Preserve the ordinary unseeded headless entry point for existing test basenames.
    if not args and name in RESOURCE_CAPTURES:
        return False, None, []
    if name not in SCENARIO_TESTS:
        if args:
            raise ReviewCheckError(f"No scenario options are approved for {name}; ask the host.")
        return False, None, []

    seeds, feature_flags = SCENARIO_TESTS[name]
    seen = set()
    user_options = []
    resolution = None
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
        elif option == "--resolution" and name in RESOURCE_CAPTURES:
            if value not in RESOLUTIONS:
                raise ReviewCheckError(f"Expected --resolution={' or '.join(RESOLUTIONS)}.")
            resolution = value
        elif (separator or name == "natural_floorboards"
              or option not in ("--gui", "--screenshots", *feature_flags)):
            raise ReviewCheckError(f"Unsupported scenario option for {name}: {argument!r}")
        if option not in ("--gui", "--resolution"):
            user_options.append(argument)

    if "--scenario-seed" not in seen:
        raise ReviewCheckError(f"{name} requires --scenario-seed with an approved value: {seeds}.")
    graphical = "--gui" in seen
    if "--screenshots" in seen and not graphical:
        raise ReviewCheckError("--screenshots requires --gui.")
    if resolution and not graphical:
        raise ReviewCheckError("--resolution requires --gui.")
    if graphical and name in RESOURCE_CAPTURES and (not resolution or "--screenshots" not in seen):
        raise ReviewCheckError("Resource GUI replay requires --resolution and --screenshots.")
    return graphical, resolution, user_options


def command(root, args, env):
    if args == ["python"]:
        return [sys.executable, "-B", "-E", "-s", "-m", "unittest", "discover", "-s", "tests", "-v"], None, None
    graphical = False
    replay = None
    if args == ["import"]:
        options = ["--headless", "--path", "game", "--editor", "--import", "--quit"]
    else:
        resolution = None
        if args == ["menu-gui"]:
            name = "main_menu"
            graphical, user_options = True, ["--scenario-seed=21", "--screenshots"]
        elif len(args) >= 2 and args[0] == "godot":
            name = args[1]
            graphical, resolution, user_options = scenario_options(name, args[2:])
            if name in REPLAY_PASS and user_options:
                replay = (name, resolution)
        else:
            raise ReviewCheckError("Expected import, godot TEST_NAME [approved options], menu-gui, or python.")
        script = test_script(root, name)
        if graphical:
            if not (env.get("DISPLAY") or env.get("WAYLAND_DISPLAY")):
                raise ReviewCheckError("Graphical verification requires an existing display; ask the host.")
            mode = ["--audio-driver", "Dummy", "--single-window"]
            if resolution:
                if not env.get("DISPLAY"):
                    raise ReviewCheckError("Resource GUI replay requires an existing X11 display; ask the host.")
                mode.extend(["--display-driver", "x11", "--resolution", resolution])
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
    return ([str(executable), "--log-file", f"user://{GODOT_LOG}", *options],
            REPLAY_TIMEOUT if graphical or replay else None, replay)


def replay_outputs(root, env, replay):
    name, resolution = replay
    log = Path(env["XDG_DATA_HOME"]) / "godot/app_userdata/The Producer" / GODOT_LOG
    captures = []
    if resolution:
        issue, labels = RESOURCE_CAPTURES[name]
        captures = [root / "game/.godot" / f"issue-{issue}-{resolution}-{label}.png" for label in labels]
    return log, captures


def file_stamp(path):
    if not path.is_file():
        return None
    info = path.stat()
    return info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def verify_replay(root, replay, log, captures, previous):
    for path in (log, *captures):
        stamp = file_stamp(path)
        if not stamp or not stamp[1] or stamp == previous[path]:
            raise ReviewCheckError(f"Replay did not produce fresh output: {path.relative_to(root)}")
    passed = False
    with log.open(encoding="utf-8", errors="replace") as output:
        for line in output:
            if line.startswith(("ERROR:", "SCRIPT ERROR:")):
                raise ReviewCheckError(f"Godot reported errors; see {log.relative_to(root)}.")
            passed |= line.startswith(REPLAY_PASS[replay[0]])
    if not passed:
        raise ReviewCheckError(f"Missing expected replay PASS result; see {log.relative_to(root)}.")
    if captures:
        width, height = (int(size) for size in replay[1].split("x"))
        # Check the PNG signature and the IHDR dimensions reported by Godot.
        header = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + width.to_bytes(4, "big") + height.to_bytes(4, "big")
        for path in captures:
            with path.open("rb") as image:
                if image.read(len(header)) != header:
                    raise ReviewCheckError(f"Unexpected screenshot format or size: {path.relative_to(root)}")
            print(f"Replay screenshot: {path.relative_to(root)}")
    print(f"Replay log: {log.relative_to(root)}")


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
    argv, timeout, replay = command(root, args, env)
    if replay:
        log, captures = replay_outputs(root, env, replay)
        previous = {path: file_stamp(path) for path in (log, *captures)}
    try:
        result = subprocess.run(argv, cwd=root, env=env, check=False, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise ReviewCheckError(
            f"Godot verification exceeded {timeout}s; inspect the captured output and ask the host."
        ) from exc
    finally:
        if identity(root) != before:
            raise ReviewCheckError("Review HEAD or worktree changed during verification.")
        verify_outputs(root)
    if result.returncode == 0 and replay:
        verify_replay(root, replay, log, captures, previous)
    # subprocess uses negative numbers for signals; report the usual shell status.
    return result.returncode if result.returncode >= 0 else 128 - result.returncode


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
