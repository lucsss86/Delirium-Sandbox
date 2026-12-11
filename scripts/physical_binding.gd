extends RefCounted
## Independent visual weights and native physical authoring. All poses remain native.
const Author=preload("res://scripts/creator_authoring.gd")
const ZUP=Quaternion(Vector3.RIGHT,-PI/2.0)
const DEFAULT=[0.0,0.0,0.0,1.0,1.0]

static func enabled(d:Dictionary)->bool:
	return d.has("physical_binding")

static func fresh()->Dictionary:
	var edits:Array=[]
	for i in range(21):edits.append(DEFAULT.duplicate())
	return {"edits":edits,"joints":[]}

# Optional version-one field; older mods without rotations remain byte-compatible.
static func rotation(d:Dictionary,index:int)->Quaternion:
	var rows:Array=d.get("physical_binding",{}).get("rotations",[])
	return Author.quat(rows[index]) if rows.size()==21 else Quaternion.IDENTITY

static func set_rotation(d:Dictionary,index:int,q:Quaternion)->void:
	var b:Dictionary=d.physical_binding
	if b.get("rotations",[]).size()!=21:
		b.rotations=[]
		for i in range(21):b.rotations.append([0.0,0.0,0.0,1.0])
	var v:Quaternion=q.normalized();b.rotations[index]=[v.x,v.y,v.z,v.w]

static func rotated(d:Dictionary)->bool:
	for q in d.get("physical_binding",{}).get("rotations",[]):
		if absf(float(q[0]))+absf(float(q[1]))+absf(float(q[2]))>0.000001:return true
	return false

static func valid(d:Dictionary)->bool:
	if not enabled(d):return true
	var b:Variant=d.physical_binding
	if not b is Dictionary:return false
	var edits:Variant=b.get("edits",[])
	var joints:Variant=b.get("joints",[])
	if not edits is Array or edits.size()!=21 or not joints is Array or joints.size() not in [0,21]:return false
	for row in edits:
		if not row is Array or row.size()!=5:return false
		for i in range(5):
			if not Author.number(row[i],-0.5 if i<3 else 0.35,0.5 if i<3 else 2.5):return false
	var rotations:Variant=b.get("rotations",[])
	if not rotations is Array or rotations.size() not in [0,21]:return false
	for q in rotations:
		if not q is Array or q.size()!=4:return false
		var norm:float=0.0
		for v in q:
			if not Author.number(v,-1.001,1.001):return false
			norm+=float(v)*float(v)
		if absf(norm-1.0)>0.01:return false
	for p in joints:
		if not p is Array or p.size()!=3:return false
		for x in p:
			if not Author.number(x,-8,8):return false
	for i in range(1,joints.size()):
		if Author.point(joints[i]).distance_to(Author.point(joints[Author.PARENTS[i]]))<0.005:return false
	return true

static func manual(d:Dictionary)->bool:
	if not enabled(d):return false
	if rotated(d) or not d.physical_binding.joints.is_empty() or absf(float(d.get("weight",77))-77)>0.001:return true
	for row in d.physical_binding.edits:
		for i in range(5):
			if absf(float(row[i])-float(DEFAULT[i]))>0.00001:return true
	return false

static func spawn(rt,d:Dictionary,at:Vector3,body:String,seed:int=0,custom:PackedFloat32Array=PackedFloat32Array())->int:
	if not enabled(d) or not valid(d):return -1
	if rt.has_method("spawn_bound"):
		var edits:=PackedFloat32Array()
		var joints:=PackedFloat32Array()
		var with_rotation:bool=rotated(d)
		if with_rotation and not rt.has_method("binding_rotation_support"):return -1
		for i in range(21):
			for x in d.physical_binding.edits[i]:edits.append(float(x))
			if with_rotation:
				var q:Quaternion=rotation(d,i)
				edits.append_array(PackedFloat32Array([q.x,q.y,q.z,q.w]))
		for p in d.physical_binding.joints:joints.append_array(PackedFloat32Array([p[0],-float(p[2]),p[1]]))
		return rt.spawn_bound(at,body,seed,custom,joints,float(d.get("weight",77)),edits)
	# Stock body binding is usable on old bridges; never silently ignore authored edits.
	if manual(d):return -1
	return rt.spawn(at,0.0) if body=="Average" else rt.spawn_body(at,0.0,body,seed,custom)

static func capture_reference(rt,d:Dictionary)->Dictionary:
	var id:int=spawn(rt,d,Vector3.ZERO,"Average")
	if id<0:return {}
	var f:PackedFloat32Array=rt.part_frames(id)
	var dims:PackedFloat32Array=rt.body_dimensions(id)
	rt.remove(id)
	if f.size()!=147 or dims.size()!=63:return {}
	return {"frames":f,"dims":dims}

static func configure(skeleton:Skeleton3D,model:MeshInstance3D,binding_reference:Dictionary,dims:PackedFloat32Array,frames:PackedFloat32Array)->Dictionary:
	if binding_reference.is_empty() or dims.size()!=63 or frames.size()!=147 or skeleton.get_bone_count()!=21:return {}
	var old:PackedFloat32Array=binding_reference.dims
	var rest:PackedFloat32Array=binding_reference.frames
	var skin:=Skin.new()
	var scales:Array[Vector3]=[]
	for i in range(21):
		var t:=Transform3D(Basis(Author.physical_rot(rest,i)),Author.physical_pos(rest,i))
		skeleton.set_bone_rest(i,t)
		skin.add_bind(i,t.affine_inverse())
		var radial:float=dims[i*3+1]/maxf(old[i*3+1],0.0001)
		var axial:float=(dims[i*3+1]+dims[i*3+2])/maxf(old[i*3+1]+old[i*3+2],0.0001)
		scales.append(Vector3(radial,axial,radial))
	model.skin=skin
	var state:Dictionary={"scales":scales}
	drive(skeleton,frames,state)
	return state

static func drive(skeleton:Skeleton3D,frames:PackedFloat32Array,state:Dictionary)->void:
	if frames.size()!=147 or state.is_empty():return
	for i in range(21):
		skeleton.set_bone_pose_position(i,Author.physical_pos(frames,i))
		skeleton.set_bone_pose_rotation(i,Author.physical_rot(frames,i))
		skeleton.set_bone_pose_scale(i,state.scales[i])
