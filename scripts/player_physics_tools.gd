extends RefCounted
const GripModel=preload("res://scripts/floating_weapon.gd")
## Player-only camera and physical tool overlay. No modification to the native solver.
var host
var sandbox
var first_person:bool=false
var fp_actor:=-1
var fp_nodes:Dictionary={}
var fp_hidden:Array=[]
var fp_weight:=0.0
const FP_BODY_LAYER:int=1<<19
var fp_skin:MeshInstance3D
var fp_skin_layers:int=1
var fp_camera:Camera3D
var fp_camera_mask:int=0
var fp_arms:MeshInstance3D
var fp_gun_mesh:Node3D
var fp_gun_rest:=Vector3.ZERO
# The local armed viewmodel is a presentation-only copy; native bodies and
# world-space grips keep their exact physical transforms.
var fp_armed_skeleton:Skeleton3D
var fp_armed_weapon:Node3D
var fp_armed_source:Node3D
var fp_armed_layers:Dictionary={}
var crouched:bool=false
var fire_held:bool=false
var retry_fire:float=0.0
var look_clock:float=0.0
var crouch_blend:float=0.0
var rotation_axis:Vector3=Vector3.UP
var rotation_time:float=0.0
var rotation_direction:float=1.0
# Shared view limits: neck/head only, no idle spine or pelvis steering.
const LOOK_YAW:float=PI/3.0
const LOOK_UP:float=40.0*PI/180.0
const LOOK_DOWN:float=82.0*PI/180.0
const EYE_CLEARANCE:float=0.018
const MOVE_TURN_RATE:float=5.8
var movement_turn_actor:int=-1
var movement_turn_clock:float=0.0
var movement_impulse_actor:int=-1
var head_track_actor:int=-1
var head_track_offset:=Vector2.ZERO
var active_actor:int=-1
var pose_owned:bool=false
var gun:Node3D
var toolgun_screen:Label3D
var toolgun_model:Node3D
var outline:MeshInstance3D
var outline_mesh:ImmediateMesh
var line_mat:StandardMaterial3D
var beam_visual:MeshInstance3D
var reticle:Label
func _init(studio,controller)->void:
	host=studio;sandbox=controller
func active()->bool:
	return host.player_mode and not host.free_move and not host.taxi_drive and sandbox._alive(sandbox.hero)
func equipped()->bool:
	return active() and sandbox.equipped=="Physgun" and host.tool=="Grab"
func facing_reference(id:int,f:PackedFloat32Array)->float:
	if host.session_mode==5 and host.offboard_sandbox!=null and host.offboard_sandbox.owns(id):return wrapf(host.offboard_sandbox.core.yaw+PI,-PI,PI)
	if host.recovery.active(id):
		var state:Dictionary=host.recovery.states.get(id,{})
		if state.has("view_heading"):return float(state["view_heading"])
	# Shoulder line is much less noisy than the swinging thigh pair.
	var side:Vector3=sandbox.brain._p(f,18)-sandbox.brain._p(f,14)
	if Vector2(side.x,side.z).length_squared()>0.01:return atan2(-side.z,side.x)
	return host.recovery._body_heading(f)
static func limited_angles(facing:float,yaw:float,pitch:float)->Vector2:
	return Vector2(facing+clampf(wrapf(yaw-facing,-PI,PI),-LOOK_YAW,LOOK_YAW),clampf(pitch,-LOOK_UP,LOOK_DOWN))
static func view_vector(angles:Vector2)->Vector3:
	return Vector3(-sin(angles.x)*cos(angles.y),-sin(angles.y),-cos(angles.x)*cos(angles.y))
func view_angles(id:int,f:PackedFloat32Array)->Vector2:
	if host.session_mode==5:
		var facing:float=facing_reference(id,f)
		var limit:float=PI/4 if sandbox.equipped in ["Physgun","Gun","Toolgun"] else deg_to_rad(75)
		return Vector2(facing+clampf(wrapf(host.yaw-facing,-PI,PI),-limit,limit),clampf(host.pitch,-deg_to_rad(55),deg_to_rad(84)))
	return limited_angles(facing_reference(id,f),host.yaw,host.pitch)
func tracked_view(id:int,f:PackedFloat32Array)->Vector3:
	var facing:float=facing_reference(id,f)
	return view_vector(limited_angles(facing,facing+head_track_offset.x,head_track_offset.y)) if head_track_actor==id else view_vector(view_angles(id,f))
func update_head_tracking(id:int,f:PackedFloat32Array,dt:float)->void:
	if head_track_actor!=id:
		head_track_actor=id;head_track_offset=Vector2.ZERO
	var facing:float=facing_reference(id,f)
	var angles:Vector2=view_angles(id,f)
	var goal:=Vector2(wrapf(angles.x-facing,-PI,PI),angles.y)
	head_track_offset.x=move_toward(head_track_offset.x,goal.x,dt*6.0)
	head_track_offset.y=move_toward(head_track_offset.y,goal.y,dt*5.0)
