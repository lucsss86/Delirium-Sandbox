extends SceneTree
func _initialize()->void:call_deferred("run")
func run()->void:
	var root3:=Node3D.new();root.add_child(root3)
	var mesh:=MeshInstance3D.new();var shape:=BoxMesh.new();shape.size=Vector3.ONE*0.24;mesh.mesh=shape;mesh.material_override=StandardMaterial3D.new();root3.add_child(mesh)
	var damage=load("res://scripts/voxel_damage.gd").new();damage.low_poly=true
	var rig={"radius":0.12,"half":0.12,"boxed":[0.12,0.12,0.12],"name":"Test block"}
	damage.hit(mesh,rig,Vector3(0,0,0.12),Vector3.FORWARD,1.0)
	var state:Dictionary=damage.states[mesh.get_instance_id()];var dug:PackedByteArray=state.dug;var count:int=0
	for b in dug:count+=int(b!=0)
	var wound:MeshInstance3D=state.wound
	assert(count>0 and mesh.mesh.get_surface_count()==0 and wound.mesh.get_surface_count()==1)
	var a:Array=wound.mesh.surface_get_arrays(0);var colors:PackedColorArray=a[Mesh.ARRAY_COLOR];var red:int=0
	for c in colors:
		if c.r>c.g*3.0:red+=1
	assert(red>0)
	var before:int=count
	damage.hit(mesh,rig,Vector3(0.07,0,0.12),Vector3.FORWARD,1.0)
	count=0
	for b in damage.states[mesh.get_instance_id()].dug:count+=int(b!=0)
	assert(count>before)
	damage.clear(mesh);assert(mesh.mesh==shape)
	print("POLY_VOXEL_PASS removed=",count," triangles=",a[Mesh.ARRAY_VERTEX].size()/3," colored vertices=",red)
	quit()
