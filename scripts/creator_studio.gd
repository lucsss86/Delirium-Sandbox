extends Control
## Separate viewport: no gameplay camera/input or editor state is mutated.
const Mods=preload("res://scripts/creator_mods.gd")
var host
var mods
var kind:String="character"
var data:Dictionary={}
var bytes:=PackedByteArray()
var draft:Dictionary={}
var mode:String="Rig"
var selected:int=0
var yaw:float=0.0
var pitch:float=0.12
var distance:float=3.5
var focus:=Vector3(0,0.85,0)
var viewport:SubViewport
var surface:SubViewportContainer
var stage:Node3D
var camera:Camera3D
var model:MeshInstance3D
var grid_node:MeshInstance3D
var overlay:Control
var list:ItemList
var details:VBoxContainer
var status:Label
var name_field:LineEdit
var picker:FileDialog
var touch:Dictionary={}
var drag_kind:String=""
var previous:=Vector2.ZERO
var previous_pinch:float=0.0
var mirror:bool=false
var history:Array=[]
var show_mesh:bool=true
var pose_points:Array=[]
var pose_skeleton:Skeleton3D
var test_body:RigidBody3D
var test_runtime
var test_id:int=-1
var test_bind:Array[Quaternion]=[]
var saved_running:bool=true
var saved_mouse:int=0
var last_import_path:String=""
func open(studio,registry,type:String)->void:
	host=studio;mods=registry;kind=type;mode="Rig" if kind=="character" else "Collision"
	saved_running=host.running;saved_mouse=Input.mouse_mode;host.running=false;Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	host.add_child(self);set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);mouse_filter=Control.MOUSE_FILTER_STOP
	var layer:=CanvasLayer.new();layer.layer=120;add_child(layer)
	var root:=PanelContainer.new();layer.add_child(root);root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel:=StyleBoxFlat.new();panel.bg_color=Color("202731");root.add_theme_stylebox_override("panel",panel)
	var theme_dark:=Theme.new();theme_dark.default_font_size=14
	for cls in ["Button","LineEdit","OptionButton","Label","CheckBox","ItemList","SpinBox"]:
		theme_dark.set_color("font_color",cls,Color("e1e8f0"));theme_dark.set_color("font_hover_color",cls,Color.WHITE);theme_dark.set_color("font_pressed_color",cls,Color("bde7ff"))
	root.theme=theme_dark
	var layout:=VBoxContainer.new();root.add_child(layout)
	var bar:=HBoxContainer.new();layout.add_child(bar)
	var title:=Label.new();title.text="PHORIA / "+("CHARACTER STUDIO" if kind=="character" else "OBJECT STUDIO");title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;bar.add_child(title)
	_button(bar,"Import GLB",_choose_model);_button(bar,"Import Mod",_choose_mod);_button(bar,"Close",close)
	var tabs:=HBoxContainer.new();layout.add_child(tabs)
	for tab in (["Rig","Pose","Auto Rig","Simulate","Export Mod"] if kind=="character" else ["Collision","Properties","Simulate","Export Mod"]):_button(tabs,tab,_set_mode.bind(tab))
	var body:=HBoxContainer.new();body.size_flags_vertical=Control.SIZE_EXPAND_FILL;layout.add_child(body)
	var left:=VBoxContainer.new();left.custom_minimum_size.x=126;body.add_child(left)
	var lbl:=Label.new();lbl.text="HIERARCHY" if kind=="character" else "COLLIDERS";left.add_child(lbl)
	list=ItemList.new();list.size_flags_vertical=Control.SIZE_EXPAND_FILL;left.add_child(list);list.item_selected.connect(_select)
	var middle:=VBoxContainer.new();middle.size_flags_horizontal=Control.SIZE_EXPAND_FILL;body.add_child(middle)
	var views:=HBoxContainer.new();middle.add_child(views)
	for item in ["Front","Back","Left","Right","Top","Bottom","3D"]:_button(views,item,_view.bind(item))
	var frame:=Control.new();frame.size_flags_vertical=Control.SIZE_EXPAND_FILL;middle.add_child(frame)
	surface=SubViewportContainer.new();surface.stretch=true;surface.mouse_filter=Control.MOUSE_FILTER_IGNORE;frame.add_child(surface);surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport=SubViewport.new();viewport.own_world_3d=true;viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS;viewport.msaa_3d=Viewport.MSAA_DISABLED;surface.add_child(viewport)
	stage=Node3D.new();viewport.add_child(stage)
	var env:=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color("151b23");env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.environment.ambient_light_color=Color("bdc9e1");env.environment.ambient_light_energy=0.65;stage.add_child(env)
	var light:=DirectionalLight3D.new();light.rotation_degrees=Vector3(-45,-40,0);light.light_energy=1.15;stage.add_child(light)
	camera=Camera3D.new();camera.current=true;camera.fov=45;stage.add_child(camera)
	var grid:=ImmediateMesh.new();var gm:=StandardMaterial3D.new();gm.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;gm.albedo_color=Color("43515f")
	grid.surface_begin(Mesh.PRIMITIVE_LINES,gm)
	for i in range(-20,21):
		var x:float=i*0.25;grid.surface_add_vertex(Vector3(x,0,-5));grid.surface_add_vertex(Vector3(x,0,5));grid.surface_add_vertex(Vector3(-5,0,x));grid.surface_add_vertex(Vector3(5,0,x))
	grid.surface_end();grid_node=MeshInstance3D.new();grid_node.mesh=grid;stage.add_child(grid_node)
	model=MeshInstance3D.new();stage.add_child(model)
	overlay=Control.new();frame.add_child(overlay);overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);overlay.mouse_filter=Control.MOUSE_FILTER_STOP;overlay.draw.connect(_draw_overlay);overlay.gui_input.connect(_viewport_input);overlay.resized.connect(overlay.queue_redraw)
	var scroll:=ScrollContainer.new();scroll.custom_minimum_size.x=185;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;body.add_child(scroll)
	details=VBoxContainer.new();details.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(details)
	status=Label.new();status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;status.text="Import a self-contained GLB to begin. Drag joints or collision corners; drag empty space to orbit. Middle drag / two fingers to pan.";layout.add_child(status)
	picker=FileDialog.new();picker.use_native_dialog=true;picker.access=FileDialog.ACCESS_FILESYSTEM;layer.add_child(picker);picker.file_selected.connect(_file_selected)
	_refresh();_camera()