func limit_camera_input()->void:
	# Sandbox offboard uses the same unrestricted input heading in both views.
	# The character head/spine are still limited by sandbox_offboard_mode.overlay.
	if host.session_mode==5:return
	if not first_person or not active():return
	var id:int=sandbox.hero
	var f:PackedFloat32Array=host.runtime.part_frames(id)
	if f.size()!=147 or host.runtime.is_severed(id,12):return
	var angles:Vector2=view_angles(id,f)
	host.yaw=wrapf(angles.x,-PI,PI);host.pitch=angles.y
func eye_camera()->bool:
	if not first_person or not active():return false
	var id:int=sandbox.hero
	var f:PackedFloat32Array=host.agents[id].get("rendered_frames",PackedFloat32Array())
	if f.size()!=147:f=host.runtime.part_frames(id)
	if f.size()!=147 or host.runtime.is_severed(id,12):return false
	var angles:Vector2=Vector2(host.yaw,host.pitch) if host.session_mode==5 else view_angles(id,f)
	if host.session_mode!=5:
		host.yaw=wrapf(angles.x,-PI,PI);host.pitch=angles.y
	var head:Vector3=sandbox.brain._p(f,12)
	var direction:Vector3=view_vector(angles)
	# Position and view orientation are separate. Never lower the camera when looking down.
	var horizontal:=Vector3(-sin(angles.x),0.0,-cos(angles.x))
	var part:Dictionary=host.agents[id]["rig"][12]
	var native_axis:Vector3=host.recovery._q(f,12)*Vector3.UP
	var axis:=Vector3(native_axis.x,native_axis.z,-native_axis.y)
	var clearance:float=float(part["radius"])+float(part.get("half",0.0))*absf(axis.dot(horizontal))+EYE_CLEARANCE
	host.cam.global_position=head+horizontal*clearance
	host.cam.look_at(host.cam.global_position+direction,Vector3.UP)
	return true
func _restore_fp_gun()->void:
	if is_instance_valid(fp_gun_mesh):fp_gun_mesh.position=fp_gun_rest
	fp_gun_mesh=null
func _clear_armed_view()->void:
	for item in fp_armed_layers:
		if is_instance_valid(item):item.layers=fp_armed_layers[item]
	fp_armed_layers.clear();fp_armed_source=null
	if is_instance_valid(fp_armed_weapon):fp_armed_weapon.hide();fp_armed_weapon.queue_free()
	fp_armed_weapon=null
	if is_instance_valid(fp_armed_skeleton):fp_armed_skeleton.queue_free()
	fp_armed_skeleton=null
func _clear_fp_visual()->void:
	_clear_armed_view()
	_restore_fp_gun()
	if is_instance_valid(fp_skin):fp_skin.layers=fp_skin_layers
	if is_instance_valid(fp_camera):fp_camera.cull_mask=fp_camera_mask
	if is_instance_valid(fp_arms):fp_arms.hide();fp_arms.queue_free()
	fp_skin=null;fp_camera=null;fp_arms=null
	for item in fp_hidden:
		if is_instance_valid(item):item.show()
	fp_hidden.clear()
	for item in fp_nodes.values():
		if is_instance_valid(item):item.queue_free()
	fp_nodes.clear();fp_actor=-1;fp_weight=0.0
