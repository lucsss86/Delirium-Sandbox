extends "res://scripts/studio.gd"
var failures:int=0
func _ready()->void:
	super._ready();call_deferred("run_test")
func check(ok:bool,msg:String)->void:
	print("CHECK ",msg," ",ok)
	if not ok:failures+=1
func run_test()->void:
	var bytes:=FileAccess.get_file_as_bytes("res://assets/skins/fred.glb")
	open_creator_studio("character");await get_tree().process_frame
	var editor=creator_studio
	check(editor!=null,"character studio opens")
	if not editor.load_bytes(bytes,"Test Fred"):check(false,"GLB import: "+creator_mods.error);get_tree().quit(1);return
	check(editor.draft.bones.size()==21,"21 auto rig handles")
	editor._set_mode("Pose");check(is_instance_valid(editor.pose_skeleton),"pose mesh built")
	var original_length:float=creator_mods.v(editor.draft.bones[15]).distance_to(creator_mods.v(editor.draft.bones[16]))
	editor._move_point(16,creator_mods.v(editor.pose_points[16])+Vector3(0,0.06,0.1))
	check(absf(creator_mods.v(editor.pose_points[15]).distance_to(creator_mods.v(editor.pose_points[16]))-original_length)<0.001,"hand IK preserves limb length")
	editor._set_mode("Rig");var pt:Vector3=creator_mods.v(editor.draft.bones[16]);editor._move_point(16,pt+Vector3(0.04,0,0));check(creator_mods.v(editor.draft.bones[16]).distance_to(pt)>0.03,"manual rig edit")
	check(editor._save(),"character saved")
	var key:String=editor.draft.id
	check(creator_mods.export_mod(key,"user://test_character.phoriamod"),"mod export")
	var copied:String=creator_mods.import_mod("user://test_character.phoriamod");check(not copied.is_empty(),"mod reimport")
	var fresh=preload("res://scripts/creator_mods.gd").new();check(fresh.entries.has(key),"persistent catalog after registry reload")
	editor._set_mode("Simulate");editor._start_test();check(editor.test_id>=0,"native simulator initialized")
	await get_tree().physics_frame;await get_tree().physics_frame
	editor.close();await get_tree().process_frame
	select_character_model(key);var id:int=sandbox.spawn("Homer",Vector3(2,0,0),"Average")
	check(id>=0 and agents[id].has("custom_skeleton"),"native actor with imported skeleton")
	if id>=0:
		var f:PackedFloat32Array=runtime.part_frames(id);check(f.size()==147,"native body transforms")
		check(agents[id].body=="Custom","native body sizing applied")
		check(agents[id].get("native_fitted",false),"native fitted rig selected")
		check(runtime.rig_pose(id).size()==87,"native rig returned local rotations and root")
		check(agents[id].custom_model_node.skin.get_bind_count()==21,"21 skin bindings")
	open_creator_studio("object");await get_tree().process_frame
	editor=creator_studio
	check(editor.load_bytes(bytes,"Test object"),"object GLB import")
	editor._auto_compound();check(editor.draft.boxes.size()>=2,"automatic compound collision fitted")
	editor._fit_box();editor._add_box();check(editor.draft.boxes.size()==2,"compound collision edited")
	editor._set_mode("Simulate");editor._start_test();check(is_instance_valid(editor.test_body),"object test physics")
	await get_tree().physics_frame;await get_tree().physics_frame
	editor._stop_test();check(editor._save(),"object saved");key=editor.draft.id;editor.close();await get_tree().process_frame
	var before:int=props.size();_spawn_prop(key,Vector3(4,0,0));check(props.size()==before+1,"custom object spawned")
	if props.size()>before:check(_prop_collision_parts(props.back()).size()==2,"two native collision proxies")
	print("RESULT ",failures," failures");get_tree().quit(1 if failures else 0)
