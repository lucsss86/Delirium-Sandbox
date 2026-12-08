extends "res://scripts/studio.gd"
# Actual native sandbox capture, no HUD or replacement solver.
var output: String
func _ready()->void:
	super._ready();frontend_active=false;call_deferred("showcase")
func clean()->void:
	_set_session(0);_set_stage("Empty");frontend_active=false;sandbox.ai_enabled=false;running=false
	if is_instance_valid(frontend):frontend.root.hide()
	for id in agents.keys():selected=id;_remove_homer()
	_clear_props();dock_visible=false;ui_hidden=true;_update_layout()
	fred_skin.set_enabled(true)
func camera_at(at:Vector3,dist:float,angle:float)->void:
	follow=false;target=at;distance=dist;yaw=angle;pitch=.13;_update_camera()
func capture(name:String,id:int,mode:int)->void:
	var folder:=output.path_join(name);DirAccess.make_dir_recursive_absolute(folder)
	for i in range(90):
		if i==18 and mode==0:
			var f:PackedFloat32Array=runtime.part_frames(id)
			runtime.impulse(id,10,sandbox.brain._p(f,10),Vector3(34,0,0))
		if i==18 and mode==1:
			_spawn_prop("Heavy block",Vector3(0,0.6,-2.1))
			var prop:RigidBody3D=props.back();prop.linear_velocity=Vector3(0,0,2.4)
		if i==18 and mode==2:
			var f:PackedFloat32Array=runtime.part_frames(id)
			recovery.shot_interrupt(id);_release_native_authority(id);runtime.shot(id,10,sandbox.brain._p(f,10),Vector3.RIGHT,8.0)
		for j in range(2):await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		var im:Image=render_view.get_texture().get_image();im.resize(640,360,Image.INTERPOLATE_LANCZOS);im.save_png(folder.path_join("%04d.png"%i))
	print("SHOWCASE ",name," frames=90 id=",id," fred=",agents[id].get("fred_skin",false)," core=",runtime.core_version())
func showcase()->void:
	output=OS.get_environment("DELIRIUM_SHOWCASE_OUT")
	if output.is_empty():output="/tmp/sdk-showcase"
	for mode in range(3):
		clean();var id:int=sandbox.spawn("Homer",Vector3.ZERO);selected=id
		if not agents[id].get("fred_skin",false):push_error("Fred skin not loaded");get_tree().quit(2);return
		camera_at(Vector3(0,.85,-.25),4.6,.55);running=true
		await capture(["balance","object-brace","shot"][mode],id,mode)
	get_tree().quit()
