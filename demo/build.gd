extends Node3D

const WOOD = "995332"
const PLASTER = "f4ebd7"
const STEEL = "293439"
const PALE = "e4d6b8"
const ANGLE = {"south":0.0, "north":PI, "east":PI/2, "west":-PI/2}
var palette = {}
var blocks = {}
var asset_root = ""
var cache = preload("res://model_cache.gd").new()
var bench_info = {}
var grass_used = false
var rng = RandomNumberGenerator.new()
var forest = []
var woodland
var meadow
var tree_meshes = {}
var tree_cards = {}
const FOREST_SHAPES = ["fir_sapling_medium_a","fir_sapling_medium_b","fir_sapling_medium_c"]
const Impostors = preload("res://impostors.gd")
var tree_digest = ""
var tree_info = {}

func load_trees(asset):
	if tree_digest == asset.sha256:
		return true
	var meshes = load_pack("models/trees.glb",asset)
	if not meshes.has_all(FOREST_SHAPES):
		return false
	tree_meshes = meshes
	tree_digest = asset.sha256
	tree_cards = Impostors.build(self,meshes,FOREST_SHAPES.duplicate(),tree_digest,384)
	return true

func load_pack(relative,asset):
	var library = cache.instance(asset_root.path_join(relative),asset.sha256)
	if not library:
		return {}
	var meshes = {}
	for model in library.find_children("*","MeshInstance3D",true,false):
		var mesh = model.mesh
		for i in mesh.get_surface_count():
			var mat = mesh.surface_get_material(i)
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				mat.alpha_scissor_threshold = .22 if relative == "models/meadow.glb" else .27
				mat.backlight_enabled = true
				mat.backlight = Color(.18,.23,.09)
		meshes[str(model.name)] = mesh
	library.free()
	return meshes

func batch_instances(parent, mesh, transforms):
	var batch = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for j in batch.instance_count:
		batch.set_instance_transform(j,transforms[j])
	var instance = MultiMeshInstance3D.new()
	instance.multimesh = batch
	parent.add_child(instance)
	return instance

func batch_lod(parent, mesh, card, transforms, distance):
	var detail = batch_instances(parent,mesh,transforms)
	if card:
		var proxy = batch_instances(parent,card,transforms)
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		proxy.visibility_range_begin = distance
		proxy.visibility_range_begin_margin = 2
		# The full mesh draws only while its distant replacement is too close.
		detail.visibility_parent = detail.get_path_to(proxy)
	return detail

func natural_grove(positions):
	# Group by spatial cell as well as shape for frustum culling.
	var cells = {}
	for p in positions:
		var shape = posmod(roundi(p.x*13+p.z*31),FOREST_SHAPES.size())
		var cell = Vector3i(floori(p.x/64),shape,floori(p.z/64))
		if not cells.has(cell):
			cells[cell] = []
		var scale_factor = p.y/tree_meshes[FOREST_SHAPES[shape]].get_aabb().size.y
		var rotation = Basis(Vector3.UP,p.x+p.z).scaled(Vector3.ONE*scale_factor)
		cells[cell].append(Transform3D(rotation,Vector3(p.x,0,p.z)))
	for cell in cells:
		var key = FOREST_SHAPES[cell.y]
		batch_lod(woodland,tree_meshes[key],tree_cards.get(key),cells[cell],135)

func paint(color):
	if not palette.has(color):
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(color)
		m.roughness = 0.46 if color in [STEEL, WOOD] else 0.84
		palette[color] = m
	return palette[color]

func mesh_at(parent, mesh, pos, color):
	var ob = MeshInstance3D.new()
	ob.mesh = mesh
	ob.material_override = paint(color)
	parent.add_child(ob)
	ob.position = pos
	return ob

func solid(parent, pos, size):
	var body = StaticBody3D.new()
	var collision = CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	body.add_child(collision)
	parent.add_child(body)
	body.position = pos
	return body

func box(parent, pos, size, color, collide=false):
	if not blocks.has(size):
		var mesh = BoxMesh.new()
		mesh.size = size
		blocks[size] = mesh
	if collide:
		solid(parent, pos, size)
	return mesh_at(parent, blocks[size], pos, color)