func _button(parent:Control,title:String,action:Callable)->Button:
	var b:=Button.new();b.text=title;b.custom_minimum_size.y=32;b.pressed.connect(action);parent.add_child(b);return b
func _text(s:String)->void:status.text=s
func _choose_model()->void:
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE;picker.filters=PackedStringArray(["*.glb ; Embedded 3D model"]);picker.title="Import GLB";picker.set_meta("purpose","model");picker.popup_centered_ratio(0.85)
func _choose_mod()->void:
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE;picker.filters=PackedStringArray(["*.phoriamod ; Phoria mod"]);picker.title="Import mod";picker.set_meta("purpose","mod");picker.popup_centered_ratio(0.85)
func _choose_export()->void:
	if not _save():return
	picker.file_mode=FileDialog.FILE_MODE_SAVE_FILE;picker.filters=PackedStringArray(["*.phoriamod ; Phoria mod"]);picker.current_file=draft.id+".phoriamod";picker.title="Export mod";picker.set_meta("purpose","export");picker.popup_centered_ratio(0.85)
func _file_selected(path:String)->void:
	match str(picker.get_meta("purpose","model")):
		"model":
			var input_file:=FileAccess.open(path,FileAccess.READ)
			if input_file==null or input_file.get_length()>Mods.MAX_BYTES:_text("Cannot open model or file exceeds 32 MB");return
			input_file.close()
			load_bytes(FileAccess.get_file_as_bytes(path),path.get_file().get_basename())
		"mod":
			var id:String=mods.import_mod(path)
			if id.is_empty():_text(mods.error);return
			if mods.entries[id].type!=kind:_text("Mod installed in its matching catalog. Close this studio to spawn it.");return
			var d:Dictionary=mods.entries[id];var buf:=FileAccess.get_file_as_bytes(Mods.ROOT+"/"+id+"/model.glb")
			if load_bytes(buf,d.name):draft=d.duplicate(true);_refresh();_text("Mod imported and ready to edit")
		"export":_text("Mod exported: "+path if mods.export_mod(draft.id,path) else mods.error)
