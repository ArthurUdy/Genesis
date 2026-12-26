extends Node3D

const CELL = 7
const RADIUS = 2
const BORDER_CELL = 12
const FIELD_CELL = 14
const FIELD_RADIUS = 7
const WILDFLOWERS = ["dandelion_01_c","celandine_01_a","shrub_03_c","flower_gazania_e"]
const TURF = ["grass_bermuda_01_medium_c","grass_bermuda_01_medium_e","grass_bermuda_01_medium_f"]
const TUFTS = ["grass_medium_01_tall_a","grass_medium_01_tall_c","grass_medium_02_a","grass_medium_01_small_b"]
const SHRUBS = ["searsia_lucida_e","shrub_02_d","searsia_lucida_f","shrub_02_b"]
const FLOWERS = ["flower_gazania_h","periwinkle_plant_03","celandine_01_b","flower_gazania_g","flower_heliophila_small"]
var builder
var plants
var cards = {}
var meadow_digest
var field = {}
var field_center
var field_pending = []
var spare_cells = {}
var spare_field = {}
var rng = RandomNumberGenerator.new()
var seed_value
var noise = FastNoiseLite.new()
var exclusions = []
var cells = {}
var borders = Node3D.new()
var stats = {}
var center
var pending = []

# Reuse Poly Haven's tuft atlas to fill the gaps between individual 3D blades.
func turf_patch(material, distant=false):
	var surface = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var boxes = [Rect2(28,889,177,112),Rect2(249,911,255,97),Rect2(589,890,214,129)]
	for i in 3:
		var side = Vector3.RIGHT.rotated(Vector3.UP,i*PI/3)
		var up = Vector3.UP + side.cross(Vector3.UP)*.26
		for corner in [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(0,1),Vector2(1,0),Vector2(1,1)]:
			surface.set_uv((boxes[i].position+corner*boxes[i].size)/1024.)
			surface.set_normal(Vector3.UP)
			surface.add_vertex(side*(corner.x-.5)*.31+up*(1.-corner.y)*.112)
	var blades = ShaderMaterial.new()
	blades.shader = preload("res://blades.gdshader")
	blades.set_shader_parameter("atlas",material.albedo_texture)
	blades.set_shader_parameter("distant",distant)
	surface.set_material(blades)
	return surface.commit()

func setup(owner_node, ground, meshes, world_seed, digest):
	builder = owner_node
	plants = meshes
	meadow_digest = digest
	seed_value = int(world_seed)
	noise.seed = seed_value
	noise.frequency = .27
	plants["turf"] = turf_patch(plants["grass_medium_01_small_b"].surface_get_material(0))
	plants["distant_turf"] = turf_patch(plants["grass_medium_01_small_b"].surface_get_material(0),true)
	var surface = ShaderMaterial.new()
	surface.shader = preload("res://turf.gdshader")
	for key in ["lawn","leafy_grass","grass_ground"]:
		var mat = plants[key].surface_get_material(0)
		surface.set_shader_parameter(key+"_color",mat.albedo_texture)
		surface.set_shader_parameter(key+"_normal",mat.normal_texture)
		surface.set_shader_parameter(key+"_arm",mat.ao_texture)
	ground.material_override = surface
	add_child(borders)

func footprint(o, offset, size):
	var rotation = Basis(Vector3.UP,builder.ANGLE[o.facing])
	var origin = Vector3(o.position[0],0,o.position[2])+rotation*offset
	var extent = (rotation*size).abs()
	var dims = Vector2(extent.x,extent.z)
	exclusions.append(Rect2(Vector2(origin.x,origin.z)-dims*.5,dims))

func clear_ground(p, margin):
	if maxf(absf(p.x),absf(p.z)) > 500-margin:
		return false
	var pos = Vector2(p.x,p.z)
	for rect in exclusions:
		if rect.grow(margin).has_point(pos):
			return false
	return true

func choose(options):
	return options[rng.randi_range(0,options.size()-1)]

func scatter(groups, key, p, size, margin):
	if not clear_ground(p,margin):
		return
	if not groups.has(key):
		groups[key] = []
	var basis = Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size)
	groups[key].append(Transform3D(basis,p-Vector3.UP*.002))

func around(p, radius):
	var angle = rng.randf()*TAU
	return p+Vector3(cos(angle),0,sin(angle))*radius*sqrt(rng.randf())