func _imported_first_person(a:Dictionary)->bool:
	var data:Dictionary=a.get("als_skin",{})
	var mesh:MeshInstance3D=data.get("mesh") if not data.is_empty() else null
	if not is_instance_valid(mesh):return false
	if fp_skin!=mesh or fp_camera!=host.cam:
		_clear_armed_view()
		if is_instance_valid(fp_skin):fp_skin.layers=fp_skin_layers
		if is_instance_valid(fp_camera):fp_camera.cull_mask=fp_camera_mask
		if is_instance_valid(fp_arms):fp_arms.hide();fp_arms.queue_free()
		fp_skin=mesh;fp_skin_layers=mesh.layers;fp_camera=host.cam;fp_camera_mask=fp_camera.cull_mask
		fp_skin.layers=FP_BODY_LAYER;fp_camera.cull_mask=fp_camera_mask&~FP_BODY_LAYER
		fp_arms=MeshInstance3D.new();fp_arms.name="ALSFirstPersonArms"
		fp_arms.mesh=host.als_mannequin.first_person_mesh();fp_arms.skin=data.fit.skin
		fp_arms.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		a.root.add_child(fp_arms);fp_arms.skeleton=fp_arms.get_path_to(data.skeleton)
		fp_arms.custom_aabb=mesh.custom_aabb
	# For an ordinary held firearm, render a local copy of the live arm pose
	# and gun together. Long stocks otherwise intersect the eye on this rig.
	var off=host.offboard_sandbox
	var gun:Variant=a.get("held_weapon_visual")
	var visual:Node3D=null
	var armed:bool=sandbox.equipped=="Gun" and is_instance_valid(gun) and gun.has_meta("held_grip") and off!=null and off.owns(sandbox.hero) and not off.special_pose and not host._xray_actor(sandbox.hero)
	if armed:
		for child in gun.get_children():
			if child is GripModel:visual=child;break
	if is_instance_valid(visual):
		if fp_armed_source!=visual or not is_instance_valid(fp_armed_skeleton):
			_clear_armed_view()
			fp_armed_source=visual
			fp_armed_skeleton=Skeleton3D.new();fp_armed_skeleton.name="ALSArmedViewSkeleton";a.root.add_child(fp_armed_skeleton)
			for i in range(21):
				fp_armed_skeleton.add_bone("native_"+str(i));fp_armed_skeleton.set_bone_pose_scale(i,data.fit.sizes[i])
			fp_arms.skeleton=fp_arms.get_path_to(fp_armed_skeleton)
			fp_armed_weapon=GripModel.new();fp_armed_weapon.name="ALSArmedViewWeapon";a.root.add_child(fp_armed_weapon);fp_armed_weapon.set_model(visual.model)
			for item in visual.get_children():
				if item is GeometryInstance3D:fp_armed_layers[item]=item.layers;item.layers=FP_BODY_LAYER
			for item in fp_armed_weapon.get_children():
				if item is GeometryInstance3D:item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pistol:bool=visual.model in ["pistol","deagle","taser"]
		var arm_scale:float=clampf(float(a.rig[18].half)/maxf(.001,float(host.als_mannequin.authored_rig[18].half)),.65,1.55)
		# Camera-space translation of the entire assembly preserves hand contact.
		# It does not modify the physical gun, hit detection, or the actual aim ray.
		var shift:Vector3=host.cam.global_basis*Vector3(0.025,-0.025 if pistol else -0.075,-0.12 if pistol else -0.30)*arm_scale
		var physical:Skeleton3D=data.skeleton
		fp_armed_skeleton.global_transform=physical.global_transform;fp_armed_skeleton.global_position+=shift
		fp_arms.global_transform=mesh.global_transform;fp_arms.global_position+=shift
		for i in range(21):
			fp_armed_skeleton.set_bone_pose_position(i,physical.get_bone_pose_position(i))
			fp_armed_skeleton.set_bone_pose_rotation(i,physical.get_bone_pose_rotation(i))
		fp_armed_weapon.global_transform=visual.global_transform;fp_armed_weapon.global_position+=shift
	else:
		if is_instance_valid(fp_armed_skeleton):
			fp_arms.skeleton=fp_arms.get_path_to(data.skeleton);_clear_armed_view()
		if fp_arms.transform!=mesh.transform:fp_arms.transform=mesh.transform
	fp_arms.visible=mesh.visible and not host._xray_actor(sandbox.hero)
	return true
func first_person_visual_tick(dt:float)->void:
	if not first_person or not active() or host.cam==null or not host.agents.has(sandbox.hero):
		if fp_actor>=0:_clear_fp_visual()
		return
	var id:int=sandbox.hero;var a:Dictionary=host.agents[id]
	if fp_actor!=id:_clear_fp_visual();fp_actor=id
	var f:PackedFloat32Array=a.get("rendered_frames",PackedFloat32Array())
	if f.size()!=147:f=host.runtime.part_frames(id)
	if f.size()!=147 or host.runtime.is_severed(id,12):_clear_fp_visual();return
	if _imported_first_person(a):return
	if host.session_mode!=5:return
	var parts:Array=a["nodes"]
	# Hide the head and its facial mesh from the local camera, not the body.
	for face_part in [parts[12]]+a.get("face",[]):
		if is_instance_valid(face_part):
			face_part.hide()
			if not fp_hidden.has(face_part):fp_hidden.append(face_part)
	var off=host.offboard_sandbox
	var ready:bool=off!=null and off.owns(id) and not off.special_pose and not host._xray_actor(id)
	var gun_body:Variant=a.get("held_weapon_visual")
	var gun_view:bool=ready and sandbox.equipped=="Gun" and is_instance_valid(gun_body) and not host.runtime.is_severed(id,18) and not host.runtime.is_severed(id,19) and not host.runtime.is_severed(id,20)
	var tool_view:bool=ready and sandbox.equipped in ["Physgun","Toolgun"] and not host.runtime.is_severed(id,20)
	var using_viewmodel:bool=ready and (sandbox.equipped=="Fists" or gun_view or tool_view)
	if not gun_view:_restore_fp_gun()
	fp_weight=move_toward(fp_weight,1.0 if using_viewmodel else 0.0,dt*9.0)
	# While ragdolling use the real limbs. Armed viewmodels retain real hand/muzzle alignment.
	if not using_viewmodel:
		for i in [14,15,16,18,19,20]:
			if fp_nodes.has(i) and is_instance_valid(fp_nodes[i]):fp_nodes[i].hide()
			if fp_hidden.has(parts[i]):parts[i].show();fp_hidden.erase(parts[i])
		return
	var camera:Transform3D=host.cam.global_transform
	# Armed arms and weapon share the same physical transform. No extra camera-space offset.
	var gun_shift:=Vector3.ZERO
	if gun_view:
		var visual:Node3D=null
		for child in gun_body.get_children():
			if child is GripModel:visual=child;break
		if visual!=null:
			if fp_gun_mesh!=visual:
				_restore_fp_gun();fp_gun_mesh=visual;fp_gun_rest=visual.position
			visual.position=fp_gun_rest
		else:_restore_fp_gun()
	var adjusted:PackedFloat32Array=f.duplicate()
	var moving:bool=off.core.mode in ["Walk","Run","Sprint"]
	for upper in [14,18]:
		if host.runtime.is_severed(id,upper) or host.runtime.is_severed(id,upper+1) or host.runtime.is_severed(id,upper+2):
			for i in range(upper,upper+3):
				if fp_nodes.has(i) and is_instance_valid(fp_nodes[i]):fp_nodes[i].hide()
				if fp_hidden.has(parts[i]):parts[i].show();fp_hidden.erase(parts[i])
			continue
		if not gun_view and not tool_view:
			var hand:Vector3=off.world(host.recovery._p(f,upper+2))
			var local:Vector3=camera.affine_inverse()*hand
			# Bring naturally swinging wrists into the lower peripheral view, preserving the
			# original animation's left/right and vertical swing. Punches keep real extension.
			var shift:float=0.19 if moving else 0.18
			if not off.gta_strike.is_empty():shift=0.065
			if host.pitch>0.50:shift*=clampf(1.0-(host.pitch-0.50),0.15,1.0)
			local.z-=shift*fp_weight
			if moving and off.gta_strike.is_empty():
				# Camera-facing wrist bias is blended with the live run swing, not a static fist rig.
				local.z=lerpf(local.z,minf(local.z,-0.47),0.65*fp_weight)
				local.y=lerpf(local.y,maxf(local.y,-0.40),0.45*fp_weight)
			if not moving and off.gta_strike.is_empty():
				local.x+=(-0.045 if upper==14 else 0.045)*fp_weight
				local.y-=0.025*fp_weight
			var goal:Vector3=camera*local
			adjusted=off.arm(adjusted,upper,goal,Vector3.DOWN+camera.basis.x*(-0.25 if upper==14 else 0.25))
		for i in range(upper,upper+3):
			var original:MeshInstance3D=parts[i]
			if not fp_nodes.has(i):
				var mesh:=MeshInstance3D.new();mesh.name="FPArm_%d"%i;mesh.mesh=original.mesh;mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				host.add_child(mesh);fp_nodes[i]=mesh
			var model:MeshInstance3D=fp_nodes[i]
			model.material_override=original.material_override
			model.global_transform=Transform3D(Basis(Quaternion(Vector3.RIGHT,-PI/2.0)*host.recovery._q(adjusted,i)),off.world(host.recovery._p(adjusted,i))+gun_shift)
			model.show();original.hide()
			if not fp_hidden.has(original):fp_hidden.append(original)
