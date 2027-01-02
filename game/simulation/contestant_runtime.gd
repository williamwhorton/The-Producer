extends RefCounted
## Private, scene-free contestant behavior for the authored prototype house.

signal haunting_established
signal prepared_bulb_spent(room: StringName)

const Scheduler = preload("res://simulation/event_scheduler.gd")
const Calendar = preload("res://simulation/scenario_calendar.gd")
const House = preload("res://simulation/house_layout.gd")
const ObservationProjector = preload("res://observation/observation_projector.gd")
const SupernaturalEmergence = preload("res://simulation/supernatural_emergence.gd")
const DEFAULT_ANCHOR_THRESHOLD := SupernaturalEmergence.DEFAULT_ANCHOR_THRESHOLD

enum Motive { UNDERSTAND_CUE, KEEP_DISTANCE }
# These describe perceived cues, not the true cause of an event.
enum Cue { STARTLE, ANOMALOUS_EVIDENCE, STAGING_EVIDENCE, CHRONIC_PRESSURE, RELIEF, TELEPHONE_RING, UNEXPLAINED_KNOCK, FLOORBOARD_CREAK, BULB_POP, DOLL_SEEN }
enum Temperature { COMFORTABLE, HOT, COLD }
enum RingAppraisal { UNEXPLAINED, ANOMALOUS, STAGED }
enum Bulb { UNPREPARED, READY, SPENT, REPLACED }
enum OrdinaryPhase { RETRIEVE, BOOK_IN_HAND, SUSTAIN }
enum Outcome { ACTIVE, VICTORY, ABANDONED }

# The shelf has one open end; the desk blocks its front. Interact from the
# adjacent walkable cell, then read somewhere distinct from the shelf.
const _READING_SPOTS := [Vector3i(-2, 0, 1), Vector3i(2, 0, 0), Vector3i(0, 0, -1)]
# Provisional routine lengths in executed activity ticks, independent of travel,
# calendar compression and the selected playback speed.
const _DAY_DWELL := Vector2i(12, 20)
const _NIGHT_DWELL := Vector2i(36, 56)
const _REST_PRESSURE_LIMIT := 60
const _NIGHT_REST_PRESSURE := 48
const _LEAD_OFFSETS := [Vector3i.RIGHT, Vector3i.BACK, Vector3i.LEFT, Vector3i.FORWARD]

# Prototype values only: no final memory capacity, psychology scale, or balance.
const _MEMORY_LIMIT := 8
const _NATURAL_BASELINE := 0
const _EVIDENCE_SUPPORT := 1
const _PRESSURE_BASELINE := 1
const _UNLOADED_STARTLE := 2
const _LOADED_STARTLE := 3
const _THERMAL_LIMIT := 3
const _RING_FAMILIARITY_LIMIT := 2
const _DEFAULT_STAY_MOTIVATION := 3
const _DISTRUST_WEIGHT := 2
# Leave a few quiet ticks between attempts; this is a cadence, not an energy cost.
const _KNOCK_INTERVAL := 4
# Prototype ward: extend a territorial entity's existing reluctance around
# groups, long enough to matter after the companion leaves.
const _WARD_TICKS := 8

var _clock: Scheduler
var _calendar: Calendar
var _exit_id: StringName
var _actors: Dictionary[StringName, Dictionary] = {}
var _departed: Dictionary[StringName, Dictionary] = {}
var _temperatures: Dictionary[StringName, Temperature] = {}
var _prepared_creaky_cells: Dictionary[Vector3i, bool] = {}
var _natural_creaky_cells: Dictionary[Vector3i, bool] = {}
var _bulbs: Dictionary[StringName, Dictionary] = {}
var _telephone: Dictionary
var _last_ring: Dictionary = {}
var _observations: ObservationProjector
var _reading_spots: Array = _READING_SPOTS.duplicate()
var _emergence: SupernaturalEmergence
var _next_knock_tick := 0
var _ward_until_tick := 0
var _speech_actions: Dictionary[StringName, Dictionary] = {}
var _heard_openers: Dictionary[StringName, Dictionary] = {}
var _outcome := Outcome.ACTIVE
var _doll_hook: StringName
var _doll_placements: Dictionary[int, Dictionary] = {}


func _init(cast: Dictionary[StringName, Dictionary], clock: Scheduler, motives: Dictionary,
		trusted_contacts: Dictionary = {}, stay_motivations: Dictionary = {},
		exit_id: StringName = &"front", preparations: Dictionary = {},
		observations: ObservationProjector = null, additional_reading_spots: Array[Vector3i] = [],
		anchor_threshold: int = DEFAULT_ANCHOR_THRESHOLD,
		natural_floorboards: Array[Vector3i] = [], calendar: Calendar = null) -> void:
	_clock = clock
	_calendar = calendar
	_exit_id = exit_id
	_observations = observations if observations != null else ObservationProjector.new([], [])
	for spot: Vector3i in additional_reading_spots:
		if spot != House.BOOKSHELF_ACCESS and spot not in _reading_spots:
			_reading_spots.append(spot)
	_emergence = SupernaturalEmergence.new(clock, anchor_threshold)
	# Installed capabilities are supplied at setup; live commands cannot add them.
	for room: StringName in preparations.get("thermostat_rooms", []):
		if House.ROOMS.has(room):
			_temperatures[room] = Temperature.COMFORTABLE
	_telephone = preparations.get("telephone", {}).duplicate()
	_doll_hook = preparations.get("nightly_doll_for", &"")
	for cell: Variant in preparations.get("creaky_cells", []):
		if cell is Vector3i and (House.is_walkable(cell) or cell == House.STAIR_CREAK_CELL):
			_prepared_creaky_cells[cell] = true
	for cell: Vector3i in natural_floorboards:
		_natural_creaky_cells[cell] = true
	# The preview models one prepared fixture per eligible room.
	for cell: Variant in preparations.get("bulb_cells", []):
		if cell is Vector3i and (House.is_walkable(cell) or House.is_light_fixture(cell)):
			var room := House.room_at(cell)
			if not _bulbs.has(room):
				_bulbs[room] = {"cell": cell, "state": Bulb.READY}
	for id: StringName in cast:
		_actors[id] = {
			"cell": cast[id].start_cell,
			"motive": motives.get(id, Motive.KEEP_DISTANCE),
			"stay_motivation": stay_motivations.get(id, _DEFAULT_STAY_MOTIVATION),
			"trusted_contacts": trusted_contacts.get(id, []).duplicate(),
			"contact_sightings": {},
			"asked_about_book": false,
			"pending_cue": null,
			"ordinary": {},
			"last_occupation": &"",
			"rest_pressure": 0,
			"activity": &"",
			"route": [] as Array[Vector3i],
			"memory": [],
			"fear": _NATURAL_BASELINE,
			"fear_tick": -1,
			"stress": _NATURAL_BASELINE,
			"effective_stress_baseline": _NATURAL_BASELINE,
			"thermal_baseline": _NATURAL_BASELINE,
			"thermal_load": _NATURAL_BASELINE,
			"synthetic_pressure": _NATURAL_BASELINE,
			"ring_familiarity": 0,
			"creak_familiar": false,
			"doll_is_personal": id == _doll_hook,
			"ring_appraisal": cast[id].get("ring_appraisal", RingAppraisal.UNEXPLAINED),
			"supernatural_belief": 0,
			"staging_suspicion": 0,
		}
	_trace_state()
	_clock.schedule_autonomous(_clock.current_tick() + 1, _step)


