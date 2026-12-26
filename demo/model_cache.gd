extends RefCounted

# Bump when changing glTF import settings or texture processing.
const REVISION = 1
var outcomes = {}
var models = {}

func prepare_meadow(root):
	var prepared = {}
	for model in root.find_children("*","MeshInstance3D",true,false):
		for i in model.mesh.get_surface_count():
			var material = model.mesh.surface_get_material(i)
			for texture in [material.albedo_texture,material.normal_texture,material.ao_texture]:
				if texture and not prepared.has(texture):
					var image = texture.get_image()
					if not image.has_mipmaps():
						if texture == material.albedo_texture and image.get_format() == Image.FORMAT_RGBA8:
							image.fix_alpha_edges()
						image.generate_mipmaps(texture == material.normal_texture)
						texture.set_image(image)
					prepared[texture] = true

func import_model(path):
	var doc = GLTFDocument.new()
	var state = GLTFState.new()
	if doc.append_from_file(path,state) != OK:
		return null
	var root = doc.generate_scene(state)
	if not root:
		return null
	if path.get_file() == "meadow.glb":
		prepare_meadow(root)
	var packed = PackedScene.new()
	var result = packed.pack(root)
	root.free()
	return packed if result == OK else null

func prepare(path, digest):
	var name = path.get_file()
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
		outcomes[name] = "missing"
		return
	if models.has(digest):
		return
	var key = "user://model-%d-%d-%s" % [REVISION,Engine.get_version_info().hex,digest]
	var cache = key + ".scn"
	var graphical = DisplayServer.get_name() != "headless"
	if graphical and FileAccess.file_exists(cache):
		var packed = ResourceLoader.load(cache,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE)
		if packed is PackedScene and packed.can_instantiate():
			models[digest] = packed
			outcomes[name] = "hit"
			return
	var packed = import_model(path)
	if not packed:
		outcomes[name] = "failed"
		return
	models[digest] = packed
	outcomes[name] = "memory"
	# Headless texture data may be placeholders. Never put it into a graphics cache.
	if graphical:
		var temp = key + "-%d.scn" % OS.get_process_id()
		if ResourceSaver.save(packed,temp,ResourceSaver.FLAG_BUNDLE_RESOURCES) == OK:
			if DirAccess.rename_absolute(temp,cache) == OK:
				outcomes[name] = "built"
			else:
				DirAccess.remove_absolute(temp)

func instance(path, digest):
	if not models.has(digest):
		prepare(path,digest)
	return models[digest].instantiate() if models.has(digest) else null