func cylinder(parent, pos, radius, top, height, color):
	var mesh = CylinderMesh.new()
	mesh.radial_segments = 11
	mesh.height = height
	mesh.bottom_radius = radius
	mesh.top_radius = top
	return mesh_at(parent,mesh,pos,color)

func grove(parent, positions):
	var layers = [[],[],[],[],[]]
	for p in positions:
		var h = p.y
		var r = h * .21
		for i in 5:
			var scale3 = Vector3(.024*h,.68*h,.024*h) if i == 0 else Vector3(r,.48*h,r)*(1.0-.13*(i-1))
			var center = h*(.34 if i == 0 else .28+.14*i)
			layers[i].append(Transform3D(Basis.from_scale(scale3),Vector3(p.x,center,p.z)))
	for i in 5:
		var mesh = CylinderMesh.new()
		mesh.radial_segments = 10
		mesh.bottom_radius = 1
		mesh.top_radius = .72 if i == 0 else .035
		mesh.height = 1
		mesh.material = paint(["604832","204839","29563e","376749","4b7852"][i])
		batch_instances(parent,mesh,layers[i])

func clear_build_sites(objects):
	var positions = []
	var models = {}
	var loaded = 0
	var expected = 0
	for road_data in objects.values():
		if road_data.has("tree_asset"):
			expected += road_data.tree_positions.size()
			for tree in get_node(road_data.id).get_meta("models",[]):
				models[tree] = true
				loaded += 1
	for p in forest:
		var hidden = false
		for o in objects.values():
			if o.type == "plain":
				continue
			var local = Vector3(p.x-o.position[0],0,p.z-o.position[2]).rotated(Vector3.UP,-ANGLE[o.facing])
			var margin = 7 if o.type == "house" else (13 if o.has("tree_asset") else 4)
			if abs(local.x) < o.size[0]/2+margin and abs(local.z) < o.size[2]/2+margin:
				hidden = true
				break
		if not hidden:
			positions.append(p)
	for child in woodland.get_children():
		child.free()
	if loaded:
		natural_grove(positions)
	else:
		grove(woodland,positions)
	tree_info = {"requested":expected,"loaded":loaded,"models":models.size(),
		"woodland":positions.size() if loaded else 0,"impostors":tree_cards.size() if loaded else 0}
	if meadow:
		meadow.populate(objects)

func ridge(parent):
	var noise = FastNoiseLite.new()
	noise.seed = 145
	noise.frequency = .006
	noise.fractal_octaves = 5
	var terrain = SurfaceTool.new()
	terrain.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last = []
	for ring in 27:
		var row = []
		for i in 384:
			var angle = TAU*i/384
			var p = Vector3(cos(angle),0,sin(angle))*(510+ring*15)
			var strength = sin(PI*ring/26.0)
			p.y = -6+strength*(145+noise.get_noise_2d(p.x,p.z)*162)
			row.append(p)
		if ring > 0:
			for i in row.size():
				var j = (i+1)%row.size()
				for p in [last[i],row[i],row[j],last[i],row[j],last[j]]:
					var snow = smoothstep(153,182,p.y+12*sin(p.x*.19))
					terrain.set_color(Color("465f58").lerp(Color("839397"),p.y/200).lerp(Color("edf4fa"),snow))
					terrain.add_vertex(p)
		last = row
	terrain.generate_normals()
	var mountain = mesh_at(parent,terrain.commit(),Vector3.ZERO,"ffffff")
	mountain.material_override.vertex_color_use_as_albedo = true
	mountain.material_override.vertex_color_is_srgb = true

func avenue_tree(parent,p,h):
	cylinder(parent,p+Vector3.UP*h*.31,.19,.103,h*.62,"68503b")
	solid(parent,p+Vector3.UP*1.7,Vector3(.34,3.4,.34))
	for i in 6:
		var a = i*2.4+p.x*.1
		var crown = SphereMesh.new()
		crown.radial_segments = 10
		crown.rings = 5
		crown.radius = 1.04 if i else 1.24
		crown.height = 2.68 if i else 3.2
		var offset = Vector3(cos(a)*.69,h*(.64+.07*sin(a)),sin(a)*.69)
		if i == 0:
			offset = Vector3.UP*h*.79
		var leaf = mesh_at(parent,crown,p+offset,["648040","497039","537d3d","648843","426b36","50783a"][i])
		leaf.rotation.z = .3*cos(a)

