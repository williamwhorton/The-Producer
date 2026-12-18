extends RefCounted
## A projection of the authoritative tick. It never schedules or advances gameplay.

const SECONDS_PER_DAY := 86_400
const SECONDS_PER_HOUR := 3_600

var _start_second: int
var _seconds_per_tick: int


func _init(start_second: int, seconds_per_tick: int) -> void:
	_start_second = start_second
	_seconds_per_tick = seconds_per_tick


func label_at_tick(tick: int) -> String:
	return label_at_second(_start_second + tick * _seconds_per_tick)


@warning_ignore("integer_division")
func label_at_second(total: int) -> String:
	var second := total % SECONDS_PER_DAY
	return "Day %d · %02d:%02d" % [
		1 + total / SECONDS_PER_DAY, second / SECONDS_PER_HOUR, (second % SECONDS_PER_HOUR) / 60,
	]


func first_checkpoint_after_start(second_of_day: int) -> int:
	return second_of_day if second_of_day > _start_second else second_of_day + SECONDS_PER_DAY


func tick_at_second(second: int) -> float:
	return float(second - _start_second) / _seconds_per_tick


func daylight_at_tick(tick: int) -> float:
	return daylight_at_second(_start_second + tick * _seconds_per_tick)


func daylight_at_second(total: int) -> float:
	var hour := float(total % SECONDS_PER_DAY) / SECONDS_PER_HOUR
	# Fade in 06:00–07:00, hold through 18:00, fade out by 19:00.
	return clampf(minf(hour - 6.0, 19.0 - hour), 0.0, 1.0)