func load_bytes(buf:PackedByteArray,display_name:String)->bool:
	_stop_test();var imported:Dictionary=mods.load_model(buf,kind)
	if imported.is_empty():_text(mods.error);return false
	data=imported;bytes=buf;history.clear();pose_points.clear();selected=0
	draft={"id":"mod_"+str(Time.get_ticks_usec())+"_"+str(randi()),"version":1,"type":kind,"name":display_name.substr(0,60)}
	var bounds:AABB=data.bounds
	if kind=="character":draft.bones=Mods.default_bones(bounds,data.hints);draft.weight=77.0;focus=Vector3.UP*0.85;distance=3.5
	else:
		draft.boxes=[{"center":Mods.arr(bounds.get_center()),"size":Mods.arr(bounds.size.max(Vector3.ONE*0.02))}];draft.mass=12.0;draft.friction=0.8;draft.bounce=0.1;focus=bounds.get_center();distance=maxf(2.0,bounds.size.length()*2.5)
	grid_node.position.y=bounds.position.y if kind=="object" else 0.0
	model.mesh=mods.make_mesh(data);mode="Rig" if kind=="character" else "Collision";_refresh();_camera();_text("Model imported. Edit the handles, then save or export the mod.");return true
func _set_mode(tab:String)->void:
	_stop_test();mode=tab
	if kind=="character" and not draft.is_empty() and mode=="Pose":_build_pose()
	_refresh();overlay.queue_redraw()
func _refresh()->void:
	list.clear()
	for child in details.get_children():details.remove_child(child);child.queue_free()
	var heading:=Label.new();heading.text=mode.to_upper();details.add_child(heading)
	if draft.is_empty():_button(details,"Import model",_choose_model);return
	name_field=LineEdit.new();name_field.text=draft.name;name_field.max_length=60;name_field.text_changed.connect(func(s):draft.name=s);details.add_child(name_field)
	if kind=="character":
		for name in Mods.NAMES:list.add_item(name)
	else:
		for i in range(draft.boxes.size()):list.add_item("Box %d"%(i+1))
	selected=clampi(selected,0,list.item_count-1);list.select(selected)
	if mode=="Export Mod":
		_button(details,"Save to catalog",_save);_button(details,"Export .phoriamod",_choose_export);_button(details,"Import .phoriamod",_choose_mod)
	elif mode=="Auto Rig":
		_button(details,"Detect / fit skeleton",_auto_rig);_number("Body mass (kg)",float(draft.get("weight",77)),30,300,_property.bind("weight"));_button(details,"Preview skin weights",_set_mode.bind("Pose"));_note("Uses named bones when available, otherwise a biped geometry heuristic. Review all 21 handles before saving.")
	elif mode=="Simulate":
		_button(details,"Start simulation",_start_test);_button(details,"Push / impulse",_push_test);_button(details,"Reset test",_stop_test);_note("Native Euphoria test for characters; isolated Godot physics for objects.")
	elif kind=="character":
		var check:=CheckBox.new();check.text="Mirror X";check.button_pressed=mirror;check.toggled.connect(func(on):mirror=on);details.add_child(check)
		var p:Vector3=Mods.v((pose_points if mode=="Pose" else draft.bones)[selected])
		for i in range(3):_number(["X","Y","Z"][i],p[i],-8,8,_set_axis.bind(i))
		_button(details,"Undo",_undo);_button(details,"Reset pose" if mode=="Pose" else "Auto fit",_reset_pose if mode=="Pose" else _auto_rig)
		_note("Drag a joint in any view. Pose mode moves its descendants and previews skinning.")
	elif mode=="Properties":
		for spec in [["mass",0.1,500.0],["friction",0.0,1.0],["bounce",0.0,1.0]]:_number(str(spec[0]),float(draft[spec[0]]),float(spec[1]),float(spec[2]),_property.bind(str(spec[0])))
	else:
		for i in range(3):_number("Center "+["X","Y","Z"][i],Mods.v(draft.boxes[selected].center)[i],-12,12,_set_axis.bind(i))
		for i in range(3):_number("Size "+["X","Y","Z"][i],Mods.v(draft.boxes[selected].size)[i],0.02,16,_box_size.bind(i))
		_button(details,"+ Collision box",_add_box);_button(details,"Remove box",_remove_box);_button(details,"Fit bounding box",_fit_box);_button(details,"Auto compound (4 boxes)",_auto_compound);_button(details,"Undo",_undo)
		_note("Drag a center or corner. Compound boxes match the native Euphoria obstacle bridge.")
	_button(details,"Save to catalog",_save)
	overlay.queue_redraw()