func release_movement_turn()->void:
	if movement_turn_actor>=0:
		var id:int=movement_turn_actor
		movement_turn_actor=-1;movement_turn_clock=0.0
		if host.agents.has(id) and not sandbox.brain.blocked(id) and not sandbox.brain.actions.has(id):
			host.runtime.message(id,"bodyBalance useBodyTurn=false")
func movement_facing(id:int,move:Vector2,f:PackedFloat32Array,dt:float)->void:
	# Travel and facing are separate: backward and strafe input keep camera-facing balance.
	if not active() or id!=sandbox.hero or f.size()!=147 or move.length()<0.12 or not host.runtime.is_balancing(id):
		release_movement_turn();return
	if movement_turn_actor!=id:
		release_movement_turn();movement_turn_actor=id;movement_turn_clock=0.0
	movement_turn_clock-=dt
	if movement_turn_clock>0.0:return
	movement_turn_clock=0.045
	var at:Vector3=sandbox.brain._p(f,0)+Vector3(-sin(host.yaw),0.0,-cos(host.yaw))*3.0
	host.runtime.message(id,"bodyBalance useBodyTurn=true bodyTurnTimeout=0.24 useHeadLook=false headLookPos="+sandbox.brain._v(at))
func begin_simulation_tick()->void:
	movement_impulse_actor=-1
func before_native_step()->int:
	# apply_impulse also queues the SDK look-at-impact extra. Suppress only that
	# extra for this voluntary movement step; all injury/balance reactions remain.
	var id:int=movement_impulse_actor
	if id<0 or not active() or id!=sandbox.hero or sandbox.brain.blocked(id):return -1
	var flags:int=host._effective_reaction_flags()
	if (flags&8)==0:return -1
	host.runtime.reaction_flags(id,flags&~8)
	return id
func after_native_step(id:int)->void:
	if id>=0 and host.agents.has(id):host.runtime.reaction_flags(id,host._effective_reaction_flags())
func center_screen()->Vector2:
	return host.render_image.get_global_rect().get_center()
func set_fire(on:bool)->void:
	if not on:
		fire_held=false
		host._end_pointer()
		return
	if not equipped() or fire_held:return
	fire_held=true;retry_fire=0.15
	host._begin_pointer(center_screen())
func clear_input()->void:
	fire_held=false;rotation_time=0.0;crouched=false;retry_fire=0.0
func reset()->void:
	_clear_fp_visual();clear_input();first_person=false;crouch_blend=0.0
	head_track_actor=-1;head_track_offset=Vector2.ZERO
	release_movement_turn()
	_release_pose()
	if is_instance_valid(gun):gun.hide()
	if is_instance_valid(toolgun_model):toolgun_model.hide()
	if is_instance_valid(outline):outline.hide()
	if is_instance_valid(beam_visual):beam_visual.hide()
	if is_instance_valid(reticle):reticle.hide()
