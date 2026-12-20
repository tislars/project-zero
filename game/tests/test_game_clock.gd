extends GutTest


func test_paused_runs_no_ticks_and_keeps_no_time() -> void:
	assert_eq(GameClock.advance(0.0, 10.0, 0), [0, 0.0])


func test_speed_one_is_a_game_day_per_real_minute() -> void:
	var ticks := 0
	var carry := 0.0
	for frame: int in 60 * 64:  # one real minute at 64 fps, a frame time that floats hold exactly
		var step: Array = GameClock.advance(carry, 1.0 / 64.0, 1)
		ticks += step[0]
		carry = step[1]
	assert_eq(ticks, 24)


func test_speed_five_is_five_times_faster() -> void:
	var step: Array = GameClock.advance(0.0, 10.0, 5)  # 10 s at 2 ticks per second
	assert_eq(step[0], GameClock.MAX_TICKS_PER_FRAME, "one long frame is capped")
	assert_eq(step[1], 0.0, "time past the cap is dropped, so a stall doesn't run away")
	assert_eq(GameClock.advance(0.0, 1.0, 5), [2, 0.0])


func test_leftover_time_carries_into_the_next_frame() -> void:
	var step: Array = GameClock.advance(0.0, 1.0, 1)  # 0.4 of a tick
	assert_eq(step[0], 0)
	assert_almost_eq(step[1], 1.0, 0.0001)
	step = GameClock.advance(step[1], 1.5, 1)  # 2.5 s in total: one tick, 0 s left
	assert_eq(step[0], 1)
	assert_almost_eq(step[1], 0.0, 0.0001)


func test_clock_ticks_the_state() -> void:
	var clock := GameClock.new()
	add_child_autofree(clock)
	clock.state = GameState.create(ProvinceIndex.load_from("res://tests/fixtures/provinces_small.json"), ["BEL", "NLD"] as Array[String])
	clock.speed = 5
	clock._process(1.0)
	assert_eq(clock.state.hour, 2)
	clock.speed = 0
	clock._process(1.0)
	assert_eq(clock.state.hour, 2)


func test_date_reads_like_a_calendar() -> void:
	assert_eq(Hud.format_date(0), "1 Sep 1939, 00:00")
	assert_eq(Hud.format_date(30 * 24 + 6), "1 Oct 1939, 06:00")
	assert_eq(Hud.format_date(122 * 24 + 23), "1 Jan 1940, 23:00")


func test_changing_speed_drops_saved_up_time() -> void:
	var clock := GameClock.new()
	add_child_autofree(clock)
	clock.state = GameState.create(ProvinceIndex.load_from("res://tests/fixtures/provinces_small.json"), ["BEL", "NLD"] as Array[String])
	clock.speed = 1
	clock._process(2.4)
	clock.speed = 5
	clock._process(0.01)
	assert_eq(clock.state.hour, 0)
