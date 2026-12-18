extends RefCounted
## A projection of the authoritative tick. It never schedules or advances gameplay.

const SECONDS_PER_DAY := 86_400
const SECONDS_PER_HOUR := 3_600

var _start_second: int
var _seconds_per_tick: int


func _init(start_second: int, seconds_per_tick: int) -> void:
	_start_second = start_second
	_seconds_per_tick = seconds_per_tick


@warning_ignore("integer_division")
func label_at_tick(tick: int) -> String:
	var total := _start_second + tick * _seconds_per_tick
	var second := total % SECONDS_PER_DAY
	return "Day %d · %02d:%02d" % [
		1 + total / SECONDS_PER_DAY, second / SECONDS_PER_HOUR, (second % SECONDS_PER_HOUR) / 60,
	]


func daylight_at_tick(tick: int) -> float:
	var second := (_start_second + tick * _seconds_per_tick) % SECONDS_PER_DAY
	var hour := float(second) / SECONDS_PER_HOUR
	# Fade in 06:00–07:00, hold through 18:00, fade out by 19:00.
	return clampf(minf(hour - 6.0, 19.0 - hour), 0.0, 1.0)
