extends Node
## Autoload "TestWatchdog": keeps automated test runs from hanging forever.
## Active only when the game is started as a test (a test flag such as
## --shots=, --forest, --fell, --spoon, --scenario=..., or an explicit
## --timeout=). In normal play it does nothing.
##
## Two guards:
## - total time: after --timeout=<seconds> (default 900 s) the test is ended:
##   a clean quit with exit code 2 if the game still runs;
## - stall: if the main loop does not tick for STALL_S seconds (endless loop,
##   a thread that never finishes, a deadlock) a separate thread kills the
##   process (exit code != 0), since a clean quit is impossible then.
## Both print a line starting with "WATCHDOG:" and, when --shots=<folder> is
## given, write TIMEOUT.txt / STALLED.txt there (stdout is buffered when
## redirected and may be lost on a kill; the file is not).

const DEFAULT_TIMEOUT_S := 900.0
const STALL_S := 120.0 ## seconds without a frame; --stall=<s> changes it
## Flags that mean "this is a test run".
const TEST_FLAGS := ["--forest", "--fell", "--axe", "--prepare", "--cabin", "--fireplace", "--looks",
	"--views", "--marks", "--saw", "--knife", "--sandpaper", "--reference", "--analysis", "--spoon",
	"--autotest", "--perf", "--bark", "--buck", "--limb"]
const TEST_PREFIXES := ["--shots=", "--timeout=", "--stall=", "--scenario=", "--stack=", "--out=", "--audio=", "--only="]

var _limit_s := 0.0
var _stall_s := STALL_S
var _start_ms := 0
var _beat_ms := 0
var _stop := false
var _thread: Thread
var _report_dir := ""
var _ended := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var is_test := false
	for a in args:
		if a in TEST_FLAGS:
			is_test = true
		for p: String in TEST_PREFIXES:
			if a.begins_with(p):
				is_test = true
		if a.begins_with("--timeout="):
			_limit_s = a.trim_prefix("--timeout=").to_float()
		if a.begins_with("--stall="):
			_stall_s = maxf(a.trim_prefix("--stall=").to_float(), 2.0)
		if a.begins_with("--shots="):
			_report_dir = a.trim_prefix("--shots=")
	# scripts run with -s (SceneTree tests) count as tests too
	if not is_test and OS.get_cmdline_args().has("-s"):
		is_test = true
	if not is_test:
		return
	if _limit_s <= 0.0:
		_limit_s = DEFAULT_TIMEOUT_S
	_start_ms = Time.get_ticks_msec()
	_beat_ms = _start_ms
	_thread = Thread.new()
	_thread.start(_watch)
	print("WATCHDOG: test run, limit %d s, stall %d s" % [int(_limit_s), int(_stall_s)])


func _process(_delta: float) -> void:
	if _thread == null or _ended:
		return
	_beat_ms = Time.get_ticks_msec()
	if (_beat_ms - _start_ms) * 0.001 > _limit_s:
		_ended = true
		_report("TIMEOUT", "test still running after %d s: ended" % int(_limit_s))
		get_tree().quit(2)


## Runs on its own thread: notices a main loop that stopped ticking.
func _watch() -> void:
	while not _stop:
		OS.delay_msec(1000)
		var now := Time.get_ticks_msec()
		if (now - _beat_ms) * 0.001 > _stall_s:
			_report("STALLED", "main loop frozen for %d s: process killed" % int(_stall_s))
			_kill()
			return
		# the main loop is alive but the quit did not happen: force it
		if _ended and (now - _start_ms) * 0.001 > _limit_s + 60.0:
			_report("TIMEOUT", "quit did not complete: process killed")
			_kill()
			return


## Ends the process with a failure exit code (OS.kill on Windows exits with 0,
## which a test script would read as success; taskkill /F gives 1).
func _kill() -> void:
	var pid := OS.get_process_id()
	if OS.get_name() == "Windows":
		OS.execute("taskkill", ["/F", "/PID", str(pid)])
	OS.kill(pid)


func _report(kind: String, msg: String) -> void:
	var line := "WATCHDOG: %s — %s" % [kind, msg]
	print(line)
	printerr(line)
	if _report_dir != "":
		DirAccess.make_dir_recursive_absolute(_report_dir)
		var f := FileAccess.open(_report_dir.path_join(kind + ".txt"), FileAccess.WRITE)
		if f != null:
			f.store_line(line)
			f.store_line("elapsed: %.1f s" % ((Time.get_ticks_msec() - _start_ms) * 0.001))


func _exit_tree() -> void:
	_stop = true
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
