extends DirectionalLight3D

var sky_material = ShaderMaterial.new()
var environment
var minutes = 608
var dial = Button.new()
var panel = PanelContainer.new()
var slider = HSlider.new()
var sun_direction = Vector3.ZERO

func setup(env, ui, font, style):
	environment = env
	sky_material.shader = preload("res://sky.gdshader")
	env.sky.sky_material = sky_material
	shadow_enabled = true
	directional_shadow_max_distance = 105
	shadow_blur = 1.5
	ui.add_child(dial)
	dial.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	dial.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	dial.offset_right = -22
	dial.offset_top = 80
	dial.add_theme_font_override("font",font)
	dial.add_theme_font_size_override("font_size",21)
	for state in ["normal","hover","pressed"]:
		dial.add_theme_stylebox_override(state,style)
	dial.add_theme_color_override("font_hover_color",Color("ffda90"))
	dial.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	dial.tooltip_text = "调整时间 (T)"
	dial.pressed.connect(toggle)
	ui.add_child(panel)
	panel.add_theme_stylebox_override("panel",style)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -22
	panel.offset_top = 138
	panel.visible = false
	var layout = VBoxContainer.new()
	panel.add_child(layout)
	layout.add_child(slider)
	slider.custom_minimum_size = Vector2(292,32)
	slider.max_value = 1439
	slider.step = 1
	slider.value_changed.connect(set_minutes)
	var row = HBoxContainer.new()
	layout.add_child(row)
	for hour in [0,6,12,18]:
		var button = Button.new()
		button.text = "%02d:00" % hour
		button.flat = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(set_minutes.bind(hour*60))
		row.add_child(button)
	set_minutes(minutes)

func toggle():
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.visible = not panel.visible
	if panel.visible:
		slider.grab_focus()

func set_minutes(value):
	minutes = clampi(int(value),0,1439)
	dial.text = "%02d:%02d" % [floori(minutes/60.0),minutes%60]
	slider.set_value_no_signal(minutes)
	# Local +X is east and +Z is south. Tilt the orbit towards the south at noon.
	var phase = TAU*(minutes/1440.0-.25)
	sun_direction = Vector3(cos(phase),sin(phase)*.68,sin(phase)*sqrt(1.-.68*.68))
	sky_material.set_shader_parameter("sun_direction",sun_direction)
	var altitude = sun_direction.y
	var day = smoothstep(-.17,.23,altitude)
	var gold = 1.-smoothstep(.025,.36,absf(altitude))
	var moonlit = altitude < 0
	var direction = -sun_direction if moonlit else sun_direction
	basis = Basis.looking_at(-direction,Vector3.UP)
	light_color = Color("a4c3ff") if moonlit else Color("fff0d8").lerp(Color("ff9c51"),gold)
	light_energy = (.24 if moonlit else 1.32)*smoothstep(0,.22,absf(altitude))
	environment.ambient_light_color = Color("7995d4").lerp(Color("d5e4ff"),day)
	environment.ambient_light_energy = lerpf(.12,.39,day)
	var haze = Color("354d78").lerp(Color("cedeea"),day)
	environment.fog_light_color = haze.lerp(Color("ffb580"),gold*.54)
	environment.fog_light_energy = lerpf(.24,1.,day)

func report():
	return {"time":dial.text,"sun":[sun_direction.x,sun_direction.y,sun_direction.z],
		"moon":[-sun_direction.x,-sun_direction.y,-sun_direction.z]}
