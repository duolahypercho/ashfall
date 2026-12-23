extends RefCounted
## The lab only captures the 3D picture. This grabs the root viewport, interface included, at any size:
##   await preload("res://ui/shot.gd").grab(lab, "title", Vector2i(1920, 1080))     writes .snaps/ui-title.png
## The window stays small; only the root viewport renders at that size for two frames.

static func grab(lab: Node, name: String, size := Vector2i(1920, 1080)) -> Image:
	var win := Core.get_window()
	var mode := win.content_scale_mode; var aspect := win.content_scale_aspect; var base := win.content_scale_size
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_size = size
	await lab.step(3)
	var image := win.get_texture().get_image()
	win.content_scale_mode = mode; win.content_scale_aspect = aspect; win.content_scale_size = base
	# with hdr_2d the root viewport holds linear values; the window converts them on the way to the screen
	if win.use_hdr_2d:
		image.convert(Image.FORMAT_RGBAH); image.linear_to_srgb()
	image.convert(Image.FORMAT_RGB8)
	DirAccess.make_dir_recursive_absolute("res://.snaps")
	image.save_png("res://.snaps/ui-%s.png" % name)
	print("wrote .snaps/ui-%s.png %s" % [name, image.get_size()])
	return image
