extends RefCounted
## Bounded local-space surface ribbons. Only active flows are updated, at 15 Hz.
const STEP=1.0/15.0
const MAX_FLOWS=18
const MAX_MARKS=36
var flows:Array[Dictionary]=[]
var marks:Array[Dictionary]=[]
var clock:float=0.0
var material:StandardMaterial3D
func _init()->void:
	material=StandardMaterial3D.new();material.albedo_color=Color(0.43,0.025,0.035);material.roughness=0.40;material.cull_mode=BaseMaterial3D.CULL_DISABLED
func _project(part:Dictionary,p:Vector3)->Array:
	var r:float=float(part.radius);var h:float=float(part.half)
	if part.get("boxed")!=null:
		var a:Array=part.boxed;var ext:=Vector3(a[0],a[1],a[2]);var q:Vector3=p.clamp(-ext,ext)
		var outside:Vector3=p-q;var n:Vector3=outside.normalized()
		if outside.length_squared()<0.00000001:
			var margin:Vector3=ext-p.abs();var axis:int=margin.min_axis_index();n=Vector3.ZERO;n[axis]=1.0 if p[axis]>=0 else -1.0;q[axis]=ext[axis]*n[axis]
		return [q,n]
	var axis_point:=Vector3(0,clampf(p.y,-h,h),0);var normal:Vector3=(p-axis_point).normalized()
	if normal.length_squared()<0.1:normal=Vector3.FORWARD
	return [axis_point+normal*r,normal]
func _start_mark(node:Node3D,p:Vector3,n:Vector3)->Dictionary:
	while marks.size()>=MAX_MARKS:
		var old:Dictionary=marks.pop_front();var mesh:Variant=old.mesh.get_ref()
		if is_instance_valid(mesh):mesh.queue_free()
	var mesh:=MeshInstance3D.new();mesh.name="SurfaceFlow";mesh.material_override=material;mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;node.add_child(mesh)
	var m:Dictionary={"mesh":weakref(mesh),"node":weakref(node),"points":[p+n*0.0015],"normals":[n],"age":0.0};marks.append(m);return m
func start(node:Node3D,part:Dictionary,world:Vector3,speed:float=0.14)->void:
	if part.is_empty() or not part.has("radius") or not is_instance_valid(node):return
	var surface:Array=_project(part,node.to_local(world));var p:Vector3=surface[0];var n:Vector3=surface[1]
	for f in flows:
		if f.node.get_ref()==node and Vector3(f.origin).distance_to(p)<0.025:
			f.speed=clampf(speed,0.14,0.48);return
	if flows.size()>=MAX_FLOWS:return
	flows.append({"node":weakref(node),"part":part,"p":p,"normal":n,"origin":p,"age":0.0,"mark":_start_mark(node,p,n),"volume":0.25,"speed":clampf(speed,0.14,0.48)})
func _ribbon(mark:Dictionary)->void:
	var mesh:Variant=mark.mesh.get_ref()
	if not is_instance_valid(mesh):return
	var points:Array=mark.points;var normals:Array=mark.normals
	if points.size()<2:return
	var surf:=SurfaceTool.new();surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var left:Array[Vector3]=[];var right:Array[Vector3]=[]
	for i in range(points.size()):
		var p:Vector3=points[i];var n:Vector3=normals[i];var tangent:Vector3=Vector3(points[mini(i+1,points.size()-1)])-Vector3(points[maxi(0,i-1)])
		var side:Vector3=tangent.cross(n).normalized()*lerpf(0.007,0.0025,float(i)/float(maxi(1,points.size()-1)))
		left.append(p-side);right.append(p+side)
	for i in range(points.size()-1):
		for row in [[left[i],normals[i]],[right[i],normals[i]],[right[i+1],normals[i+1]],[left[i],normals[i]],[right[i+1],normals[i+1]],[left[i+1],normals[i+1]]]:
			surf.set_normal(row[1]);surf.add_vertex(row[0])
	mesh.mesh=surf.commit()
func tick(dt:float,emit:Callable,enabled:bool)->void:
	if not enabled:clear();return
	clock+=dt
	if clock<STEP:return
	var elapsed:float=minf(clock,0.15);clock=0.0
	for i in range(marks.size()-1,-1,-1):
		var m:Dictionary=marks[i];m.age=float(m.age)+elapsed;var mesh:Variant=m.mesh.get_ref()
		if not is_instance_valid(mesh) or m.age>180.0:
			if is_instance_valid(mesh):mesh.queue_free()
			marks.remove_at(i)
	for i in range(flows.size()-1,-1,-1):
		var f:Dictionary=flows[i];var node:Variant=f.node.get_ref()
		f.age=float(f.age)+elapsed
		if not is_instance_valid(node):flows.remove_at(i);continue
		if f.age>7.0:
			emit.call(node.to_global(Vector3(f.p)+Vector3(f.normal)*0.005),Vector3.DOWN,1);flows.remove_at(i);continue
		var down:Vector3=node.global_basis.inverse()*Vector3.DOWN;var n:Vector3=f.normal
		var speed:float=float(f.get("speed",0.14))
		var tangent:Vector3=down.slide(n);var p:Vector3=f.p
		if tangent.length()<0.20 and down.dot(n)>0.75:
			# At a lower exposed tip the liquid detaches from the moving part.
			emit.call(node.to_global(p+n*0.005),Vector3.DOWN,1,lerpf(0.20,0.85,clampf((speed-0.14)/0.34,0.0,1.0)),0.06);flows.remove_at(i);continue
		var next:Array=_project(f.part,p+tangent*elapsed*speed)
		var q:Vector3=next[0];var normal:Vector3=next[1]
		if q.distance_to(p)<0.001:
			if f.age>lerpf(2.2,0.55,clampf((speed-0.14)/0.34,0.0,1.0)):
				emit.call(node.to_global(p+n*0.005),Vector3.DOWN,1);flows.remove_at(i)
			continue
		f.p=q;f.normal=normal
		var m:Dictionary=f.mark
		if not is_instance_valid(m.mesh.get_ref()):flows.remove_at(i);continue
		if m.points.size()>=18:
			f.mark=_start_mark(node,p,n);m=f.mark
		m.points.append(q+normal*0.0015);m.normals.append(normal);_ribbon(m)
		if f.age>lerpf(3.0,0.65,clampf((speed-0.14)/0.34,0.0,1.0)) and down.dot(normal)>0.40:
			emit.call(node.to_global(q+normal*0.005),Vector3.DOWN,1,lerpf(0.20,0.85,clampf((speed-0.14)/0.34,0.0,1.0)),0.06);flows.remove_at(i)
func clear_part(node:Node3D)->void:
	for i in range(flows.size()-1,-1,-1):
		if flows[i].node.get_ref()==node:flows.remove_at(i)
	for i in range(marks.size()-1,-1,-1):
		if marks[i].node.get_ref()==node:
			var mesh:Variant=marks[i].mesh.get_ref()
			if is_instance_valid(mesh):mesh.queue_free()
			marks.remove_at(i)
func clear()->void:
	for m in marks:
		var mesh:Variant=m.mesh.get_ref()
		if is_instance_valid(mesh):mesh.queue_free()
	marks.clear();flows.clear()