func owns(id:int)->bool:return pose_owned and active_actor==id
func _release_pose()->void:
	if pose_owned and host.agents.has(active_actor) and not sandbox.brain.blocked(active_actor) and not sandbox.brain.actions.has(active_actor) and not sandbox.brain.manual_active.has(active_actor) and not sandbox.brain.player_aiming.has(active_actor):
		host.runtime.follow_mask(active_actor,PackedFloat32Array(),0.0,0.0,0.0)
	pose_owned=false;active_actor=-1
func crouch_pose(id:int,out:PackedFloat32Array,f:PackedFloat32Array,amount:float,dt:float,deep:bool=false)->void:
	var brain=sandbox.brain
	var heading:float=host.recovery._body_heading(f)
	var forward:=Vector3(-sin(heading),0,-cos(heading))
	# Flex thighs/shins using the actual limb lengths, without teleporting the rig.
	for upper in [1,4]:
		if host.runtime.is_severed(id,upper) or host.runtime.is_severed(id,upper+2):continue
		var thigh:Vector3=brain._p(f,upper)
		var foot:Vector3=brain._p(f,upper+2)
		var length:float=thigh.distance_to(brain._p(f,upper+1))+brain._p(f,upper+1).distance_to(foot)
		var goal:Vector3=thigh+(foot-thigh).normalized()*maxf(0.14,length*(1.0-(0.50 if deep else 0.22)*amount))
		brain._arm_pose(out,f,upper,goal,forward)
		var j:int=(upper+2)*7+3
		for k in range(4):out[j+k]=f[j+k]
	if host.recovery.feet_supported(id,f):
		var hip:Vector3=brain._p(f,0)
		var foot_y:float=minf(brain._p(f,3).y,brain._p(f,6).y)
		var rest:Dictionary=host.agents[id]
		if not rest.has("crouch_height"):rest["crouch_height"]=clampf(hip.y-foot_y,0.35,1.2)
		var target:float=float(rest["crouch_height"])-(0.40 if deep else 0.18)*amount
		var velocity:Vector3=host.runtime.velocity(id)
		var force:float=clampf((target-(hip.y-foot_y))*300.0-velocity.y*35.0,-120.0,65.0)
		host.runtime.impulse(id,0,hip,Vector3.UP*force*dt)
func overlay(id:int,out:PackedFloat32Array,f:PackedFloat32Array,dt:float)->void:
	# Hands/crouching must not rotate the torso simply because the camera moved.
	if crouched:crouch_pose(id,out,f,1.0,dt)
	else:host.agents[id].erase("crouch_height")
func tick(dt:float,move:Vector2)->void:
	if not active():head_track_actor=-1;release_movement_turn();_release_pose();return
	var id:int=sandbox.hero
	var brain=sandbox.brain
	crouch_blend=move_toward(crouch_blend,1.0 if crouched else 0.0,dt*4.0)
	if brain.blocked(id) or brain.actions.has(id) or brain.restrained.has(id) or host.recovery.rising(id) or host.recovery.action_states.has(id):release_movement_turn();_release_pose();return
	var f:PackedFloat32Array=host.runtime.part_frames(id)
	if f.size()!=147 or host.runtime.is_severed(id,12):release_movement_turn();_release_pose();return
	if host.runtime.is_fallen(id) and not (crouched and (brain._p(f,12)-brain._p(f,0)).normalized().y>0.65):release_movement_turn();_release_pose();return
	update_head_tracking(id,f,dt)
	var direction:Vector3=tracked_view(id,f)
	var at:Vector3=brain._p(f,12)+direction*5.0
	if brain.physical(id) or brain.player_aiming.has(id):movement_facing(id,move,f,dt)
	else:release_movement_turn()
	look_clock+=dt
	if look_clock>=0.05:
		look_clock=0.0
		if brain.physical(id) or brain.player_aiming.has(id) or not host.recovery.active(id):brain._look(id,at)
	# Native physical player owns these overlays. Original animation mode retains its own pose.
	if not brain.physical(id) or host.recovery.active(id) or brain.player_aiming.has(id) or brain.manual_active.has(id):
		pose_owned=false;active_actor=-1;return
	var out:PackedFloat32Array=f.duplicate()
	var holding_gun:bool=equipped() and not host.runtime.is_severed(id,20)
	if holding_gun:
		direction=tracked_view(id,f)
		var side:Vector3=(brain._p(f,18)-brain._p(f,14)).normalized()
		var right:Vector3=brain._p(f,18)+direction*0.31-Vector3.UP*0.07
		brain._arm_pose(out,f,18,right,side-Vector3.UP)
		if not host.runtime.is_severed(id,16):brain._arm_pose(out,f,14,right+direction*0.09-side*0.10,-side-Vector3.UP)
	overlay(id,out,f,dt)
	if holding_gun or crouched:
		if holding_gun and not crouched:
			host.runtime.follow_arms(id,out,0.65)
		else:host.runtime.stable_pose(id,out,0.60 if holding_gun else 0.0,0.68,0.0)
		pose_owned=true;active_actor=id
	else:_release_pose()
