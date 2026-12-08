extends "res://scripts/studio.gd"
# Real game frames from repeatable demonstrations, not replacement animation.
var output:=""
var preview_camera:Camera3D
func _ready()->void:
	super._ready();frontend_active=false;call_deferred("showcase")
func clean()->void:
	_set_session(0);_set_stage("Empty");frontend_active=false;sandbox.ai_enabled=false;running=false
	if is_instance_valid(frontend):frontend.root.hide()
	for id in agents.keys():selected=id;_remove_homer()
	_clear_props();dock_visible=false;_update_layout()
func camera_at(at:Vector3,dist:float,angle:float=0.0)->void:
	follow=false;target=at;distance=dist;yaw=angle;pitch=.10;_update_camera()
func frames(name:String,count:int=30)->void:
	var folder:=output.path_join(name);DirAccess.make_dir_recursive_absolute(folder)
	for i in range(count):
		for j in range(4):await get_tree().physics_frame
		if name=="fred":yaw=.08*sin(float(i)*.14);_update_camera()
		if name=="player":
			var c:Vector3=runtime.center(sandbox.hero);preview_camera.global_position=c+Vector3(3.2,1.4,3.6);preview_camera.look_at(c+Vector3.UP*.25,Vector3.UP);preview_camera.make_current()
		await RenderingServer.frame_post_draw
		var im:=get_viewport().get_texture().get_image();im.resize(480,270,Image.INTERPOLATE_LANCZOS);im.save_png(folder.path_join("%04d.png"%i))
	print("SHOWCASE ",name," ",count," frames")
func showcase()->void:
	output=OS.get_environment("DELIRIUM_SHOWCASE_OUT")
	if output.is_empty():output=ProjectSettings.globalize_path("res://docs/showcase/frames")
	DirAccess.make_dir_recursive_absolute(output)
	clean();fred_skin.set_enabled(false)
	var h:int=sandbox.spawn("Homer",Vector3(-1.0,0,0));fred_skin.set_enabled(true)
	var f:int=sandbox.spawn("Homer",Vector3(1.0,0,0));fred_skin.set_enabled(false)
	camera_at(Vector3(0,.85,0),4.7);running=true
	await frames("fred",24)
	clean();var a:int=sandbox.spawn("Fighter",Vector3(-.7,0,0),"Average",1);var b:int=sandbox.spawn("Fighter",Vector3(.7,0,0),"Average",2)
	camera_at(Vector3(0,.9,0),4.8);sandbox.ai_enabled=true;running=true
	await frames("ai",75)
	clean();_set_session(5);frontend_active=false;dock_visible=false;_update_layout();running=true;auto_recovery=false
	var hero:int=sandbox.hero
	mechanisms.shoulder_distance=4.0;mechanisms.shoulder_offset=.75;pitch=.24;follow=true
	for i in range(12):await get_tree().physics_frame
	_sandbox_tool("Hero shoot");var hf:PackedFloat32Array=runtime.part_frames(hero)
	recovery.shot_interrupt(hero);_release_native_authority(hero);runtime.shot(hero,10,sandbox.brain._p(hf,10),Vector3.RIGHT,8.0);stick=Vector2(0,1)
	preview_camera=Camera3D.new();preview_camera.fov=50;render_view.add_child(preview_camera)
	await frames("player",30);stick=Vector2.ZERO;preview_camera.queue_free();cam.make_current()
	clean();_spawn_homer(Vector3.ZERO,"Homer");var id:int=selected;_set_session(3)
	var an=animator;var k:String=an.target_key;var base:PackedFloat32Array=runtime.part_frames(id)
	an.part=14;an.whole_pose.button_pressed=false;an.playhead=0.0;an.add_pose();an.physics_duration.value=2.0;an.add_physics()
	an.playhead=.25;an._edit_actor(k,base,Vector3.ZERO,Vector3.FORWARD,1.2);an.add_muscular()
	an.playhead=.75;an._edit_actor(k,base,Vector3.ZERO,Vector3.FORWARD,-1.1);an.add_muscular()
	an.playhead=.50;an._edit_actor(k,base,Vector3.ZERO,Vector3.FORWARD,.1);an._update_time();an._update_overlay();an.part_picker.select(14)
	camera_at(Vector3(0,.85,0),3.9,.05);await frames("animator",12);an.toggle_play();await frames("animator_play",30);an.stop();an.dirty=false;an.save_pending=false
	clean();_open_named("Map maker");map_maker.set_enabled(true)
	var platform:RigidBody3D=map_maker.spawn_geometry("Platform",Vector3(0,0,0));map_maker.spawn_geometry("Ramp",Vector3(0,0,3));map_maker.select(platform);camera_at(Vector3(0,0,1.5),8.5,.48);pitch=.48;_update_camera()
	for i in range(24):
		map_maker._resize(platform,Vector3(4+float(i)/12.0,.35,4))
		for j in range(4):await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		var folder:=output.path_join("map");DirAccess.make_dir_recursive_absolute(folder);var im:=get_viewport().get_texture().get_image();im.resize(480,270,Image.INTERPOLATE_LANCZOS);im.save_png(folder.path_join("%04d.png"%i))
	print("SHOWCASE map 24 frames");get_tree().quit()
