extends Node3D

var builder = preload("res://build.gd").new()
var player = CharacterBody3D.new()
var camera = Camera3D.new()
var ui = CanvasLayer.new()
var status = Label.new()
var metrics = Label.new()
var daylight = preload("res://daylight.gd").new()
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
var graphics = "balanced"
var graphics_warning = ""
var loading = true
var screen
var load_ms = 0

func setup_graphics(args):
	if DisplayServer.get_name() == "headless":
		return
	Engine.max_fps = 60
	if not testing:
		get_window().focus_exited.connect(func(): Engine.max_fps = 60 if loading else 15)
		get_window().focus_entered.connect(func(): Engine.max_fps = 60)
	if not args.has("dlss") and not args.has("dlss-fg") and not args.has("rtx"):
		return
	# Only the optional RTX build exposes these enums and the Streamline singleton.
	var sl = Engine.get_singleton("Streamline") if Engine.has_singleton("Streamline") else null
	if not sl:
		graphics_warning = "当前引擎缺少 Streamline，使用原生分辨率。可运行 init.cmd --rtx 安装 RTX 引擎"
		return
	if not sl.get_capability(ClassDB.class_get_integer_constant("Streamline","STREAMLINE_CAPABILITY_DLSS")):
		graphics_warning = "DLSS 不可用，使用原生分辨率"
		return
	var viewport = get_viewport()
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.scaling_3d_mode = ClassDB.class_get_integer_constant("Viewport","SCALING_3D_MODE_DLSS")
	viewport.scaling_3d_scale = 2.0/3.0
	graphics = "dlss"
	if not args.has("rtx"):
		viewport.set("use_pathtracing",false)
		if args.has("dlss-fg"):
			setup_frame_generation(sl,viewport)
		return
	var device = RenderingServer.get_rendering_device()
	var rt = ClassDB.class_get_integer_constant("RenderingDevice","SUPPORTS_RAYTRACING_PIPELINE")
	var rr = ClassDB.class_get_integer_constant("Streamline","STREAMLINE_CAPABILITY_DLSS_RR")
	if not device.has_feature(rt) or not sl.get_capability(rr):
		graphics_warning = "路径追踪或 DLSS 光线重建不可用，仅启用 DLSS 超分"
		return
	viewport.scaling_3d_scale = .5
	camera.environment.set("pathtracing_max_bounces",1)
	camera.environment.set("pathtracing_denoiser",ClassDB.class_get_integer_constant("RenderingServer","PT_DENOISER_DLSS_RAY_RECONSTRUCTION"))
	camera.environment.set("pathtracing_enabled",true)
	graphics = "rtx"

func setup_frame_generation(sl,viewport):
	var fg = ClassDB.class_get_integer_constant("Streamline","STREAMLINE_CAPABILITY_DLSS_G")
	var reflex = ClassDB.class_get_integer_constant("Streamline","STREAMLINE_CAPABILITY_REFLEX")
	if not sl.get_capability(fg) or not sl.get_capability(reflex):
		graphics_warning = "DLSS 帧生成或 Reflex 不可用，仅启用 DLSS 超分"
		return
	sl.set_parameter(ClassDB.class_get_integer_constant("Streamline","STREAMLINE_PARAM_REFLEX_MODE"),1)
	viewport.set("frame_generation",true)
	if not viewport.get("frame_generation"):
		graphics_warning = "无法启用 DLSS 帧生成，仅启用 DLSS 超分"
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	graphics = "dlss-fg"

func setup_light():
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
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
	add_child(daylight)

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
	daylight.setup(camera.environment,ui,mono,style)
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
		status.position.y = daylight.dial.position.y + daylight.dial.size.y + 10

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
	var prefix = {"balanced":"","dlss":"DLSS   ","dlss-fg":"DLSS FG   Render ","rtx":"RTX + DLSS   "}[graphics]
	metrics.text = prefix + "FPS %3d   CPU %s   GPU %s" % [Engine.get_frames_per_second(),percent(cpu_percent),percent(gpu_percent)]

func update_label():
	var mode = "飞行 Q/E 升降" if flying else "步行"
	status.text = "Genesis   ·   v%d   |   %s     WASD 移动    左键环视    Shift 加速    F 切换    R 复位    T 时间    Esc 释放" % [version,mode]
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
		"fps":Engine.get_frames_per_second(),"fps_limit":Engine.max_fps,"cpu_percent":cpu_percent,"gpu_percent":gpu_percent,
		"player":[pos.x,pos.y,pos.z],"camera":str(camera.global_transform),
		"size":str(get_viewport().get_visible_rect().size),"pid":OS.get_process_id()}
	info.graphics = graphics
	info.frame_generation = get_viewport().get("frame_generation") == true
	info.pathtracing = camera.environment.get("pathtracing_enabled") == true
	info.merge(daylight.report())
	info.model_cache = builder.cache.outcomes
	info.load_ms = load_ms
	info.scale_3d = get_viewport().scaling_3d_scale
	if graphics == "rtx":
		var tlas = ClassDB.class_get_integer_constant("Viewport","RENDER_INFO_RT_TLAS_INSTANCES")
		info.rt_instances = get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,tlas)
	if graphics_warning:
		info.warning = graphics_warning
	return info