func _note(message:String)->void:
	var l:=Label.new();l.text=message;l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;l.custom_minimum_size.x=160;details.add_child(l)
func _number(title:String,value:float,minv:float,maxv:float,call:Callable)->void:
	var l:=Label.new();l.text=title;details.add_child(l)
	var s:=SpinBox.new();s.min_value=minv;s.max_value=maxv;s.step=0.01;s.value=value;s.value_changed.connect(call);details.add_child(s)
func _select(i:int)->void:selected=i;_refresh()
func _record()->void:
	history.append({"draft":draft.duplicate(true),"pose":pose_points.duplicate(true)});if history.size()>24:history.pop_front()
func _undo()->void:
	if history.is_empty():return
	var h:Dictionary=history.pop_back();draft=h.draft;pose_points=h.pose;_update_pose();_refresh()
func _property(value:float,key:String)->void:draft[key]=value
func _set_axis(value:float,axis:int)->void:
	_record();var p:=_point(selected);p[axis]=value;_move_point(selected,p);overlay.queue_redraw()
func _box_size(value:float,axis:int)->void:
	_record();var s:=Mods.v(draft.boxes[selected].size);s[axis]=value;draft.boxes[selected].size=Mods.arr(s);overlay.queue_redraw()
func _auto_rig()->void:
	_record();draft.bones=Mods.default_bones(data.bounds,data.hints);pose_points.clear();_refresh();_text("Auto rig estimated. Correct joints manually for unusual proportions.")
func _fit_box()->void:
	_record();var b:AABB=data.bounds;draft.boxes=[{"center":Mods.arr(b.get_center()),"size":Mods.arr(b.size.max(Vector3.ONE*0.02))}];selected=0;_refresh()
func _auto_compound()->void:
	_record()
	var points:=PackedVector3Array()
	for item in data.surfaces:points.append_array(item.a[Mesh.ARRAY_VERTEX])
	var groups:Array=[points]
	for _pass in range(2):
		var split:Array=[]
		for group in groups:
			var bounds:=AABB(group[0],Vector3.ZERO)
			for p in group:bounds=bounds.expand(p)
			var axis:int=bounds.size.max_axis_index();var cut:float=bounds.get_center()[axis]
			var lo:=PackedVector3Array();var hi:=PackedVector3Array()
			for p in group:
				if p[axis]<cut:lo.append(p)
				else:hi.append(p)
			if lo.is_empty() or hi.is_empty():split.append(group)
			else:split.append(lo);split.append(hi)
		groups=split
	draft.boxes=[]
	for group in groups:
		var bounds:=AABB(group[0],Vector3.ZERO)
		for p in group:bounds=bounds.expand(p)
		draft.boxes.append({"center":Mods.arr(bounds.get_center()),"size":Mods.arr(bounds.size.max(Vector3.ONE*0.02))})
	selected=0;_refresh();_text("Compound collision estimated. Edit the boxes before saving.")
