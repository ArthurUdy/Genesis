extends RefCounted

# Orthographic front, side and overhead views share one transparent atlas.
const VIEWS = [Basis.IDENTITY, Basis(Vector3.UP,PI/2), Basis(Vector3.RIGHT,PI/2)]
const CORNERS = [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(0,1),Vector2(1,0),Vector2(1,1)]

static func bake(parent, meshes, names, grid, pixels):
	var viewport = SubViewport.new()
	viewport.size = Vector2i.ONE * grid * pixels
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	parent.add_child(viewport)
	var camera = Camera3D.new()
	camera.set_orthogonal(grid,.1,4)
	camera.position = Vector3(grid*.5,-grid*.5,2)
	viewport.add_child(camera)
	camera.force_update_transform()
	var index = 0
	for key in names:
		var bounds = meshes[key].get_aabb()
		var size = bounds.size[bounds.size.max_axis_index()] * 1.1
		for view in VIEWS:
			var model = MeshInstance3D.new()
			model.mesh = meshes[key]
			var basis = view.scaled(Vector3.ONE / size)
			var center = Vector3(index%grid+.5,-floori(float(index)/grid)-.5,0)
			model.transform = Transform3D(basis,center-basis*bounds.get_center())
			viewport.add_child(model)
			model.force_update_transform()
			index += 1
	RenderingServer.force_draw(false)
	var image = viewport.get_texture().get_image()
	viewport.free()
	return image

static func build(parent, meshes, names, digest, pixels):
	if DisplayServer.get_name() == "headless":
		return {}
	names.sort()
	var grid = ceili(sqrt(names.size()*VIEWS.size()))
	var key = (digest + str(names) + str(pixels)).sha256_text()
	var path = "user://foliage-v2-" + key + ".png"
	var image = Image.load_from_file(path) if FileAccess.file_exists(path) else null
	if not image or image.get_size() != Vector2i.ONE*grid*pixels or image.is_invisible():
		image = bake(parent,meshes,names,grid,pixels)
		if not image or image.is_invisible():
			return {}
		var temp = path.get_basename()+"-%d.png" % OS.get_process_id()
		if image.save_png(temp) == OK and DirAccess.rename_absolute(temp,path) != OK:
			DirAccess.remove_absolute(temp)
	image.fix_alpha_edges()
	image.generate_mipmaps()
	var material = ShaderMaterial.new()
	material.shader = preload("res://impostors.gdshader")
	material.set_shader_parameter("atlas",ImageTexture.create_from_image(image))
	var cards = {}
	var index = 0
	for name in names:
		var bounds = meshes[name].get_aabb()
		var size = bounds.size[bounds.size.max_axis_index()] * 1.1
		var surface = SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for view in VIEWS:
			var cell = Vector2(index%grid,floori(float(index)/grid))
			for uv in CORNERS:
				surface.set_uv((cell+uv)/grid)
				surface.set_normal(view.inverse()*Vector3.BACK)
				var offset = Vector3(uv.x-.5,.5-uv.y,0)*size
				surface.add_vertex(bounds.get_center()+view.inverse()*offset)
			index += 1
		surface.set_material(material)
		cards[name] = surface.commit()
	return cards
