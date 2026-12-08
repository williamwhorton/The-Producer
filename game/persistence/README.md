# Persistence boundary

Save/load and campaign continuity belong here, outside the simulation and
the player-facing views. No format, storage API, or campaign state is
selected by #27. The preview does not read or write game saves.

## #18 — Fixed-scenario persistence spike

[Issue #18](https://github.com/williamwhorton/The-Producer/issues/18) approves
this investigation only. The [headless harness](../tests/season_persistence.gd)
uses the #27 game project, the #28 seeded scheduler, the
[#30 authored house](../scenarios/house_preview.json), and the #39
observation projector. Both experiment scripts live under `tests/`, which
the player export excludes.

The private checkpoint records the fixture ID, authored scenario SHA-256,
schema version, exact seed, elapsed simulation time and two ring inputs. The
harness runs the fixed scenario to tick 2, with a ring already delivered
and a second queued while paused. Loading replays these bounded inputs into
a new scheduler and runtime. It reconstructs private memory, actor and RNG
state, and a pending command without serializing the scheduler's `Callable`s.
The v1 schema stored completed ticks; v2 uses microseconds so it can retain
fractional progress. Reading v1 converts whole ticks to v2 time. Unsupported
versions, scenario mismatches, and invalid time values fail before replay.

| Format tested on the same checkpoint | Observed result | Tradeoff |
| --- | --- | --- |
| Godot binary `FileAccess.store_var` / `get_var`, object encoding and decoding disabled | Disk round trip and v1 migration passed; the reconstructed run matched its uninterrupted reference. | Native Variant types can be stored directly, but the format is opaque to inspect and couples tooling to Godot. Binary encoding still needs an application schema and compatibility checks. |
| Plain JSON via `FileAccess` and `JSON` | The same round trip, migration and continuation checks passed. | Readable and editable with ordinary tools; engine values need explicit encodings. Godot parses JSON numbers as floats, so the seed `9007199254740993` is a decimal string. The report encodes cells as three coordinates. |

The standalone JSON report is written from a detached `attended_speech_history()`
result. The disk read confirms the exact allowed record (text, source, stream,
tick and location). It omits private belief, unattended words and the remote
side of the synthetic call. The report reader needs no checkpoint. Current
camera markers are projected again from the reconstructed run; a previously
delivered sound does not replay. The queued ring still produces one new, localized
observation on tick 3. This follows [ADR-0004](../../docs/decisions/ADR-0004-producer-observation-boundary.md)
and [ADR-0005](../../docs/decisions/ADR-0005-house-surveillance-and-communications.md).

### Recommendation for later approval

Start with an explicit versioned JSON schema for a **private checkpoint** and a
separate schema or entry point for **producer-authorized observations**, retaining
only attended text as speech history. Keep saves out of any player-facing
report query. Prefer a bounded private snapshot of mutable season state over
replaying an entire season: identify the scenario revision and stable domain
IDs, store clock and RNG state, and represent pending work as typed data with
explicit ordering, rebuilt into runtime events after validation. Migrate known
older versions before applying state; reject unsupported ones cleanly. Confirm
the actual snapshot and compatibility policy when save/load is approved.

This experiment replays one fixed, short fixture on one pinned engine and
code revision. It does not establish arbitrary checkpoint restoration, engine
upgrade compatibility, campaign transitions, or a size/performance comparison.
It writes temporary, self-generated files. Crash-safe replacement, backup
recovery, untrusted-file validation, and dialog/UI integration were not tested.
Separate data paths protect normal presentation; local save files are not a
security boundary against someone who can inspect disk.

### Verification and human testing

From the repository root with Godot `4.7.2.stable.official.ed1daf0bf`:

1. Run `timeout --kill-after=5s 60s godot --headless --path game --script res://tests/season_persistence.gd -- --show-report`.
   Expect exit 0 and `PASS: native Variant and JSON checkpoint round trips, v1 migration, v2 continuation, and detached attended-only report`.
   The printed report should have one line of speech, `I'm fine.`, from `house_audio`
   in the Parlor at tick 2. Expect no missed local words, remote words, or private beliefs.
2. Run `timeout --kill-after=5s 60s bash game/tests/headless.sh`.
   Expect exit 0, including the preview, scheduler, authored scenario,
   live observation, persistence and export privacy checks.
3. On a desktop, run `godot --path game`. Look for both furnished rooms, the
   marked exit, and both moving contestant markers. Click **Pause**, then
   **Resume**; the markers should stop and continue. There is no save/load menu
   for this experiment. Close the preview when finished.

Both bounded commands above passed on Linux with the pinned Godot version,
including the player pack boot with no diagnostic output. For a rendered
regression check, from the repository root after editor import, ran:

```sh
godot --path game --resolution 1040x640 --fixed-fps 4 --quit-after 5 --write-movie "$PWD/game/.godot/issue18-motion.png"
```

Inspected frames 0 and 4 at 1040×640 using the Compatibility renderer on an
NVIDIA RTX 3080 Ti: both rooms, exit, and HUD were visible; `test_a` and
`test_b` changed positions and their labels turned gold. Mouse interaction and
Pause/Resume were not manually exercised in that capture.
