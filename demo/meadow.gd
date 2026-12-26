extends Node3D

var builder = preload("res://build.gd").new()
var player = CharacterBody3D.new()
var camera = Camera3D.new()
var ui = CanvasLayer.new()
var status = Label.new()
var metrics = Label.new()
var cpu_percent = null
var gpu_percent = null
var flying = false
var world_file = ""
var session = ""
var version = -1
var previous = ""
var objects = {}
var roots = {}
var clock = 0.0
var testing = false
var busy = false
var last_action = ""
var changed = []

func setup_light():
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky = ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("27649b")
	sky.sky_horizon_color = Color("9fcade")
	sky.sky_curve = .23
	sky.sun_angle_max = 6
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d5e4ff")
	env.ambient_light_energy = .39
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = .91
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 2
	env.fog_enabled = true
	env.fog_density = .00095
	env.fog_sky_affect = .28
	env.fog_light_color = Color("cedeea")
	camera.environment = env
	camera.fov = 61
	camera.far = 1400
	var sun = DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-37,36,0)
	sun.light_color = Color("fff0d8")
	sun.light_energy = 1.32
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 105
	sun.shadow_blur = 1.5

func home():
	flying = false
	player.position = Vector3(0,.08,19)
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	camera.position = Vector3(0,1.64,0)
	camera.rotation = Vector3(.106,0,0)

func setup_ui():
	add_child(ui)
	ui.add_child(status)
	var font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Segoe UI"])
	status.add_theme_font_override("font",font)
	ui.add_child(metrics)
	var mono = SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas","Courier New"])
	metrics.add_theme_font_override("font",mono)
	metrics.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	metrics.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	metrics.offset_right = -22
	metrics.offset_top = 22
	metrics.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	metrics.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var style = StyleBoxFlat.new()
	style.bg_color = Color(.025,.075,.075,.8)
	style.set_content_margin_all(12)
	style.set_corner_radius_all(6)
	for label in [status,metrics]:
		label.add_theme_stylebox_override("normal",style)
		label.add_theme_font_size_override("font_size",17)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	metrics.custom_minimum_size = Vector2(0,status.get_line_height()+24)
	update_metrics()
	get_viewport().size_changed.connect(layout_ui)
	var timer = Timer.new()
	timer.wait_time = 1.0
	timer.timeout.connect(update_metrics)
	ui.add_child(timer)
	timer.start()

func layout_ui():
	var width = get_viewport().get_visible_rect().size.x
	status.position = Vector2(22,22)
	if status.get_minimum_size().x + metrics.get_minimum_size().x + 66 > width:
		status.position.y = metrics.position.y + metrics.size.y + 10

func percent(value):
	return "  --" if value == null else "%3d%%" % value

func update_metrics():
	cpu_percent = null
	gpu_percent = null
	var path = session.path_join("performance.json")
	if FileAccess.file_exists(path):
		var sample = JSON.parse_string(FileAccess.get_file_as_string(path))
		if sample is Dictionary and sample.get("pid") == OS.get_process_id() and abs(Time.get_unix_time_from_system()-sample.get("timestamp",0)) < 4:
			cpu_percent = sample.get("cpu")
			gpu_percent = sample.get("gpu")
	metrics.text = "FPS %3d   CPU %s   GPU %s" % [Engine.get_frames_per_second(),percent(cpu_percent),percent(gpu_percent)]

func update_label():
	var mode = "飞行 Q/E 升降" if flying else "步行"
	status.text = "Genesis   ·   v%d   |   %s     WASD 移动    左键环视    Shift 加速    F 切换    R 复位    Esc 释放" % [version,mode]
	layout_ui()

