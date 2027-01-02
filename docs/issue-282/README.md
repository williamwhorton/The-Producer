# Rowan House nightly preparation (#282)

[#175](https://github.com/williamwhorton/The-Producer/issues/175) authorizes a finite kit and a separate nightly allowance. At each checkpoint, the existing Rowan House inventory shows unassigned kit stock, a list of drafted changes and how many of the night's three actions remain. Placement and reset use world drag-and-drop; select an installed doll to move or recover it. Undo last removes the last operation, Clear draft removes all operations, and a valid redrag of an already assigned unit can revise its target. Invalid drops preserve the last valid plan. The paused house and actual inventory change only at commit.

## Provisional values and supported operations

Both casts retain **23 initial points** and use **4 units of kit space** (previously 2), allowing two dolls or a mix of dolls and spare bulbs. The spare bulb was install-only in #281; it can now be retained for maintenance. Quantities are limited by points, capacity and physical site compatibility, independently of participant hooks.

| Existing capability | Nightly operation | Effort |
| --- | --- | ---: |
| Porcelain doll (2 points, 2 kit space) | Place from kit; recover to kit if it fits | 1 each |
| Porcelain doll | Move a placed unit to another valid location | 2 |
| Popping bulb (2 points, 1 kit space) | Use a spare at the original spent fixture | 3 |
| Prepared floorboard/tread | Passive; installation belongs to initial setup | — |
| Disconnected phone ringer, remote thermostat | Existing remote ring and temperature settings use the live scheduler | — |

The catalogue defines operation eligibility and effort separately from acquisition points and kit bulk. Duplicate operations on one unit in a single draft are rejected; move an installed doll with one relocation rather than recover-and-place it in the same draft. Physical targets remain subject to fixture compatibility and portable clearance. Under Rowan House's current setup, dolls all start in the kit, so recovery normally returns stock to space already freed by placement; the ledger also validates capacity for other loadouts. A spent prepared bulb remains spent even when ordinary light replacement restores illumination. Reset retires the spent unit's fixture claim and transfers it to the distinct spare. No new bulb installation at night, structural changes, phone modifications, thermostat maintenance, or outside acquisition is offered. Resource-free legacy scenarios still use their original single-doll checkpoint.

The transaction publishes valid equipment changes at the boundary, then lets ordinary simulation advance the existing hour. It neither schedules a live order nor rewrites existing orders, time, participant memory or activity. Existing proximity-based doll discovery still happens during live ticks; spotting the same acquired doll again does not replay its first discovery. A new night renews the three-action allowance only; abandonment discards an uncommitted draft, and New Skirmish starts a separate allocation.

## Evidence

`bash game/tests/headless.sh` passed on Godot 4.7.2, including both authored Rowan House casts, checkpoint timing/activity/queue and immediate-victory regressions, standalone ledger capacity and lifecycle checks, and the privacy export and isolated player boot. The focused nightly replay covers a zero-action commit after cancel, single placement, 1+2 placement/relocation, two recoveries, invalid duplicate targets, rejection of a 1+3 draft, an exact three-action reset, spare exhaustion, no carryover, abort and matching seed-21 results after restart. `godot --headless --path game --script res://tests/strategic_pacing_trace.gd -- --matrix baseline spaced` completed for seeds 21, 22 and 47.

Real X11/OpenGL replays with scripted viewport input and dummy audio passed at both desktop sizes. The inspected captures show green proposed props, an unchanged committed house before confirmation, visible stock/effort counts, a spent fixture target and clear camera/floor controls. The replay moves the first checkpoint near the start to make the checks quick; ordinary play still pauses at 02:00.

| Window | Rendered captures |
| --- | --- |
| 1248×768 | [1+2 draft](issue-282-1248x768-multi-action.png) · [Spent bulb target](issue-282-1248x768-reset-targeting.png) |
| 1600×900 | [1+2 draft](issue-282-1600x900-multi-action.png) · [Reset draft](issue-282-1600x900-reset-draft.png) |

```sh
godot --headless --path game --editor --import
bash game/tests/headless.sh
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1248x768 --script res://tests/nightly_resources.gd -- --scenario-seed=21 --screenshots
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1600x900 --script res://tests/nightly_resources.gd -- --scenario-seed=21 --screenshots
```

Replays write captures to `game/.godot/`. Add `--record-evidence` to refresh the linked captures. Physical mouse/keyboard acceptance and audible playback remain for human testing.
