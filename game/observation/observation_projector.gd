extends RefCounted
## The producer's live observation boundary. Capture inputs are simulation-side only.

const House = preload("res://simulation/house_layout.gd")
const HOUSE_CAMERAS := &"house_cameras"
const HOUSE_AUDIO := &"house_audio"
enum Loudness { WHISPER, ORDINARY, LOUD, VERY_LOUD }

var _camera_rooms: Array
var _audio_rooms: Array
var _pending_sounds: Array[Dictionary] = []
var _pending_flashes: Array[Dictionary] = []
var _listening_focus: StringName = &""
var _conversations: Array[Dictionary] = []
var _previous_line: Dictionary = {}
var _last_speech_tick := -1


func _init(camera_rooms: Array, audio_rooms: Array) -> void:
	_camera_rooms = camera_rooms.duplicate()
	_audio_rooms = audio_rooms.duplicate()


func _project_cameras(tick: int, active_cast: Dictionary[StringName, Dictionary],
		apparition_captures: Array[Dictionary] = []) -> Dictionary:
	var contestants: Array[Dictionary] = []
	for id: StringName in active_cast:
		var actor: Dictionary = active_cast[id]
		var cell: Variant = actor.get("cell")
		if not cell is Vector3i:
			continue
		var room := House.room_at(cell)
		if room == &"" or room not in _camera_rooms:
			continue
		# A route names a destination and activity before the actor even moves.
		# Cameras report physical movement, never the route or the decision behind it.
		var observation := {
			"contestant_id": id,
			"source": HOUSE_CAMERAS,
			"tick": tick,
			"location": {"room_id": room, "cell": cell},
			"activity": &"moving" if actor.get("last_move_tick") == tick else &"stationary",
		}
		# Facing is the physical heading after an executed step or turn.
		# This does not disclose a destination, sound source or line of sight.
		if actor.has("facing"):
			observation["facing"] = actor.facing
		if observation.activity == &"stationary" and actor.get("action_tick") == tick:
			match actor.get("visible_action"):
				&"reading":
					observation.activity = &"reading"
				&"resting":
					observation.activity = &"resting"
		if actor.has("seated_at"):
			# The walkable approach remains the route origin when they stand.
			# The camera sees the occupied furniture, including during speech.
			var seat: StringName = actor.seated_at
			observation.location.cell = House.furniture_center_cell(seat)
			observation["seat"] = seat
		if actor.get("gesture_tick") == tick:
			match actor.get("visible_gesture"):
				&"fans_self":
					observation["gesture"] = &"fans_self"
				&"rubs_arms":
					observation["gesture"] = &"rubs_arms"
				&"turns_toward_sound":
					observation["gesture"] = &"turns_toward_sound"
				&"raises_hands":
					observation["gesture"] = &"raises_hands"
				&"picks_up_book":
					observation["gesture"] = &"picks_up_book"
		# A visible speaking gesture is independent of the microphone.
		# No listener, words or speaker attribution is transferred to audio.
		if not observation.has("gesture") and actor.get("spoken_tick") == tick:
			observation["gesture"] = &"speaking"
		contestants.append(observation)
	var apparitions: Array[Dictionary] = []
	# Coverage alone cannot grant sight of an apparition. Only a positive
	# capture from a player-authorized camera belongs in this snapshot.
	for capture: Dictionary in apparition_captures:
		var room := _covered_room(capture, tick, _camera_rooms)
		if room != &"" and capture.get("source") == HOUSE_CAMERAS \
				and capture.get("kind") == &"apparition":
			apparitions.append({"source": HOUSE_CAMERAS, "tick": tick,
				"location": {"room_id": room, "cell": capture.cell}})
	var snapshot := {"tick": tick, "contestants": contestants}
	if not apparitions.is_empty():
		snapshot["apparitions"] = apparitions
	return snapshot


func _project_room_lighting(tick: int, dimmed_cells: Array[Vector3i]) -> Array[Dictionary]:
	var dimmed_rooms: Array[Dictionary] = []
	for cell: Vector3i in dimmed_cells:
		var room := House.room_at(cell)
		if room != &"" and room in _camera_rooms:
			dimmed_rooms.append({"source": HOUSE_CAMERAS, "tick": tick, "room_id": room})
	return dimmed_rooms


func _capture_sound(event: Dictionary, tick: int, loudness := Loudness.ORDINARY,
		play_after := 0.0) -> void:
	var room := _covered_room(event, tick, _audio_rooms)
	var kind: StringName = event.get("kind", &"")
	if not _can_hear(room, loudness) or kind not in [
		&"telephone_ring", &"knock", &"floorboard_creak", &"bulb_pop",
	]:
		return
	var evidence := {"kind": kind, "source": HOUSE_AUDIO, "tick": tick}
	if room == _listening_focus and loudness != Loudness.VERY_LOUD:
		evidence["location"] = {"room_id": room}
		# Only recognizable fixture sounds are pinned; cause is immaterial.
		if kind in [&"telephone_ring", &"bulb_pop"]:
			evidence.location["cell"] = event.cell
	elif kind == &"bulb_pop":
		evidence.kind = &"sharp_pop"
	if play_after > 0.0:
		# Hold the already-authorized microphone cue until the rendered edge
		# reaches the tread. Never publish this internal presentation timing.
		evidence["play_after"] = play_after
	_pending_sounds.append(evidence)