func preload_models(next):
	var packs = {}
	for obj in next.values():
		for field in ["meadow_asset","tree_asset","asset"]:
			if obj.has(field):
				packs[obj[field].path] = obj[field].sha256
	var done = 0
	for path in packs:
		screen.update_stage(5+floori(60.0*done/packs.size()))
		var job = WorkerThreadPool.add_task(builder.cache.prepare.bind(builder.asset_root.path_join(path),packs[path]))
		while not WorkerThreadPool.is_task_completed(job):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(job)
		done += 1
	screen.update_stage(65)
	await get_tree().process_frame

func restore_view(saved_version):
	if testing or not FileAccess.file_exists(session.path_join("view.json")):
		return
	var view = JSON.parse_string(FileAccess.get_file_as_string(session.path_join("view.json")))
	if view is Dictionary and view.get("version") == saved_version:
		player.position = Vector3(view.x,view.y,view.z)
		player.rotation.y = view.yaw
		camera.rotation.x = view.pitch
		flying = view.fly
		daylight.set_minutes(view.get("minutes",daylight.minutes))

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
	if loading:
		restore_view(int(data.version))
		if screen:
			await preload_models(next)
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
	var rebuild_ground = changed.any(func(id): return affects_ground(objects.get(id),next.get(id)))
	objects = next
	if loading and screen:
		screen.update_stage(76)
		await get_tree().process_frame
	if rebuild_ground:
		builder.clear_build_sites(objects)
	version = int(data.version)
	update_label()
	if not loading:
		acknowledge()

func acknowledge():
	write_json("receipt.json",report())
	print("APPLIED ",version," ",changed)

func is_same_object(a,b):
	return JSON.stringify(a) == JSON.stringify(b)

func affects_ground(before,after):
	if not before or not after or before.type != "house" or after.type != "house":
		return true
	# Roof and floor edits leave the planting footprint and forest exclusions intact.
	return before.position != after.position or before.facing != after.facing or before.balcony != after.balcony

func _ready():
	var started = Time.get_ticks_msec()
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
	setup_graphics(args)
	setup_ui()
	home()
	if DisplayServer.get_name() != "headless":
		screen = preload("res://loading.gd").new()
		ui.add_child(screen)
		await RenderingServer.frame_post_draw
	await refresh()
	if version < 0:
		get_tree().quit(3)
		return
	if screen:
		await finish_loading()
	loading = false
	load_ms = Time.get_ticks_msec()-started
	acknowledge()

func finish_loading():
	var meadow = builder.meadow
	if meadow:
		var total = meadow.field_pending.size()
		while not meadow.field_pending.is_empty():
			screen.update_stage(80+floori(15.0*(total-meadow.field_pending.size())/total))
			# Fill the initial field under the overlay, then return to the walking budget.
			var start = Time.get_ticks_msec()
			while not meadow.field_pending.is_empty() and Time.get_ticks_msec()-start < 12:
				meadow.grow_field(meadow.field_pending.pop_back())
			await get_tree().process_frame
	for i in 6:
		screen.update_stage(95+i)
		await RenderingServer.frame_post_draw
	var fade = create_tween()
	fade.tween_property(screen,"modulate:a",0.0,.22)
	await fade.finished
	screen.queue_free()
	if not testing and not get_window().has_focus():
		Engine.max_fps = 15

func _exit_tree():
	if not loading and not testing and version >= 0:
		var p = player.position
		write_json("view.json",{"version":version,"x":p.x,"y":p.y,"z":p.z,"yaw":player.rotation.y,
			"pitch":camera.rotation.x,"fly":flying,"minutes":daylight.minutes})
		var path = session.path_join("receipt.json")
		if FileAccess.file_exists(path):
			var receipt = JSON.parse_string(FileAccess.get_file_as_string(path))
			if receipt is Dictionary and receipt.get("pid") == OS.get_process_id():
				DirAccess.remove_absolute(path)

func _unhandled_input(event):
	if testing or loading:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		daylight.panel.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotation.y -= event.relative.x*.0025
		camera.rotation.x = clamp(camera.rotation.x-event.relative.y*.0025,-1.53,1.53)
	if event is InputEventKey and event.pressed and not event.echo:
		handle_key(event.keycode)

func handle_key(key):
	match key:
		KEY_ESCAPE:
			daylight.panel.hide()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		KEY_T: daylight.toggle()
		KEY_R: home()
		KEY_F:
			flying = not flying
			player.velocity = Vector3.ZERO
	update_label()

func _physics_process(delta):
	if testing or loading:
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
	if action.mode == "time":
		daylight.set_minutes(action.minutes)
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
	if loading:
		return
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