func _trace_state() -> void:
	_clock._trace(&"contestant_state", {"active": _actors, "departed": _departed})


## Simulation outcome for the scenario caller; not part of producer observations.
func has_established_haunting() -> bool:
	return _emergence._has_resident()


func outcome() -> Outcome:
	return _outcome


func abandon() -> bool:
	if _outcome != Outcome.ACTIVE:
		return false
	_outcome = Outcome.ABANDONED
	_clock.close_live_triggers()
	return true


func camera_snapshot() -> Dictionary:
	return _observations._project_cameras(_clock.current_tick(), _actors)


func dimmed_room_observations() -> Array[Dictionary]:
	var dimmed_cells: Array[Vector3i] = []
	for bulb: Dictionary in _bulbs.values():
		if bulb.state == Bulb.SPENT:
			dimmed_cells.append(bulb.cell)
	return _observations._project_room_lighting(_clock.current_tick(), dimmed_cells)


func take_audible_events() -> Array[Dictionary]:
	return _observations._take_audible_events(_clock.current_tick(), _clock.tick_progress())


func focus_room(room: StringName) -> void:
	_observations.focus_room(room)


func attended_speech_history() -> Array[Dictionary]:
	return _observations.attended_speech_history()


func take_bulb_flashes() -> Array[Dictionary]:
	return _observations._take_bulb_flashes(_clock.current_tick())


# Producer-operated devices expose their own settings and availability.
func thermostat_setting(room: StringName) -> int:
	return _temperatures.get(room, -1)


func telephone_room() -> StringName:
	return House.room_at(_telephone.cell) if _can_ring() else &""


func bulb_status(room: StringName) -> Bulb:
	return _bulbs[room].state if _bulbs.has(room) else Bulb.UNPREPARED


func can_stage_doll() -> bool:
	return _outcome == Outcome.ACTIVE and _doll_hook != &"" and _doll_placements.is_empty()


func stage_doll(placement: Dictionary) -> bool:
	if not can_stage_doll() or placement.is_empty() \
			or not House.supports_portable(placement.cell, placement.on_furniture):
		return false
	# Placement changes the environment only. Discovery is resolved on live ticks.
	set_prepared_doll(0, placement)
	return true


func set_prepared_doll(unit: int, placement: Dictionary) -> void:
	if placement.is_empty():
		_doll_placements.erase(unit)
	else:
		_doll_placements[unit] = placement.duplicate()


func prepared_dolls() -> Dictionary[int, Dictionary]:
	return _doll_placements.duplicate(true)


func _near_doll(witness: Vector3i, source: Vector3i) -> bool:
	var offset := (source - witness).abs()
	return offset.y == 0 and offset.x + offset.z <= 1 \
			and House.room_at(witness) == House.room_at(source)


func queue_temperature(room: StringName, setting: Temperature) -> int:
	var ticket := _clock.queue_live_trigger(
		func() -> bool: return _temperatures.has(room) and setting in Temperature.values(),
		func() -> void: _temperatures[room] = setting)
	if ticket != 0:
		_clock._trace(&"queued_temperature", {"id": ticket, "room": room, "setting": setting})
	return ticket


func queue_telephone_ring() -> int:
	var ticket := _clock.queue_live_trigger(_can_ring, _ring)
	if ticket != 0:
		_clock._trace(&"queued_ring", {"id": ticket})
	return ticket


func queue_bulb_pop(room: StringName) -> int:
	var ticket := _clock.queue_live_trigger(
		func() -> bool: return bulb_status(room) == Bulb.READY,
		_pop_bulb.bind(room))
	if ticket != 0:
		_clock._trace(&"queued_bulb_pop", {"id": ticket, "room": room})
	return ticket


# Trusted world action for a completed physical replacement. The ordinary
# replacement restores light but doesn't reinstall the prepared mechanism.
func replace_spent_bulb(room: StringName) -> bool:
	if bulb_status(room) != Bulb.SPENT:
		return false
	_bulbs[room].state = Bulb.REPLACED
	_clock._trace(&"bulb_replaced", {"room": room, "cell": _bulbs[room].cell})
	return true


func can_reset_prepared_bulb(cell: Vector3i) -> bool:
	var bulb: Dictionary = _bulbs.get(House.room_at(cell), {})
	return bulb.get("cell") == cell and bulb.state in [Bulb.SPENT, Bulb.REPLACED]


