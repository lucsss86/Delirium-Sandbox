extends Control
func _ready()->void:
	var black:=ColorRect.new();black.color=Color.BLACK;add_child(black);black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center:=CenterContainer.new();add_child(center);center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack:=VBoxContainer.new();stack.alignment=BoxContainer.ALIGNMENT_CENTER;center.add_child(stack)
	var icon:=TextureRect.new();icon.texture=preload("res://assets/delirium-icon.png");icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;icon.custom_minimum_size=Vector2(104,104);stack.add_child(icon)
	var logo:=TextureRect.new();logo.texture=preload("res://assets/ui/delirium-wordmark-white.svg");logo.custom_minimum_size=Vector2(390,64);logo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;logo.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;stack.add_child(logo)
	var sub:=Label.new();sub.text="SANDBOX  /  BY PVCPC";sub.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;sub.add_theme_font_size_override("font_size",16);stack.add_child(sub)
	stack.modulate.a=0.0
	var intro:=create_tween();intro.tween_property(stack,"modulate:a",1.0,0.36);intro.tween_interval(0.22)
	await intro.finished
	var outro:=create_tween();outro.tween_property(stack,"modulate:a",0.0,0.22);await outro.finished
	var scene:Resource=ResourceLoader.load("res://main.tscn")
	if scene is PackedScene:get_tree().change_scene_to_packed(scene)
	else:sub.text="Project loading failed. Check the Godot error log.";stack.modulate.a=1.0