func _can_hear(room: StringName, loudness: int) -> bool:
	if _listening_focus == &"" or room == &"":
		return false
	return room == _listening_focus or loudness == Loudness.VERY_LOUD or (
			loudness == Loudness.LOUD and House.rooms_are_adjacent(room, _listening_focus))


func _capture_bulb_flash(event: Dictionary, tick: int) -> void:
	var room := _covered_room(event, tick, _camera_rooms)
	if room == &"" or event.get("kind") != &"bulb_pop":
		return
	_pending_flashes.append({
		"kind": &"bulb_flash",
		"source": HOUSE_CAMERAS,
		"tick": tick,
		"location": {"room_id": room, "cell": event.cell},
	})


func _take_audible_events(tick: int, progress := 1.0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var waiting: Array[Dictionary] = []
	for event: Dictionary in _pending_sounds:
		if event.tick == tick and progress < event.get("play_after", 0.0):
			waiting.append(event)
		else:
			event.erase("play_after")
			result.append(event)
	_pending_sounds = waiting
	return _mark_freshness(result, tick)


func _take_bulb_flashes(tick: int) -> Array[Dictionary]:
	var result := _pending_flashes
	_pending_flashes = []
	return _mark_freshness(result, tick)


func _mark_freshness(result: Array[Dictionary], tick: int) -> Array[Dictionary]:
	for event: Dictionary in result:
		event["freshness"] = &"current" if event.tick == tick else &"stale"
	return result


func focus_room(room: StringName) -> void:
	var next := room if room in _audio_rooms and House.ROOMS.has(room) else &""
	if next != _listening_focus:
		_listening_focus = next
		_pending_sounds.clear()
		_previous_line = {}


func attended_speech_history() -> Array[Dictionary]:
	return _conversations.duplicate(true)


# The simulation supplies all simultaneous speech for this tick at capture time.
# No retrospective speech buffer exists.
func _capture_speech(events: Array[Dictionary], tick: int) -> void:
	if tick <= _last_speech_tick:
		return
	_last_speech_tick = tick
	var line: Dictionary = {}
	var audible_continuation := false
	for event: Dictionary in events:
		if event.get("kind") != &"room_speech" and not (
			event.get("kind") == &"phone_speech" and event.get("side") == &"local"
		):
			continue
		var room := _covered_room(event, tick, _audio_rooms)
		var loudness: Variant = event.get("loudness", Loudness.ORDINARY)
		if not loudness is int or loudness < Loudness.WHISPER or loudness > Loudness.VERY_LOUD:
			continue
		if not _can_hear(room, loudness):
			continue
		if not line.is_empty():
			# No stream isolation: when speech overlaps, only speech presence
			# comes through in this prototype. Mixing remains a design decision.
			line = {"kind": &"indistinct_speech", "source": HOUSE_AUDIO, "tick": tick}
			break
		line = {"kind": &"indistinct_speech", "source": HOUSE_AUDIO, "tick": tick}
		var words: Variant = event.get("text")
		if loudness == Loudness.WHISPER or not words is String or words.strip_edges().is_empty():
			continue
		line.kind = &"speech"
		line["text"] = words
		if room == _listening_focus and loudness != Loudness.VERY_LOUD:
			line["location"] = {"room_id": room}
			audible_continuation = event.get("continues_audibly") == true
			# This field means the voice was recognized in the captured audio,
			# not merely that the simulation knows the speaker's identity.
			var voice: Variant = event.get("recognized_voice")
			if voice is StringName and voice != &"":
				line["speaker"] = voice
	var previous := _previous_line
	_previous_line = {}
	if line.is_empty():
		return
	_pending_sounds.append(line)
	if line.kind != &"speech":
		return
	var entry := line.duplicate(true)
	entry.erase("kind")
	# Group only established on-mic continuity in the same room. Never bridge
	# missing ticks or rely on hidden conversation identifiers.
	if audible_continuation and not previous.is_empty() and tick == previous.tick + 1 \
			and entry.location == previous.get("location"):
		_conversations.back().lines.append(entry)
	else:
		_conversations.append({"lines": [entry]})
	_previous_line = entry


func _covered_room(event: Dictionary, tick: int, covered_rooms: Array) -> StringName:
	var cell: Variant = event.get("cell")
	if not cell is Vector3i or event.get("tick") != tick:
		return &""
	var room := House.room_at(cell)
	if room == &"" or room not in covered_rooms:
		return &""
	return room