# Caller has validated the fixture and committed a separate acquired spare.
func reset_prepared_bulb(cell: Vector3i) -> void:
	_bulbs[House.room_at(cell)].state = Bulb.READY
	_clock._trace(&"prepared_bulb_reset", {"room": House.room_at(cell), "cell": cell})


func _pop_bulb(room: StringName) -> void:
	var bulb: Dictionary = _bulbs[room]
	bulb.state = Bulb.SPENT
	prepared_bulb_spent.emit(room)
	var cell: Vector3i = bulb.cell
	var tick := _clock.current_tick()
	var event := {"kind": &"bulb_pop", "cell": cell, "tick": tick}
	_clock._trace(&"bulb_popped", event)
	_observations._capture_sound(event, tick, ObservationProjector.Loudness.LOUD)
	_observations._capture_bulb_flash(event, tick)
	# This cutaway fixture uses the source room for both sight and hearing.
	# Register the combined cue once per witness; both channels describe one event.
	perceive_event(cell, Cue.BULB_POP, _room_witnesses(room))


func _can_ring() -> bool:
	var cell: Variant = _telephone.get("cell")
	return (cell is Vector3i and (House.is_walkable(cell) or (
			cell == House.PHONE_CELL and House.is_walkable(House.PHONE_APPROACH)
			and House.room_at(House.PHONE_APPROACH) == House.room_at(cell)))
			and _telephone.get("disconnected") == true and _telephone.get("ringer_prepared") == true)


func _ring() -> void:
	var cell: Vector3i = _telephone.cell
	var room := House.room_at(cell)
	# The headless acoustic fixture covers the source room only. This event is
	# an audible signal in the world even when no contestant is there to hear it.
	var tick := _clock.current_tick()
	_last_ring = {"kind": &"telephone_ring", "cell": cell, "room": room, "tick": tick}
	_observations._capture_sound(_last_ring, tick)
	perceive_event(cell, Cue.TELEPHONE_RING, _room_witnesses(room))


func _room_witnesses(room: StringName) -> Array[StringName]:
	var witnesses: Array[StringName] = []
	for id: StringName in _actors:
		if House.room_at(_actors[id].cell) == room:
			witnesses.append(id)
	return witnesses


func _creak(cell: Vector3i, crossing: StringName = &"", play_after := 0.0) -> void:
	var room := House.room_at(cell)
	var tick := _clock.current_tick()
	_clock._trace(&"floorboard_creak", {"cell": cell,
		"natural": _natural_creaky_cells.has(cell), "prepared": _prepared_creaky_cells.has(cell)})
	_observations._capture_sound({"kind": &"floorboard_creak", "cell": cell, "tick": tick},
			tick, ObservationProjector.Loudness.ORDINARY, play_after)
	var witnesses := _room_witnesses(room)
	if crossing != &"" and crossing not in witnesses:
		witnesses.append(crossing)
	perceive_event(cell, Cue.FLOORBOARD_CREAK, witnesses)


func _step_entity() -> void:
	var entity := _emergence._entity
	if entity.is_empty():
		return
	var room: StringName = entity.origin_room
	var witnesses := _room_witnesses(room)
	var tick := _clock.current_tick()
	# The entity tries to drive off a lone intruder but keeps quiet around
	# groups. It cannot act outside the room that shaped it.
	var reason: StringName
	if tick < _ward_until_tick:
		reason = &"ward_active"
	elif witnesses.is_empty():
		reason = &"territory_empty"
	elif witnesses.size() > 1:
		reason = &"avoid_group"
	elif tick < _next_knock_tick:
		reason = &"quiet_interval"
	elif not _emergence._can_manifest():
		reason = &"energy_depleted"
	else:
		var cell: Vector3i = entity.get("imprint_cell", _actors[witnesses[0]].cell)
		var event := {"kind": &"knock", "room": room, "cell": cell, "tick": tick}
		_next_knock_tick = tick + _KNOCK_INTERVAL
		_clock._trace(&"entity_action", {"event": event, "reason": &"repel_lone_intruder",
			"emerged_tick": entity.emerged_tick})
		_observations._capture_sound(event, tick)
		perceive_event(cell, Cue.UNEXPLAINED_KNOCK, witnesses)
		return
	_clock._trace(&"entity_wait", {"room": room, "reason": reason})


# The #31 shared fixture explicitly assumes everyone still inside perceived this cue.
func present_disturbance(cell: Vector3i) -> bool:
	return perceive_event(cell, Cue.STARTLE, _actors.keys())


# Trusted simulation input: the caller supplies actual witnesses, not potential
# recipients or producer surveillance coverage. No player-facing command
# supplies witnesses or cue appraisals.
func perceive_event(cell: Vector3i, cue: Cue, witnesses: Array[StringName]) -> bool:
	# Fixtures on furniture and the tread have sources actors cannot stand in.
	if (not House.is_walkable(cell) and not (
			(cue == Cue.DOLL_SEEN and House.supports_portable(cell, true))
			or (cue == Cue.TELEPHONE_RING and cell == House.PHONE_CELL)
			or (cue == Cue.BULB_POP and House.is_light_fixture(cell))
			or (cue == Cue.FLOORBOARD_CREAK and cell == House.STAIR_CREAK_CELL)
			)) or cue not in Cue.values():
		return false
	for id: StringName in witnesses:
		if not _actors.has(id):
			return false
	_clock._trace(&"perception", {"cell": cell, "cue": Cue.keys()[cue], "witnesses": witnesses})
	for id: StringName in _actors:
		if id in witnesses:
			_remember(_actors[id], cell, cue)
	return true


# The #33 synthetic no-source contact resolves immediately in its test fixture.
# Live contact selects evidence with the same rule and delivers it through speech.
func consider_sharing_evidence(speaker_id: StringName, listener_id: StringName,
		cell: Vector3i, cue: Cue) -> bool:
	if not _actors.has(listener_id):
		return false
	for entry: Dictionary in _shareable_evidence(speaker_id, listener_id):
		if entry.cell == cell and entry.cue == cue:
			_deliver_claim(speaker_id, listener_id, entry)
			return true
	return false


