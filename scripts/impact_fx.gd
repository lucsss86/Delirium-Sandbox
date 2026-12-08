extends RefCounted
## Mobile raster adaptation of Playroom's BloodPix pool: original count/size/lifetimes.
## Native ragdoll remains unchanged. This does not implement Bevy's voxel surface removal.
const MAX := 400
const LIFE := 6.0
const POOL_LIFE := 40.0
const SIZE := 0.035
const SPLAT := 0.3
var owner:Node3D
var enabled:=true
var pools:=true
var drops:Array[Dictionary]=[]
var mesh:BoxMesh
var shades:Array[StandardMaterial3D]=[]
var splats:Array[ArrayMesh]=[]
var pool_material:StandardMaterial3D
func _init(root:Node3D)->void:
	owner=root
	mesh=BoxMesh.new();mesh.size=Vector3.ONE*SIZE
	pool_material=StandardMaterial3D.new();pool_material.vertex_color_use_as_albedo=true;pool_material.roughness=0.25;pool_material.cull_mode=BaseMaterial3D.CULL_DISABLED
	for c in [Color(0.75,0.02,0.03),Color(0.55,0.0,0.02),Color(0.95,0.12,0.08)]:
		var m:=StandardMaterial3D.new();m.albedo_color=c;m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;shades.append(m)
func emit(at:Vector3,dir:Vector3,count:int)->void:
	if not enabled:return
	for i in range(count):
		if drops.size()>=MAX:
			var oldest:Dictionary=drops.pop_front();oldest["node"].queue_free()
		var node:=MeshInstance3D.new();node.mesh=mesh;node.material_override=shades[i%3];node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;owner.add_child(node);node.position=at
		var v:=dir.normalized()*randf_range(0.4,2.4)+Vector3(randf_range(-1,1),randf_range(0.3,1.5),randf_range(-1,1))
		drops.append({"node":node,"v":v,"age":0.0,"landed":false})
var blunt_nodes:Array[Node3D]=[]
func emit_blunt(at:Vector3,normal:Vector3,speed:float)->void:
	if not is_instance_valid(owner):return
	while blunt_nodes.size()>0 and not is_instance_valid(blunt_nodes[0]):blunt_nodes.pop_front()
	if blunt_nodes.size()>=16:
		var old:Node3D=blunt_nodes.pop_front()
		if is_instance_valid(old):old.queue_free()
	var root:=Node3D.new();owner.add_child(root);root.global_position=at;blunt_nodes.append(root)
	var n:Vector3=normal.normalized() if normal.length_squared()>0.01 else Vector3.UP
	var axis:Vector3=n.cross(Vector3.UP).normalized()
	if axis.length_squared()<0.01:axis=Vector3.RIGHT
	var other:Vector3=n.cross(axis).normalized()
	var power:float=clampf(speed/7.0,0.35,1.0)
	var mat:=StandardMaterial3D.new();mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;mat.albedo_color=Color(0.91,0.88,0.78);mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	var flash:=MeshInstance3D.new();var ball:=SphereMesh.new();ball.radius=0.045;ball.height=0.09;ball.radial_segments=8;ball.rings=4;flash.mesh=ball;flash.material_override=mat;flash.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;root.add_child(flash)
	var tween:Tween=root.create_tween().set_parallel(true)
	tween.tween_property(flash,"scale",Vector3.ONE*(1.5+power),0.12)
	for i in range(6):
		var spark:=MeshInstance3D.new();var cube:=BoxMesh.new();cube.size=Vector3(0.018,0.018,0.06);spark.mesh=cube;spark.material_override=mat;spark.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;root.add_child(spark)
		var angle:float=TAU*float(i)/6.0
		var d:Vector3=(n*0.45+axis*cos(angle)+other*sin(angle)).normalized()
		spark.look_at(spark.global_position+d,Vector3.RIGHT if absf(d.dot(Vector3.UP))>0.98 else Vector3.UP)
		tween.tween_property(spark,"position",d*(0.13+0.23*power),0.18)
		tween.tween_property(spark,"scale",Vector3.ONE*0.15,0.18)
	tween.tween_property(mat,"albedo_color:a",0.0,0.18)
	tween.chain().tween_callback(root.queue_free)
