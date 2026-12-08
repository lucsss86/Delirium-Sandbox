extends RefCounted
## Host-owned physical appendages driven by the native SDK, without changing its 21-part ABI.
const ZUP:=Quaternion(Vector3.RIGHT,-PI/2.0)
var host
var part_index:int=16
var attached:Dictionary={}
var picker:OptionButton
func _init(studio)->void:host=studio
func build(parent:Control)->void:
	host._heading(parent,"PHYSICAL BODY PARTS")
	picker=OptionButton.new();parent.add_child(picker)
	picker.item_selected.connect(func(i:int):part_index=picker.get_item_id(i))
	host._button(parent,"Attach body part to aim",func():host._set_tool("Attach Body Part");host.dock_visible=false;host._update_layout())
	host._button(parent,"Spawn loose body part",func():host._set_tool("Spawn Body Part");host.dock_visible=false;host._update_layout())
	host._info(parent,"Physical pin joint + native appendage muscles. Each extra part is a separate dynamic body. Remove it with the Remove tool.")
func populate()->void:
	picker.clear()
	for i in range(host.rig.size()):picker.add_item(str(host.rig[i]["name"]),i)
	if picker.item_count>part_index:picker.select(part_index)
func clear()->void:
	for key in attached.keys():_detach(key)
func _body(part:int,at:Transform3D,source:int=-1)->RigidBody3D:
	if not host._can_add_prop() or part<0 or part>=host.rig.size():return null
	var r:Dictionary=host.agents[source].rig[part] if host.agents.has(source) else host.rig[part]
	var b:=RigidBody3D.new();var radius:float=float(r.radius);var half:float=float(r.half)
	b.mass=clampf(float(r.get("mass",2.0)),.3,12.0);b.continuous_cd=true
	var c:=CollisionShape3D.new();var mi:=MeshInstance3D.new()
	var size:=Vector3(radius,half+radius,radius)*2.0
	if r.get("boxed")!=null:
		var h:Array=r.boxed;size=Vector3(h[0],h[1],h[2])*2.0
		var shape:=BoxShape3D.new();shape.size=size;c.shape=shape
		var mesh:=BoxMesh.new();mesh.size=size;mi.mesh=mesh
	else:
		var shape:=CapsuleShape3D.new();shape.radius=radius;shape.height=size.y;c.shape=shape
		var mesh:=CapsuleMesh.new();mesh.radius=radius;mesh.height=size.y;mesh.radial_segments=16;mesh.rings=8;mi.mesh=mesh
	mi.material_override=host.agents[source].nodes[part].material_override.duplicate() if host.agents.has(source) else host.material_body.duplicate()
	b.set_meta("kind","Body part: "+str(r.name));b.set_meta("half",size*.5);b.set_meta("euphoria_part",part)
	host.add_child(b);b.global_transform=at;b.add_child(c);b.add_child(mi)
	host.props.append(b);host.sandbox.undo_stack.append(["prop",b]);return b
func spawn_loose(at:Vector3)->RigidBody3D:
	return _body(part_index,Transform3D(Basis.IDENTITY,at+Vector3.UP*.45))
func _pose(f:PackedFloat32Array,part:int)->Transform3D:
	var j:int=part*7
	return Transform3D(Basis(ZUP*Quaternion(f[j+3],f[j+4],f[j+5],f[j+6]).normalized()),Vector3(f[j],f[j+2],-f[j+1]))
func attach(id:int,parent_part:int,point:Vector3,ray:Vector3)->RigidBody3D:
	if not host.agents.has(id) or parent_part<0 or parent_part>=21 or host.runtime.is_severed(id,parent_part) or attached.size()>=32:return null
	var f:PackedFloat32Array=host.runtime.part_frames(id)
	if f.size()!=147:return null
	var parent:=_pose(f,parent_part);var local:=parent.affine_inverse()*point
	var outward:Vector3=(point-parent.origin).normalized()
	if outward.length_squared()<.1:outward=-ray.normalized()
	if outward.length_squared()<.1:outward=Vector3.RIGHT
	var basis:=Basis(Quaternion(Vector3.UP,outward));var r:Dictionary=host.agents[id].rig[part_index]
	var extent:float=float(r.half)+float(r.radius)
	if r.get("boxed")!=null:extent=float(r.boxed[1])
	var body:=_body(part_index,Transform3D(basis,point+outward*extent),id)
	if body==null:return null
	body.set_meta("appendage_owner",id)
	var proxy:=AnimatableBody3D.new();proxy.collision_layer=0;proxy.collision_mask=0;proxy.sync_to_physics=false;host.add_child(proxy);proxy.global_transform=Transform3D(parent.basis,point)
	var joint:=PinJoint3D.new();host.add_child(joint);joint.global_position=point;joint.node_a=proxy.get_path();joint.node_b=body.get_path();joint.exclude_nodes_from_collision=true
	var neutral:Quaternion=parent.basis.get_rotation_quaternion().inverse()*basis.get_rotation_quaternion()
	var reaction:Quaternion=(neutral*Quaternion(Vector3.RIGHT,.45)).normalized()
	attached[body.get_instance_id()]={"body":body,"owner":id,"parent":parent_part,"local":local,"proxy":proxy,"joint":joint,"neutral":neutral,"reaction":reaction}
	host._set_status("Attached "+str(r.name)+" • native muscular joint")
	return body
func _detach(key:int)->void:
	if not attached.has(key):return
	var a:Dictionary=attached[key];attached.erase(key)
	if is_instance_valid(a.joint):a.joint.queue_free()
	if is_instance_valid(a.proxy):a.proxy.queue_free()
	if is_instance_valid(a.body):a.body.remove_meta("appendage_owner")
func remove_owner(id:int)->void:
	for key in attached.keys():
		if int(attached[key].owner)==id:_detach(key)
func _append_q(row:PackedFloat32Array,q:Quaternion)->void:row.append_array(PackedFloat32Array([q.x,q.y,q.z,q.w]))
func _append_v(row:PackedFloat32Array,v:Vector3)->void:row.append_array(PackedFloat32Array([v.x,v.y,v.z]))
func tick(_dt:float)->void:
	for key in attached.keys():
		var a:Dictionary=attached[key];var id:int=a.owner;var part:int=a.parent
		if not is_instance_valid(a.body) or a.body.is_queued_for_deletion() or not host.agents.has(id) or host.runtime.is_severed(id,part):_detach(key);continue
		var f:PackedFloat32Array=host.runtime.part_frames(id)
		if f.size()!=147:continue
		var parent:=_pose(f,part);a.proxy.global_transform=Transform3D(parent.basis,parent*a.local)
		var body:RigidBody3D=a.body
		if body.freeze or not host.running:continue
		var row:=PackedFloat32Array([float(part),0,0,0,1,0,0,0])
		_append_q(row,ZUP.inverse()*body.global_basis.get_rotation_quaternion());_append_v(row,ZUP.inverse()*body.angular_velocity)
		_append_q(row,a.neutral);_append_q(row,a.reaction);row.append_array(PackedFloat32Array([18,3,24,1]))
		var out:PackedFloat32Array=host.runtime.appendage_drives(id,row)
		if out.size()==5 and out[4]<2.0:body.apply_torque(ZUP*Vector3(out[0],out[1],out[2]))