func _shareable_evidence(speaker: StringName, listener: StringName) -> Array[Dictionary]:
	var claims: Array[Dictionary] = []
	if (speaker == listener or not _actors.has(speaker)
			or listener not in _actors[speaker].trusted_contacts):
		return claims
	for entry: Dictionary in _actors[speaker].memory:
		if not entry.has("reported_by") and entry.cue in [
			Cue.ANOMALOUS_EVIDENCE, Cue.STAGING_EVIDENCE, Cue.TELEPHONE_RING,
		]:
			claims.append(entry)
	return claims


func _choose_contact(speaker: StringName, actor: Dictionary, room: StringName) -> StringName:
	if actor.ordinary.get("night_rest", false):
		return &""
	for listener: StringName in actor.trusted_contacts:
		var present := _available_for_speech(listener, room)
		var sighting: Dictionary = actor.contact_sightings.get(listener, {})
		var claims := _shareable_evidence(speaker, listener)
		claims.reverse()
		for claim: Dictionary in claims:
			if listener in claim.get("shared_with", []):
				continue
			if present:
				_start_speech(speaker, listener, room, _report_words(claim, actor), claim)
				return &"share_evidence"
			# Finish an occupation first. Travel to a last witnessed position once
			# per claim and contact; don't pursue their unseen current location.
			if (actor.ordinary.is_empty() and not sighting.is_empty()
					and House.room_at(sighting.cell) != room
					and listener not in claim.get("sought", [])):
				if not claim.has("sought"):
					claim["sought"] = []
				claim.sought.append(listener)
				var route := House.find_route(actor.cell, sighting.cell)
				if not route.is_empty():
					_begin(actor, &"seek_contact", route)
					return &"seek_contact_to_report"
		if (present and not actor.asked_about_book and actor.activity == &"rest"
				and actor.get("action_tick", -1) == _clock.current_tick() - 1
				and sighting.get("reading", false) and sighting.tick == _clock.current_tick() - 1):
			actor.asked_about_book = true
			_start_speech(speaker, listener, room, ["Is that book from the Study shelf?"])
			return &"check_in_about_book"
	return &""


func _report_words(claim: Dictionary, actor: Dictionary) -> Array[String]:
	var room := String(House.room_at(claim.cell)).capitalize()
	match claim.cue:
		Cue.TELEPHONE_RING:
			var view := "I'd rather leave it alone." if actor.motive == Motive.KEEP_DISTANCE \
				else "I'd like to know what set it off."
			return ["I heard a phone ring.", "It was in the %s. %s" % [room, view]]
		Cue.STAGING_EVIDENCE:
			return ["I noticed something in the %s." % room, "It looked staged to me."]
		_: # Anomalous evidence
			return ["I noticed something in the %s." % room, "I couldn't explain it."]


func _choose_reply(id: StringName, actor: Dictionary, room: StringName) -> bool:
	var heard: Dictionary = _heard_openers.get(id, {})
	if (heard.is_empty() or not _available_for_speech(heard.speaker, room)
			or room != heard.room or actor.ordinary.get("night_rest", false)):
		return false
	var trusted: bool = heard.speaker in actor.trusted_contacts
	if not trusted and actor.motive != Motive.UNDERSTAND_CUE:
		return false
	var words: String
	if heard.cue == null:
		if not actor.ordinary.get("holds_book", false):
			return false
		words = "Yes, I picked it up in the Study."
	elif heard.cue == Cue.TELEPHONE_RING:
		if actor.ring_appraisal == RingAppraisal.STAGED:
			words = "Someone could have set it up to ring."
		elif heard.firsthand:
			words = "I heard it too. I'd like to try the phone myself." \
				if actor.motive == Motive.UNDERSTAND_CUE else "I heard it too. Let's leave it."
		elif actor.motive == Motive.UNDERSTAND_CUE:
			words = "Could it just be a fault with the phone?"
		else:
			words = "Thanks for telling me."
	else:
		words = "What did you notice about it?" if actor.motive == Motive.UNDERSTAND_CUE \
			else "Thanks for telling me."
	_start_speech(id, heard.speaker, room, [words], {}, true)
	return true


func _start_speech(speaker: StringName, listener: StringName, room: StringName,
		parts: Array[String], claim: Dictionary = {}, reply: bool = false) -> void:
	_speech_actions[speaker] = {"listener": listener, "room": room, "claim": claim,
		"parts": parts, "next_part": 0, "reply": reply}


func _available_for_speech(id: StringName, room: StringName) -> bool:
	return (room != &"" and _actors.has(id) and _actors[id].activity != &"leave"
			and House.room_at(_actors[id].cell) == room)


func _perform_speech() -> void:
	var tick := _clock.current_tick()
	var sounds: Array[Dictionary] = []
	var room_counts := {}
	var spoken: Array[StringName] = []
	for speaker: StringName in _speech_actions.keys():
		var action: Dictionary = _speech_actions[speaker]
		var listener: StringName = action.listener
		# Check both participants after movement and departures, before each fragment.
		if not _available_for_speech(speaker, action.room) or not _available_for_speech(listener, action.room):
			_speech_actions.erase(speaker)
			continue
		_actors[speaker]["spoken_tick"] = tick
		sounds.append({"kind": &"room_speech", "tick": tick, "cell": _actors[speaker].cell,
			"text": action.parts[action.next_part],
			"continues_audibly": action.next_part > 0 or action.reply})
		room_counts[action.room] = room_counts.get(action.room, 0) + 1
		spoken.append(speaker)
	for speaker: StringName in spoken:
		var action: Dictionary = _speech_actions[speaker]
		var listener: StringName = action.listener
		action.next_part += 1
		if action.next_part < action.parts.size():
			# The speaker can finish talking after a missed fragment, but the
			# listener must hear the whole opener to receive a claim or reply.
			if room_counts[action.room] > 1:
				action["missed_part"] = true
			continue
		_speech_actions.erase(speaker)
		if action.reply:
			continue
		var claim: Dictionary = action.claim
		if not claim.is_empty():
			# A finished attempt consumes this opener even if competing words
			# masked it. Don't trap two speakers in repeated reciprocal reports.
			if not claim.has("shared_with"):
				claim["shared_with"] = []
			claim.shared_with.append(listener)
		if room_counts[action.room] > 1 or action.get("missed_part", false):
			continue
		var firsthand := false
		if not claim.is_empty():
			firsthand = _actors[listener].memory.any(func(entry: Dictionary) -> bool:
				return (not entry.has("reported_by") and entry.cue == claim.cue
					and entry.cell == claim.cell and entry.tick == claim.tick))
			if not firsthand:
				_deliver_claim(speaker, listener, claim)
		_heard_openers[listener] = {"speaker": speaker, "room": action.room,
			"cue": claim.get("cue"), "firsthand": firsthand}
	if not sounds.is_empty():
		_observations._capture_speech(sounds, tick)