func border(groups, p):
	scatter(groups,choose(SHRUBS),p,rng.randf_range(.93,1.26),.83)
	for i in 3:
		scatter(groups,choose(["searsia_lucida_g","shrub_02_d","searsia_lucida_f"]),around(p,1.25),rng.randf_range(.48,.91),.63)
	for i in 10:
		scatter(groups,choose(["fern_02_a","fern_02_c","shrub_03_b","shrub_04"]),around(p,1.2),rng.randf_range(.7,1.25),.44)
	for i in 3:
		var patch = around(p,1.75)
		var flower = choose(FLOWERS)
		for j in rng.randi_range(4,9):
			scatter(groups,flower,around(patch,.58),rng.randf_range(.85,1.46),.28)
	for i in 32:
		scatter(groups,choose(TUFTS),around(p,1.9),rng.randf_range(.8,1.65),.19)

func batch_border(key, transforms):
	# A single species can span the entire avenue. Cull it one patch at a time.
	var patches = {}
	for transform in transforms:
		var p = transform.origin
		var id = Vector2i(floori(p.x/BORDER_CELL),floori(p.z/BORDER_CELL))
		if not patches.has(id):
			patches[id] = []
		patches[id].append(transform)
	var mesh = plants[key]
	var small = mesh.get_aabb().size.y < .6
	for patch in patches.values():
		builder.batch_lod(borders,mesh,cards.get(key),patch,24 if small else 48)

func populate(objects):
	exclusions.clear()
	for o in objects.values():
		match o.type:
			"house":
				footprint(o,Vector3.ZERO,Vector3(10.32,0,8.3))
				footprint(o,Vector3(0,0,4.65),Vector3(3,0,1.7))
				if o.balcony > 0:
					footprint(o,Vector3(0,0,4+o.balcony*.5),Vector3(9.1,0,o.balcony+.2))
			"bench":
				footprint(o,Vector3.ZERO,Vector3(2.2,0,1.4))
			"road":
				footprint(o,Vector3.ZERO,Vector3(o.length,0,o.width+1.28))
				footprint(o,Vector3(0,0,-o.gap*.5),Vector3(2.26,0,o.gap))
	for child in borders.get_children():
		child.free()
	var groups = {}
	for o in objects.values():
		rng.seed = seed_value+o.id.hash()
		if o.type == "house":
			var local = Transform3D(Basis(Vector3.UP,builder.ANGLE[o.facing]),Vector3(o.position[0],0,o.position[2]))
			for pos in [Vector3(-6.25,0,3.4),Vector3(6.4,0,1.7),Vector3(-3,0,-5.5),Vector3(4.6,0,-5.2)]:
				border(groups,local*pos)
			for side in [-1,1]:
				var start = local*Vector3(side*2,0,5.65+o.balcony)
				var bed = local*Vector3(side*5.52,0,5.3+o.balcony*.63)
				border(groups,bed)
				scatter(groups,"searsia_lucida_c",bed,.87,.65)
				scatter(groups,"searsia_lucida_e",bed+local.basis*Vector3(-side*.7,0,.68),.74,.42)
				var mix_flowers = ["flower_gazania_h","periwinkle_plant_02","celandine_01_a"]
				for j in 5:
					var patch = start.lerp(bed,j*.24)
					var flower = mix_flowers[j%3]
					for i in 14:
						scatter(groups,flower,around(patch,.73),rng.randf_range(1.05,1.62),.24)
		if o.type == "road":
			for pt in o.tree_positions:
				var trunk = Vector3(pt[0],0,pt[2])
				border(groups,around(trunk,1.45))
				for i in 5:
					scatter(groups,choose(["fern_02_b","grass_medium_02_e"]),around(trunk,1.2),rng.randf_range(.74,1.3),.45)
	var species = groups.keys()
	for key in WILDFLOWERS + SHRUBS:
		if not species.has(key):
			species.append(key)
	if not cards.has_all(species):
		cards = builder.Impostors.build(self,plants,species,meadow_digest,128)
	stats = {"surfaces":3,"border_plants":0,"species_groups":groups.size(),"impostors":cards.size(),
		"field_radius":FIELD_CELL*FIELD_RADIUS,"field_plants":0}
	for key in groups:
		batch_border(key,groups[key])
		stats.border_plants += groups[key].size()
	for tiles in [cells,spare_cells,field,spare_field]:
		for tile in tiles.values():
			tile.free()
		tiles.clear()
	field_center = null
	center = null
	update_cells()

