# Operation outcomes and continuity

## Approved single-scenario outcome (#45, #51)

The sole victory condition is a genuine persistent haunting: at least one
permanently resident ghost that can sustain itself and generate energy without
the player or participants. Victory occurs on the tick residency is established;
neither departure nor evacuation is required. Autonomous knocks and high energy
can occur with a temporary ghost and do not establish a haunting. A quiet
resident still qualifies. No death, survivor or body-count requirement applies.

### Prototype rules and tuning

- A location begins without an entity or stored psychic energy. Seeded emergence
  checks on the first tick with positive stored energy, then every **8 ticks**
  while energy remains positive somewhere in the house. A fully depleted house
  resets that cadence; the next onset can roll immediately. There is no producer
  order prerequisite. A newly emerged ghost starts at zero anchoring.
  It can manifest on a later tick using positive energy already accounted for
  in its origin room. Knocks spend no energy and still follow the territorial
  rules for witnesses, cooldown and ward suppression. At zero energy a temporary
  ghost is inactive until energy returns; this prototype does not model extinction.
- At the end of each subsequent tick, use the origin room's energy after decay
  and input. With positive energy, an acute input of at least **4** in that room
  gives **+3** anchoring. This input is the existing sum of witnessed startle
  intensities for that tick. Otherwise, positive energy and any current local
  participant stress give **+1**. Without either qualifying condition, anchoring
  loses **2**, floored at zero: leaving or recovering to zero stress can weaken
  an anchor even if stored energy remains. No new participant response is needed.
- The score is bounded at the configurable scenario-runtime threshold
  (provisional default **600**; see [#255 measurements](../issue-255-haunting-escalation.md)).
  Reaching it latches permanence in memory for
  the current scenario. Ordinary recovery, departure and temporary suppression
  cannot undo it.
- Starting on the next tick, a permanent ghost adds **2** to its origin room
  each tick regardless of occupancy, ward or visible activity. It is no longer
  dependent on available energy to act. The existing decay of one per nonempty
  room still applies, so a vacant resident's room starting above zero gains
  **1 net per tick**. Energy has no gameplay cap; addition saturates only at the
  signed integer representation limit.

### Evaluation and limits

The simulation-only `has_established_haunting()` result is true once the ghost
becomes permanent. It is read on the authoritative tick transition, and only
the latched victory is presented to the player. The #45 seeded headless test
uses real voluntary departures triggered by fixture-supplied staging evidence,
then advances the same runtime
**64 ticks** after the last departure with no orders or participant input. It
compares a temporary ghost against a resident, checking the outcome, ability
to manifest given an eligible witness, and energy accounting. The house remains
quiet during the empty interval because there is no eligible witness.

Ghost origins, permanent removal, multiple ghosts, propagation and final
balance are deferred.

## Single-skirmish lifecycle (#51)

- A scenario combines a location, participants, cover story and initial
  conditions. A cover story can suggest an endpoint; actual termination policy
  is scenario-specific. The skirmish has no pre-existing automatic non-victory
  endpoint. Deferred: future scenario-specific endpoints, duration rules,
  campaign transitions and save/load.
- On the first permanence transition the operation ends automatically. Orders
  already resolved that tick are part of the world; orders still waiting are
  discarded and further orders are rejected. Existing world conditions,
  autonomous behavior and observation continue in optional aftermath.
- A stable text confirmation and observation-only controls mark the transition.
  Room microphone focus, floor and camera navigation, attended speech history,
  speed and manual pause remain available under [#26](../issue-26-observation-workflow.md).
  The terminal confirmation is the only added player-visible knowledge about
  residency. Exact thresholds, progress, private thoughts, unobserved fates and
  causal history remain private.
- **View results** ends observation immediately. Before victory, confirmed
  abandonment stops the skirmish and reports a distinct non-success. An open
  confirmation is superseded by victory; it cannot reverse the result.
  **New skirmish** returns to fresh preparation, without keeping orders,
  installed equipment or terminal state.

## Participant fates and continuity

Distinguish voluntary departure, attempted escape, rule-related removal, death,
disappearance and survival where the scenario supports them. Actual fate and
observed knowledge are distinct. The original story's prize, duration and
witness outcomes remain illustrative.

Under #20, each location has a separate scenario and cover story; a televised
show, franchise and reputation metric are outside that premise. Local fates and
exposure are not independent victory conditions. Future locations do not require
inherited artifacts.