func _notice_contacts() -> void:
	var tick := _clock.current_tick()
	for id: StringName in _actors:
		var actor: Dictionary = _actors[id]
		var room := House.room_at(actor.cell)
		for listener: StringName in actor.trusted_contacts:
			if not _available_for_speech(listener, room):
				continue
			var contact: Dictionary = _actors[listener]
			actor.contact_sightings[listener] = {"cell": contact.cell, "tick": tick,
				"reading": contact.get("visible_action") == &"reading" and contact.get("action_tick") == tick}


func _deliver_claim(speaker: StringName, listener: StringName, claim: Dictionary) -> void:
	_clock._trace(&"shared_evidence", {"cell": claim.cell, "cue": Cue.keys()[claim.cue],
		"speaker": speaker, "listener": listener})
	_remember(_actors[listener], claim.cell, claim.cue, speaker)


func _remember(actor: Dictionary, cell: Vector3i, cue: Cue, reported_by: StringName = &"") -> void:
	var memory: Array = actor.memory
	if memory.size() == _MEMORY_LIMIT:
		memory.pop_front()
	var entry := {"tick": _clock.current_tick(), "cell": cell, "cue": cue}
	if reported_by != &"":
		entry["reported_by"] = reported_by
	memory.append(entry)
	match cue:
		Cue.STARTLE, Cue.UNEXPLAINED_KNOCK, Cue.BULB_POP:
			var spike := _LOADED_STARTLE if actor.stress > _NATURAL_BASELINE else _UNLOADED_STARTLE
			_startle(actor, cell, spike, cue)
		Cue.ANOMALOUS_EVIDENCE:
			actor.supernatural_belief = _EVIDENCE_SUPPORT
		Cue.STAGING_EVIDENCE:
			actor.staging_suspicion = _EVIDENCE_SUPPORT
		Cue.CHRONIC_PRESSURE:
			actor.synthetic_pressure = _PRESSURE_BASELINE
			_update_stress(actor)
		Cue.RELIEF:
			actor.synthetic_pressure = _NATURAL_BASELINE
			_update_stress(actor)
		Cue.TELEPHONE_RING:
			# An attributed report can inform appraisal but isn't another ring.
			if reported_by == &"":
				var spike := maxi(1, _UNLOADED_STARTLE + actor.stress - actor.ring_familiarity)
				_startle(actor, cell, spike, cue)
				actor.ring_familiarity = mini(actor.ring_familiarity + 1, _RING_FAMILIARITY_LIMIT)
			match actor.ring_appraisal:
				RingAppraisal.ANOMALOUS:
					actor.supernatural_belief = _EVIDENCE_SUPPORT
				RingAppraisal.STAGED:
					actor.staging_suspicion = _EVIDENCE_SUPPORT
		Cue.FLOORBOARD_CREAK:
			# A first creak can cause brief unease; familiar creaks still register.
			# This ambient cue queues neither an acute startle nor a decision.
			if not actor.creak_familiar:
				_raise_fear(actor, 1)
				actor.creak_familiar = true
		Cue.DOLL_SEEN:
			# Personal relevance can cause unease without prescribing behavior or belief.
			if actor.doll_is_personal:
				_raise_fear(actor, 1)


func _startle(actor: Dictionary, cell: Vector3i, spike: int, cue: Cue) -> void:
	_emergence._record_startle(cell, spike)
	_raise_fear(actor, spike)
	# Only the latest perceived startle is pending at the next decision.
	actor.pending_cue = {"cell": cell, "kind": cue}


func _raise_fear(actor: Dictionary, spike: int) -> void:
	if spike >= actor.fear:
		actor.fear = spike
		actor.fear_tick = _clock.current_tick()


func _update_stress(actor: Dictionary) -> void:
	actor.effective_stress_baseline = maxi(actor.synthetic_pressure, actor.thermal_baseline)
	actor.stress = maxi(actor.synthetic_pressure, actor.thermal_load)


func _update_condition(actor: Dictionary) -> void:
	# Sample the occupied room before this tick's movement, using its live setpoint.
	var room := House.room_at(actor.cell)
	var setting: Temperature = _temperatures.get(room, Temperature.COMFORTABLE)
	var uncomfortable := setting != Temperature.COMFORTABLE
	actor.thermal_baseline = _THERMAL_LIMIT if uncomfortable else _NATURAL_BASELINE
	actor.thermal_load = int(move_toward(actor.thermal_load, actor.thermal_baseline, 1))
	_update_stress(actor)
	if actor.fear > _NATURAL_BASELINE and actor.fear_tick < _clock.current_tick():
		actor.fear -= 1


