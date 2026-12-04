## Scene transitions with a loading screen. Scenes load on a background thread
## (ResourceLoader.load_threaded_request) so the window never freezes on big floors.
## Only one floor is ever in memory: change_scene() frees the previous scene.
extends Node

signal scene_changed(scene: Node)

const LOADING_SCREEN := preload("res://scenes/ui/loading_screen.tscn")

var _screen: LoadingScreen
var _path := ""
var _loading := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_screen = LOADING_SCREEN.instantiate()
	add_child(_screen)
	set_process(false)              # only polls while a background load is in flight


func is_loading() -> bool:
	return _loading


## Load `path` in the background, then swap it in. `info` (optional) supplies the title and tip.
func change_scene(path: String, info: FloorData = null) -> void:
	if _loading:
		return
	_loading = true
	get_tree().paused = false
	await _screen.show_for(info)
	var err := ResourceLoader.load_threaded_request(path)
	if err != OK:
		push_error("Cannot load scene %s (error %d)" % [path, err])
		_loading = false
		await _screen.hide_screen()
		return
	_path = path                    # set only after the request, so _process never polls too early
	set_process(true)


func _process(_delta: float) -> void:
	if not _loading or _path == "":
		set_process(false)
		return
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(_path, progress)
	match status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_screen.set_progress(progress[0] if progress.size() > 0 else 0.0)
		ResourceLoader.THREAD_LOAD_LOADED:
			set_process(false)
			_finish(ResourceLoader.load_threaded_get(_path) as PackedScene)
		_:
			set_process(false)
			push_error("Loading %s failed" % _path)
			_loading = false
			_screen.hide_screen()


func _finish(packed: PackedScene) -> void:
	_screen.set_progress(1.0)
	get_tree().change_scene_to_packed(packed)
	# Wait for the new scene's _ready (floors build their terrain there) plus a frame to render.
	await get_tree().process_frame
	await get_tree().process_frame
	_path = ""
	_loading = false
	scene_changed.emit(get_tree().current_scene)
	await _screen.hide_screen()