func animated_active(id:int)->bool:
	return active() and id==sandbox.hero and host.session_mode==1 and not sandbox.brain.player_aiming.has(id)
func animated_body_heading(id:int,old:float,dt:float,moving:bool)->float:
	if not animated_active(id) or not moving:return old
	return old+clampf(wrapf(host.yaw-old,-PI,PI),-dt*MOVE_TURN_RATE,dt*MOVE_TURN_RATE)
func directional_clip(move:Vector2,gait:String)->String:
	if absf(move.x)>absf(move.y):return "combat_walk_strafe_r" if move.x>0.0 else "combat_walk_strafe_l"
	if move.y<0.0:return "combat_walk_strafe_b"
	return gait
func _reattach(out:PackedFloat32Array,base:PackedFloat32Array,rig:Array,i:int,explicit_rotation:bool)->void:
	var recovery=host.recovery
	var parent:int=int(rig[i]["parent"])
	var parent_q:Quaternion=recovery._q(out,parent)
	var q:Quaternion=recovery._q(out,i)
	if not explicit_rotation:q=(parent_q*recovery._q(base,parent).inverse()*recovery._q(base,i)).normalized()
	var anchor:Array=rig[i]["anchor_parent"];var own:Array=rig[i]["anchor"]
	var at:Vector3=recovery._p(out,parent)+parent_q*Vector3(anchor[0],anchor[1],anchor[2])-q*Vector3(own[0],own[1],own[2])
	recovery._write(out,i,at,q)
func animated_overlay(id:int,base:PackedFloat32Array)->PackedFloat32Array:
	if not animated_active(id) or base.size()!=147:return base
	var brain=sandbox.brain
	var recovery=host.recovery
	var out:PackedFloat32Array=base.duplicate()
	var rig:Array=host.agents[id]["rig"]
	var shoulder:Vector3=brain._p(base,18)-brain._p(base,14)
	var view:Vector3=tracked_view(id,base)
	# Resolve head-forward from the rig's neutral pose; rotate only neck and head.
	if not host.runtime.is_severed(id,12):
		var left:Array=rig[14]["frame"]["pos"];var right:Array=rig[18]["frame"]["pos"]
		var side:=Vector3(float(right[0])-float(left[0]),float(right[1])-float(left[1]),0.0).normalized()
		var bind:Array=rig[12]["frame"]["rot"]
		var bind_q:=Quaternion(bind[0],bind[1],bind[2],bind[3]).normalized()
		var local_forward:Vector3=bind_q.inverse()*Vector3(-side.y,side.x,0.0)
		var head_q:Quaternion=recovery._q(base,12)
		var current:Vector3=(head_q*local_forward).normalized()
		var goal:Vector3=brain._native_vec(view).normalized()
		if current.length_squared()>0.1 and goal.length_squared()>0.1:
			var delta:=Quaternion(current,goal).normalized()
			var neck_delta:Quaternion=Quaternion.IDENTITY.slerp(delta,0.45)
			var neck_q:Quaternion=(neck_delta*recovery._q(base,11)).normalized()
			var desired:Quaternion=(delta*head_q).normalized()
			recovery._write(out,11,recovery._p(base,11),neck_q)
			_reattach(out,base,rig,11,true)
			recovery._write(out,12,recovery._p(base,12),desired)
			_reattach(out,base,rig,12,true)
	if equipped() and not host.runtime.is_severed(id,20):
		view=tracked_view(id,base)
		var side:Vector3=shoulder.normalized();var goal:Vector3=brain._p(base,18)+view*0.31-Vector3.UP*0.07
		brain._arm_pose(out,base,18,goal,side-Vector3.UP)
		for i in [18,19,20]:_reattach(out,base,rig,i,i!=20)
		if not host.runtime.is_severed(id,16):
			brain._arm_pose(out,base,14,goal+view*0.09-side*0.10,-side-Vector3.UP)
			for i in [14,15,16]:_reattach(out,base,rig,i,i!=16)
	if crouch_blend>0.001:
		# Lower the authored root and solve both leg chains back to their original ankles.
		var amount:float=crouch_blend*0.13
		var floor_height:float=recovery._floor(out)
		out=recovery._shift_z(out,-amount)
		out=recovery._foot_ik(out,floor_height,host.get_world_3d())
	return out
func rotate(axis:Vector3,angle:float)->void:
	if not host._holding():return
	rotation_axis=axis.normalized();rotation_direction=signf(angle);rotation_time=0.22