func _step() -> void:
	if _outcome == Outcome.ABANDONED:
		return
	# Manual triggers have resolved. Act on current occupancy before movement
	# and before the emergence check, so creation itself is always silent.
	_step_entity()
	var stress_by_room: Dictionary[StringName, int] = {}
	var believers_by_room: Dictionary[StringName, int] = {}
	var creaks: Array[Vector3i] = []
	var stair_creaks: Dictionary[StringName, float] = {}
	var departures: Array[StringName] = []
	var is_night := _calendar != null and _calendar.daylight_at_tick(_clock.current_tick()) == 0.0
	for id: StringName in _actors:
		var actor: Dictionary = _actors[id]
		_update_condition(actor)
		actor.rest_pressure = mini(actor.rest_pressure + 1, _REST_PRESSURE_LIMIT)
		# Same pre-movement occupancy as thermal exposure. Archived contestants
		# supply neither pressure nor belief on later ticks.
		var room := House.room_at(actor.cell)
		stress_by_room[room] = stress_by_room.get(room, 0) + actor.stress
		if actor.supernatural_belief > 0:
			believers_by_room[room] = believers_by_room.get(room, 0) + 1
		var route: Array[Vector3i] = actor.route
		if not route.is_empty():
			var from: Vector3i = actor.cell
			if not _move_one_cell(actor):
				_finish_ordinary(id, actor, &"failed")
				_begin(actor, &"", [])
				actor.erase("knock_lead")
				actor.erase("phone_lead")
			elif from.y != actor.cell.y and _prepared_creaky_cells.has(House.STAIR_CREAK_CELL) \
					and from in House.STAIRS[0] and actor.cell in House.STAIRS[0]:
				stair_creaks[id] = House.STAIR_CREAK_PROGRESS if from.y < actor.cell.y \
						else 1.0 - House.STAIR_CREAK_PROGRESS
			elif _natural_creaky_cells.has(actor.cell) or _prepared_creaky_cells.has(actor.cell):
				creaks.append(actor.cell)
		else:
			var cue: Variant = actor.pending_cue
			var reason := _choose(id, actor, is_night)
			if reason != &"":
				_clock._trace(&"decision", {"contestant_id": id, "activity": actor.activity,
					"reason": reason, "cue": cue, "route": actor.route, "motive": actor.motive,
					"staging_suspicion": actor.staging_suspicion, "stress": actor.stress,
					"stay_motivation": actor.stay_motivation})
		if actor.activity == &"leave" and actor.route.is_empty():
			departures.append(id)
		if not _doll_placements.is_empty():
			# The approach remains the route origin; a seated witness is in the chair.
			var witness: Vector3i = House.furniture_center_cell(actor.seated_at) \
					if actor.has("seated_at") else actor.cell
			var seen: Dictionary = actor.get("seen_doll_units", {})
			for unit: int in _doll_placements:
				var source: Vector3i = _doll_placements[unit].cell
				if not seen.has(unit) and _near_doll(witness, source):
					seen[unit] = true
					actor["seen_doll_units"] = seen
					actor["has_seen_doll"] = true
					perceive_event(source, Cue.DOLL_SEEN, [id])
	# Resolve footsteps after movement, while a departing contestant is still
	# on the interior threshold. Hearing does not depend on cast iteration order.
	for cell: Vector3i in creaks:
		_creak(cell)
	for id: StringName in stair_creaks:
		_creak(House.STAIR_CREAK_CELL, id, stair_creaks[id])
	for id: StringName in departures:
		var actor: Dictionary = _actors[id]
		actor["departure"] = {
			"kind": &"voluntary_departure",
			"tick": _clock.current_tick(),
			"exit_id": _exit_id,
		}
		_departed[id] = actor
		_actors.erase(id)
	# Resolve against end-of-tick positions, independent of the order in which
	# the investigator and a possible companion moved.
	for id: StringName in _actors:
		var actor: Dictionary = _actors[id]
		if actor.route.is_empty() and actor.has("knock_lead"):
			var lead: Vector3i = actor.knock_lead
			actor.erase("knock_lead")
			_finish_knock_investigation(id, actor, lead)
	# An opener offers exactly one decision opportunity, including when the
	# recipient spends that tick travelling or reacts to a higher-priority cue.
	_heard_openers.clear()
	_perform_speech()
	_notice_contacts()
	_trace_state()
	_emergence._step(stress_by_room, believers_by_room)
	if _outcome == Outcome.ACTIVE and has_established_haunting():
		_outcome = Outcome.VICTORY
		# Work queued during this tick belongs to the next tick, which is
		# already aftermath even when the clock advances several ticks at once.
		_clock.close_live_triggers()
		haunting_established.emit()
	_clock.schedule_autonomous(_clock.current_tick() + 1, _step)


func _move_one_cell(actor: Dictionary) -> bool:
	var route: Array[Vector3i] = actor.route
	if not House.can_step(actor.cell, route.front()):
		return false
	_face_toward(actor, route.front())
	actor.cell = route.pop_front()
	if route.is_empty() and actor.has("phone_lead"):
		_face_toward(actor, actor.phone_lead)
		actor.erase("phone_lead")
	actor["last_move_tick"] = _clock.current_tick()
	return true