func _add_box()->void:
	if draft.boxes.size()>=8:_text("Maximum eight boxes to limit mobile collision cost");return
	_record();draft.boxes.append({"center":[0,0,0],"size":[0.3,0.3,0.3]});selected=draft.boxes.size()-1;_refresh()
func _remove_box()->void:
	if draft.boxes.size()<=1:return
	_record();draft.boxes.remove_at(selected);selected=mini(selected,draft.boxes.size()-1);_refresh()
func _point(i:int)->Vector3:return Mods.v((pose_points if mode=="Pose" else draft.bones)[i]) if kind=="character" else Mods.v(draft.boxes[i].center)
func _move_point(i:int,p:Vector3)->void:
	if kind=="object":draft.boxes[i].center=Mods.arr(p);return
	var points:Array=pose_points if mode=="Pose" else draft.bones
	if mode=="Pose" and i in [3,6,16,20]:
		_pose_ik(i,p);_update_pose();return
	var delta:Vector3=p-Mods.v(points[i]);points[i]=Mods.arr(p)
	if mode=="Pose":
		for j in range(i+1,21):
			var parent:int=Mods.PARENTS[j]
			while parent>=0 and parent!=i:parent=Mods.PARENTS[parent]
			if parent==i:points[j]=Mods.arr(Mods.v(points[j])+delta)
	elif mirror and Mods.MIRROR[i]!=i:points[Mods.MIRROR[i]]=Mods.arr(Vector3(-p.x,p.y,p.z))
	_update_pose()
func _pose_ik(end:int,target:Vector3)->void:
	# Analytic two-bone preview IK. Preserve the two segment lengths and previous bend plane.
	var mid:int=Mods.PARENTS[end];var base:int=Mods.PARENTS[mid]
	var a:Vector3=Mods.v(pose_points[base]);var b:Vector3=Mods.v(pose_points[mid]);var c:Vector3=Mods.v(pose_points[end])
	var l1:float=Mods.v(draft.bones[base]).distance_to(Mods.v(draft.bones[mid]));var l2:float=Mods.v(draft.bones[mid]).distance_to(Mods.v(draft.bones[end]))
	if minf(l1,l2)<0.003:return
	var offset:Vector3=target-a;var axis:Vector3=offset.normalized() if offset.length()>0.001 else (c-a).normalized()
	if axis.length_squared()<0.001:axis=Vector3.DOWN
	var length:float=clampf(offset.length(),absf(l1-l2)+0.001,l1+l2-0.001)
	var pole:Vector3=(b-a).slide(axis).normalized()
	if pole.length_squared()<0.001:pole=Vector3.FORWARD.slide(axis).normalized()
	if pole.length_squared()<0.001:pole=Vector3.RIGHT.slide(axis).normalized()
	var along:float=(l1*l1-l2*l2+length*length)/(2.0*length)
	pose_points[mid]=Mods.arr(a+axis*along+pole*sqrt(maxf(0.0,l1*l1-along*along)))
	pose_points[end]=Mods.arr(a+axis*length)
func _build_pose()->void:
	if is_instance_valid(pose_skeleton):pose_skeleton.queue_free()
	pose_points=draft.bones.duplicate(true);pose_skeleton=Skeleton3D.new();stage.add_child(pose_skeleton)
	var skin:=Skin.new()
	for i in range(21):
		pose_skeleton.add_bone(Mods.NAMES[i]);pose_skeleton.set_bone_rest(i,Transform3D(Basis.IDENTITY,Mods.v(draft.bones[i])));skin.add_bind(i,Transform3D(Basis.IDENTITY,-Mods.v(draft.bones[i])))
	model.mesh=mods.make_mesh(data,draft.bones);model.skin=skin;model.skeleton=model.get_path_to(pose_skeleton);_update_pose()
