extends RefCounted
## Tests (and lab tools) run as SceneTree scripts. Under one, every save file
## goes to user://test_sandbox/ instead of user:// (path()), so a test, even
## one stopped halfway, can never overwrite the real settings.cfg, save.cfg
## or progress.cfg.
##
## prepare() (Settings, at start-up) makes a fresh sandbox: the real
## settings.cfg is copied in (read only: tests run with this PC's settings),
## unless the environment variable DP_TEST_DEFAULTS is set (then the tests
## start from the defaults). save.cfg and progress.cfg always start empty.

const DIR := "user://test_sandbox/"

static var _prepared := false


## True under a tool script (tests).
static func active() -> bool:
	var loop := Engine.get_main_loop()
	return loop != null and loop.get_script() != null


## Where `real_path` (a user:// file) lives right now.
static func path(real_path: String) -> String:
	return DIR + real_path.get_file() if active() else real_path


## A fresh sandbox (once per run; nothing outside DIR is written).
static func prepare() -> void:
	if _prepared or not active():
		return
	_prepared = true
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in ["settings.cfg", "save.cfg", "progress.cfg", "progress_test.cfg"]:
		if FileAccess.file_exists(DIR + f):
			DirAccess.remove_absolute(DIR + f)
	if OS.get_environment("DP_TEST_DEFAULTS") == "" and FileAccess.file_exists("user://settings.cfg"):
		var bytes := FileAccess.get_file_as_bytes("user://settings.cfg")
		var f := FileAccess.open(DIR + "settings.cfg", FileAccess.WRITE)
		if f:
			f.store_buffer(bytes)