func _choose(id: StringName, actor: Dictionary, is_night: bool) -> StringName:
	var start: Vector3i = actor.cell
	# Distrust can outweigh the reason to stay. Chronic pressure can tip a
	# close choice, but a startle alone still only prompts a cue reaction.
	var distrust_pressure: int = actor.staging_suspicion * _DISTRUST_WEIGHT
	var leave_pressure: int = distrust_pressure + actor.stress
	if actor.staging_suspicion > 0 and leave_pressure > actor.stay_motivation:
		var exit_route := House.route_to_exit(start, _exit_id)
		if not exit_route.is_empty():
			_speech_actions.erase(id)
			_finish_ordinary(id, actor, &"interrupted")
			_begin(actor, &"leave", exit_route)
			if distrust_pressure > actor.stay_motivation:
				return &"distrust_outweighs_staying"
			return &"distrust_and_stress_outweigh_staying"

	if actor.pending_cue != null:
		var pending: Dictionary = actor.pending_cue
		actor.pending_cue = null
		var cue: Vector3i = pending.cell
		var activity := &"investigate"
		var reaction: Array[Vector3i]
		if actor.motive == Motive.UNDERSTAND_CUE:
			if pending.kind == Cue.TELEPHONE_RING and cue == House.PHONE_CELL:
				reaction = House.find_route(start, House.PHONE_APPROACH)
			else:
				reaction = _investigate(start, cue)
		else:
			activity = &"avoid"
			var refuge := Vector3i(2, 0, 0) if House.room_at(cue) == &"parlor" else Vector3i(-3, 0, 0)
			var blocked: Array[Vector3i] = []
			if start != cue:
				blocked.append(cue)
			# If the cue cuts off the refuge, stay put for this reaction.
			reaction = House.find_route(start, refuge, blocked)
		if activity == &"avoid" or not reaction.is_empty():
			_speech_actions.erase(id)
			_finish_ordinary(id, actor, &"interrupted")
			if (reaction.size() > 1 and pending.kind == Cue.TELEPHONE_RING
					and House.room_at(start) == House.room_at(cue)):
				_face_toward(actor, cue)
				_show_gesture(actor, &"turns_toward_sound")
			_begin(actor, activity, reaction)
			if activity == &"investigate" and pending.kind == Cue.TELEPHONE_RING \
					and cue == House.PHONE_CELL:
				if actor.route.is_empty():
					_face_toward(actor, cue)
				else:
					actor["phone_lead"] = cue
			if activity == &"investigate" and pending.kind == Cue.UNEXPLAINED_KNOCK:
				actor["knock_lead"] = cue
			return &"investigate_perceived_cue" if activity == &"investigate" else &"avoid_perceived_cue"

	if _speech_actions.has(id):
		return &""
	if actor.activity == &"seek_contact":
		actor.activity = &""
	var room := House.room_at(start)
	if _choose_reply(id, actor, room):
		return &"reply_to_contact"
	var contact := _choose_contact(id, actor, room)
	if contact != &"":
		return contact

	# A stationary participant can show discomfort during a long rest as well
	# as at a break. Avoid repeating the same gesture on every dwell tick.
	if actor.thermal_load == _THERMAL_LIMIT and actor.thermal_baseline == _THERMAL_LIMIT:
		var setting: Temperature = _temperatures[House.room_at(start)]
		var gesture := &"fans_self" if setting == Temperature.HOT else &"rubs_arms"
		if actor.ordinary.is_empty() or (actor.activity == &"rest" and actor.get("visible_gesture") != gesture):
			_show_gesture(actor, gesture)
	# As with cue reactions, finish the current travel leg before reconsidering.
	# A pending priority action can supersede retrieval, the next leg, or a dwell.
	if not actor.ordinary.is_empty():
		if actor.ordinary.get("night_rest", false) and actor.stress > 0:
			_finish_ordinary(id, actor, &"interrupted")
		elif actor.ordinary.phase == OrdinaryPhase.BOOK_IN_HAND:
			_choose_reading_destination(id, actor)
		else:
			_perform_ordinary(id, actor)
		return &""
	return &"ordinary_routine" if _choose_ordinary(actor, is_night) else &""


func _routes_to(start: Vector3i, spots: Array) -> Array[Array]:
	var routes: Array[Array] = []
	for goal: Vector3i in spots:
		var route := House.find_route(start, goal)
		if not route.is_empty():
			routes.append(route)
	return routes


func _choose_ordinary(actor: Dictionary, is_night: bool) -> bool:
	var start: Vector3i = actor.cell
	var route: Array[Vector3i] = []
	var rest_spots := [Vector3i(-3, 0, 0), House.seat_approach(&"parlor_chair"), Vector3i(3, 0, 1)]
	var night_rest: bool = is_night and actor.rest_pressure >= _NIGHT_REST_PRESSURE \
			and actor.fear == 0 and actor.stress == 0
	if night_rest:
		var comfortable_spots := (rest_spots + House.BEDSIDE_SPOTS).filter(func(spot: Vector3i) -> bool:
			return _temperatures.get(House.room_at(spot), Temperature.COMFORTABLE) == Temperature.COMFORTABLE)
		route = _nearest_rest_route(start, comfortable_spots)
		night_rest = not route.is_empty()
	var reading := false
	if not night_rest:
		# A completed book occupation makes another shelf trip less useful than
		# taking a break. An interrupted one remains an available choice.
		var shelf_route := House.find_route(start, House.BOOKSHELF_ACCESS)
		var rest_route := _nearest_rest_route(start, rest_spots + [House.seat_approach(&"reading_chair")])
		if not shelf_route.is_empty() and (rest_route.is_empty() or (
				actor.last_occupation != &"read" and _clock.draw_int(0, 2) == 0)):
			reading = true
			route = shelf_route
		else:
			route = rest_route
	if route.is_empty():
		if not House.is_walkable(start):
			return false
		route = [start]
	var dwell := _NIGHT_DWELL if night_rest else _DAY_DWELL
	actor.ordinary = {
		"target": route.back(),
		"phase": OrdinaryPhase.RETRIEVE if reading else OrdinaryPhase.SUSTAIN,
		"remaining": _clock.draw_int(dwell.x, dwell.y),
		"holds_book": false,
		"night_rest": night_rest,
	}
	_begin(actor, &"read" if reading else &"rest", route)
	return true


func _nearest_rest_route(start: Vector3i, spots: Array) -> Array[Vector3i]:
	var best: Array[Vector3i] = []
	for route: Array[Vector3i] in _routes_to(start, spots):
		if best.is_empty() or route.size() < best.size():
			best = route
	return best