func rotate_tick(dt:float)->void:
	if not equipped():return
	retry_fire=maxf(0.0,retry_fire-dt)
	if fire_held and not host._holding() and not host.queued_pointer and retry_fire<=0.0:
		retry_fire=0.15;host._begin_pointer(center_screen())
	if not host._holding():return
	var pressed:Dictionary=host.mobile_hud.pressed_actions if host.mobile_hud!=null else {}
	if pressed.has("Near"):host._phys_distance(-dt*1.8)
	if pressed.has("Far"):host._phys_distance(dt*1.8)
	if pressed.has("Rotate") or PCBindings.down("rotate"):rotate(Vector3.UP,1.0)
	if pressed.has("Tilt") or PCBindings.down("tilt"):rotate(host.cam.global_basis.x,1.0)
	if PCBindings.down("rotate_reverse"):rotate(Vector3.UP,-1.0)
	if PCBindings.down("tilt_reverse"):rotate(host.cam.global_basis.x,-1.0)
	if rotation_time<=0.0:return
	rotation_time=maxf(0.0,rotation_time-dt)
	if is_instance_valid(host.drag_prop):
		var prop:RigidBody3D=host.drag_prop
		var desired:Vector3=rotation_axis*rotation_direction*2.0
		prop.apply_torque_impulse((desired-prop.angular_velocity).limit_length(3.0)*prop.mass*0.28*dt)
	elif host.agents.has(host.drag_id):
		var id:int=host.drag_id
		var part:int=host.drag_part
		var f:PackedFloat32Array=host.runtime.part_frames(id)
		if f.size()!=147 or part<0 or part>=21:return
		var center:Vector3=sandbox.brain._p(f,part)
		var lever:Vector3=rotation_axis.cross(Vector3.RIGHT if absf(rotation_axis.x)<0.8 else Vector3.FORWARD).normalized()*0.12
		var impulse:Vector3=rotation_axis.cross(lever).normalized()*rotation_direction*10.0*dt
		host.runtime.impulse(id,part,center+lever,impulse)
		host.runtime.impulse(id,part,center-lever,-impulse)
func _piece(size:Vector3,at:Vector3,color:Color,glow:bool=false)->void:
	var n:=MeshInstance3D.new();var mesh:=BoxMesh.new();mesh.size=size;n.mesh=mesh
	var mat:=StandardMaterial3D.new();mat.albedo_color=color;mat.metallic=0.25;mat.roughness=0.52
	if glow:mat.emission_enabled=true;mat.emission=color;mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	n.material_override=mat;gun.add_child(n);n.position=at
func _make_visual()->void:
	gun=Node3D.new();gun.name="PhysicalTool";host.add_child(gun)
	_piece(Vector3(0.10,0.09,0.32),Vector3(0,0.015,-0.08),Color(0.14,0.18,0.21))
	_piece(Vector3(0.055,0.13,0.065),Vector3(0,-0.05,0.035),Color(0.09,0.10,0.12))
	_piece(Vector3(0.16,0.05,0.065),Vector3(0,-0.035,-0.18),Color(0.19,0.24,0.27))
	for side in [-1.0,1.0]:
		_piece(Vector3(0.028,0.065,0.19),Vector3(side*0.08,0.025,-0.27),Color(0.15,0.65,0.95),true)
	_piece(Vector3(0.065,0.065,0.10),Vector3(0,0.02,-0.25),Color(0.17,0.90,1.0),true)
	outline=MeshInstance3D.new();outline_mesh=ImmediateMesh.new();outline.mesh=outline_mesh;host.add_child(outline)
	line_mat=StandardMaterial3D.new();line_mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;line_mat.albedo_color=Color(0.15,0.95,1.0);line_mat.no_depth_test=true
	outline_mesh.surface_begin(Mesh.PRIMITIVE_LINES,line_mat)
	for i in range(8):
		for bit in [1,2,4]:
			if (i&bit)!=0:continue
			for k in [i,i|bit]:outline_mesh.surface_add_vertex(Vector3(1.0 if (k&1)!=0 else -1.0,1.0 if (k&2)!=0 else -1.0,1.0 if (k&4)!=0 else -1.0))
	outline_mesh.surface_end();outline.hide()
	beam_visual=MeshInstance3D.new();var cylinder:=CylinderMesh.new();cylinder.top_radius=0.009;cylinder.bottom_radius=0.009;cylinder.height=1.0;cylinder.radial_segments=8;cylinder.rings=1
	var beam_mat:=StandardMaterial3D.new();beam_mat.albedo_color=Color(0.22,0.95,1.0);beam_mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_visual.mesh=cylinder;beam_visual.material_override=beam_mat;beam_visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;host.add_child(beam_visual);beam_visual.hide()
	reticle=Label.new();reticle.text="+";reticle.add_theme_font_size_override("font_size",22);reticle.mouse_filter=Control.MOUSE_FILTER_IGNORE;host.render_image.add_child(reticle)