func tick(dt:float)->void:
	for i in range(drops.size()-1,-1,-1):
		var d:Dictionary=drops[i]
		var node:MeshInstance3D=d["node"]
		d["age"]=float(d["age"])+dt
		var landed:bool=d["landed"]
		var life:float=POOL_LIFE if landed and pools else LIFE
		if float(d["age"])>life or not enabled or (landed and not pools):
			node.queue_free();drops.remove_at(i);continue
		if not landed:
			var v:Vector3=d["v"]+Vector3.DOWN*9.81*dt
			var next:=node.position+v*dt
			var hit:=owner.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(node.position,next))
			if not hit.is_empty() or next.y<=0.003:
				if not pools:
					node.queue_free();drops.remove_at(i);continue
				var at:Vector3=hit.get("position",Vector3(next.x,0.003,next.z))
				var normal:Vector3=hit.get("normal",Vector3.UP)
				if normal.length_squared()<0.0001:normal=Vector3.UP
				normal=normal.normalized()
				node.position=at+normal*0.003
				node.quaternion=Quaternion(Vector3.UP,normal)
				if splats.is_empty():
					for variant_index in range(8):splats.append(_pixel_splat(variant_index))
				node.mesh=splats[i%8]
				node.material_override=pool_material
				d["landed"]=true;d["v"]=Vector3.ZERO;d["age"]=0.0
			else:node.position=next;d["v"]=v
		else:
			var spread:=0.35+0.65*(1.0-pow(1.0-clampf((float(d["age"])-0.3)/1.2,0,1),2.0))
			var k:=SPLAT*spread*(0.35 if not pools else 1.0)*clampf(life-float(d["age"]),0.05,1)
			node.scale=Vector3(k,k,k)
func clear()->void:
	for d in drops:d["node"].queue_free()
	drops.clear()

# Same 12-pixel stepped splat idea as Delirium's splat_mesh. The original
# deterministic organic profile and discrete depth levels are retained here.
func _pixel_splat(seed:int)->ArrayMesh:
	var rng:=RandomNumberGenerator.new();rng.seed=seed*2654435761+12345
	var n:=12
	var waves:Array[Vector3]=[];var spikes:Array[Vector3]=[]
	for k in range(3):waves.append(Vector3(2+k*2+floor(rng.randf()*2),0.08/(1+k*0.5)*(0.5+rng.randf()),rng.randf()*TAU))
	for k in range(3+rng.randi_range(0,3)):spikes.append(Vector3(rng.randf()*TAU,0.08+rng.randf()*0.15,0.12+rng.randf()*0.12))
	var depths:=PackedInt32Array();depths.resize(n*n)
	for y in range(n):
		for x in range(n):
			var c:Vector2=(Vector2(x,y)+Vector2.ONE*0.5)/n-Vector2.ONE*0.5
			var angle:=c.angle();var w:=0.0;var sp:=0.0
			for v in waves:w+=v.y*sin(v.x*angle+v.z)
			for v in spikes:sp+=v.y*exp(-pow(absf(wrapf(angle-v.x,-PI,PI))/v.z,2))
			if c.length()<minf(0.46,0.24*(1+w)+sp):depths[y*n+x]=4
	for level in range(1,4):
		var old:=depths.duplicate()
		for y in range(n):
			for x in range(n):
				if old[y*n+x]<=level:continue
				var neighbors: Array[Vector2i] = [
					Vector2i(1, 0), Vector2i(-1, 0),
					Vector2i(0, 1), Vector2i(0, -1)
				]
				for d in neighbors:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= n or q.y >= n or old[q.y*n+q.x] < level:
						depths[y*n+x] = level
						break
	var tool:=SurfaceTool.new();tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shades2: Array[Color]=[Color8(40,0,2),Color8(125,3,9),Color8(104,0,6),Color8(86,0,5)]
	for y in range(n):
		for x in range(n):
			var d:int=depths[y*n+x]
			if d==0:continue
			var a:=Vector3(float(x)/n-0.5,d*0.005,float(y)/n-0.5)
			var b:=a+Vector3(1.0/n,0,0);var c:=a+Vector3(1.0/n,0,1.0/n);var e:=a+Vector3(0,0,1.0/n)
			for v in [a,b,c,a,c,e]:tool.set_normal(Vector3.UP);tool.set_color(shades2[d-1]);tool.add_vertex(v)
	return tool.commit()