func _update_pose()->void:
	if mode!="Pose" or not is_instance_valid(pose_skeleton):return
	for i in range(21):
		pose_skeleton.set_bone_pose_position(i,Mods.v(pose_points[i]));pose_skeleton.set_bone_pose_rotation(i,Quaternion(Mods.direction(draft.bones,i),Mods.direction(pose_points,i)))
func _reset_pose()->void:pose_points=draft.bones.duplicate(true);_update_pose();_refresh()
func _clear_pose()->void:
	if is_instance_valid(pose_skeleton):pose_skeleton.queue_free();pose_skeleton=null
	model.skin=null;model.skeleton=NodePath("")
	if not data.is_empty():model.mesh=mods.make_mesh(data)
func _view(which:String)->void:
	match which:
		"Front":yaw=0;pitch=0
		"Back":yaw=PI;pitch=0
		"Left":yaw=-PI/2;pitch=0
		"Right":yaw=PI/2;pitch=0
		"Top":pitch=PI/2-0.001
		"Bottom":pitch=-PI/2+0.001
		"3D":yaw=0.6;pitch=0.24
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE if which=="3D" else Camera3D.PROJECTION_ORTHOGONAL;_camera()
func _camera()->void:
	camera.position=focus+Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*distance;camera.look_at(focus);camera.size=distance*0.82;overlay.queue_redraw()
func _project(p:Vector3)->Vector2:return camera.unproject_position(p)
func _corners(b:Dictionary)->Array[Vector3]:
	var out:Array[Vector3]=[];var c:=Mods.v(b.center);var h:=Mods.v(b.size)*0.5
	for i in range(8):out.append(c+Vector3(h.x if i&1 else -h.x,h.y if i&2 else -h.y,h.z if i&4 else -h.z))
	return out
func _draw_overlay()->void:
	if draft.is_empty() or mode=="Simulate":return
	if kind=="character":
		for i in range(21):
			var p:Vector3=_point(i);var s:=_project(p)
			if i>0:overlay.draw_line(_project(_point(Mods.PARENTS[i])),s,Color("dab767"),2,true)
			overlay.draw_circle(s,7 if i==selected else 4,Color("71d6ff") if i==selected else Color("f3cf80"))
	else:
		for j in range(draft.boxes.size()):
			var cs:=_corners(draft.boxes[j]);var color:=Color("6ee7b1") if j==selected else Color("719eaa")
			for i in range(8):
				for bit in [1,2,4]:
					if i&bit==0:overlay.draw_line(_project(cs[i]),_project(cs[i|bit]),color,1.5,true)
				if j==selected:overlay.draw_circle(_project(cs[i]),4,color)
			overlay.draw_circle(_project(_point(j)),6,color)
func _hit(pos:Vector2)->String:
	if draft.is_empty() or mode=="Simulate" or mode=="Export Mod":return "orbit"
	if kind=="object" and mode=="Collision":
		var cs:=_corners(draft.boxes[selected])
		for i in range(8):
			if _project(cs[i]).distance_to(pos)<11:_record();return "corner:"+str(i)
	var count:int=21 if kind=="character" else draft.boxes.size();var best:float=18;var index:int=-1
	for i in range(count):
		var d:float=_project(_point(i)).distance_to(pos)
		if d<best:best=d;index=i
	if index>=0:
		selected=index;list.select(index);_record();return "joint"
	return "orbit"
func _world_delta(pos:Vector2,old:Vector2,anchor:Vector3)->Vector3:
	var depth:float=(anchor-camera.position).dot(-camera.global_basis.z)
	return camera.project_position(pos,maxf(depth,0.05))-camera.project_position(old,maxf(depth,0.05))