func landscape(parent, land):
	forest.clear()
	woodland = Node3D.new()
	meadow = null
	grass_used = false
	rng.seed = int(land.seed)
	var ground = box(parent,Vector3(0,-.1,0),Vector3(1000,.2,1000),"90a85e",true)
	if land.has("meadow_asset"):
		var meshes = load_pack("models/meadow.glb",land.meadow_asset)
		if not meshes.is_empty():
			meadow = preload("res://vegetation.gd").new()
			parent.add_child(meadow)
			meadow.setup(self,ground,meshes,land.seed,land.meadow_asset.sha256)
			grass_used = true
	if not grass_used:
		base_grass(ground)
	ridge(parent)
	for i in 1150:
		var a = rng.randf()*TAU
		var p = Vector3(cos(a),0,sin(a))*rng.randf_range(52,430)
		if abs(p.z) > 28 and abs(p.x) > 8:
			p.y = rng.randf_range(5,17)
			forest.append(p)
	parent.add_child(woodland)

func base_grass(ground):
	var mat = ground.material_override
	var path = asset_root.path_join("textures/aerial_grass_rock.jpg")
	if FileAccess.file_exists(path):
		var image = Image.load_from_file(path)
		if image:
			image.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(image)
			mat.albedo_color = Color("c7e9b3")
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			grass_used = true
	if not grass_used:
		var noise = NoiseTexture2D.new()
		noise.noise = FastNoiseLite.new()
		noise.seamless = true
		noise.color_ramp = Gradient.new()
		noise.color_ramp.colors = PackedColorArray([Color("819651"),Color("e9dfa0")])
		mat.albedo_texture = noise
	mat.uv1_scale = Vector3(140,140,140)

func pane(frame, x, y, w):
	var glass = paint("6a99a7")
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(.31,.53,.60,.40)
	glass.roughness = .12
	var window = box(frame,Vector3(x,y,0),Vector3(w,1.72,.035),"6a99a7")
	window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for side in [-1,1]:
		box(frame,Vector3(x+side*w/2,y,0),Vector3(.095,1.87,.24),STEEL)
		box(frame,Vector3(x,y+side*.89,0),Vector3(w+.12,.09,.24),STEEL)
	box(frame,Vector3(x,y,0),Vector3(.053,1.76,.1),STEEL)
	box(frame,Vector3(x,y+.4,0),Vector3(w,.05,.1),STEEL)
	box(frame,Vector3(x,y-.97,.06),Vector3(w+.31,.09,.39),WOOD)

func wall(root, y, side, width, door):
	var frame = Node3D.new()
	root.add_child(frame)
	frame.rotation.y = side*PI/2
	frame.position = frame.basis*Vector3(0,y,3.9 if side%2 == 0 else 4.9)
	var center = width*.303
	var half = 1.04
	var end = width/2
	for s in [-1,1]:
		var edge = end-center-half
		box(frame,Vector3(s*(end-edge/2),1.55,0),Vector3(edge,3.1,.2),PLASTER)
		box(frame,Vector3(s*center,.345,0),Vector3(half*2,.69,.2),PLASTER)
		box(frame,Vector3(s*center,2.765,0),Vector3(half*2,.67,.2),PLASTER)
		pane(frame,s*center,1.56,half*2)
	var middle = center-half
	if door:
		for s in [-1,1]:
			box(frame,Vector3(s*(middle+.85)/2,1.55,0),Vector3(middle-.85,3.1,.2),PLASTER)
			box(frame,Vector3(s*.84,1.2,0),Vector3(.115,2.4,.29),WOOD)
			solid(frame,Vector3(s*(end+.79)/2,1.55,0),Vector3(end-.79,3.1,.2))
		box(frame,Vector3(0,2.75,0),Vector3(1.7,.7,.2),PLASTER,true)
		box(frame,Vector3(0,2.4,0),Vector3(1.79,.12,.29),WOOD)
		box(frame,Vector3(-.79,1.18,-.89),Vector3(.075,2.36,1.58),WOOD,true)
		box(frame,Vector3(-.73,1.09,-1.52),Vector3(.09,.06,.18),"e1b477")
		for s in [-1,1]:
			box(frame,Vector3(1.25*s,1.85,.19),Vector3(.17,.35,.15),STEEL)
			box(frame,Vector3(1.25*s,1.85,.205),Vector3(.18,.22,.17),"ffdc99")
	else:
		box(frame,Vector3(0,1.55,0),Vector3(middle*2,3.1,.2),PLASTER)
		solid(frame,Vector3(0,1.55,0),Vector3(width,3.1,.2))