func visual_tick()->void:
	if active() and sandbox.equipped=="Gun" and host.session_mode==5 and not host.runtime.is_severed(sandbox.hero,20):
		if not is_instance_valid(gun):_make_visual()
		gun.hide();outline.hide();beam_visual.hide()
		if is_instance_valid(toolgun_model):toolgun_model.hide()
		reticle.position=host.render_image.size*0.5-Vector2(7,15);reticle.show();return
	if (not equipped() and not (active() and sandbox.equipped=="Toolgun")) or host.runtime.is_severed(sandbox.hero,20):
		if is_instance_valid(gun):gun.hide();outline.hide();reticle.hide();beam_visual.hide()
		if is_instance_valid(toolgun_model):toolgun_model.hide()
		return
	if not is_instance_valid(gun):_make_visual()
	var a:Dictionary=host.agents[sandbox.hero]
	var hand:Node3D=a["nodes"][20]
	var direction:Vector3=-host.cam.global_basis.z
	if host.session_mode==5 and host.offboard_sandbox!=null and host.offboard_sandbox.owns(sandbox.hero):
		var f:PackedFloat32Array=host.runtime.part_frames(sandbox.hero)
		if f.size()==147:direction=host.offboard_sandbox.weapon_direction(f)
	gun.global_transform=GripModel.grip_transform("physgun",hand.global_position,direction)
	gun.show()
	if sandbox.equipped=="Toolgun":
		if not is_instance_valid(toolgun_model):
			toolgun_model=Node3D.new();host.add_child(toolgun_model)
			for part in [[Vector3(0.10,0.10,0.27),Vector3(0,0,-0.06),Color(0.2,0.23,0.24)],[Vector3(0.055,0.13,0.06),Vector3(0,-0.07,0.035),Color(0.1,0.11,0.12)],[Vector3(0.14,0.11,0.09),Vector3(0,0.075,0.015),Color(0.13,0.37,0.32)],[Vector3(0.05,0.06,0.13),Vector3(0,0,-0.23),Color(0.6,0.7,0.72)]]:
				var n:=MeshInstance3D.new();var box:=BoxMesh.new();box.size=part[0];n.mesh=box;var material:=StandardMaterial3D.new();material.albedo_color=part[2];n.material_override=material;toolgun_model.add_child(n);n.position=part[1]
			toolgun_screen=Label3D.new();toolgun_screen.font_size=24;toolgun_screen.pixel_size=0.0017;toolgun_screen.position=Vector3(0,0.08,0.064);toolgun_screen.modulate=Color(0.4,1,0.8);toolgun_model.add_child(toolgun_screen)
		toolgun_model.global_transform=gun.global_transform;toolgun_model.show();gun.hide()
		toolgun_screen.text=host.mechanisms.chosen if host.mechanisms!=null else "TOOLS"
	else:
		if is_instance_valid(toolgun_model):toolgun_model.hide()
	reticle.position=host.render_image.size*0.5-Vector2(7,15);reticle.show()
	outline.hide();beam_visual.hide()
	if sandbox.equipped=="Toolgun":
		if host.mechanisms!=null and host.mechanisms.toolgun_pulse>0.0 and host.mechanisms.toolgun_hit.is_finite():
			var start:Vector3=toolgun_model.to_global(Vector3(0,0,-0.30));var end:Vector3=host.mechanisms.toolgun_hit;var ray:Vector3=end-start
			if ray.length()>0.02:
				beam_visual.global_transform=Transform3D(Basis(Quaternion(Vector3.UP,ray.normalized())).scaled_local(Vector3(1,ray.length(),1)),(start+end)*0.5);beam_visual.show()
		return
	var center:=Vector3.ZERO;var half:=Vector3.ZERO;var basis:=Basis.IDENTITY
	if is_instance_valid(host.drag_prop):
		var p:RigidBody3D=host.drag_prop;center=p.global_position;half=p.get_meta("half",Vector3.ONE*0.15);basis=p.global_basis.orthonormalized()
	elif host.agents.has(host.drag_id) and host.drag_part>=0:
		var actor:Dictionary=host.agents[host.drag_id];var node:Node3D=actor["nodes"][host.drag_part];var shape:Dictionary=actor["rig"][host.drag_part]
		center=node.global_position;basis=node.global_basis.orthonormalized();half=Vector3(float(shape["radius"]),float(shape["radius"])+float(shape.get("half",0.0)),float(shape["radius"]))
	elif host.sdk_animals.has(host.animal_drag_id):
		var pose:Transform3D=host._sdk_animal_pose(host.animal_drag_id,host.animal_drag_part)
		var mesh:CapsuleMesh=host.sdk_animals[host.animal_drag_id].nodes[host.animal_drag_part].mesh
		center=pose.origin;basis=pose.basis;half=Vector3(mesh.radius,mesh.height*0.5,mesh.radius)
	else:return
	# Reuse one unit wire box; only its transform changes.
	outline.global_transform=Transform3D(basis.scaled_local(half+Vector3.ONE*0.025),center);outline.show()
	var end:Vector3=center
	if host.agents.has(host.drag_id) and host.drag_part>=0:
		var node:Node3D=host.agents[host.drag_id]["nodes"][host.drag_part]
		end=node.global_position+node.global_basis*host.grab_anchor_local
	if host.animal_drag_id>=0:end=host._sdk_animal_anchor()
	var start:Vector3=muzzle();var d:Vector3=end-start
	if d.length()>0.02:
		beam_visual.global_transform=Transform3D(Basis(Quaternion(Vector3.UP,d.normalized())).scaled_local(Vector3(1.0,d.length(),1.0)),(start+end)*0.5)
		beam_visual.show()
func muzzle()->Vector3:
	if equipped() and is_instance_valid(gun) and gun.visible:return gun.to_global(Vector3(0,0.02,-0.36))
	return host.cam.global_position-host.cam.global_basis.y*0.22+host.cam.global_basis.x*0.25