func write_json(file, data):
	var path = session.path_join(file)
	var f = FileAccess.open(path+".tmp",FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	# Windows readers can briefly hold the destination without delete sharing.
	for attempt in 20:
		if DirAccess.rename_absolute(path+".tmp",path) == OK:
			return
		OS.delay_msec(10)
	push_error("回执写入失败 " + path)

func report():
	var ids = {}
	for key in roots:
		ids[key] = str(roots[key].get_instance_id())
	var pos = player.position
	var info = {"version":version,"nodes":ids,"changed":changed,"bench":builder.bench_info,
		"meadow":builder.meadow.stats if builder.meadow else {},
		"grass":builder.grass_used,"trees":builder.tree_info,"device":RenderingServer.get_video_adapter_name(),
		"fps":Engine.get_frames_per_second(),"cpu_percent":cpu_percent,"gpu_percent":gpu_percent,
		"player":[pos.x,pos.y,pos.z],"camera":str(camera.global_transform),
		"size":str(get_viewport().get_visible_rect().size),"pid":OS.get_process_id()}
	return info

func refresh():
	var raw = FileAccess.get_file_as_string(world_file)
	if raw == previous:
		return
	var cut = raw.rfind(',\n  "integrity": "')
	var data = JSON.parse_string(raw)
	if cut < 0 or not data is Dictionary or data.get("schema_version") != 1 or (raw.left(cut)+"\n}").sha256_text() != data.get("integrity"):
		status.text = "读取失败，保留上次场景 v%d" % version
		return
	previous = raw
	var next = data.state.objects
	changed = []
	for key in roots.keys():
		if not next.has(key) or not is_same_object(objects[key],next[key]):
			if objects[key].type == "bench":
				builder.bench_info = {}
			roots[key].free()
			roots.erase(key)
			changed.append(key)
	for key in next:
		if not roots.has(key):
			roots[key] = builder.build(next[key])
			if not changed.has(key):
				changed.append(key)
	objects = next
	if not changed.is_empty():
		builder.clear_build_sites(objects)
	version = int(data.version)
	update_label()
	write_json("receipt.json",report())
	print("APPLIED ",version," ",changed)

func is_same_object(a,b):
	return JSON.stringify(a) == JSON.stringify(b)

func _ready():
	var args = OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("请从 genesis.cmd play 启动")
		get_tree().quit(2)
		return
	world_file = args[0]
	builder.asset_root = args[1]
	session = args[2]
	testing = args.has("test")
	get_window().title = "Genesis  /  " + world_file.get_base_dir().get_file()
	add_child(builder)
	add_child(player)
	player.add_child(camera)
	var shape = CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .31
	shape.shape.height = 1.79
	shape.position.y = .9
	player.add_child(shape)
	player.floor_snap_length = .25
	setup_light()
	setup_ui()
	home()
	refresh()
	if version < 0:
		get_tree().quit(3)
		return
	if not testing and FileAccess.file_exists(session.path_join("view.json")):
		var view = JSON.parse_string(FileAccess.get_file_as_string(session.path_join("view.json")))
		if view is Dictionary and view.get("version") == version:
			player.position = Vector3(view.x,view.y,view.z)
			player.rotation.y = view.yaw
			camera.rotation.x = view.pitch
			flying = view.fly
			update_label()

func _exit_tree():
	if not session.is_empty() and not testing and version >= 0:
		var p = player.position
		write_json("view.json",{"version":version,"x":p.x,"y":p.y,"z":p.z,"yaw":player.rotation.y,"pitch":camera.rotation.x,"fly":flying})

func _input(event):
	if testing:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotation.y -= event.relative.x*.0025
		camera.rotation.x = clamp(camera.rotation.x-event.relative.y*.0025,-1.53,1.53)
	if event is InputEventKey and event.pressed and not event.echo:
		handle_key(event.keycode)

func handle_key(key):
	match key:
		KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		KEY_R: home()
		KEY_F:
			flying = not flying
			player.velocity = Vector3.ZERO
	update_label()

func _physics_process(delta):
	if testing:
		return
	var dir = Vector3.ZERO
	for pair in [[KEY_W,Vector3.FORWARD],[KEY_S,Vector3.BACK],[KEY_A,Vector3.LEFT],[KEY_D,Vector3.RIGHT]]:
		if Input.is_physical_key_pressed(pair[0]):
			dir += pair[1]
	var lift = int(Input.is_key_pressed(KEY_E))-int(Input.is_key_pressed(KEY_Q))
	travel(dir,lift,Input.is_key_pressed(KEY_SHIFT),delta)

func travel(dir,lift,fast,delta):
	var speed = 8.2 if fast else 3.6
	if flying:
		dir = camera.global_basis*dir
		dir.y += lift
		player.position += dir.normalized()*delta*speed*2.5
		player.position.y = clamp(player.position.y,.02,190)
	else:
		walk(player.basis*dir.normalized()*speed,delta)
	player.position.x = clamp(player.position.x,-499,499)
	player.position.z = clamp(player.position.z,-499,499)
	if player.position.y < -2:
		home()

func walk(motion,delta):
	player.velocity.x = motion.x
	player.velocity.z = motion.z
	player.velocity.y = -1 if player.is_on_floor() else player.velocity.y-18*delta
	player.move_and_slide()

func physical_checks():
	var start = player.transform
	var checks = {}
	handle_key(KEY_F)
	for tick in 60:
		travel(Vector3.ZERO,1,true,1.0/60)
	checks["flight_height"] = player.position.y
	handle_key(KEY_R)
	checks["reset"] = not flying and player.position.is_equal_approx(start.origin)
	for key in ["entry","wall","bench"]:
		var x = {"entry":0,"wall":1.57,"bench":2.8}[key]
		player.position = Vector3(x,.09,7.8)
		player.velocity = Vector3.ZERO
		for tick in 115:
			await get_tree().physics_frame
			walk(Vector3.FORWARD*3.6,1.0/60)
		checks[key] = [player.position.x,player.position.y,player.position.z,player.is_on_floor()]
	player.transform = start
	player.velocity = Vector3.ZERO
	return checks

func command(action):
	busy = true
	last_action = action.id
	var result = {}
	if action.mode == "close":
		get_tree().quit()
		return
	if testing and action.mode == "physics":
		result["checks"] = await physical_checks()
	if action.mode == "capture":
		var original = camera.transform
		var views = {
			"front":[Vector3(6.8,5.15,18.1),Vector3(0,3.45,1.6)],
			"inside":[Vector3(-2.7,1.81,-2.68),Vector3(.85,1.48,4.6)],
			"overview":[Vector3(22,24,37),Vector3(3,0,6)],
			"bench":[Vector3(1.15,1.43,7.65),Vector3(2.44,.84,4.88)],
			"garden":[Vector3(-.78,.65,10.17),Vector3(-4.12,.43,7.9)],
			"plain":[Vector3(0,14,25),Vector3(0,3,-32)]}
		if action.view in views:
			var pair = views[action.view]
			camera.global_position = pair[0]
			camera.look_at(pair[1])
		ui.visible = action.view == "hud"
		for i in 12:
			await RenderingServer.frame_post_draw
		var image = get_viewport().get_texture().get_image()
		var path = session.path_join(action.id+".png")
		if image.save_png(path) == OK:
			result["screenshot"] = path
		camera.transform = original
		ui.visible = true
	result.merge(report())
	result["id"] = action.id
	write_json("response.json",result)
	busy = false

func _process(delta):
	clock += delta
	if clock < .2 or busy:
		return
	clock = 0
	refresh()
	var path = session.path_join("command.json")
	if FileAccess.file_exists(path):
		var action = JSON.parse_string(FileAccess.get_file_as_string(path))
		if action is Dictionary and action.id != last_action and action.id.is_valid_identifier():
			command(action)
