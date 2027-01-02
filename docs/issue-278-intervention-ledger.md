# Intervention resource foundation (#278)

The [approved #175 decision](https://github.com/williamwhorton/The-Producer/issues/175) separates initial acquisition points, abstract kit capacity and nightly effort. [#253](https://github.com/williamwhorton/The-Producer/issues/253) supplies physical targeting; [#184](https://github.com/williamwhorton/The-Producer/issues/184) supplies the existing checkpoint. This ledger is executable in isolation. [#281](issue-281/README.md) uses it for initial preparation, successful bulb activation and retained-doll accounting at the existing one-change checkpoint.

## Provisional fixture

The caller supplies initial points and kit capacity to `Ledger.new(points, capacity)`. The focused test uses several configurations (including 19 points and 3 bulk for the initial allocation case) to isolate each constraint. None is a scenario default or a balance recommendation. The catalogue's `DEFINITIONS` table configures the per-unit costs and allowed operations here; the standalone ledger's `NIGHTLY_ALLOWANCE` is 3. This is the runtime capability definition for existing equipment, independent of candidate catalogue authoring or generation.

| Stable ID | Points | Kit bulk | Initial installation | Nightly operation (effort) | Lifecycle |
| --- | ---: | ---: | --- | --- | --- |
| `floorboards` | 3 | 2 | Authored board or stair tread | — | Passive, remains installed |
| `bulb` | 2 | 1 | Actual supported light fixture | Reset spent fixture (3) | One pop; replacement draws a different kit unit |
| `phone` | 3 | 2 | Existing house telephone | — | Repeatable; runtime still requires a disconnected phone with a prepared ringer |
| `thermostat` | 4 | 2 | Authored wall control | — | Adjustable through existing runtime settings |
| `doll` | 2 | 2 | Open floor or supported furniture | Place (1), relocate (2), recover (1) | Reusable; recovery must fit in kit |

All five capabilities can be acquired into kit in this accounting fixture. No nightly use is offered for retained floorboard, phone or thermostat units. A bulb reset is maintenance at an already prepared fixture, not a new installation. A room can hold multiple compatible installations: the current runtime's single bulb or temperature control endpoint per room is an equipment conflict, and floorboard sites are individually addressable. A board and a doll can occupy the same floor cell. Nightly doll drops from the scene supply exact positions for footprint checks; cell-only callers retain the cell-plus-surface occupancy check. Natural features are outside the ledger, including when a natural board shares a site with a preparation.

## API and invariants

- `acquire_kit(capability, quantity)` atomically purchases a positive whole number of retained units. `acquire_installed(capability, cell, on_furniture)` purchases one unit directly at a compatible, available site. They return an empty array or `0` on rejection respectively. The two forms share a point budget; only retained equipment uses kit space. `undo_initial(id)` removes one reservation and refunds its exact initial cost. Unit IDs are stable for the run and are not recycled after undo.
- `start()` fixes the acquired set and the remaining points. No nightly or live operation adds units or refunds points. `KIT` and `RECOVERED` are both available stock; `INSTALLED` has a target; `SPENT` never returns to stock. A spent bulb's installation holds the reset target until a replacement takes over. The spent identity remains in the ledger.
- `open_night(id)` takes a positive, monotonically increasing checkpoint ID supplied by the caller. `revise_night(id, operations)` replaces the entire draft. Each record uses `kind` (catalogue operation enum), `unit` (acquired ID), and for target operations `cell` plus optional `on_furniture` (default `false`). Doll drops also supply the scene-validated `position` (`Vector3`), retained on the installed unit for subsequent footprint checks. Apply operations in order: an earlier placement can make room for a later recovery. A unit can be selected only once in a draft. Rejection preserves both the committed ledger and the last valid draft. An empty list cancels the plan and leaves the checkpoint open for further revision.
- `commit_night(id)` publishes the validated draft once, including an empty draft for skipping. Each new checkpoint starts with its own three actions. The ledger does not advance time, schedule operations, model partial installation or permit live activation during an open checkpoint.
- `record_activation(id)` accounts for a **successful** live execution only. It spends an installed bulb once and makes no accounting change for repeatable phone and adjustable temperature. It does not dispatch effects or authorize runtime context. `snapshot()` returns a detached copy of committed producer-owned equipment and summary information about the current draft. Neither availability nor readback takes a cast, a fear hook, observation history or private world state.

## Later integration

Create one ledger during initial setup from scenario resource configuration. Map successful installed allocations to existing preparation/runtime inputs, including both phone prerequisites; use the runtime's legal execution path before recording a live activation. At the actual checkpoint, use its identity and build a draft from player choices. Validate world-side applicability before publishing the ledger and applying the corresponding world changes, then let the existing scheduler progress the ordinary nightly interval. Integration must preserve manual pause, observation and queued orders. It will need a prepared bulb reset distinct from ordinary light replacement, and a portable placement path independent of the legacy scenario's named doll hook. No economy selection, scene controls, persistence format or scheduler changes are part of #278.

## Checks

```sh
godot --headless --path game --editor --import
godot --headless --path game --script res://tests/intervention_ledger.gd
bash game/tests/headless.sh
```

The focused assertions cover point, capacity and identity conservation, Rowan House fixture conflicts, the difference between a spent and a reusable unit, rejected and revised drafts, nightly refresh, and equipment-only readback. The existing suite exercises both Rowan House casts, the checkpoint, live phone, temperature and bulb behavior, natural boards, and observation/export privacy.
