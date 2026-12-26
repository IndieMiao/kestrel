extends SceneTree
# KES-C-110: tools/engine_tests.py runs this before running engine tests side by side. Each test
# gets its own user data folder through the environment; this prints where user:// really is.

func _initialize():
    print("USER_DIR_PROBE ", OS.get_user_data_dir())
    quit(0)