func _drag(pos:Vector2,old:Vector2)->void:
	var delta:Vector2=pos-old
	if drag_kind=="orbit":yaw-=delta.x*0.009;pitch=clampf(pitch+delta.y*0.009,-1.55,1.55);_camera()
	elif drag_kind=="pan":focus-=_world_delta(pos,old,focus);_camera()
	elif drag_kind=="joint":var p:=_point(selected);_move_point(selected,p+_world_delta(pos,old,p));overlay.queue_redraw()
	elif drag_kind.begins_with("corner:"):
		var index:int=int(drag_kind.get_slice(":",1));var cs:=_corners(draft.boxes[selected]);var a:Vector3=cs[index^7];var b:Vector3=cs[index]+_world_delta(pos,old,cs[index]);draft.boxes[selected]={"center":Mods.arr((a+b)*0.5),"size":Mods.arr((a-b).abs().max(Vector3.ONE*0.02))};overlay.queue_redraw()
func _viewport_input(e:InputEvent)->void:
	if e is InputEventMouseButton and e.device!=-1:
		if e.button_index==MOUSE_BUTTON_WHEEL_UP:distance=maxf(0.35,distance*0.89);_camera()
		elif e.button_index==MOUSE_BUTTON_WHEEL_DOWN:distance=minf(35,distance*1.12);_camera()
		elif e.pressed:drag_kind=_hit(e.position) if e.button_index==MOUSE_BUTTON_LEFT else ("pan" if e.button_index==MOUSE_BUTTON_MIDDLE else "orbit");previous=e.position
		else:drag_kind="";_refresh()
	elif e is InputEventMouseMotion and e.device!=-1 and not drag_kind.is_empty():_drag(e.position,previous);previous=e.position
	elif e is InputEventScreenTouch:
		if e.pressed:
			touch[e.index]=e.position
			if touch.size()==1:drag_kind=_hit(e.position);previous=e.position
			else:drag_kind="pan";previous_pinch=0
		else:
			touch.erase(e.index);drag_kind="";previous_pinch=0;_refresh()
	elif e is InputEventScreenDrag and touch.has(e.index):
		var old:Vector2=touch[e.index];touch[e.index]=e.position
		if touch.size()==1 and not drag_kind.is_empty():_drag(e.position,old)
		elif touch.size()==2:
			var p:Array=touch.values();var gap:float=p[0].distance_to(p[1]);focus-=_world_delta(e.position,old,focus)*0.5
			if previous_pinch>0:distance=clampf(distance*previous_pinch/maxf(gap,1),0.35,35)
			previous_pinch=gap;_camera()
	overlay.accept_event()
func _save()->bool:
	if draft.is_empty():return false
	if not mods.save_mod(draft,bytes):_text(mods.error);return false
	_text("Saved to the "+("Models" if kind=="character" else "Objects")+" catalog.");return true