func balcony(root, depth):
	var z = 4 + depth
	box(root,Vector3(0,3.19,4+depth/2),Vector3(8.8,.16,depth),WOOD,true)
	box(root,Vector3(0,3.17,z),Vector3(8.9,.18,.09),STEEL)
	for j in 33:
		box(root,Vector3(-4.32+j*.27,3.79,z-.06),Vector3(.034,1.06,.034),STEEL)
	box(root,Vector3(0,4.32,z-.06),Vector3(8.75,.085,.09),STEEL)
	solid(root,Vector3(0,3.79,z-.06),Vector3(8.75,1.1,.09))
	for s in [-1,1]:
		var x = s*4.32
		box(root,Vector3(x,4.32,4+depth/2),Vector3(.09,.085,depth),STEEL)
		solid(root,Vector3(x,3.79,4+depth/2),Vector3(.09,1.1,depth))
		for j in range(1,ceil(depth/.27)):
			box(root,Vector3(x,3.79,4+j*.27),Vector3(.034,1.06,.034),STEEL)
		box(root,Vector3(x,1.56,z-.095),Vector3(.15,3.12,.15),WOOD,true)
		box(root,Vector3(x,.17,z-.095),Vector3(.27,.34,.27),"938579")

func house(root, o):
	var n = int(o.floors)
	for level in n:
		var y = .17+level*3.1
		box(root,Vector3(0,y-.085,0),Vector3(10,.17,8),"af764a",true)
		for i in 4:
			wall(root,y,i,10.0 if i%2 == 0 else 7.6,i == 0 and (level == 0 or (level == 1 and o.balcony > 0)))
		for s in [-1,1]:
			for t in [-1,1]:
				box(root,Vector3(4.94*s,y+1.55,3.94*t),Vector3(.19,3.1,.19),WOOD)
		box(root,Vector3(0,y+3.04,0),Vector3(10.24,.13,8.24),WOOD)
		if level == 0:
			for j in range(-12,13):
				box(root,Vector3(j*.38,.171,0),Vector3(.009,.003,7.8),"7d5036")
			var lamp = OmniLight3D.new()
			root.add_child(lamp)
			lamp.position = Vector3(0,2.65,0)
			lamp.omni_range = 6.8
			lamp.light_energy = 1.8
			lamp.light_color = Color("ffdfb3")
			cylinder(root,Vector3(0,2.96,0),.32,.16,.24,STEEL)
			cylinder(root,Vector3(0,2.834,0),.27,.27,.02,"fff1cf")
	box(root,Vector3(0,.08,4.4),Vector3(2.5,.16,.8),PALE)
	box(root,Vector3(0,.04,5),Vector3(2.7,.08,.4),"b7a488")
	var ramp = solid(root,Vector3(0,.057,4.6),Vector3(2.5,.06,1.24))
	ramp.rotation.x = .14
	if n > 1 and o.balcony > 0:
		balcony(root,o.balcony)
	var base = .17+n*3.1
	var tile = {"red":"b3402a","slate":"384c5a","green":"2b6254"}[o.roof]
	for j in 32:
		box(root,Vector3(0,base+j*.066+.033,0),Vector3(10.0-j*.307,.067,8),WOOD)
	for s in [-1,1]:
		var panel = box(root,Vector3(s*2.78,base+.96,0),Vector3(6.15,.2,9.3),tile)
		panel.rotation.z = -s*.4
		for j in 25:
			var seam = box(root,Vector3(s*2.78,base+1.069,-4.56+.38*j),Vector3(6.13,.045,.046),tile)
			seam.rotation.z = panel.rotation.z
		box(root,Vector3(s*5.59,base-.22,0),Vector3(.14,.22,9.34),STEEL)
	box(root,Vector3(0,base+2.17,0),Vector3(.24,.21,9.4),tile)
	box(root,Vector3(3.18,base+1.4,-2),Vector3(.76,2.8,.76),"8d5944")
	box(root,Vector3(3.18,base+2.78,-2),Vector3(.91,.17,.91),STEEL)

