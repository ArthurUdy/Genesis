extends Control

var progress = 0
var photo
var shade = GradientTexture2D.new()

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var path = "res://wallpaper.jpg"
	if FileAccess.file_exists(path):
		var image = Image.load_from_file(path)
		if image:
			photo = ImageTexture.create_from_image(image)
	shade.gradient = Gradient.new()
	shade.gradient.offsets = PackedFloat32Array([0,.76,1])
	shade.gradient.colors = PackedColorArray([Color("081c2000"),Color("091e2100"),Color("0419169f")])
	shade.fill_to = Vector2(0,1)
	resized.connect(queue_redraw)

func update_stage(amount):
	progress = amount
	queue_redraw()

func _draw():
	var rect = Rect2(Vector2.ZERO,size)
	draw_rect(rect,Color("153934"))
	if photo and size.x > 0 and size.y > 0:
		var source = photo.get_size()
		var crop = size / maxf(size.x/source.x,size.y/source.y)
		draw_texture_rect_region(photo,rect,Rect2((source-crop)*.5,crop))
	draw_texture_rect(shade,rect,false)
	var bar = Rect2(size.x*.18,size.y*.928,size.x*.64,maxf(3,size.y*.004))
	draw_rect(bar,Color(1,1,1,.3))
	bar.size.x *= progress/100.0
	draw_rect(bar,Color("ffe4a7"))