func _start_test()->void:
	_stop_test()
	if kind=="object":
		grid_node.position.y=0.0
		var floor_body:=StaticBody3D.new();floor_body.name="TestFloor";stage.add_child(floor_body);var c:=CollisionShape3D.new();var shape:=BoxShape3D.new();shape.size=Vector3(12,.1,12);c.shape=shape;c.position.y=-.05;floor_body.add_child(c)
		test_body=RigidBody3D.new();test_body.mass=float(draft.mass);test_body.position=Vector3.UP*2;stage.add_child(test_body)
		for box in draft.boxes:
			var cs:=CollisionShape3D.new();var b:=BoxShape3D.new();b.size=Mods.v(box.size);cs.shape=b;cs.position=Mods.v(box.center);test_body.add_child(cs)
		var mat:=PhysicsMaterial.new();mat.friction=float(draft.friction);mat.bounce=float(draft.bounce);test_body.physics_material_override=mat
		model.hide();var copy:=MeshInstance3D.new();copy.mesh=model.mesh;test_body.add_child(copy);_text("Object test running in isolated physics world");return
	if not ClassDB.class_exists("DeliriumRuntime"):_text("Native runtime unavailable");return
	# The same fixed 21-body Euphoria rig used by the gameplay actor.
	test_runtime=ClassDB.instantiate("DeliriumRuntime")
	var path:String={"stock":"res://assets/homer-original.json","mixed":"res://assets/homer-gtaiv.json"}.get(host.character_profile,"res://assets/homer-gta1040.json")
	var profile:=FileAccess.get_file_as_string(path)
	var tasks:String=ProjectSettings.globalize_path("user://gta-taskParams.txt") if host.gta_task_profile_active else ""
	var numbers:String=FileAccess.get_file_as_string("res://assets/gtaiv/number_profiles/"+host.number_profile+".txt") if host.number_profile!="stock" else ""
	var exe:String=FileAccess.get_file_as_string("user://gta-exe-path.txt").strip_edges() if FileAccess.file_exists("user://gta-exe-path.txt") else ""
	if not test_runtime.initialize_assets(profile,tasks,exe,numbers):_text("Native simulation initialization failed");test_runtime=null;return
	var native_rig:Array=JSON.parse_string(profile).build
	test_id=test_runtime.spawn_body(Vector3.ZERO,0.0,"Custom",1,Mods.physical_sizes(draft,native_rig))
	if test_id<0:_text("Native test spawn failed");test_runtime=null;return
	_build_pose();test_bind.clear();var refs:Array=[]
	var frames:PackedFloat32Array=test_runtime.part_frames(test_id)
	if frames.size()!=147:_text("Native test returned invalid frames");_stop_test();return
	for i in range(21):refs.append([frames[i*7],frames[i*7+2],-frames[i*7+1]])
	for i in range(21):
		var j:int=i*7;var native:Quaternion=Mods.ZUP*Quaternion(frames[j+3],frames[j+4],frames[j+5],frames[j+6]).normalized();test_bind.append(native.inverse()*Quaternion(Mods.direction(draft.bones,i),Mods.direction(refs,i)))
	_text("Native Euphoria test running. Apply impulse to check the rig.")
func _push_test()->void:
	if is_instance_valid(test_body):test_body.apply_central_impulse(Vector3(2,1,0)*test_body.mass)
	elif test_runtime!=null and test_id>=0:test_runtime.impulse(test_id,10,Vector3(0,1.3,0),Vector3(100,0,0))
func _stop_test()->void:
	if is_instance_valid(test_body):test_body.queue_free();test_body=null
	if is_instance_valid(stage) and stage.has_node("TestFloor"):stage.get_node("TestFloor").queue_free()
	if test_runtime!=null:
		if test_id>=0:test_runtime.remove(test_id)
		test_runtime=null;test_id=-1
	if is_instance_valid(model):model.show();_clear_pose()
	if is_instance_valid(grid_node) and not data.is_empty():grid_node.position.y=data.bounds.position.y if kind=="object" else 0.0
func _physics_process(_dt:float)->void:
	if test_runtime==null or test_id<0 or not is_instance_valid(pose_skeleton):return
	test_runtime.step();var f:PackedFloat32Array=test_runtime.part_frames(test_id)
	if f.size()!=147:return
	for i in range(21):
		var j:int=i*7;pose_skeleton.set_bone_pose_position(i,Vector3(f[j],f[j+2],-f[j+1]));pose_skeleton.set_bone_pose_rotation(i,Mods.ZUP*Quaternion(f[j+3],f[j+4],f[j+5],f[j+6]).normalized()*test_bind[i])
func close()->void:
	_stop_test();host.running=saved_running;host.creator_studio=null;Input.mouse_mode=saved_mouse
	if host.catalog!=null:host.catalog._category("Models" if kind=="character" else "Objects")
	queue_free()
