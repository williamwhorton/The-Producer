extends RefCounted
## Original, short mono placeholders for the focused-room microphone.

const MIX_RATE := 22050
const DURATIONS := {
	&"telephone_ring": 0.48, &"bulb_pop": 0.08, &"knock": 0.22, &"floorboard_creak": 0.31,
}


static func create(kind: StringName) -> AudioStreamWAV:
	var sample_count := roundi(DURATIONS[kind] * MIX_RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 122
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	for index in sample_count:
		var time := float(index) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var sample := 0.0
		match kind:
			&"telephone_ring":
				var burst := fmod(time, 0.24)
				var envelope := clampf(minf(burst, 0.17 - burst) * 190.0, 0.0, 1.0)
				sample = (sin(TAU * 660.0 * time) + 0.6 * sin(TAU * 880.0 * time)) \
						* envelope * 0.24
			&"bulb_pop":
				sample = noise * exp(-110.0 * time) * 0.50
			&"knock":
				var tap := fmod(time, 0.115)
				sample = (sin(TAU * 135.0 * tap) + 0.3 * noise) * exp(-65.0 * tap) * 0.34
			&"floorboard_creak":
				var phase := TAU * (360.0 * time - 310.0 * time * time)
				var envelope := sin(PI * time / DURATIONS[kind])
				sample = (sin(phase + sin(phase * 0.31)) + 0.25 * noise) \
						* envelope * (0.6 + 0.4 * sin(TAU * 19.0 * time)) * 0.19
		pcm.encode_s16(index * 2, roundi(sample * 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.data = pcm
	return stream