func road(root,o):
	var w = o.width
	var length = o.length
	box(root,Vector3(0,.006,0),Vector3(length,.036,w),"505457")
	for s in [-1,1]:
		box(root,Vector3(0,.032,s*(w/2-.16)),Vector3(length,.01,.095),"f1e7c9")
		box(root,Vector3(0,.01,s*(w/2+.32)),Vector3(length,.055,.64),"bcb6a9")
	for j in range(-floori((length-3)/12),floori((length-3)/12)+1):
		box(root,Vector3(j*6,.031,0),Vector3(3,.012,.105),"f2d392")
	var path_length = o.gap-w/2-1.2
	box(root,Vector3(0,.02,-(w+path_length)/2),Vector3(2.22,.045,path_length),"d1bd9d")
	var natural = o.has("tree_asset") and load_trees(o.tree_asset)
	var models = []
	for i in o.tree_positions.size():
		var p = o.tree_positions[i]
		var local = root.to_local(Vector3(p[0],0,p[2]))
		if natural and tree_meshes.has(o.tree_instances[i].model):
			var spec = o.tree_instances[i]
			var tree = MeshInstance3D.new()
			tree.mesh = tree_meshes[spec.model]
			tree.position = local + Vector3.DOWN*.008
			tree.rotation.y = deg_to_rad(spec.yaw)
			tree.scale = Vector3.ONE*spec.scale
			root.add_child(tree)
			models.append(spec.model)
			var height = minf(3.4,tree.get_aabb().size.y*spec.scale)
			solid(root,local+Vector3.UP*height*.5,Vector3(.34,height,.34))
		else:
			avenue_tree(root,local,6.6+sin(local.x*.57+local.z))
	root.set_meta("models",models)

func bench(root, o):
	var path = asset_root.path_join("models/bench.glb")
	var model = cache.instance(path,o.asset.sha256)
	bench_info = {"loaded":false}
	if model:
		root.add_child(model)
		var bounds = AABB()
		var mats = []
		for node in model.find_children("*","MeshInstance3D",true,false):
			var local = root.global_transform.affine_inverse()*node.global_transform
			bounds = bounds.merge(local*node.get_aabb())
			var mat = node.get_active_material(0)
			if mat and not mat.resource_name in mats:
				mats.append(mat.resource_name)
		bench_info = {"loaded":true,"materials":mats,"size":[bounds.size.x,bounds.size.y,bounds.size.z],"bottom":bounds.position.y}
	else:
		box(root,Vector3(0,.42,0),Vector3(1.8,.06,.56),WOOD)
		box(root,Vector3(0,.67,-.24),Vector3(1.8,.46,.07),WOOD)
		for s in [-1,1]:
			box(root,Vector3(s*.7,.2,0),Vector3(.08,.4,.43),STEEL)
	solid(root,Vector3(0,.45,0),Vector3(1.8,.9,.56))

func build(o):
	var root = Node3D.new()
	add_child(root)
	root.name = o.id
	root.position = Vector3(o.position[0],o.position[1],o.position[2])
	root.rotation.y = ANGLE[o.facing]
	match o.type:
		"plain": landscape(root,o)
		"house": house(root,o)
		"road": road(root,o)
		"bench": bench(root,o)
	return root
