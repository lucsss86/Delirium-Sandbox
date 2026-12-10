extends SceneTree
const FX=preload("res://scripts/impact_fx.gd")
const Flow=preload("res://scripts/wound_surface_flow.gd")
const Damage=preload("res://scripts/voxel_damage.gd")
func _initialize()->void:call_deferred("run")
func run()->void:
	var host:=Node3D.new();root.add_child(host)
	var upper:=MeshInstance3D.new();var lower:=MeshInstance3D.new()
	for node in [upper,lower]:
		var c:=CapsuleMesh.new();c.radius=0.12;c.height=0.36;node.mesh=c;node.material_override=StandardMaterial3D.new();host.add_child(node)
	upper.position=Vector3(0,0.6,0);lower.position=Vector3(0,0.32,0)
	var p:Dictionary={"name":"Upper","radius":0.12,"half":0.06,"boxed":null,"parent":-1}
	var q:Dictionary={"name":"Lower","radius":0.12,"half":0.06,"boxed":null,"parent":0}
	upper.set_meta("flow_index",0);upper.set_meta("flow_part",p);lower.set_meta("flow_index",1);lower.set_meta("flow_part",q)
	var flow=Flow.new()
	var local:Vector3=Vector3(0,-0.15,0.05)
	var route:Dictionary={"part":p,"visited":[upper.get_instance_id()],"hops":0}
	assert(flow._transfer(route,upper,local))
	assert(route.node.get_ref()==lower)
	flow._paint(upper,Vector3(0.12,0.03,0),Vector3.RIGHT,Vector3(0.12,0,0),Vector3.RIGHT)
	var m:Dictionary=flow.marks[0];flow._flush(m)
	upper.rotation.z=0.8
	flow._paint(upper,Vector3(0.12,0,0),Vector3.RIGHT,Vector3(0.12,-0.04,0),Vector3.RIGHT)
	assert(m.segments.size()==2)
	assert(m.mesh.get_ref()!=null)
	var dmg=Damage.new();dmg.low_poly=true
	var point:Vector3=upper.to_global(Vector3(0,0,0.12))
	dmg.hit(upper,p,point,upper.global_basis*Vector3.FORWARD)
	var state:Dictionary=dmg.states[upper.get_instance_id()]
	assert(state.wound.mesh.get_surface_count()>0 and upper.mesh.get_surface_count()>0)
	var colors:PackedColorArray=state.wound.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for c in colors:assert(is_equal_approx(c.a,1.0))
	assert(FX.wound_profile(60).z<0.8)
	print("PERSISTENT_SURFACE_AND_OPAQUE_WOUND_PASS segments=",m.segments.size()," backing vertices=",colors.size())
	quit()
