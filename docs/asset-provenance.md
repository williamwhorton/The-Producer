# Prototype asset inventory and sourcing checks

The [asset manifest](asset-manifest.json) records what players encounter in
`game/`, including the default Rowan House study and the opt-in four-person
QA scenario. Its baseline is the merged [playable skirmish (#49)](https://github.com/williamwhorton/The-Producer/pull/169),
[as-built layout (#167)](https://github.com/williamwhorton/The-Producer/pull/240)
and [participant animation (#235)](https://github.com/williamwhorton/The-Producer/pull/244).
See the [game guide](../game/README.md#launch-and-inspect) for fixture controls.
Spikes, test-only screenshots, Godot import/cache products and unrelated
editor art are outside this inventory. Portraits used by both game and tests
are included.

The only separate media files found under `game/` are four dossier SVGs; their
`.import` sidecars record Godot's import settings. The rest of the presentation
is authored in scenes or generated from code and Godot defaults. The project
has four short effect streams and **no music, ambience loops, recorded dialogue,
or voice synthesis**. Dialogue is text. The [Linux privacy pack](../game/export_presets.cfg)
uses all resources except `tests/*`; the opt-in scenario and its portraits
are included in that pack. That illustrates inclusion, not a release selection.

Commit author, asset creator and license holder can be different. The manifest
records the evidence available, including the scope of the
[repository license](../LICENSE.md), and leaves unknowns explicit. Godot's
bundled font is an external work with its own notice. This is a prototype record
for [#246](https://github.com/williamwhorton/The-Producer/issues/246).
Visual identity ([#22](https://github.com/williamwhorton/The-Producer/issues/22)),
audio direction ([#192](https://github.com/williamwhorton/The-Producer/issues/192)),
and asset retention, sourcing, credits and license policy
([#55](https://github.com/williamwhorton/The-Producer/issues/55)) remain
Creative Director decisions.

## Maintaining and checking the manifest

1. Add an entry to `docs/asset-manifest.json` for new media, or extend a group
   if the source, author and terms match. Use a unique `id` and choose
   `project-generated` (created by project code), `project-authored` (local
   scenes or art files), `engine-built-in` (Godot defaults), or `external`
   (third-party authored media, even when shipped inside Godot).
2. List standalone files under `files` using their exact `game/...` paths.
   For procedural art, built-in defaults or inline scene contents, describe
   the group in `use` and link its implementation in `evidence`. Link local
   sources and, where relevant, versioned upstream sources, acquisition or
   creation records and license notices. Do not list generated sidecars or
   duplicate a standalone file across entries.
3. Fill in `source`, `author`, `license`, `redistribution`, `attribution` and
   `unknowns`. Use a specific `Unknown — …` explanation when evidence is
   missing; link the best available evidence, at least the file or its use
   site. Record derivatives and included sub-assets, including any separate
   credit language. Unresolved rights stay visible for release follow-up.
4. From the repository root (Git and Python 3.10+):

   ```sh
   python3 -m unittest discover -s tests -p test_asset_manifest.py -v
   ```

   Expect `test_player_project_inventory ... ok`. The check looks at tracked
   and unignored new files under `game/` (excluding `tests/` and `.godot/`).
   It reports common image, model, font, audio and Godot resource extensions
   and files with import sidecars that are missing from `files`. It checks
   required fields, unique IDs/file paths, existing local evidence files and
   HTTPS evidence URL syntax. It does not fetch URLs, validate link fragments,
   discover art embedded in scripts/scenes, identify unrecognized file types
   before import, or verify rights. Review those items in the diff. The check
   is separate from startup, export and the Godot test runner; documented
   unknowns are valid and do not block prototype use.

## What to source or improve first

| Priority for evaluation | Need | What must remain readable or usable |
| --- | --- | --- |
| 1 — [#233](https://github.com/williamwhorton/The-Producer/issues/233) | Reusable participant figures, movement, posture and expressions | Distinguish people, reading vs. resting, orientation and outward reactions in a real dollhouse view. Dossier identities should match figure identities. |
| 2 — #55 | Functional room and prop silhouettes and intervention feedback | Recognize doors, stairs, usable furniture, phone, thermostat and bulb at normal zoom. Preserve selection and cutaways. Keep observed effects legible without revealing their hidden cause. |
| 3 — #55 / #192 | Clear event sounds and equivalent visual cues | Distinguish captured rings, knocks, pops and creaks; preserve mic reach. Keep play usable with audio muted or flashes reduced. |
| 4 — #55 / #22 | Dossier polish, title/icon and UI presentation, atmospheric treatment | Keep captions, context controls and floor navigation readable at small scale. Audit font glyph coverage. Evaluate ambience or music only if approved and if it leaves room for evidence cues. |

These are evaluation priorities, including checking whether an existing
placeholder can remain useful; they do not select replacements.

## Integration constraints and future acceptance checks

### Figures, furnishings and presentation (#233 / #55)

- The [figure](../game/world/participant_figure.gd) is a `Node3D` hierarchy
  of rigid primitives with local **+Z forward**. Code computes transforms,
  gait and pose blending. There are no imported meshes, skeletons, skin
  weights, clips, blend shapes or facial/eye controls to retarget. A future
  rig needs a presentation mapping for observed walking, turning, stairs,
  seat support, reaching/reading, gestures and pick bounds. Calibrate scale
  and origin against doors, cells, stairs, chairs and the book prop. Animation
  must consume observed displacement instead of driving simulation.
- The [dollhouse adapter](../game/world/dollhouse.gd) uses executed observed
  motion, with camera coverage and floor cutaway controlling visibility.
  Pause freezes pose, catch-up shows the newest segment, and visual picking
  and actual occupancy are distinct. Compare a quiet and disturbed run at
  default zoom and one closer level, in daylight and dimmed rooms, on both
  floors. Check walking/turning, seated rest, reading and reactions for
  stair/seat clipping, overlap, lost pickability or misleading gestures
  at pause and faster speeds. Test whether identity and activity read
  without relying on prototype name labels before discussing a new camera mode.
- Try distinct looks on a shared rig and pose set across the four participants.
  Compare frame-time spikes, mesh/material draw cost and memory against the
  current scene on the same hardware and Godot Compatibility settings.
  Capture both floors, a crowded room and live effects with the same camera
  and seed. Record hardware, resolution and settings before proposing budgets.

### Audio and accessible feedback (#55)

- The [audio factory](../game/world/effect_sounds.gd) generates short mono
  PCM streams at startup, one `AudioStreamPlayer` per effect. The focused mic
  supplies already-authorized events; there is no camera-relative panning.
  A same-kind cue retriggers its player. An unattributed `sharp_pop` reuses
  the bulb-pop stream. Pause/focus changes and muting can stop playback.
  Captions and reduced flashes are separate; see the
  [observation contract](issue-26-observation-workflow.md).
- For future samples, try local import and export on the pinned engine.
  [Godot's guidance](https://docs.godotengine.org/en/4.7/tutorials/assets_pipeline/importing_audio_samples.html)
  describes WAV, Ogg Vorbis and MP3. Compare clarity of transients, start
  latency, levels/clipping, mono compatibility, retriggers/overlap and
  memory/pack size. Test loop seams only if loops are approved. Inspect the
  resulting stream and export; today's rates and durations describe placeholders,
  not future source specifications.
- In a repeatable phone/pop run, compare the local room, an adjacent room
  and Mic off. Equivalent natural/staged/supernatural cues should not identify
  a hidden cause. Try **Mute effect audio** and **Reduce flashes** (F6):
  essential captions, persistent dimming and interaction states should still
  convey the authorized outcome. Any approved ambience must not mask or
  impersonate an evidence cue.
- For candidates in either workstream, check exact files and embedded
  dependencies against creation/acquisition records, documented license
  and redistribution terms, and proposed credits. Resolve discrepancies
  under #55 before release retention; verify credits and notices in the
  package during the later [#61 release audit](https://github.com/williamwhorton/The-Producer/issues/61).
