extends RefCounted
## Presentation profiles only; native weapon data still controls physical damage.
const Grip=preload("res://scripts/floating_weapon.gd")
const SUPPORTED=["PISTOL","DEAGLE","SHOTGUN","BARETTA","MICRO_UZI","MP5","AK47","M4","SNIPERRIFLE","M40A1"]
var host
var rng:=RandomNumberGenerator.new()
var streams:Dictionary={}
var last_shot:Dictionary={}
var live:Array[Node3D]=[]
func _init(studio)->void:host=studio;rng.randomize()
static func family(name:String)->String:
	match Grip.resolve_model(name):
		"ak47","sniper":return "rifle"
		"smg":return "smg"
		"shotgun":return "shotgun"
		"rpg":return "heavy"
	return "pistol"
static func cadence(name:String)->float:
	match Grip.resolve_model(name):
		"smg":return 0.14
		"ak47":return 0.19
		"sniper":return 0.85
		"shotgun":return 0.72
		"deagle":return 0.38
	return 0.28
func pulse(id:int)->float:
	return maxf(0.0,0.15-(Time.get_ticks_msec()*0.001-float(last_shot.get(id,-100.0))))
func forget(id:int)->void:last_shot.erase(id)
func clear()->void:
	last_shot.clear()
	for node in live:
		if is_instance_valid(node):node.queue_free()
	live.clear()
func flash(id:int,origin:Vector3,dir:Vector3,weapon_name:String)->void:
	if dir.length_squared()<0.01:return
	last_shot[id]=Time.get_ticks_msec()*0.001
	for i in range(live.size()-1,-1,-1):
		if not is_instance_valid(live[i]):live.remove_at(i)
	if live.size()>=20:live.pop_front().queue_free()
	var node:=Node3D.new();host.add_child(node);node.global_transform=Transform3D(Grip.aim_basis(dir),origin);live.append(node)
	var magnitude:float=float({"pistol":0.15,"smg":0.18,"rifle":0.25,"shotgun":0.32,"heavy":0.38}.get(family(weapon_name),0.15))*rng.randf_range(0.85,1.2)
	# Two crossed tapered emissive cones, a short luminous core and fading local light.
	for i in range(2):
		var mesh:=CylinderMesh.new();mesh.top_radius=0.0;mesh.bottom_radius=magnitude*0.35;mesh.height=magnitude*(1.8 if i==0 else 0.95);mesh.radial_segments=5;mesh.rings=1
		var instance:=MeshInstance3D.new();instance.mesh=mesh;instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material:=StandardMaterial3D.new();material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;material.albedo_color=Color(1.0,0.57,0.16,0.86) if i==0 else Color(1.0,0.96,0.72,0.94);material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;material.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
		instance.material_override=material;node.add_child(instance);instance.rotation.x=-PI/2.0;instance.rotation.z=rng.randf_range(-0.3,0.3);instance.position.z=-mesh.height*0.5
	var light:=OmniLight3D.new();light.light_color=Color(1.0,0.68,0.32);light.light_energy=1.8;light.omni_range=2.1;light.shadow_enabled=false;node.add_child(light)
	var tween:Tween=node.create_tween().set_parallel(true);tween.tween_property(node,"scale",Vector3(0.15,0.15,0.42),0.085);tween.tween_property(light,"light_energy",0.0,0.065);tween.chain().tween_callback(node.queue_free)
func audio(origin:Vector3,family_name:String,volume:float)->void:
	var path:String="res://assets/sfx/gun_"+family_name+"_%d.wav"%rng.randi_range(0,2)
	if not streams.has(path):
		var stream:AudioStream=null
		if ResourceLoader.exists(path):stream=ResourceLoader.load(path) as AudioStream
		if stream==null and FileAccess.file_exists(path):stream=AudioStreamWAV.load_from_file(path)
		streams[path]=stream
	var audio_stream:AudioStream=streams[path]
	if audio_stream==null:return
	var player:=AudioStreamPlayer3D.new();player.stream=audio_stream;player.volume_db=volume;player.pitch_scale=rng.randf_range(0.96,1.04);player.unit_size=5.0;player.max_distance=65.0
	host.add_child(player);player.global_position=origin;player.finished.connect(player.queue_free);player.play()