func grow_cell(id):
	if spare_cells.has(id):
		cells[id] = spare_cells[id]
		spare_cells.erase(id)
		cells[id].show()
		return
	rng.seed = seed_value+hash(id)
	var tile = Node3D.new()
	var groups = {}
	var origin = Vector3(id.x*CELL,0,id.y*CELL)
	var count = 0
	for i in 2100:
		var p = origin+Vector3(rng.randf()*CELL,0,rng.randf()*CELL)
		var richness = noise.get_noise_2d(p.x,p.z)
		var size = rng.randf_range(.67,1.36)+richness*.55
		if i%27 == 0 and richness > -.22:
			scatter(groups,choose(TUFTS),p,size,.18)
		elif i%6 == 0:
			scatter(groups,choose(TURF),p,size,.07)
		else:
			scatter(groups,"turf",p,size,.115)
	add_child(tile)
	for key in groups:
		var batch = builder.batch_instances(tile,plants[key],groups[key])
		if key in TURF or key == "turf":
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			batch.visibility_range_end = 21
		count += groups[key].size()
	tile.set_meta("count",count)
	cells[id] = tile

func grow_field(id):
	if spare_field.has(id):
		field[id] = spare_field[id]
		spare_field.erase(id)
		field[id].show()
		stats.field_plants += field[id].get_meta("count")
		return
	rng.seed = seed_value+hash(id)+100003
	var tile = Node3D.new()
	var origin = Vector3(id.x*FIELD_CELL,0,id.y*FIELD_CELL)
	var groups = {}
	for i in 520:
		var p = origin+Vector3(rng.randf(),0,rng.randf())*FIELD_CELL
		scatter(groups,"distant_turf",p,rng.randf_range(1.2,2.4),.36)
	var flower = choose(WILDFLOWERS)
	for i in 16:
		var patch = origin+Vector3(rng.randf(),0,rng.randf())*FIELD_CELL
		for j in rng.randi_range(3,8):
			scatter(groups,flower,around(patch,.85),rng.randf_range(.88,1.4),.19)
	if noise.get_noise_2d(origin.x,origin.z) > .15 and origin.length() > 34:
		scatter(groups,choose(SHRUBS),origin+Vector3(7,0,7),1.15,.85)
	add_child(tile)
	var count = 0
	for key in groups:
		if key == "distant_turf":
			var batch = builder.batch_instances(tile,plants[key],groups[key])
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			builder.batch_lod(tile,plants[key],cards.get(key),groups[key],22)
		count += groups[key].size()
	tile.set_meta("count",count)
	stats.field_plants += count
	field[id] = tile

func park_tile(id, active, spare, capacity):
	# Keep a couple of rows for walking back across a cell boundary.
	var tile = active[id]
	active.erase(id)
	tile.hide()
	spare[id] = tile
	if spare.size() > capacity:
		var oldest = spare.keys()[0]
		spare[oldest].free()
		spare.erase(oldest)

func update_field(current):
	if field_center == current:
		return
	field_center = current
	field_pending.clear()
	var area = Rect2i(current-Vector2i.ONE*FIELD_RADIUS,Vector2i.ONE*(FIELD_RADIUS*2+1))
	for id in field.keys():
		if not area.has_point(id):
			stats.field_plants -= field[id].get_meta("count")
			park_tile(id,field,spare_field,32)
	for x in range(area.position.x,area.end.x):
		for z in range(area.position.y,area.end.y):
			var id = Vector2i(x,z)
			if not field.has(id):
				field_pending.append(id)
	field_pending.sort_custom(func(a,b): return a.distance_squared_to(current) > b.distance_squared_to(current))

func update_cells():
	var camera = get_viewport().get_camera_3d()
	if not camera:
		return
	var p = camera.global_position
	update_field(Vector2i(floori(p.x/FIELD_CELL),floori(p.z/FIELD_CELL)))
	var current = Vector2i(floori(p.x/CELL),floori(p.z/CELL))
	if current == center:
		return
	var first_load = center == null
	center = current
	pending.clear()
	var active = Rect2i(center-Vector2i.ONE*RADIUS,Vector2i.ONE*(RADIUS*2+1))
	for id in cells.keys():
		if not active.has_point(id):
			park_tile(id,cells,spare_cells,12)
	for x in range(active.position.x,active.end.x):
		for z in range(active.position.y,active.end.y):
			var id = Vector2i(x,z)
			if not cells.has(id):
				pending.append(id)
	if first_load:
		while not pending.is_empty():
			grow_cell(pending.pop_back())
	count_plants()

func count_plants():
	stats["local_plants"] = 0
	for tile in cells.values():
		stats.local_plants += tile.get_meta("count")

func _process(_delta):
	if stats.is_empty():
		return
	update_cells()
	if not pending.is_empty():
		grow_cell(pending.pop_back())
		count_plants()
	else:
		for i in mini(3,field_pending.size()):
			grow_field(field_pending.pop_back())