func _choose_reading_destination(id: StringName, actor: Dictionary) -> void:
	var routes := _routes_to(actor.cell, _reading_spots)
	if routes.is_empty():
		_finish_ordinary(id, actor, &"failed")
		return
	# Favor staying near the shelf, while leaving a quiet reading destination
	# elsewhere in the house viable. The participant is already carrying a book.
	var local := routes.filter(func(route: Array) -> bool:
		return House.room_at(route.back()) == House.room_at(actor.cell))
	var choices := routes + local + local
	var route: Array[Vector3i] = choices[_clock.draw_int(0, choices.size() - 1)]
	actor.ordinary.target = route.back()
	actor.ordinary.phase = OrdinaryPhase.SUSTAIN
	_clock._trace(&"reading_destination", {"contestant_id": id, "route": route})
	_begin(actor, &"read", route)


# Execute only at the actual interaction cell. The next cognitive decision
# can use the physical outcome (book in hand) without prescribing an appraisal.
func _perform_ordinary(id: StringName, actor: Dictionary) -> void:
	var action: Dictionary = actor.ordinary
	if (actor.cell != action.target or not House.is_walkable(actor.cell)
			or (action.phase == OrdinaryPhase.RETRIEVE and actor.cell != House.BOOKSHELF_ACCESS)
			or (action.phase == OrdinaryPhase.SUSTAIN and actor.activity == &"read"
				and (not action.holds_book or actor.cell not in _reading_spots))):
		_finish_ordinary(id, actor, &"failed")
		return
	if action.phase == OrdinaryPhase.RETRIEVE:
		action.holds_book = true
		action.phase = OrdinaryPhase.BOOK_IN_HAND
		_face_toward(actor, House.BOOKSHELF_CELL)
		_show_gesture(actor, &"picks_up_book")
		_clock._trace(&"book_retrieved", {"contestant_id": id, "cell": actor.cell})
		return
	actor["visible_action"] = &"reading" if actor.activity == &"read" else &"resting"
	if actor.activity == &"rest" and not action.has("rest_started"):
		action["rest_started"] = true
		_try_sit(actor)
	actor["action_tick"] = _clock.current_tick()
	if action.get("night_rest", false):
		actor.rest_pressure = maxi(0, actor.rest_pressure - 3)
	action.remaining -= 1
	if action.remaining == 0:
		_finish_ordinary(id, actor, &"completed")


func _try_sit(actor: Dictionary) -> void:
	# Claim only after arriving on the usable side. Concurrent arrivals can
	# take a standing break without committing a second person to the chair.
	for seat: StringName in House.REST_SEATS:
		if actor.cell != House.seat_approach(seat) or _actors.values().any(
				func(other: Dictionary) -> bool: return other.get("seated_at") == seat):
			continue
		actor["seated_at"] = seat
		var front: Vector3i = House.OBSTACLES[seat].seat_front
		actor["facing"] = Vector2i(front.x, front.z)
		return


func _finish_ordinary(id: StringName, actor: Dictionary, outcome: StringName) -> void:
	if actor.ordinary.is_empty():
		return
	_clock._trace(&"ordinary_finished", {"contestant_id": id, "activity": actor.activity,
		"outcome": outcome, "cell": actor.cell})
	if outcome == &"completed":
		actor.last_occupation = actor.activity
	# A fetched book is set down where the activity ends. This slice does not
	# track loose props or deplete the shelf's supply.
	actor.ordinary = {}
	actor.activity = &""
	actor.erase("seated_at")


func _finish_knock_investigation(id: StringName, actor: Dictionary, lead: Vector3i) -> void:
	var room := House.room_at(lead)
	# Two firsthand knocks in this room on different ticks justify trying the
	# ward. Neither a startle of another kind nor a secondhand claim counts.
	var heard_tick := -1
	for entry: Dictionary in actor.memory:
		if (entry.cue != Cue.UNEXPLAINED_KNOCK or entry.has("reported_by")
				or House.room_at(entry.cell) != room):
			continue
		if heard_tick != -1 and heard_tick != entry.tick:
			_attempt_ward(id, actor, room)
			return
		heard_tick = entry.tick


func _attempt_ward(id: StringName, actor: Dictionary, room: StringName) -> void:
	_show_gesture(actor, &"raises_hands")
	var tick := _clock.current_tick()
	var reason: StringName
	if _emergence._entity.get("origin_room") != room:
		reason = &"no_entity_here"
	elif _room_witnesses(room).size() < 2:
		reason = &"alone"
	elif tick < _ward_until_tick:
		reason = &"already_warded"
	else:
		# The entity has already acted this tick. Suppress the next eight
		# opportunities without changing energy, emergence, or persistence.
		_ward_until_tick = tick + 1 + _WARD_TICKS
		reason = &"territorial_entity_suppressed"
	_clock._trace(&"ward_attempt", {"contestant_id": id, "room": room, "reason": reason})


func _show_gesture(actor: Dictionary, gesture: StringName) -> void:
	actor["visible_gesture"] = gesture
	actor["gesture_tick"] = _clock.current_tick()


func _face_toward(actor: Dictionary, cell: Vector3i) -> void:
	var offset: Vector3i = cell - actor.cell
	var facing := Vector2i(signi(offset.x), signi(offset.z))
	if facing != Vector2i.ZERO:
		actor["facing"] = facing


func _investigate(start: Vector3i, cue: Vector3i) -> Array[Vector3i]:
	var best: Array[Array] = []
	for offset: Vector3i in _LEAD_OFFSETS:
		var lead := cue + offset
		if not House.can_step(cue, lead) or House.room_at(lead) != House.room_at(cue):
			continue
		var route := House.find_route(start, lead)
		if route.is_empty():
			continue
		if not best.is_empty() and route.size() < best[0].size():
			best.clear()
		if best.is_empty() or route.size() == best[0].size():
			best.append(route)
	if best.is_empty():
		return []
	# As in #5, the seed only breaks ties between equivalent leads, not motives.
	return best[0] if best.size() == 1 else best[_clock.draw_int(0, best.size() - 1)]


func _begin(actor: Dictionary, activity: StringName, route: Array[Vector3i]) -> void:
	actor.activity = activity
	# #29 routes include the current cell; consume at most one new cell next tick.
	if not route.is_empty():
		route.pop_front()
	actor.route = route
