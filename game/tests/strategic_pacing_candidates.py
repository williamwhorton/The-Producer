"""Compare #213 and #255 pacing candidates in disposable Godot project copies."""

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


PROJECT = Path(__file__).resolve().parents[1]
TRACE = "strategic_pacing_trace.gd"
CANDIDATES = {
    "double_dwell": (
        "contestant_runtime.gd",
        (
            ("_DAY_DWELL := Vector2i(12, 20)", "_DAY_DWELL := Vector2i(24, 40)"),
            ("_NIGHT_DWELL := Vector2i(36, 56)", "_NIGHT_DWELL := Vector2i(72, 112)"),
        ),
    ),
    "spaced_rolls": (
        "supernatural_emergence.gd",
        (("if origin == &\"\":", "if origin == &\"\" or (_clock.current_tick() - 1) % 8 != 0:"),),
    ),
    "intermittent_sustained_input": (
        "supernatural_emergence.gd",
        (
            (
                "\t\tenergy = _add_energy(energy, stress_by_room.get(room, 0))",
                "\t\tif _clock.current_tick() % 2 == 0:\n"
                "\t\t\tenergy = _add_energy(energy, stress_by_room.get(room, 0))",
            ),
        ),
    ),
    "periodic_checks": (
        "supernatural_emergence.gd",
        (("if tick < _next_check_tick:", "if (tick - 1) % _check_interval != 0:"),),
    ),
    "half_stress_credit": (
        "supernatural_emergence.gd",
        (
            (
                "energy = _add_energy(energy, stress_by_room.get(room, 0))",
                "energy = _add_energy(energy, (stress_by_room.get(room, 0) + 1) >> 1)",
            ),
        ),
    ),
}
HISTORICAL = ("double_dwell", "spaced_rolls", "intermittent_sustained_input")


def run_godot(project, *args):
    result = subprocess.run(
        ["godot", "--headless", "--path", str(project), "--no-header", *args],
        capture_output=True,
        text=True,
        timeout=240,
        check=True,
    )
    # Godot can report a script error yet return exit status zero.
    if any(line.startswith(("SCRIPT ERROR:", "ERROR:"))
           for line in (result.stdout + result.stderr).splitlines()):
        raise RuntimeError(result.stdout + result.stderr)
    return result.stdout


def compare(candidate):
    filename, replacements = CANDIDATES[candidate]
    with tempfile.TemporaryDirectory(prefix="pacing-213-") as scratch:
        project = Path(scratch) / "game"
        shutil.copytree(PROJECT, project, ignore=shutil.ignore_patterns(".godot", "tests"))
        (project / "tests").mkdir()
        shutil.copy2(PROJECT / "tests" / TRACE, project / "tests" / TRACE)

        path = project / "simulation" / filename
        source = path.read_text(encoding="utf-8")
        for original, alternate in replacements:
            if source.count(original) != 1:
                raise RuntimeError(f"{candidate}: expected exactly one match for {original!r}")
            source = source.replace(original, alternate)
        path.write_text(source, encoding="utf-8")

        run_godot(project, "--editor", "--import")
        profile = "pre_255" if candidate in HISTORICAL else "baseline"
        output = run_godot(project, "--script", "res://tests/" + TRACE, "--", "--matrix", profile)
        rows = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
        if len(rows) != 18:
            raise RuntimeError(f"{candidate}: expected eighteen matched seed/case summaries")
        for row in rows:
            if candidate in HISTORICAL and row["case"] not in ("quiet", "low", "concentrated"):
                continue
            row["profile"] = candidate
            print(json.dumps(row, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", nargs="?", choices=CANDIDATES)
    args = parser.parse_args()
    for name in ([args.candidate] if args.candidate else HISTORICAL):
        compare(name)
