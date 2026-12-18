# Game Design Overview

## Player role and fantasy [CONFIRMED]
The human player orchestrates a deceptive residential operation to generate a genuine, persistent haunting. Each scenario has a location (which may be revisited with another scheme), participant group, cover story and initial conditions; the participants believe they are there for an ordinary purpose, such as a residential study, contest or contracted stay. Surveillance is equipment, not a television show; no broadcast, franchise, audience or competition requirement. Working title unchanged. Use participant/scenario/player in new design work. The permanent haunting is the objective, not the fate of any particular participant (#51).

## Contestant autonomy [CONFIRMED architectural/design principle]

We simulate people whose decisions result in movement and other behavior, not movement for its own sake. Individual cognition chooses intentions and interprets evidence; reusable physical and communicative actions execute them and produce world outcomes. The same interaction can have different psychological consequences for different contestants. Independently progressing activities, purposeful downtime and context-sensitive responses are central to gameplay. See [ADR-0007](decisions/ADR-0007-contestant-cognition-and-behavior.md). Exact motivations, activity catalogues, dialogue and relationship mechanics remain incremental design work.

**Confirmed:** no scripted live contestant events or predetermined dramatic outcomes; author initial conditions, rules and reusable capabilities, not narrative sequences. See [#26 design](issue-26-observation-workflow.md).

## Primary loop [PROPOSED]
Observe partial evidence -> plan production interventions -> stage scares/manipulations -> watch autonomous contestant and entity responses -> assess fear, suspicion, retention and psychic yield -> adapt/contain consequences -> invest in supernatural development.

## Producer action families [CONFIRMED direction; five starter actions approved; expanded toolkit OPEN]

- **Untimed pre-contest house preparation:** the producer can take **as long as desired before the start** to plan, install equipment, perform structural alterations and arrange props, **within budget**. Deliberately squeaky floorboards or new hidden sound devices must be prepared here and cannot be casually added after contestants arrive. Candidate examples include squeaky floorboards, creepy dolls, a remote thermostat and hidden speakers.
- **During-contest prepared effects:** the producer can trigger **physically supported** disturbances—for example, unsettling sound effects, flickering lights, window rattles or an empty-room piano playing—**provided an appropriate practical means exists**. The five starter actions are approved; detailed mechanisms, expanded catalogue and action budget remain open. The producer chooses the intervention; contestants choose their response.
- **Small nonstructural interventions during play [CONFIRMED category]:** quick, prank-like alterations such as relocating a doll or staging a bloody-looking knife to appear on a table overnight can occur **while the contest is underway**. They are **separate** from live triggers of installed effects and cannot perform structural work, install complicated devices or remodel rooms. **APPROVED:** select a permitted change from an **abstract/menu action**, then assume it is **successfully carried out unseen**. No stealth gameplay, navigation or chance of being caught placing the prop. **CONFIRMED:** a **flat number of selections per night**, one slot per valid change, with candidate changes balanced for **roughly equal intended effectiveness**. The **numeric limit**, slot expiration/carryover and curfew hours are OPEN; staging will be available during the automatically paused nightly preparation phase (#173). No separate time/effort points or automatic suspicion penalty limits action capacity. **Comparable intended effect is not identical NPC reaction**; contestants may investigate the result afterward. **CONFIRMED (A-11):** offered personalized alterations have genuine personal significance; discovery, psychological impact and behavior remain autonomous and are not guaranteed.
- **Further optional effects [PROPOSED]:** projected/holographic apparitions, subject to feasible fiction and an approved small art/effect scope. These are **manufactured illusions**, separate from genuinely autonomous supernatural manifestations.

**Timing should be the primary challenge in early levels/lower difficulties [CONFIRMED direction]**: decide *when* to trigger a prepared effect, taking account of contestant location, behavior and competing observation opportunities. **Budget limits pre-contest setup [CONFIRMED]**, while **limited available equipment/loadouts [PROPOSED]** could add a secondary constraint. The reference is the *Orcs Must Die!* **prepare/position → active intervention** structure, **not** mandatory waves, combat or trap damage. Exact currencies, costs, reaction windows and difficulty scaling are OPEN. A small **prepared-capability + context-sensitive action** model is the recommended starting point, instead of either a magic scare menu or detailed cable-and-motor construction simulation. The Creative Director has approved the physical-plausibility/preparation direction, **not an exhaustive inventory, full mechanic or resource economy**. See [ADR-0006](decisions/ADR-0006-producer-preparation-and-practical-effects.md).

## Pre-researched contestant dossiers and personalized alterations [CONFIRMED direction]

The producer **personally selected and researched the cast before the competition**. The player starts with a **brief baseball-card-style dossier for every contestant**: photo, age, sex, occupation and an extremely short background, including an exploitable phobia or emotionally significant personal history/event **only if known**. **Some contestants have no known exploitable trigger**; they still have dossiers and can react to environmental scares or supernatural events. An elaborate stat card, live mind reading or mandatory player-led research is not the approved starting system.

**Personalized nighttime alteration options derive from known hooks in these dossiers**, e.g., a doll staged for a contestant afraid of dolls, or an unexpected photograph of a deceased relative for someone affected by that death. **Not every contestant needs a personalized action.** Each option must be physically plausible as a quick, nonstructural intervention, executed unseen at one flat nightly slot. NPC responses remain autonomous, and every offered personalized choice must have genuine personal significance, without guaranteed psychological impact (A-11).

The dossier is an authorized **pre-contest research source** for known biographical facts; it cannot reveal a contestant's present private emotions, thoughts or plans (ADR-0004). **Future-only PROPOSAL:** cast selection and background research become strategic mechanics. The initial game **already has a selected roster and the prepared dossiers**, without requiring a recruitment or research phase. See A-12–A-14 and ADR-0006.

## Chronic pressure and acute interventions [CONFIRMED strategic interaction; quantitative mechanics OPEN]

**Core gameplay strategy:** prepare and maintain **chronic stressors** that gradually **weaken a contestant's resistance to acute disturbances**, then select the **moment and location** of acute scares to take advantage of that vulnerability. The challenge is to **balance and sequence both** rather than simply fill a house with passive stressors or repeatedly trigger loud shocks. This is an **approved design direction**, not approval of specific resistance numbers, event timings or a mandated action ratio.

Chronic cues can become familiar, and their contribution should not scale without bound; **cue-specific habituation is an approved balancing mechanism**. Sustained physical discomfort can continue even after it stops being novel. Acute shocks may have greater impact after chronic exposure, but don't directly force fear or predetermined behavior; witnesses may investigate, seek relief, avoid, cooperate or attempt to leave, according to their autonomy. Excessive chronic pressure and repeated acute events have possible behavioral consequences rather than guaranteed producer success. Recovery, relief and diminishing returns are approved qualitatively; numerical formulas and UI feedback remain OPEN.

In the approved action model, the action's **time profile** (chronic condition, recurring ambient cue, acute shock or persistent object with acute discovery) is distinct from its **producer activation category** (setup, live trigger, overnight staging). See [Issue #16 action proposal](issue-16-initial-action-mechanics-proposal.md) and S-07/S-08.

## Approved starter actions and psychological mechanics (#16)

The initial list is creaky floorboards, remote temperature control, unplugged telephone ringing (not a call), lightbulb popping (spent bulb persists until repaired), and personalized overnight object placement. Other effects remain candidates.

Stress, fear, supernatural belief and staging suspicion are distinct private values. Applicable values have natural baselines, effective baselines shaped by chronic conditions and experience, and current values subject to acute spikes. Recovery tends toward the effective baseline; relief lowers chronic pressure. Acute fear may leave residual stress. Familiarity, predictability and understanding moderate repeated effects separately; physical discomfort can persist. Personality and context moderate responses through soft behavioral thresholds, never forced reactions. Personalization modifies these same mechanics. See the [approved qualitative design](issue-16-initial-action-mechanics-proposal.md). All numerical tuning remains open.

## Tension model [PROPOSED]
- Fear may contribute to haunting formation, but may also trigger attempted withdrawal/escape, panic, investigation or defensive cooperation. Whether deaths or a minimum fear threshold are required remains OPEN.
- Suspicion of **production wrongdoing** is distinct from belief in a **real haunting**.
- The producer can plan and stage mundane effects; emerging supernatural entities may act without permission.
- Contestants can thwart, avoid or neutralize supernatural assets.
- Greater supernatural power increases capability and loss-of-control risk.

## Time and pacing [CONFIRMED — #17 refined by #173, 2026-12-17]
Strategy first: simulation supports thoughtful observation, interpretation and planning. Opportunity selection is not reflex timing. Ordinary participants stay in a room unless they have purposeful reasons to leave; sustained activity, rest, interpersonal interactions and plausible routines matter more than constant motion. Normal-speed scenarios target at least one active real-world hour under ordinary play, not a forced victory lock. Calendar, speed, activity and escalation rates must be separately tunable with pause, slow/normal/faster controls and existing validated action queues. Exact multipliers, calendar compression and tuning remain open.

Visible day/night progression and nightly rounds are approved. The game automatically pauses once at a nightly round boundary; a distinct retrospective and next-round preparation screen is favored. Deliberation has unlimited wall time; preparation occupies a short in-world interval (about one hour, e.g. 02:00–03:00, provisional), substantially more limited than initial preparation. No automatic pause for ordinary events, hidden significance alerts or simulation progress during deliberation. How the in-world interval resolves, exact slots/eligible changes, and summary contents remain open. Preserve existing flat slots for valid minor changes until revised, no complex structural work or stealth checks; summarize only legitimately known information, never reconstruct missed observations or disclose private thoughts/causes. No round reset of ongoing world state. See [pacing decision](issue-17-simulation-pacing.md), #173, #175, #178, #180.

Participant cognition and purposeful/social behavior first; eventual character fidelity must communicate observed expressions, posture, intent and emotions rather than artificial mood indicators. Defer final character presentation until behavioral foundations (#174, #176, #179).

## Seasons [CONFIRMED]
Each scenario has a location, participant group, cover story and initial conditions; a location may be reused for a different scheme, but participants do not persist across locations. Example settings: rural farmhouse, suburban mansion, urban high-rise penthouse. They create different sightlines, surveillance constraints, isolation, public exposure and logistical options. Contestants differ in resilience, skepticism, social influence and reasons to stay.

## Cross-season progression [CONFIRMED concept; PROPOSED implementation]
Some skills, tools, occult knowledge or artifacts may carry over. Haunted objects can be recovered and brought to a new site to seed activity or offer specialized powers. They must remain optional and context-sensitive; horizontal variety is preferable to mandatory power creep. Artifact creation rules, inventory size, drawbacks and acquisition are OPEN.

## Supernatural progression [CONFIRMED — qualitative #23]
The normal location is entirely unhaunted on arrival. Unassisted organic emergence through participants' own interactions is exceptionally rare, not impossible; no absolute player-action gate and no approved numeric probability. Preexisting or participant-borne entities are exceptional future possibilities, not normal initialization (#172). Emotional intensity contributes psychic energy; belief facilitates probabilistic entity emergence; imprints shape entities; anchoring enables persistence. House-wide and localized conditions coexist. All genuine supernatural events originate from autonomous entities, whose actions do not consume energy. Contestant ghosts are possible but death is not required. No fixed unlock stages, guaranteed emergence or exact player-facing psychic meters. See [approved emergence design](issue-23-supernatural-escalation.md).

## Contestant agency [CONFIRMED]
Contestants can form private beliefs and alliances, share or withhold information, investigate, flee, cooperate, defend themselves, and attempt to exorcise/banish or neutralize supernatural threats. All live contestant responses must emerge from the simulation, not scripted scenes.

## Natural property characteristics and preparation [CONFIRMED direction; mechanics OPEN — #167, #175]
Real-world experience and beliefs should support player inference: plausible visible features and limited factual property information, with particulars discoverable through authorized observation. No exhaustive hidden characteristic list or guaranteed architectural stereotype. Investigate a small number of naturally unsettling mundane features (one or two suggested, not fixed), such as aged floorboards. Distinguish natural physical trigger, installed player-controllable imitation and genuine entity-caused phenomena; equivalent sensory evidence does not label source. A mundane feature is not a haunting or an installed intervention. Room/property characteristics add physically plausible opportunities; no blanket effect availability or arbitrary room locks. Prevent unrestricted stacking through a budget and/or room capacity; exact cost, cap, currency and distribution unresolved. #177 investigates before production changes.

## House observation and communications [CONFIRMED — #16 refined by #26]

All-room visual surveillance; one deliberate room-anchored microphone focus. Quiet/local sounds, louder adjacent sounds and very loud house-wide sounds are subject to actual capture and intelligibility; whispers may be indistinct. No conversation indicators based merely on private conversation state. Only attended intelligible speech is retained, grouped into conversation records with grounded attribution/time and gaps. No other automatic surveillance history, replay or psychological assessment. One house phone; cell phones prohibited; remote call coverage remains open. See [#26 design](issue-26-observation-workflow.md) and ADR-0004/0005. Player interpretation is unaided.

The house is its own UI: minimal stylistic world-first selection, on-demand highlighting, anchored contextual lists and compact time/history/menu controls. Character expressions and movement convey observable behavior; floating behavioral labels are prototype placeholders, private thoughts are never ordinary player evidence. Preparation may add compact budget/equipment controls. Player-authored notes deferred.

### Disturbance and manifestation feedback [CONFIRMED — #44]

The producer is human. Participant perception and player observation are independent. The same captured physical phenomenon uses the same presentation regardless of natural, staged or supernatural cause. The producer can infer causes from circumstances; cues carry no cause, hidden source location, ghost identity, or event category beyond the observed phenomenon. Ghosts are invisible by default. Only positive evidence from an authorized observation source can show an apparition; camera coverage or another person's reaction alone does not grant sight. Which ghosts may manifest, who can perceive them and under what circumstances remain deferred.

| Implemented prototype capability | Available player evidence |
| --- | --- |
| Disconnected telephone ring | Room-local ring and caption through the focused microphone. A fixture-anchored cue requires attributed audio and the displayed floor. Ringing is sound-only; it doesn't open a call. |
| Prepared bulb pop | Brief local flash where visible and a persistent change in room/fixture lighting until replacement. The microphone can capture the pop locally or from an adjacent room; adjacent audio has no fixture attribution. |
| Prepared creaky floorboards | Passive, movement-triggered, room-local creak and caption when captured. The sound does not disclose a particular board; there is no visual event effect. |
| Thermostat | The producer knows the setpoint of prepared equipment. Changes have no dedicated sensory effect or temperature meter; the camera can show existing reactions such as fanning or rubbing arms when they occur. |
| Autonomous entity knock | Room-local knock and caption when captured. There is no ghost marker, special occult treatment or exact origin. |
| Entity emergence, energy/imprints and quiet decisions | No direct sensory cue. Existing visible contestant activity and gestures (including turning toward sound or raising hands) remain available as behavior, not proof of a hidden event or private reaction. |
| Apparition fixture | An unlabelled, depth-tested placeholder figure on the observed floor, exercisable only by the test fixture. The live prototype supplies no positive apparition captures. |

Personalized overnight object placement is an approved design item outside the implemented playable-house effects. The preview sounds are original procedural mono waveforms (`game/world/effect_sounds.gd`); the flash and test silhouette use Godot primitives and the existing fixture/caption presentation. There are no third-party effect assets. The microphone is represented as a mono feed without camera-relative panning. F6 opens session-local effect options: audio mute keeps captured captions; reduced flashes keep ordinary fixture/room state. Changing focus or returning to a floor does not recover missed transients, and pausing stops effect playback without advancing the simulation.

## Off-site events as narrative vignettes [PROPOSED]

Instead of building a navigable 3D town, consider **self-contained still-image-and-text event dialogs** for town visits and other off-site developments, modeled on Paradox event pop-ups and *Rogue Trader*-style choice interludes. A short description and static illustration communicate context; the event may provide **a meaningful player choice or simply convey information**. Exact presentation and choice handling remain open under #26; respect #17's player-driven awareness and no automatic event-based pausing.

Example possibilities, **not confirmed scripted events**: a contestant talks to a suspiciously well-informed shopkeeper; a local newspaper prints a rumor about the estate; a contestant returns with an ambiguous account of an interaction downtown; a planted local reports whether the house's reputation is spreading. These should remain grounded in believable channels of knowledge.

Architectural intent: game systems produce the event and determine consequences; the observation/application layer decides what the producer can legitimately learn and which interventions are offered; a UI modal renders the text/image and any choices. Neither a free-roaming town nor renderer-specific 3D nodes are prerequisites. The exact off-site mechanics, choices, art cost, real-time pause semantics and information-leakage restrictions must be tested/approved under #26, #17, #3 and #20. **No new mechanic is approved by Issue #1.**

## Information interface [CONFIRMED principle; PROPOSED details]
No automated player-facing estimates of stress/fear/suspicion in the initial design; the player interprets source-authorized evidence. The player should infer conspiracy from actions and evidence. Private conversations outside surveillance should not magically appear in production reports.

## Outcomes and season resolution [MIXED]
**Sole win objective [CONFIRMED #7, #45, #51]:** establish a permanently resident, self-sustaining ghost. Victory is immediate on residency, without waiting for departures. A temporary ghost can act autonomously without establishing a haunting. The skirmish ends intervention at victory and offers optional observer-only aftermath or immediate results. Confirmed abandonment is a distinct non-success. There is no prototype time limit; future scenario-specific endpoints remain deferred. See the [single-scenario outcome and evaluation rules](systems/season-outcomes-and-continuity.md).

**Continuity/exposure direction [CONFIRMED #20]:** participant fates and exposure may affect the current scenario. There is no broadcast, franchise, audience or reputation metric. Future locations and campaign progression are deferred.

**Survivors and deaths [CONFIRMED #7]:** no mandatory survivor, winner or death quota.

**Departures, “removal,” deaths and witnesses [OPEN]:** distinguish voluntary withdrawals and escapes from enforced rule-related removals, deaths and unresolved disappearances; do not assume every removal is death. Contestants and people outside the house have differing partial knowledge; no universal cover-up, death quota or psychic-energy conversion rule is approved. **Original story seed [PROPOSED]:** 30-day stay, 8 PM–6 AM room restriction, large cash/house reward, frightening unexplained removals, and daytime town rumors (see `vision.md`).

The producer evades detection afterward and may repeat the scheme elsewhere regardless of outcome. Exposure affects the current operation only; no separate viability gate. See `systems/season-outcomes-and-continuity.md`.
