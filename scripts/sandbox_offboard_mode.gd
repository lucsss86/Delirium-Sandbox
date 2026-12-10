extends RefCounted
const GripModel=preload("res://scripts/floating_weapon.gd")
const Core=preload("res://scripts/offboard_core.gd")
const PoseBank=preload("res://scripts/offboard_pose_bank.gd")
const Emotes=preload("res://scripts/offboard_emotes.gd")
const Melee=preload("res://scripts/team_fighters.gd")
var melee_action:Dictionary={}
var melee_queued:=false
var pose_bank=PoseBank.new()
var emotes=Emotes.new(pose_bank)
# Homer left/right indices differ from the supplied Skate bone ordering. Use named source bone indices.
const LINKS=[[7,11,2,6],[11,12,6,8],[13,14,13,14],[14,15,14,15],[15,16,15,16],[17,18,9,10],[18,19,10,11],[19,20,11,12],[1,2,21,22],[2,3,22,23],[4,5,17,18],[5,6,18,19]]
var host
var core
var index:Dictionary={}
var bank:PackedFloat32Array
var actor:=-1
var owned:=false
var feet:=Vector3.ZERO
var previous_pose:PackedFloat32Array
var enter_pose:PackedFloat32Array
var age:=0.0
var jump_requested:=false
var climb_requested:=false
var release_requested:=false
var gesture:=""
var gesture_time:=0.0
var health:Control
var active_drop:=false
var heading_offset:=0.0
var look:=Vector2.ZERO
var last_clip:=""
var clip_blend:=0.0
var current_blend_duration:=0.2
var blend_pose:PackedFloat32Array
var gta_strike:Dictionary={}
var gta_queued:=false
var gta_next_left:=false
var fire_delay:=0.0
var aim_direction:=Vector3.FORWARD
var stance_part:int=-1
var stance_point:=Vector3.ZERO
var stance_surface:Node3D
var stance_local:=Vector3.ZERO
var stance_age:=0.0
var physical_actor:=-1
var physical_elapsed:=0.0
var getup_until:float=0.0
var getup_actor:int=-1
var reaction_aim:Vector3=Vector3.INF
var reaction_actor:int=-1
var reaction_drive_ticks:int=0
var reaction_shots:int=0
var physical_requested:=-1
var last_native_dive_result:int=-1
var turn_ik_weight:=0.0
var pivot_clock:float=-1.0
var pivot_foot:int=3
var pivot_start:=Vector3.ZERO
var pivot_anchor:=Vector3.ZERO
var pivot_start_q:=Quaternion.IDENTITY
var pivot_anchor_q:=Quaternion.IDENTITY
var seat_anchor:=Vector3.ZERO
var special_pose:bool=false
var special_pose_frames:PackedFloat32Array
var special_age:float=0.0
var flying:=false
var pose_held:=false
var pose_applied:=false
var held_pose_name:="Curl"
var pose_reference:=PackedFloat32Array()
var flight_velocity:=Vector3.ZERO
var flight_last_jump:float=-10.0
var flight_pose_age:=0.0
var flight_enter_pose:=PackedFloat32Array()
func toggle_flight()->void:
	if not host.sandbox._alive(host.sandbox.hero):return
	if flying:
		flying=false;core.velocity=flight_velocity;core.mode="Air";core.air_time=0.0;core.begin_air(feet,query,false)
		host._set_status("Flight off")
	elif owns(host.sandbox.hero):
		flying=true;flight_velocity=core.velocity;flight_pose_age=0.0;flight_enter_pose=previous_pose.duplicate();clear_stance();gesture="";emotes.reset();host._set_status("Creative flight")
func set_pose_held(on:bool)->void:
	pose_held=on
func select_pose(kind:String)->void:
	_release_held_pose(physical_actor if physical_actor>=0 else actor);held_pose_name=kind;pose_reference.clear()
	host._set_status("Hold pose: "+kind)
func _release_held_pose(id:int)->void:
	if pose_applied and host.agents.has(id):
		host.runtime.stable_hold(id,PackedFloat32Array())
		host.runtime.follow_mask(id,PackedFloat32Array(),0.0,0.0,0.0)
	pose_applied=false;pose_reference.clear()
func getup_remaining()->float:
	return maxf(0.0,getup_until-host.sandbox.simulation_time) if getup_actor==host.sandbox.hero else 0.0
func request_getup()->bool:
	var id:int=host.sandbox.hero
	if not host.sandbox._alive(id) or getup_remaining()>0.0 or host.recovery.rising(id) or host.drag_id==id or host.recovery.frozen.has(id) or host.free_move or host.taxi_drive:return false
	var rt=host.runtime;var r=host.recovery;var f:PackedFloat32Array=rt.part_frames(id)
	if r.clips.is_empty() or not r._grounded_for_getup(id,f) or not r.recovery_clear(id,f):return false
	if rt.is_severed(id,1) or rt.is_severed(id,4) or rt.is_severed(id,12):return false
	# An explicit recovery request may end a grounded shot reaction; never do this for movement input.
	_release_held_pose(id);pose_held=false;interrupt(id);host._gta_task_cancel(id)
	host.freefall_actors.erase(id);r.shot_reactions.erase(id);r.blunt_reactions.erase(id)
	if not r.begin(id):return false
	getup_actor=id;getup_until=host.sandbox.simulation_time+5.0
	host.sandbox.brain.player_fire_pending=false;reaction_aim=Vector3.INF
	host._set_status("Get up — 5 second cooldown")
	return true
func _end_shot_control()->void:
	if reaction_actor>=0 and host.agents.has(reaction_actor):host.runtime.walk(reaction_actor,0.0,0.0,host.yaw)
	reaction_actor=-1;reaction_aim=Vector3.INF
func _shot_control(id:int,move:Vector2,dt:float)->void:
	# Physical Homer movement: preserve the native ShotTask and send native stick intent.
	var rt=host.runtime;var brain=host.sandbox.brain;var f:PackedFloat32Array=rt.part_frames(id)
	reaction_aim=Vector3.INF;reaction_actor=id
	if f.size()!=147 or not host.sandbox._alive(id) or host.drag_id==id or host.recovery.frozen.has(id) or host.recovery.rising(id) or host.freefall_actors.has(id):
		rt.walk(id,0.0,0.0,host.yaw);return
	var up:Vector3=(brain._p(f,12)-brain._p(f,0)).normalized()
	var supported:bool=host.recovery.feet_supported(id,f)
	if supported and up.y>0.60 and not rt.is_severed(id,1) and not rt.is_severed(id,4):
		var input:Vector2=move.limit_length(1.0)*(0.55 if host.sandbox.player_tools.crouched else 0.90)
		if host.injuries!=null:input*=host.injuries.mobility(id)
		# Same native stick/stepping path as physical Homer; no locomotion clip acquisition.
		brain.locomotion.drive(id,input,host.yaw,host.sandbox.sprint or PCBindings.down("sprint"),f,true)
		if input.length()>0.10:reaction_drive_ticks+=1
	else:rt.walk(id,0.0,0.0,host.yaw)
	if host.sandbox.equipped!="Gun" or host.weapon_idx<0 or rt.is_severed(id,18) or rt.is_severed(id,19) or rt.is_severed(id,20):return
	if host.injuries!=null and not host.injuries.usable(id,20):return
	var at:Vector3=brain.player_fire_at if brain.player_fire_pending and brain.player_fire_at.is_finite() else brain._camera_target(Vector2.INF)
	if not at.is_finite():return
	reaction_aim=at
	# Same bounded, equal/opposite arm assist as NPC reaction fire, without task or pose replacement.
	var shoulder:Vector3=brain._p(f,18);var hand:Vector3=brain._p(f,20);var elbow:Vector3=brain._p(f,19)
	var goal:Vector3=shoulder+(at-shoulder).normalized()*(shoulder.distance_to(elbow)+elbow.distance_to(hand))*0.90
	var motion:PackedFloat32Array=rt.part_motion(id);var relative:=Vector3.ZERO
	if motion.size()==126:relative=Vector3(motion[120]-motion[108],motion[122]-motion[110],-motion[121]+motion[109])
	var impulse:Vector3=((goal-hand)*26.0-relative*2.8).limit_length(9.0)*dt
	rt.impulse(id,20,hand,impulse);rt.impulse(id,18,shoulder,-impulse)
	fire_delay=maxf(0.0,fire_delay-dt)
	if brain.player_fire_pending and fire_delay<=0.0:
		var gun:RigidBody3D=host.agents[id].get("held_weapon_visual")
		if is_instance_valid(gun) and gun.has_meta("held_grip"):
			var grip:Transform3D=Melee.grip_target(host,id,gun,20,f)
			var muzzle:Vector3=grip*Vector3(0,0,-host.sandbox.weapon_muzzle_distance(host.weapon_idx))
			var aim_error:float=(-grip.basis.z).angle_to((at-muzzle).normalized())
			if aim_error>0.22 and brain.time<brain.player_fire_deadline:return
		brain._shoot_ray(id,host.weapon_idx,f)
		reaction_shots+=1;brain.player_fire_pending=false;brain.player_fire_at=Vector3.INF;fire_delay=host.sandbox.weapon_interval(host.weapon_idx)
func _dolphin_reference(p:PackedFloat32Array,id:int)->PackedFloat32Array:
	var r:Array=host.agents[id].rig
	# Build from the calibrated rest skeleton. Relative body axis is nose-to-toes;
	# the current physical root orientation and momentum determine world pitch.
	for k in [7,8,9,10]:
		if k+1<11:p=_flight_segment(p,k,k+1,Vector3.UP,r)
	for leg in [1,4]:
		p=_flight_segment(p,leg,leg+1,Vector3.DOWN,r)
		p=_flight_segment(p,leg+1,leg+2,Vector3.DOWN,r)
	var side:Vector3=(world(joint(p,18,r))-world(joint(p,14,r))).normalized()
	for u in [14,18]:
		var inward:Vector3=side*(1.0 if u==14 else -1.0)
		p=_flight_segment(p,u-1,u,-inward*0.35+Vector3.UP*0.94,r)
		p=_flight_segment(p,u,u+1,Vector3.UP+inward*0.09+Vector3.BACK*0.13,r)
		p=_flight_segment(p,u+1,u+2,Vector3.UP+inward*0.09+Vector3.BACK*0.13,r)
		var palm_axis:Vector3=host.recovery._q(p,u+2)*Vector3.UP
		p=subtree(p,u+2,Quaternion(palm_axis.normalized(),native(Vector3.UP)).normalized(),r)
	return p
func _hold_physical_pose(id:int)->void:
	if not pose_held or host.recovery.shot_locked(id) or host.recovery.rising(id) or not host.sandbox._alive(id) or host.drag_id==id or host.recovery.frozen.has(id):
		_release_held_pose(id);return
	var rt=host.runtime
	var f:PackedFloat32Array=rt.part_frames(id)
	if f.size()!=147:return
	if pose_reference.is_empty():
		# Author relative joint orientations from an upright reference, not world-space pins.
		var old_feet:Vector3=feet;var old_yaw:float=core.yaw
		feet=Vector3.ZERO;core.yaw=0.0
		var p:PackedFloat32Array=retarget("RIG_TPOSE" if held_pose_name=="Dive" else "NB_STAND_0_CYC",0.0,true,"G_BODYTWEAK_NB_CYC_CANNONBALL" if held_pose_name=="Curl" else "",0.3,1.0)
		feet=old_feet;core.yaw=old_yaw
		if p.size()!=147:return
		var r:Array=host.agents[id].rig
		var chest:Vector3=world(host.recovery._p(p,10));var side:Vector3=(world(host.recovery._p(p,18))-world(host.recovery._p(p,14))).normalized()
		var fw:Vector3=Vector3.BACK
		if held_pose_name=="Dive":p=_dolphin_reference(p,id)
		for u in ([] if held_pose_name in ["Curl","Dive"] else [14,18]):
			var sign_value:float=-1.0 if u==14 else 1.0
			var shoulder:Vector3=world(joint(p,u,r));var target:Vector3=shoulder+side*sign_value*0.58
			match held_pose_name:
				"Dab":target=chest+Vector3.UP*0.26+side*0.10+fw*0.23 if u==18 else shoulder-side*0.45+Vector3.UP*0.30
				"Skydive":target=shoulder+side*sign_value*0.35+Vector3.UP*0.17+fw*0.14
				"Open skydive":target=shoulder+side*sign_value*0.48+fw*0.17
			p=arm(p,u,target,fw)
		if held_pose_name in ["Skydive","Open skydive"]:
			for leg in [1,4]:
				p=subtree(p,leg,Quaternion(Vector3.RIGHT,-0.28),r)
				p=subtree(p,leg+1,Quaternion(Vector3.RIGHT,0.75),r)
		pose_reference=p
	var out:PackedFloat32Array=f.duplicate();var rig:Array=host.agents[id].rig
	for k in range(1,21):
		var parent:int=int(rig[k].parent)
		var q:Quaternion=host.recovery._q(out,parent)*host.recovery._q(pose_reference,parent).inverse()*host.recovery._q(pose_reference,k)
		host.recovery._write(out,k,host.recovery._p(out,k),q.normalized())
		host.sandbox.player_tools._reattach(out,f,rig,k,true)
	rt.network_lock(id,0)
	pose_applied=rt.stable_hold(id,out)>=0
	if not pose_applied:rt.stable_hold(id,PackedFloat32Array())
func _flight_tick(id:int,move:Vector2,dt:float)->void:
	var camera_forward:Vector3=Vector3(-sin(host.yaw),0,-cos(host.yaw));var side:Vector3=Vector3(cos(host.yaw),0,-sin(host.yaw))
	var rise:float=float(PCBindings.down("jump") or "Jump" in host.control_touches.values())-float(PCBindings.down("crouch") or "Crouch" in host.control_touches.values())
	var desired:Vector3=(camera_forward*move.y+side*move.x+Vector3.UP*rise).limit_length(1.0)*(12.0 if host.sandbox.sprint or PCBindings.down("sprint") else 5.0)
	flight_velocity=flight_velocity.move_toward(desired,dt*16.0)
	var step:Vector3=flight_velocity*dt
	for h in [0.12,0.85,1.58]:
		if step.length_squared()<0.000001:break
		var hit:Dictionary=query(feet+Vector3.UP*h,feet+Vector3.UP*h+step,0.15)
		if not hit.is_empty():
			var n:Vector3=hit.normal
			if flight_velocity.dot(n)<0:flight_velocity=flight_velocity.slide(n);step=flight_velocity*dt
	feet+=step;core.velocity=flight_velocity;core.mode="Air";core.yaw=wrapf(host.yaw+PI,-PI,PI)
	var f:PackedFloat32Array=_flight_pose(id,camera_forward,side,flight_velocity)
	if f.size()!=147:return
	flight_pose_age+=dt
	# Blend from the incoming animation, translated with the flying root. Restore
	# joint anchors after interpolation so entry never stretches the limbs.
	if flight_enter_pose.size()==147 and flight_pose_age<0.18:
		var incoming:PackedFloat32Array=flight_enter_pose.duplicate()
		var shift:Vector3=host.recovery._p(f,0)-host.recovery._p(incoming,0)
		for k in range(21):host.recovery._write(incoming,k,host.recovery._p(incoming,k)+shift,host.recovery._q(incoming,k))
		f=blend(incoming,f,smoothstep(0.0,0.18,flight_pose_age))
		var rig:Array=host.agents[id].rig
		for k in range(1,21):host.sandbox.player_tools._reattach(f,f,rig,k,true)
	else:flight_enter_pose.clear()
	# The final grip IK operates on the flying torso, never on the standing idle.
	if host.sandbox.equipped in ["Gun","Physgun","Toolgun"]:f=aim_weapon_pose(f)
	last_clip="Flight"
	if not host.recovery._apply(id,f,previous_pose,dt):flying=false;interrupt(id);return
	previous_pose=f;host.recovery.states[id]["prev"]=f
	fire_delay=maxf(0,fire_delay-dt)
	var brain=host.sandbox.brain
	if host.sandbox.equipped=="Gun" and brain.player_fire_pending and fire_delay<=0:
		if not host.runtime.is_severed(id,20):brain._shoot_ray(id,host.weapon_idx,f,aim_direction)
		brain.player_fire_pending=false;brain.player_fire_at=Vector3.INF;fire_delay=host.sandbox.weapon_interval(host.weapon_idx)
# Rotate a limb around its own joint anchor so the native bone lengths and
# attachment geometry remain unchanged. Direction is expressed in world space.
func _flight_segment(f:PackedFloat32Array,part:int,child:int,direction:Vector3,r:Array)->PackedFloat32Array:
	var current:Vector3=joint(f,child,r)-joint(f,part,r)
	if current.length_squared()<0.000001 or direction.length_squared()<0.000001:return f
	return subtree(f,part,Quaternion(current.normalized(),native(direction.normalized())).normalized(),r)

func _flight_pose(id:int,forward:Vector3,side:Vector3,velocity:Vector3)->PackedFloat32Array:
	# Dedicated straight airborne stance, not an idle frame. The source rest
	# skeleton provides calibrated joints; all flight limb directions are authored below.
	var f:PackedFloat32Array=retarget("RIG_TPOSE",0.0,false)
	if f.size()!=147:return f
	var r:Array=host.agents[id].rig
	var travel:Vector3=(core.horizontal(velocity)/5.0).limit_length(1.55)
	var climb:float=clampf(velocity.y/5.0,-1.0,1.0)
	# Lean toward horizontal motion (including strafe/backward). A smaller
	# pitch accompanies climbing or descending, with extra independent head tilt.
	var lean_vector:Vector3=(travel-forward*climb*0.25).limit_length(1.55)
	if lean_vector.length_squared()>0.00001:
		var axis:Vector3=native(Vector3.UP.cross(lean_vector).normalized())
		var amount:float=lean_vector.length()
		f=subtree(f,0,Quaternion(axis,amount*0.07),r)
		f=subtree(f,7,Quaternion(axis,amount*0.19),r)
		f=subtree(f,12,Quaternion(axis,amount*0.18),r)
	# Both legs are long, almost parallel and trail the flight direction.
	# The small knee difference prevents a locked, mannequin-like shape.
	for upper in [1,4]:
		var outward:Vector3=side*(-1.0 if upper==1 else 1.0)
		var thigh:Vector3=Vector3.DOWN+outward*0.045-travel*0.21+forward*climb*0.075
		var calf:Vector3=Vector3.DOWN+outward*0.025-travel*0.30+forward*climb*0.12
		f=_flight_segment(f,upper,upper+1,thigh,r)
		f=_flight_segment(f,upper+1,upper+2,calf,r)
	# An open but straight free-flight silhouette. Hands follow airflow rather
	# than idle arm swing. Arms also react during pure vertical movement.
	for upper in [14,18]:
		var chest:Vector3=world(joint(f,10,r))
		var shoulder:Vector3=world(joint(f,upper,r))
		var outward:Vector3=side*(1.0 if (shoulder-chest).dot(side)>0.0 else -1.0)
		var spread:float=0.21+maxf(0.0,-climb)*0.15+absf(travel.dot(side))*0.07
		var lateral_drag:Vector3=side*travel.dot(side)*0.23
		var upper_dir:Vector3=Vector3.DOWN+outward*spread-travel*0.28-lateral_drag-forward*climb*0.12
		var lower_dir:Vector3=Vector3.DOWN+outward*(spread*0.72)-travel*0.35-lateral_drag+forward*(0.10-climb*0.12)
		f=_flight_segment(f,upper,upper+1,upper_dir,r)
		f=_flight_segment(f,upper+1,upper+2,lower_dir,r)
	return f

func _sanitize_handoff(id:int)->void:
	if not owns(id):return
	var r=host.recovery
	var state:PackedFloat32Array=r.last_states.get(id,PackedFloat32Array())
	if state.size()!=273:return
	var travel:Vector3=native(flight_velocity if flying else core.velocity)
	var root_v:=Vector3(state[7],state[8],state[9])
	for i in range(21):
		var j:int=i*13
		var v:=Vector3(state[j+7],state[j+8],state[j+9])
		v=travel+(v-root_v).limit_length(1.5)
		state[j+7]=v.x;state[j+8]=v.y;state[j+9]=v.z
		var spin:=Vector3(state[j+10],state[j+11],state[j+12]).limit_length(5.0)
		state[j+10]=spin.x;state[j+11]=spin.y;state[j+12]=spin.z
	r.last_states[id]=state

func _leave_special(id:int)->void:
	if special_pose and host.agents.has(id) and host.recovery.active(id) and host.recovery.states[id].get("kind","")=="offboard_special":
		host.recovery.cancel(id)
	special_pose=false;special_pose_frames.clear();special_age=0.0
func _seat_blocked(id:int)->bool:
	var r=host.recovery;var rt=host.runtime;var brain=host.sandbox.brain
	return not host.sandbox._alive(id) or host.free_move or host.taxi_drive or r.shot_locked(id) or r.frozen.has(id) or host.drag_id==id or brain.actions.has(id) or host.gta_task_holds.has(id) or (host.injuries!=null and host.injuries.owns(id)) or (host.fire_system!=null and host.fire_system.active(id)) or rt.is_severed(id,1) or rt.is_severed(id,4) or (host.lan!=null and (host.lan.ready_for_clients or host.lan.world_ready))
func _special_tick(id:int,move:Vector2,dt:float)->bool:
	var mech=host.mechanisms.advanced
	var seat:RigidBody3D=mech.seat_body()
	if not is_instance_valid(seat):
		if special_pose:_leave_special(id)
		return false
	var r=host.recovery;var rt=host.runtime
	if _seat_blocked(id) or host._awareness_busy(id):
		mech.leave_seat();_leave_special(id);return false
	if not special_pose:
		var initial:PackedFloat32Array=rt.part_frames(id)
		if initial.size()!=147:return true
		interrupt(id);host._release_native_authority(id);r.cancel(id);rt.follow_mask(id,PackedFloat32Array(),0.0,0.0,0.0);rt.task(id,"stop");rt.animated(id,1)
		special_pose_frames=initial;special_pose=true;special_age=0.0;r.states[id]={"kind":"offboard_special","prev":initial}
	if not r.active(id) or r.states[id].get("kind","")!="offboard_special":mech.leave_seat();_leave_special(id);return false
	special_age+=dt;mech.control_drive=move.y;mech.control_steer=move.x
	var module:Dictionary=host.mechanisms.modules[mech.seat_id]
	seat_anchor=seat.to_global(module.p)+seat.global_basis.y*0.28
	var fwd:Vector3=-seat.global_basis.z;var yaw_angle:float=wrapf(atan2(-fwd.x,-fwd.z)+PI,-PI,PI)
	feet=seat_anchor-Vector3.UP*0.9;core.yaw=yaw_angle
	var f:PackedFloat32Array=retarget("NB_STAND_0_CYC",special_age*0.5,true)
	if f.size()!=147:mech.leave_seat();_leave_special(id);return true
	var rig:Array=host.agents[id].rig;var facing:Vector3=Vector3(sin(yaw_angle),0,cos(yaw_angle));var side:Vector3=facing.cross(Vector3.UP).normalized()
	for leg in [1,4]:
		f=subtree(f,leg,Quaternion(native(side),PI*0.48),rig);f=subtree(f,leg+1,Quaternion(native(side),-PI*0.48),rig)
	var shift:Vector3=native(seat_anchor)-r._p(f,0)
	for k in range(21):r._write(f,k,r._p(f,k)+shift,r._q(f,k))
	for upper in [14,18]:
		if not rt.is_severed(id,upper):f=arm(f,upper,world(joint(f,upper,rig))+facing*0.34+side*(-1.0 if upper==14 else 1.0)*0.15-Vector3.UP*0.20,Vector3.DOWN)
	if not r._apply(id,f,special_pose_frames,dt):mech.leave_seat();_leave_special(id);return true
	special_pose_frames=f;r.states[id]["prev"]=f;return true

# Stance correction works on the retargeted Homer sole, not source-rig stride length.
# No IK or joint rotations are replaced. The same translation is applied to all parts.
func clear_stance()->void:
	stance_part=-1;stance_surface=null;stance_age=0.0
func sole(f:PackedFloat32Array,part:int,r:Array)->Vector3:
	var q:Quaternion=host.recovery._q(f,part)
	var extent:float=float(r[part]["radius"])+absf((q*Vector3.UP).z)*float(r[part]["half"])
	if r[part].get("boxed")!=null:
		var box:Array=r[part]["boxed"]
		extent=absf((q*Vector3.RIGHT).z)*float(box[0])+absf((q*Vector3.UP).z)*float(box[1])+absf((q*Vector3.BACK).z)*float(box[2])
	return world(host.recovery._p(f,part))-Vector3.UP*extent
func stabilize_stride(f:PackedFloat32Array,root_step:Vector3,eligible:bool,dt:float)->PackedFloat32Array:
	if not eligible or previous_pose.size()!=147 or dt<=0.0:
		clear_stance();return f
	var rig:Array=host.agents[actor]["rig"]
	var travel_dir:Vector3=core.horizontal(root_step)
	if travel_dir.length()<0.001:clear_stance();return f
	travel_dir=travel_dir.normalized()
	var options:Dictionary={}
	for part in [3,6]:
		var now:Vector3=sole(f,part,rig)
		var before:Vector3=sole(previous_pose,part,rig)
		var hit:Dictionary=query(now+Vector3.UP*0.12,now-Vector3.UP*0.10,0.0)
		if hit.is_empty() or hit.normal.y<0.80:continue
		var height:float=now.y-float(hit.position.y)
		var swing:float=core.horizontal(now-before-root_step).dot(travel_dir)/dt
		var vertical:float=(now.y-before.y-root_step.y)/dt
		if height>0.065 or height< -0.09 or vertical>0.65 or swing>0.25:continue
		options[part]={"point":now,"hit":hit,"score":height+0.025*maxf(0.0,vertical)+0.02*swing,"swing":swing}
	if stance_part>=0:
		if not options.has(stance_part) or not is_instance_valid(stance_surface) or options[stance_part].hit.collider!=stance_surface or stance_age>0.55:
			clear_stance()
	if stance_part<0:
		var best:float=INF
		for part in options:
			var opt:Dictionary=options[part]
			if float(opt.swing)> -0.10 or float(opt.score)>=best or not opt.hit.collider is Node3D:continue
			best=float(opt.score);stance_part=int(part)
		if stance_part<0:return f
		var chosen:Dictionary=options[stance_part]
		stance_surface=chosen.hit.collider as Node3D
		stance_point=chosen.point;stance_local=stance_surface.to_local(stance_point);stance_age=0.0
		return f
	stance_age+=dt
	var anchor:Vector3=stance_surface.to_global(stance_local)
	var current:Vector3=options[stance_part].point
	var error:Vector3=core.horizontal(anchor-current)
	if error.length()>0.18:clear_stance();return f
	# Retain some slip instead of forcing an instant hard foot lock. Cap root correction
	# relative to gait speed and reject corrections that would move into walls.
	var correction:Vector3=(error*0.70).limit_length(minf(0.027,0.65*root_step.length()+0.002)*dt*60.0)
	if correction.length_squared()<0.000001:return f
	if not query(feet+Vector3.UP*0.75,feet+Vector3.UP*0.75+correction,0.13).is_empty():
		clear_stance();return f
	var support:Dictionary=query(feet+Vector3.UP*0.2+correction,feet-Vector3.UP*0.20+correction,0.0)
	if support.is_empty() or support.normal.y<0.80:
		clear_stance();return f
	feet+=correction
	var shift:Vector3=native(correction)
	for i in range(21):host.recovery._write(f,i,host.recovery._p(f,i)+shift,host.recovery._q(f,i))
	return f
# Analytic, length-preserving hip/knee/ankle solver. Targets derive from the current animation.
func leg_ik(f:PackedFloat32Array,upper:int,target_sole:Vector3,normal:Vector3,weight:float,r:Array,knee_bias:Vector3=Vector3.ZERO)->PackedFloat32Array:
	var foot:int=upper+2
	var hip:Vector3=joint(f,upper,r);var knee:Vector3=joint(f,upper+1,r);var ankle:Vector3=joint(f,foot,r)
	var l1:float=hip.distance_to(knee);var l2:float=knee.distance_to(ankle)
	if minf(l1,l2)<0.01:return f
	var delta:Vector3=native(target_sole-sole(f,foot,r))*weight
	var target:Vector3=ankle+delta;var axis:Vector3=(target-hip).normalized()
	if axis.length_squared()<0.001:return f
	var reach:float=clampf(target.distance_to(hip),absf(l1-l2)+0.008,l1+l2-0.008)
	var bend:Vector3=native(knee_bias) if knee_bias.length_squared()>0.001 else knee-hip
	bend=(bend-axis*bend.dot(axis)).normalized()
	if bend.length_squared()<0.001:
		bend=native(Vector3(sin(core.yaw),0,cos(core.yaw)));bend=(bend-axis*bend.dot(axis)).normalized()
	if bend.length_squared()<0.001:return f
	var along:float=(l1*l1-l2*l2+reach*reach)/(2.0*reach)
	var wanted_knee:Vector3=hip+axis*along+bend*sqrt(maxf(0.0,l1*l1-along*along))
	var wanted_ankle:Vector3=hip+axis*reach
	var foot_q:Quaternion=host.recovery._q(f,foot)
	f=subtree(f,upper,Quaternion((knee-hip).normalized(),(wanted_knee-hip).normalized()),r)
	knee=joint(f,upper+1,r);ankle=joint(f,foot,r)
	f=subtree(f,upper+1,Quaternion((ankle-knee).normalized(),(wanted_ankle-knee).normalized()),r)
	# Restore animated foot rotation, blending only a small surface tilt.
	var up:Vector3=native(Vector3.UP);var slope:Quaternion=Quaternion(up,native(normal).normalized())
	var goal:Quaternion=(Quaternion.IDENTITY.slerp(slope,weight*0.5)*foot_q).normalized()
	f=subtree(f,foot,(goal*host.recovery._q(f,foot).inverse()).normalized(),r)
	return f
func pivot_feet(f:PackedFloat32Array,eligible:bool,yaw_step:float,dt:float)->PackedFloat32Array:
	if not eligible or previous_pose.size()!=147:
		pivot_clock=-1.0;return f
	var r:Array=host.agents[actor].rig
	if pivot_clock<0.0:
		if absf(yaw_step)<0.004:return f
		pivot_foot=9-pivot_foot
		var support:int=9-pivot_foot
		pivot_start=sole(previous_pose,pivot_foot,r);pivot_anchor=sole(previous_pose,support,r)
		pivot_start_q=host.recovery._q(previous_pose,pivot_foot);pivot_anchor_q=host.recovery._q(previous_pose,support)
		pivot_clock=0.0
	var support:int=9-pivot_foot
	var support_hit:Dictionary=query(pivot_anchor+Vector3.UP*0.16,pivot_anchor-Vector3.UP*0.16,0.0)
	var landing:Vector3=sole(f,pivot_foot,r)
	var landing_hit:Dictionary=query(landing+Vector3.UP*0.18,landing-Vector3.UP*0.20,0.0)
	if support_hit.is_empty() or landing_hit.is_empty() or support_hit.normal.y<0.75 or landing_hit.normal.y<0.75 or core.horizontal(sole(f,support,r)-pivot_anchor).length()>0.28:
		pivot_clock=-1.0;return f
	pivot_clock+=dt
	var u:float=clampf(pivot_clock/0.19,0.0,1.0)
	var blend_u:float=smoothstep(0.0,1.0,u)
	landing.y=float(landing_hit.position.y)+0.012
	var target:Vector3=pivot_start.lerp(landing,blend_u)+Vector3.UP*sin(u*PI)*0.065
	var support_goal:Vector3=Vector3(pivot_anchor.x,float(support_hit.position.y)+0.012,pivot_anchor.z)
	var swing_q:Quaternion=pivot_start_q.slerp(host.recovery._q(f,pivot_foot),blend_u)
	f=leg_ik(f,support-2,support_goal,support_hit.normal,1.0,r)
	f=subtree(f,support,(pivot_anchor_q*host.recovery._q(f,support).inverse()).normalized(),r)
	f=leg_ik(f,pivot_foot-2,target,landing_hit.normal,1.0,r)
	f=subtree(f,pivot_foot,(swing_q*host.recovery._q(f,pivot_foot).inverse()).normalized(),r)
	if u>=1.0:pivot_clock=-1.0
	return f
var mixamo_bank=preload("res://scripts/mixamo_motion.gd").new()
var landing_motion:=""
var landing_age:=0.0
func _motion_basis(v:Vector3)->Vector3:
	var forward:=Vector3(sin(core.yaw),0,cos(core.yaw))
	var side:Vector3=forward.cross(Vector3.UP).normalized()
	return -side*v.x+Vector3.UP*v.y+forward*v.z
func directional_stride(f:PackedFloat32Array,travel:Vector3,armed:bool,grounded:bool)->PackedFloat32Array:
	if not grounded or travel.length_squared()<0.01:return f
	var r:Array=host.agents[actor].rig
	var forward:=Vector3(sin(core.yaw),0,cos(core.yaw));var horizontal:Vector3=core.horizontal(travel).normalized()
	if horizontal.length_squared()<0.01:return f
	var angle:float=clampf(forward.signed_angle_to(horizontal,Vector3.UP),-PI*0.48,PI*0.48)
	for upper in [1,4]:
		var foot:int=upper+2;var at:Vector3=sole(f,foot,r);var hip:Vector3=world(joint(f,upper,r))
		var offset:Vector3=at-hip;var flat:Vector3=core.horizontal(offset)
		var desired:Vector3=hip+offset+flat.rotated(Vector3.UP,angle)-flat
		var ground:Dictionary=query(at+Vector3.UP*0.12,at-Vector3.UP*0.15,0.0)
		if ground.is_empty() or at.y-float(ground.position.y)>0.07:
			f=leg_ik(f,upper,desired,Vector3.UP,0.72,r,horizontal)
	if gta_strike.is_empty() and melee_action.is_empty():
		var free_arms:Array=[14,18] if not armed and host.sandbox.fighter_loadout=="Fighter" else ([14] if armed and host.sandbox.equipped=="Gun" and not host.gun_two_hands else [])
		for upper in free_arms:
			var shoulder:Vector3=host.sandbox.brain._p(f,upper);var palm:Vector3=host.sandbox.brain._p(f,upper+2)
			var flat:Vector3=core.horizontal(palm-shoulder)
			f=arm(f,upper,palm+(flat.rotated(Vector3.UP,angle*0.40)-flat),Vector3.DOWN)
	return f
func mixamo_arm(f:PackedFloat32Array,name:String,phase:float,hand:int,weight:float)->PackedFloat32Array:
	var sample:Array=mixamo_bank.sample(name,phase,hand==16,true)
	if sample.size()!=2 or weight<=0.0:return f
	var brain=host.sandbox.brain;var upper:int=hand-2
	var shoulder:Vector3=brain._p(f,upper);var elbow:Vector3=brain._p(f,upper+1);var palm:Vector3=brain._p(f,hand)
	var length:float=shoulder.distance_to(elbow)+elbow.distance_to(palm)
	return arm(f,upper,palm.lerp(shoulder+_motion_basis(sample[0])*length,weight),_motion_basis(sample[1]))
func mixamo_air(f:PackedFloat32Array,name:String,phase:float,weight:float)->PackedFloat32Array:
	var r:Array=host.agents[actor].rig
	for upper in [1,4]:
		var sample:Array=mixamo_bank.sample(name,phase,upper==1)
		if sample.size()!=2:continue
		var hip:Vector3=world(joint(f,upper,r));var knee:Vector3=world(joint(f,upper+1,r));var ankle:Vector3=world(joint(f,upper+2,r))
		var length:float=hip.distance_to(knee)+knee.distance_to(ankle)
		var target:Vector3=sole(f,upper+2,r)+hip+_motion_basis(sample[0])*length-ankle
		f=leg_ik(f,upper,target,Vector3.UP,weight,r,_motion_basis(sample[1]))
	return f
func lower_body_ik(f:PackedFloat32Array,eligible:bool,_normal:Vector3,root_step:Vector3,dt:float,yaw_step:float=0.0)->PackedFloat32Array:
	turn_ik_weight=move_toward(turn_ik_weight,1.0 if eligible else 0.0,dt*8.0)
	if not eligible or turn_ik_weight<=0.001 or core.slide.length()>1.1:return f
	var r:Array=host.agents[actor]["rig"]
	var travel:Vector3=core.horizontal(root_step)
	var forward:=Vector3(sin(core.yaw),0,cos(core.yaw))
	var lateral:Vector3=travel-forward*travel.dot(forward)
	for upper in [1,4]:
		var part:int=upper+2;var at:Vector3=sole(f,part,r)
		var hit:Dictionary=query(at+Vector3.UP*0.18,at-Vector3.UP*0.20,0.0)
		if hit.is_empty() or hit.normal.y<0.65:continue
		var gap:float=at.y-float(hit.position.y)
		# Do not pin the swing foot; bend it slightly toward actual lateral travel.
		if gap>0.12:
			var swing:Vector3=(lateral*4.0).limit_length(0.13)
			if not query(at,at+swing,0.035).is_empty():continue
			f=leg_ik(f,upper,at+swing,Vector3.UP,turn_ik_weight*0.45,r);continue
		var goal:=Vector3(at.x,float(hit.position.y)+0.012,at.z)
		if previous_pose.size()==147 and travel.length()>0.001 and absf(yaw_step)>0.004 and gap<0.065:
			var prior:Vector3=sole(previous_pose,part,r)
			if absf(prior.y-goal.y)<0.085:
				var correction:Vector3=core.horizontal(prior-at).limit_length(0.12)
				goal+=correction*smoothstep(0.004,0.065,absf(yaw_step))*0.85
		if part==stance_part and is_instance_valid(stance_surface):
			var locked:Vector3=stance_surface.to_global(stance_local)
			goal.x+=clampf(locked.x-at.x,-0.10,0.10)*0.65;goal.z+=clampf(locked.z-at.z,-0.10,0.10)*0.65
		f=leg_ik(f,upper,goal,hit.normal,turn_ik_weight*(1.0-smoothstep(0.035,0.13,maxf(0.0,gap))),r)
	return f
func _init(studio)->void:
	host=studio
	core=Core.new()
func ready()->bool:
	if not pose_bank.ready():return false
	index=pose_bank.clips
	return not core.curves.is_empty()
func owns(id:int)->bool:
	return (owned or special_pose) and actor==id and host.recovery.active(id) and host.recovery.states[id].get("kind","") in ["offboard","offboard_special"]
func leave()->void:
	_end_shot_control();_leave_special(actor)
	if host.mechanisms!=null:host.mechanisms.advanced.leave_seat()
	_release_held_pose(actor)
	flying=false;pose_held=false
	if owns(actor):host.recovery.cancel(actor)
	if host.sandbox!=null:
		host.sandbox.brain.player_fire_pending=false;host.sandbox.brain.player_fire_at=Vector3.INF
	clear_stance();emotes.reset();gta_strike.clear();gta_queued=false;melee_action.clear();melee_queued=false;owned=false;physical_actor=-1;physical_requested=-1;physical_elapsed=0.0;actor=-1;jump_requested=false;climb_requested=false;release_requested=false;gesture="";previous_pose.clear();last_clip=""
	if is_instance_valid(health):health.hide()
func interrupt(id:int)->void:
	if id!=actor:return
	if owns(id):
		_sanitize_handoff(id);host.recovery.cancel(id)
	flying=false
	clear_stance();emotes.reset();gta_strike.clear();gta_queued=false;melee_action.clear();melee_queued=false;owned=false;gesture="";jump_requested=false;climb_requested=false;release_requested=false
func request_physical(dive:bool)->void:
	if host.session_mode==5:physical_requested=1 if dive else 0
func request_active_physical()->void:
	if host.session_mode==5:physical_requested=2
func _begin_physical(id:int,kind:int)->void:
	var dive:bool=kind==1
	var active:bool=kind==2
	if not host.sandbox._alive(id) or host.recovery.shot_locked(id) or host.recovery.rising(id):return
	_sanitize_handoff(id)
	if not host._gta_prepare(id):return
	flying=false
	owned=false;clear_stance();emotes.reset();gta_strike.clear();gta_queued=false;melee_action.clear();melee_queued=false;jump_requested=false;climb_requested=false;release_requested=false;gesture=""
	host.sandbox.brain.player_fire_pending=false;host.sandbox.brain.player_fire_at=Vector3.INF
	var runtime=host.runtime
	runtime.network_lock(id,1);runtime.animated(id,0);runtime.task(id,"stop")
	if dive:
		var direction:Vector3=-host.cam.global_basis.z
		direction.y=0.0
		if direction.length_squared()<0.001:direction=Vector3(-sin(host.yaw),0,-cos(host.yaw))
		# Invoke the same native jump/dive entry point used by the SDK task panel.
		# Do not disable balance before the SDK assesses the takeoff.
		last_native_dive_result=runtime.gta_context(id,"dive",runtime.center(id),direction.normalized(),0,0.0)
		if last_native_dive_result<0:
			runtime.message(id,"bodyBalance start=false")
			runtime.task(id,"catch")
	elif active:
		# Keep active muscles and use the original native fall/catch task. Do not
		# send bodyRelax, and do not replace the actor or inject an animation.
		runtime.message(id,"stayUpright start=false")
		if runtime.task(id,"fall")<=0:
			runtime.message(id,"bodyBalance start=false");runtime.task(id,"catch")
	else:
		runtime.message(id,"stopAllBehaviours");runtime.message(id,"bodyBalance start=false");runtime.message(id,"stayUpright start=false")
		runtime.task(id,"relax")
	physical_actor=id;physical_elapsed=0.0;active_drop=active
	host.gta_task_holds[id]={"kind":"task","remaining":0.85 if dive else (0.35 if active else 1.1),"prop":null,"update":0.0}
	host._set_status(("Native dive" if last_native_dive_result>=0 else "Native dive declined / catch fall") if dive else ("Active Euphoria ragdoll" if active else "Limp ragdoll"))
func request_jump()->void:
	var now:float=host.sandbox.simulation_time
	if now-flight_last_jump<0.30:
		flight_last_jump=-10.0;toggle_flight();jump_requested=false;return
	flight_last_jump=now
	if not flying:jump_requested=true
func request_climb()->void:climb_requested=true
func request_release()->void:release_requested=true
func request_melee()->void:
	if owned and host.sandbox.equipped=="Fists" and not flying and core.mode in ["Stand","Walk","Run","Sprint","Land"]:melee_queued=true
func melee_pose_tick(f:PackedFloat32Array,dt:float,allowed:bool)->PackedFloat32Array:
	var sandbox=host.sandbox;var brain=sandbox.brain;var role:String=sandbox.fighter_loadout
	if not allowed or role in ["Fighter","Sheriff"] or not Melee.PROFILES.has(role):melee_action.clear();melee_queued=false;return f
	var right_weapon:RigidBody3D=Melee.weapon_body(host,actor,20)
	var left_weapon:RigidBody3D=Melee.weapon_body(host,actor,16)
	var hand:int=int(melee_action.get("hand",16 if role=="Ninja" and sandbox.fighter_attack_count%2==1 and is_instance_valid(left_weapon) else 20))
	if not is_instance_valid(Melee.weapon_body(host,actor,hand)):
		melee_action.clear()
		hand=20 if is_instance_valid(right_weapon) else 16
	var body:RigidBody3D=Melee.weapon_body(host,actor,hand)
	if not is_instance_valid(body) or host.runtime.is_severed(actor,hand):melee_action.clear();melee_queued=false;return f
	var profile:Dictionary=Melee.PROFILES[role];var dir:Vector3=punch_view();dir.y=0.0;dir=dir.normalized()
	var actual:PackedFloat32Array=host.runtime.part_frames(actor)
	if actual.size()!=147:actual=f
	var side:Vector3=dir.cross(Vector3.UP)*(1.0 if hand==20 else -1.0);var r:Array=host.agents[actor].rig
	if melee_action.is_empty() and melee_queued:
		var move:String=sandbox.melee_move(role,sandbox.fighter_attack_count);sandbox.fighter_attack_count+=1
		melee_queued=false;brain.spend_strike(actor,9.0)
		melee_action={"move":move,"hand":hand,"t":0.0,"duration":float(profile.duration)*0.78/brain.strike_pace(actor),"hit":false,"previous":Melee.strike_segment(brain,actor,actual,hand,float(profile.length))}
	var goal:Vector3=brain._p(f,hand-2)+dir*0.27+side*0.06-Vector3.UP*0.16
	var blade:Vector3=(dir+Vector3.UP*0.55).normalized();var out:PackedFloat32Array=f
	if not melee_action.is_empty():
		melee_action.t=float(melee_action.t)+dt
		var phase:float=clampf(float(melee_action.t)/float(melee_action.duration),0.0,1.0)
		var move:String=melee_action.move;var drive:float=smoothstep(0.20,0.54,phase);var weight:float=smoothstep(0.0,0.16,phase)*(1.0-smoothstep(0.68,1.0,phase))
		var twist:float=lerpf(-0.52,0.72,drive)*weight*(-1.0 if move=="reverse slash" else 1.0)*(1.0 if hand==20 else -1.0)
		var lean:float=lerpf(-0.20,0.30,drive)*weight if move in ["overhead","thrust"] else 0.12*weight
		for spine in [7,8,9,10]:
			out=subtree(out,spine,Quaternion(native(side),lean*0.25)*Quaternion(Vector3.BACK,twist*0.25),r)
		var shoulder:Vector3=brain._p(out,hand-2);var attack:Vector3
		match move:
			"thrust":attack=shoulder+dir*lerpf(0.10,0.58,drive)-Vector3.UP*0.12;blade=dir
			"overhead":attack=shoulder+Vector3.UP*lerpf(0.49,-0.20,drive)+dir*lerpf(-0.14,0.50,drive);blade=Vector3.UP.lerp(dir-Vector3.UP*0.3,drive).normalized()
			"reverse slash":attack=shoulder+side*lerpf(-0.36,0.46,drive)+dir*(0.23+0.25*sin(drive*PI));blade=(-side.lerp(-side,drive)+dir*0.7).normalized()
			"low slash":attack=shoulder+side*lerpf(0.4,-0.3,drive)+dir*0.38-Vector3.UP*0.30;blade=(side.lerp(-side,drive)+dir*0.7).normalized()
			_:attack=shoulder+side*lerpf(0.45,-0.35,drive)+dir*(0.23+0.25*sin(drive*PI));blade=(side.lerp(-side,drive)+dir*0.7).normalized()
		goal=goal.lerp(attack,weight)
		var seg:PackedVector3Array=Melee.strike_segment(brain,actor,actual,hand,float(profile.length))
		if phase>0.20 and phase<0.91 and not bool(melee_action.hit):_melee_sweep(body,seg,melee_action.previous,profile,role,move,dt)
		melee_action.previous=seg
		if phase>=1.0:melee_action.clear()
	out=arm(out,hand-2,goal,side-Vector3.UP)
	if not melee_action.is_empty():
		var source:String="overhead" if str(melee_action.move)=="overhead" else "slash"
		var u:float=clampf(float(melee_action.t)/float(melee_action.duration),0.0,1.0)
		out=mixamo_arm(out,source,u,hand,smoothstep(0.0,0.18,u)*(1.0-smoothstep(0.72,1.0,u))*0.72)
	Melee.align_hand(brain,out,hand,blade)
	var other:int=36-hand
	if is_instance_valid(Melee.weapon_body(host,actor,other)) and not host.runtime.is_severed(actor,other):
		var other_goal:Vector3=brain._p(out,other-2)+dir*0.25-side*0.06-Vector3.UP*0.17
		out=arm(out,other-2,other_goal,-side-Vector3.UP)
		Melee.align_hand(brain,out,other,(dir+Vector3.UP*0.40).normalized())
	# Unoccupied arms retain authored locomotion and natural torso inheritance.
	return out
func _melee_sweep(_body:RigidBody3D,seg:PackedVector3Array,previous:PackedVector3Array,profile:Dictionary,role:String,move:String,dt:float)->void:
	if seg.size()!=2 or previous.size()!=2:return
	var candidates:Array=[]
	for id in host.agents:
		if id==actor or Melee.same_team(host,actor,id):continue
		if host.runtime.center(id).distance_squared_to(seg[0])<pow(float(profile.reach)+0.65,2):candidates.append(id)
	var query:=PhysicsRayQueryParameters3D.new();query.collision_mask=1
	var space:PhysicsDirectSpaceState3D=host.get_world_3d().direct_space_state
	var victim:int=-1;var part:int=-1;var point:=Vector3.ZERO;var best:float=INF;var spider_id:int=-1
	for k in range(9):
		var a:Vector3=previous[0].lerp(previous[1],float(k)/7.0) if k<8 else seg[0]
		var b:Vector3=seg[0].lerp(seg[1],float(k)/7.0) if k<8 else seg[1]
		if a.distance_squared_to(b)<0.00001:continue
		query.from=a;query.to=b;var wall:Dictionary=space.intersect_ray(query)
		if not wall.is_empty():
			b=wall.position
			if wall.collider.has_meta("monster_spider") and a.distance_to(b)<best:
				best=a.distance_to(b);spider_id=int(wall.collider.get_meta("monster_spider"));victim=-1;point=b
		for id in candidates:
			var hit:PackedFloat32Array=host.runtime.ray_pick(id,a,b)
			if hit.size()!=4 or host.runtime.is_severed(id,int(hit[0])):continue
			var at:=Vector3(hit[1],hit[2],hit[3]);var dist:float=a.distance_to(at)
			if dist<best:best=dist;victim=id;spider_id=-1;part=int(hit[0]);point=at
	if victim<0 and spider_id<0:return
	var fraction:float=clampf((point-seg[0]).dot(seg[1]-seg[0])/maxf((seg[1]-seg[0]).length_squared(),0.00001),0.0,1.0)
	var velocity:Vector3=(seg[0].lerp(seg[1],fraction)-previous[0].lerp(previous[1],fraction))/maxf(dt,0.001)
	if velocity.length()<0.35:return
	melee_action.hit=true
	var impulse:Vector3=velocity.normalized()*clampf(velocity.length()*4.5*float(profile.power),5.0,65.0)
	if spider_id>=0:
		host.monsters.damage(spider_id,float(profile.damage),impulse);return
	var direction:Vector3=(seg[1]-seg[0]).normalized();var along:float=(point-seg[0]).dot(direction)
	var sharp:bool=role!="Bat" and along>float({"Lancer":1.27,"Axe":0.58,"Berserk":0.58,"Knife":0.05,"Ninja":0.08}.get(role,0.10))
	if sharp:host.sandbox.brain.blade_contact(victim,part,point,impulse,velocity.length(),float(profile.damage),actor,move,direction)
	else:host.sandbox.brain._melee_contact(victim,part,point,impulse,velocity.length(),float(profile.damage),actor,float(profile.power))
func request_strike()->void:
	if not owned or host.sandbox.equipped!="Fists" or core.mode not in ["Stand","Walk","Run","Sprint","Land"]:return
	# Queue the next GTA IV punch without resetting the moving lower-body controller.
	gta_queued=true;gesture="";emotes.reset()
func request_ready()->void:
	if owned and host.sandbox.equipped=="Fists":emotes.toggle_ready()
func cancel_gesture()->void:
	gesture="";emotes.stop_channel()
func request_gesture(kind:String)->void:
	if not owned:return
	if kind.begins_with("GESTURE_CHANNEL_"):
		if core.mode in ["Stand","Walk","Run","Sprint","Land"] and host.sandbox.equipped=="Fists":
			gesture=""
			var base:String=kind.trim_prefix("GESTURE_CHANNEL_")
			if host.sandbox.player_tools.crouched and base.begins_with("G_GSTR_") and base.ends_with("_N"):base=base.trim_suffix("_N")+"_CR"
			emotes.request_channel(base)
		return
	if not index.has(kind) or not owned: return
	if core.mode not in ["Air", "Stand", "Walk", "Run", "Sprint", "Land"]: return
	if kind.begins_with("GESTURE_"):
		if core.mode!="Stand" or host.sandbox.equipped in ["Physgun","Gun","Toolgun"]:return
		emotes.stop_channel();gesture=kind;gesture_time=0.0
		return
	gesture=kind;gesture_time=0.0
	if core.mode != "Air": jump_requested=true
func hud_tick()->void:
	# The independent health CanvasLayer updates itself, including the death animation.
	pass
func _actor_slide(origin:Vector3,proposed:Vector3,dt:float)->Vector3:
	var delta:Vector3=core.horizontal(proposed-origin)
	if delta.length_squared()<0.000001:return proposed
	var corrected:Vector3=delta
	for other in host.agents:
		if other==actor or not host.sandbox._alive(other):continue
		var center:Vector3=host.runtime.center(other)
		if absf(center.y-origin.y-0.75)>0.95:continue
		var rel:Vector3=core.horizontal(origin-center);var normal:Vector3=rel.normalized()
		if rel.length_squared()<0.0001:normal=-delta.normalized()
		var clearance:float=0.43
		if rel.length()<clearance+corrected.length()+0.04 and corrected.dot(normal)<0.0:
			corrected-=normal*corrected.dot(normal)
			if rel.length()<clearance:corrected+=normal*minf(clearance-rel.length(),dt*0.9)
			var into:float=core.velocity.dot(normal)
			if into<0.0:core.velocity-=normal*into
	return origin+corrected+Vector3.UP*(proposed.y-origin.y)
func query(a:Vector3,b:Vector3,radius:float)->Dictionary:
	# Capsule sweeps approximated by a central ray and six offset rays. Native Homer is not a Godot collision body.
	if a.distance_squared_to(b)<0.000001:return {}
	var offsets:Array[Vector3]=[Vector3.ZERO]
	if radius>0:
		for axis in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
			offsets.append(axis*radius);offsets.append(-axis*radius)
	var best:Dictionary={};var dist:=INF
	for o in offsets:
		var hit:Dictionary=host.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a+o,b+o))
		if not hit.is_empty() and a.distance_squared_to(hit.position-o)<dist:
			dist=a.distance_squared_to(hit.position-o);best=hit.duplicate();best.position-=o
	return best
func native(v:Vector3)->Vector3:return Vector3(v.x,-v.z,v.y)
func world(v:Vector3)->Vector3:return Vector3(v.x,v.z,-v.y)
func joint(f:PackedFloat32Array,i:int,r:Array)->Vector3:
	var a:Array=r[i].get("anchor",[0,0,0]);return host.recovery._p(f,i)+host.recovery._q(f,i)*Vector3(a[0],a[1],a[2]) if i>0 else host.recovery._p(f,i)
func desc(r:Array,i:int,root:int)->bool:
	while i>=0:
		if i==root:return true
		if i==0:break
		i=int(r[i].get("parent",-1))
	return false
func subtree(f:PackedFloat32Array,part:int,q:Quaternion,r:Array)->PackedFloat32Array:
	var p:Vector3=joint(f,part,r);var out:=f.duplicate()
	for i in range(21):
		if desc(r,i,part):host.recovery._write(out,i,p+q*(host.recovery._p(f,i)-p),(q*host.recovery._q(f,i)).normalized())
	return out
func retarget(clip:String,t:float,loop:bool,layer:String="",layer_time:float=0.0,layer_weight:float=0.0,channel:Dictionary={})->PackedFloat32Array:
	return pose_bank.retarget(host.agents[actor]["rig"],clip,t,loop,feet,core.yaw,layer,layer_time,layer_weight,channel)
func arm(f:PackedFloat32Array,upper:int,target:Vector3,bias:Vector3)->PackedFloat32Array:
	var out:=f.duplicate();var r:Array=host.agents[actor]["rig"]
	host.sandbox.brain._arm_pose(out,f,upper,target,bias)
	for i in range(upper,upper+3):host.sandbox.player_tools._reattach(out,f,r,i,i!=upper+2)
	return out
func grip_arm(f:PackedFloat32Array,upper:int,grip:Vector3,palm_axis:Vector3,bias:Vector3)->PackedFloat32Array:
	var r:Array=host.agents[actor]["rig"]
	var shoulder:Vector3=joint(f,upper,r)
	var elbow:Vector3=joint(f,upper+1,r)
	var wrist:Vector3=joint(f,upper+2,r)
	var l1:float=shoulder.distance_to(elbow);var l2:float=elbow.distance_to(wrist)
	if minf(l1,l2)<0.01:return f
	var palm:Vector3=native(palm_axis).normalized()
	var own:Array=r[upper+2]["anchor"]
	var desired:Vector3=native(grip)-palm*absf(float(own[1]))
	var delta:Vector3=desired-shoulder;var axis:Vector3=delta.normalized()
	if axis.length_squared()<0.01:return f
	var reach:float=clampf(delta.length(),absf(l1-l2)+0.005,l1+l2-0.005)
	var along:float=(l1*l1-l2*l2+reach*reach)/(2.0*reach)
	var bend:Vector3=native(bias);bend=(bend-axis*bend.dot(axis)).normalized()
	if bend.length_squared()<0.01:bend=axis.cross(Vector3.RIGHT if absf(axis.x)<0.95 else Vector3.UP).normalized()
	var wanted_elbow:Vector3=shoulder+axis*along+bend*sqrt(maxf(0.0,l1*l1-along*along))
	var wanted_wrist:Vector3=shoulder+axis*reach
	f=subtree(f,upper,Quaternion((elbow-shoulder).normalized(),(wanted_elbow-shoulder).normalized()).normalized(),r)
	elbow=joint(f,upper+1,r);wrist=joint(f,upper+2,r)
	f=subtree(f,upper+1,Quaternion((wrist-elbow).normalized(),(wanted_wrist-elbow).normalized()).normalized(),r)
	var current:Vector3=host.recovery._q(f,upper+2)*Vector3.UP
	return subtree(f,upper+2,Quaternion(current.normalized(),palm).normalized(),r)
func weapon_direction(_f:PackedFloat32Array)->Vector3:
	return aim_direction
func aim_weapon_pose(f:PackedFloat32Array)->PackedFloat32Array:
	var r:Array=host.agents[actor]["rig"]
	if host.runtime.is_severed(actor,20) or host.runtime.is_severed(actor,19) or host.runtime.is_severed(actor,18):return f
	var brain=host.sandbox.brain
	var target:Vector3=brain.player_fire_at if brain.player_fire_pending and brain.player_fire_at.is_finite() else brain._camera_target(Vector2.INF)
	var camera_forward:Vector3=-host.cam.global_basis.z if host.cam!=null else punch_view()
	if not target.is_finite():target=world(host.recovery._p(f,20))+camera_forward*30.0
	if host.sandbox.equipped=="Gun":brain.emotions.observe_player_aim(target)
	var phys:bool=host.sandbox.equipped in ["Physgun","Toolgun"]
	var name:String="toolgun" if host.sandbox.equipped=="Toolgun" else ("physgun" if phys else str(host.runtime.weapon_name(host.weapon_idx)))
	var pistol:bool=not phys and GripModel.resolve_model(name) in ["pistol","deagle","taser"]
	var shoulder:Vector3=world(joint(f,18,r))
	var want:Vector3=(target-shoulder).normalized()
	if want.length_squared()<0.01:want=camera_forward
	var side:Vector3=want.cross(Vector3.UP).normalized()
	if side.length_squared()<0.01:side=Vector3.RIGHT
	var up:Vector3=side.cross(want).normalized()
	# Anchor-aware IK: target the actual wrist/hand, not a guessed local axis.
	var grip:Vector3=shoulder+want*(0.48 if pistol else 0.37)+side*0.02-up*(0.04 if pistol else 0.12)
	# First-person ready pose: raise and extend the actual grip, not the camera or gun mesh.
	# IK retains bone lengths and the supporting hand follows the same weapon transform.
	if host.sandbox.player_tools.first_person:
		var view_up:Vector3=host.cam.global_basis.y if host.cam!=null else up
		var view_forward:Vector3=camera_forward.normalized()
		grip+=view_up*(0.09 if pistol else 0.14)+view_forward*(0.075 if pistol else 0.10)-side*(0.07 if pistol else 0.045)
	if host.sandbox.equipped=="Toolgun" and host.mechanisms!=null:grip-=want*0.045*clampf(host.mechanisms.toolgun_pulse/0.22,0.0,1.0)
	if host.sandbox.equipped=="Gun":
		var recoil:float=clampf(host.sandbox.weapon_fx.pulse(actor)/0.15,0.0,1.0)
		grip-=want*recoil*0.045;grip+=up*recoil*0.025
	f=grip_arm(f,18,grip,want,side-up*0.8)
	var hand:Vector3=world(host.recovery._p(f,20))
	# Solve camera/muzzle parallax using the same grip transform as firing and rendering.
	for iteration in range(4):
		var held:Transform3D=GripModel.grip_transform(name,hand,want)
		var muzzle:Vector3=held*Vector3(0,0,-GripModel.model_muzzle_distance(name))
		var next:Vector3=(target-muzzle).normalized()
		if next.length_squared()<0.01:break
		want=next
	aim_direction=want
	var hand_axis:Vector3=host.recovery._q(f,20)*Vector3.UP
	f=subtree(f,20,Quaternion(hand_axis.normalized(),native(want)).normalized(),r)
	# Rotating around the wrist anchor moves the hand center slightly. Correct the
	# final muzzle ray again so firing and the visible weapon use the final pose.
	hand=world(host.recovery._p(f,20))
	for iteration in range(3):
		var final_grip:Transform3D=GripModel.grip_transform(name,hand,aim_direction)
		var final_muzzle:Vector3=final_grip*Vector3(0,0,-GripModel.model_muzzle_distance(name))
		var corrected:Vector3=(target-final_muzzle).normalized()
		if corrected.length_squared()<0.01:break
		aim_direction=corrected
	if not host.runtime.is_severed(actor,14) and not host.runtime.is_severed(actor,15) and not host.runtime.is_severed(actor,16) and (phys or host.gun_two_hands):
		var held:Transform3D=GripModel.grip_transform(name,world(host.recovery._p(f,20)),aim_direction)
		var support:Vector3=held*Vector3(GripModel.grip_points(name)[1])
		f=grip_arm(f,14,support,aim_direction,-side-up*0.65)
	return f
# Original GTA IV upper-body joint rotations layered over independent Skate locomotion.
func gta_punch_tick(f:PackedFloat32Array,dt:float,allowed:bool)->PackedFloat32Array:
	if not allowed:gta_strike.clear();gta_queued=false;return f
	var brain=host.sandbox.brain
	if gta_strike.is_empty() and gta_queued:
		var clip:String="hero_melee_hook_l" if gta_next_left else "base_melee_cross_r"
		var hand:int=16 if gta_next_left else 20
		if host.runtime.is_severed(actor,hand):hand=36-hand;clip="hero_melee_hook_l" if hand==16 else "base_melee_cross_r"
		gta_queued=false
		if not host.recovery.clips.has(clip) or host.runtime.is_severed(actor,hand):return f
		var authored:String="punch_a" if hand==20 else "punch_b"
		var duration:float=clampf(mixamo_bank.duration(authored)/brain.strike_pace(actor),0.34,1.45)
		brain.spend_strike(actor,12.0);gta_next_left=hand==20
		gta_strike={"clip":clip,"mixamo":authored,"hand":hand,"t":0.0,"duration":duration,"hit":false}
	if gta_strike.is_empty():return f
	var t:float=float(gta_strike.t)+dt;gta_strike.t=t
	var phase:float=clampf(t/float(gta_strike.duration),0.0,1.0)
	if phase>=1.0:gta_strike.clear();return f
	var sampled:PackedFloat32Array=host.recovery._sample(str(gta_strike.clip),phase)
	if sampled.size()!=147:return f
	var r:Array=host.agents[actor]["rig"]
	var w:float=smoothstep(0.0,0.15,phase)*(1.0-smoothstep(0.78,1.0,phase))
	var out:=f.duplicate()
	# Reattach from the walking pelvis. No replacement of legs, root, or cadence.
	for i in range(7,21):
		var parent:int=int(r[i]["parent"])
		var local:Quaternion=host.recovery._q(sampled,parent).inverse()*host.recovery._q(sampled,i)
		var base_local:Quaternion=host.recovery._q(f,parent).inverse()*host.recovery._q(f,i)
		var q:Quaternion=(host.recovery._q(out,parent)*base_local.slerp(local,w)).normalized()
		host.recovery._write(out,i,host.recovery._p(out,i),q)
		host.sandbox.player_tools._reattach(out,f,r,i,true)
	var view:Vector3=-host.cam.global_basis.z if host.cam!=null else punch_view()
	var facing:float=host.recovery._body_heading(f)
	var turn:float=clampf(wrapf(atan2(-view.x,-view.z)-facing,-PI,PI),-1.25,1.25)
	out=subtree(out,7,Quaternion(Vector3(0,0,1),turn*w*0.7),r)
	# Correct the authored arc toward the view without straightening away the hook.
	var hand:int=int(gta_strike.hand);var upper:int=hand-2
	var palm:Vector3=brain._p(out,hand);var shoulder:Vector3=brain._p(out,upper);var elbow:Vector3=brain._p(out,upper+1)
	var reach:float=shoulder.distance_to(elbow)+elbow.distance_to(palm)
	var envelope:float=smoothstep(0.18,0.40,phase)*(1.0-smoothstep(0.61,0.85,phase))
	out=mixamo_arm(out,str(gta_strike.get("mixamo","punch_a")),phase,hand,w*0.88)
	palm=brain._p(out,hand);shoulder=brain._p(out,upper);elbow=brain._p(out,upper+1)
	out=arm(out,upper,palm.lerp(shoulder+view*reach*0.92,envelope*0.14),elbow-shoulder)
	if phase>0.22 and phase<0.82 and not bool(gta_strike.hit):
		# Reuse the existing physical swept-contact path and its one-hit guard.
		emotes.action={"hit":false,"punch_hand":hand}
		out=strike_contact(actor,previous_pose,out,dt,"PUNCH")
		gta_strike.hit=bool(emotes.action.get("hit",false));emotes.action.clear()
	return out
# Full-body ledge animation. All edits are local to the existing animated pose;
# joint lengths and native solver handoff are preserved by the same IK/FK helpers.
func parkour_pose(f:PackedFloat32Array,out:Dictionary)->PackedFloat32Array:
	var stage:String=str(out.get("mode",""))
	var attached:bool=bool(out.get("attached",false))
	var hands:Array=out.get("palms",[])
	var grip:float=clampf(float(out.get("hand_weight",0.0)),0.0,1.0)
	if not attached and (hands.size()!=2 or grip<=0.05 or stage not in ["Air","Catch"]):return f
	if attached and stage not in ["Catch","Hang","Mantle","Settle"]:return f
	var rig:Array=host.agents[actor]["rig"]
	var rt=host.runtime;var r=host.recovery
	var forward:Vector3=out.get("parkour_forward",Vector3(sin(core.yaw),0,cos(core.yaw)))
	if not attached and hands.size()==2:
		var midpoint:Vector3=(Vector3(hands[0])+Vector3(hands[1]))*0.5
		var toward:Vector3=midpoint-world(r._p(f,0));toward.y=0.0
		if toward.length_squared()>0.001:forward=toward.normalized()
	var side:Vector3=Vector3.UP.cross(forward).normalized()
	if side.length_squared()<0.001:return f
	var phase:float=clampf(float(out.get("parkour_phase",0.0)),0.0,1.0)
	var elapsed:float=float(out.get("parkour_age",0.0))
	var anchor:Vector3=out.get("parkour_anchor",feet)
	var landing:Vector3=out.get("parkour_landing",feet)
	var w:float=1.0 if attached else grip
	if attached and stage=="Catch":w=smoothstep(0.0,0.82,phase)
	if stage=="Settle":w=1.0-smoothstep(0.0,1.0,phase)
	var pull:float=smoothstep(0.06,0.50,phase) if stage=="Mantle" else 0.0
	var press:float=smoothstep(0.34,0.70,phase)*(1.0-smoothstep(0.82,1.0,phase)) if stage=="Mantle" else 0.0
	var crouch:float=smoothstep(0.31,0.70,phase)*(1.0-smoothstep(0.90,1.0,phase)) if stage=="Mantle" else 0.0
	# Pelvis weight shift, spinal flexion and counter-rotation of the head.
	var lean:float=(0.12 if attached else 0.22)+0.24*pull+0.46*press
	var asym:float=0.10*sin(phase*PI) if stage=="Mantle" else 0.025*sin(elapsed*2.2)
	var hip_shift:Vector3=(-forward*0.045+side*asym-Vector3.UP*(0.05+0.37*crouch))*w
	if attached:
		for i in range(21):r._write(f,i,r._p(f,i)+native(hip_shift),r._q(f,i))
		f=subtree(f,0,Quaternion(native(side),(0.06+0.18*pull)*w),rig)
	for spine in [7,8,9,10]:
		var q:Quaternion=Quaternion(native(side),lean*w*0.25)*Quaternion(Vector3.BACK,asym*w*0.25)
		f=subtree(f,spine,q.normalized(),rig)
	f=subtree(f,12,Quaternion(native(side),-lean*w*0.50),rig)
	# Bend both legs during reach/catch; one leg leads over the edge before the other.
	for upper in [1,4]:
		var foot:int=upper+2
		if rt.is_severed(actor,upper) or rt.is_severed(actor,foot):continue
		var lateral:float=1.0 if (world(joint(f,upper,rig))-world(r._p(f,0))).dot(side)>0.0 else -1.0
		var lead:bool=lateral>0.0
		var goal:Vector3=sole(f,foot,rig)
		if attached:
			var hang_goal:Vector3=feet+side*lateral*0.16+forward*0.14+Vector3.UP*(0.13+(0.09 if lead else 0.0))
			if stage=="Mantle":
				var lift:float=smoothstep(0.22 if lead else 0.42,0.49 if lead else 0.70,phase)
				var over:float=smoothstep(0.51 if lead else 0.67,0.73 if lead else 0.92,phase)
				var plant:Vector3=landing+side*lateral*0.16+forward*(0.06 if lead else -0.06)+Vector3.UP*0.012
				var clear_edge:Vector3=anchor-forward*0.18+side*lateral*0.16+Vector3.UP*0.12
				goal=hang_goal.lerp(clear_edge,lift).lerp(plant,over)
			elif stage=="Settle":
				goal=landing+side*lateral*0.16+forward*(0.06 if lead else -0.06)+Vector3.UP*0.012
			else:
				goal=hang_goal+Vector3.UP*(0.025*sin(elapsed*2.8+float(upper)))
		else:
			goal+=forward*0.08*w+Vector3.UP*(0.10 if lead else 0.06)*w
		f=leg_ik(f,upper,goal,Vector3.UP,w,rig,forward+side*lateral*0.12)
	# Reach with clavicles and elbows, then pin the palms at the surface.
	# The hand contact is solved after the spine and legs so the body cannot drag it away.
	for k in range(2):
		var upper:int=14 if k==0 else 18
		if rt.is_severed(actor,upper) or rt.is_severed(actor,upper+2):continue
		var sign_value:float=1.0 if k==0 else -1.0
		var clavicle:int=upper-1
		var shrug:float=(0.15+0.12*(1.0-pull))*grip
		f=subtree(f,clavicle,Quaternion(native(forward),-sign_value*shrug),rig)
		if hands.size()==2 and grip>0.001:
			var palm:Vector3=Vector3(hands[k])+Vector3.UP*0.025
			var current:Vector3=world(r._p(f,upper+2))
			var goal:Vector3=current.lerp(palm,grip)
			var palm_axis:Vector3=(forward-Vector3.UP*(0.10+0.65*press)).normalized()
			f=grip_arm(f,upper,goal,palm_axis,side*sign_value*0.48-Vector3.UP-forward*0.18)
		elif attached and stage in ["Mantle","Settle"]:
			# Arms swing forward for balance as the hips move above the feet.
			var shoulder:Vector3=world(joint(f,upper,rig))
			var current:Vector3=world(r._p(f,upper+2))
			var goal:Vector3=shoulder+forward*0.22+side*sign_value*0.10-Vector3.UP*0.32
			f=arm(f,upper,current.lerp(goal,w),side*sign_value-Vector3.UP)
	return f

func overlay(f:PackedFloat32Array,armed:bool,attached:bool,palms:Array,hand_weight:float,dt:float)->PackedFloat32Array:
	var r:Array=host.agents[actor]["rig"]
	var facing:float=wrapf(core.yaw+PI,-PI,PI)
	var desired_yaw:float=clampf(wrapf(host.yaw-facing,-PI,PI),-deg_to_rad(65),deg_to_rad(65))
	look.x=move_toward(look.x,desired_yaw,dt*10);look.y=move_toward(look.y,clampf(host.pitch,-deg_to_rad(70),deg_to_rad(84)),dt*9)
	if attached or hand_weight>0.05:
		if palms.size()==2:
			for k in range(2):
				var upper:int=14 if k==0 else 18;var h:Vector3=world(host.recovery._p(f,upper+2));var goal:Vector3=h.lerp(palms[k],hand_weight)
				f=arm(f,upper,goal,Vector3.DOWN)
		return f
	var head_yaw:float=clampf(look.x,-deg_to_rad(22),deg_to_rad(22))
	var torso_yaw:float=clampf(look.x-head_yaw,-deg_to_rad(30),deg_to_rad(30))
	for k in [7,9]:f=subtree(f,k,Quaternion(Vector3(0,0,1),torso_yaw*0.5),r)
	if armed:
		# Use the actual authored aim chain, including shoulders, elbows and wrists.
		# Physgun uses the two-handed rifle aim clip as an adapter (not a Skate clip).
		var clip:String=host.sandbox._gun_clip("aim") if host.sandbox.equipped=="Gun" else "rifle_aim"
		if host.recovery.clips.has(clip):
			var phase:float=0.5
			if host.sandbox.equipped=="Gun" and host.sandbox.weapon_fx.pulse(actor)>0.0 and host.recovery.clips.has(host.sandbox._gun_clip("fire")):
				clip=host.sandbox._gun_clip("fire");phase=1.0-clampf(host.sandbox.weapon_fx.pulse(actor)/0.15,0.0,1.0)
			if host.sandbox.equipped=="Toolgun" and host.mechanisms!=null and host.mechanisms.toolgun_pulse>0.0 and host.recovery.clips.has("rifle_fire"):
				clip="rifle_fire";phase=1.0-clampf(host.mechanisms.toolgun_pulse/0.22,0.0,1.0)
			var gun:PackedFloat32Array=host.recovery._sample(clip,phase)
			if gun.size()==147:
				for i in range(13,21):
					if i<17 and host.sandbox.equipped=="Gun" and not host.gun_two_hands:continue
					var parent:int=int(r[i]["parent"])
					var rot:Quaternion=host.recovery._q(f,parent)*host.recovery._q(gun,parent).inverse()*host.recovery._q(gun,i)
					host.recovery._write(f,i,host.recovery._p(f,i),rot.normalized());host.sandbox.player_tools._reattach(f,f,r,i,true)
		# Pitch is applied by aim_weapon_pose after transitions, so the displayed barrel and shot agree.

	var q:=Quaternion(Vector3(0,0,1),head_yaw)*Quaternion(Vector3(cos(facing),sin(facing),0),look.y)
	f=subtree(f,12,q,r)
	return f
func blend(a:PackedFloat32Array,b:PackedFloat32Array,t:float)->PackedFloat32Array:
	if a.size()!=147 or b.size()!=147:return b
	var f:=PackedFloat32Array()
	for i in range(21):host.recovery._put(f,host.recovery._p(a,i).lerp(host.recovery._p(b,i),t),host.recovery._q(a,i).slerp(host.recovery._q(b,i),t).normalized())
	return f
func tick(move:Vector2,dt:float)->void:
	var id:int=host.sandbox.hero
	if actor!=id:
		var requested:int=physical_requested
		leave();actor=id;physical_requested=requested
	if id<0 or not host.agents.has(id) or not ready():return
	if host.free_move or host.taxi_drive:
		_end_shot_control();host.mechanisms.advanced.leave_seat();_leave_special(id);interrupt(id);return
	if host.recovery.shot_locked(id):
		interrupt(id);_release_held_pose(id);physical_requested=-1
		_shot_control(id,move,dt);return
	if reaction_actor>=0:_end_shot_control()
	if physical_requested>=0:
		host.mechanisms.advanced.leave_seat();_leave_special(id)
		var kind:int=physical_requested;physical_requested=-1;_begin_physical(id,kind)
	if physical_actor<0 and pose_held and not owns(id) and not host.recovery.rising(id) and (host.runtime.is_fallen(id) or host.freefall_actors.has(id)):
		physical_actor=id;physical_elapsed=0.0;active_drop=true
	if physical_actor==id:
		physical_elapsed+=dt
		if not host.sandbox._alive(id):_release_held_pose(id);physical_actor=-1;return
		_hold_physical_pose(id)
		if pose_applied:return
		var fallen:bool=host.runtime.is_fallen(id) or host.recovery.rising(id)
		if physical_elapsed<(0.35 if active_drop else 1.0) or fallen or host.gta_task_holds.has(id) or not host.recovery.feet_supported(id) or not host.runtime.is_balancing(id):return
		# Return to the same independent Skate offboard controller, not a new skater.
		_release_held_pose(id);physical_actor=-1;physical_elapsed=0.0;active_drop=false
	if flying and owns(id):
		if host.recovery.shot_locked(id) or host.runtime.is_dead(id) or host.drag_id==id:interrupt(id);return
		_flight_tick(id,move,dt);return
	if _special_tick(id,move,dt):return
	if owned and not owns(id):clear_stance();owned=false;emotes.reset();gta_strike.clear();gta_queued=false;melee_action.clear();melee_queued=false;gesture=""
	var recovery=host.recovery;var runtime=host.runtime;var brain=host.sandbox.brain
	if recovery.has_cuts(id):
		if owns(id):interrupt(id)
		return
	if not host.sandbox._alive(id) or recovery.shot_locked(id) or recovery.rising(id) or recovery.frozen.has(id) or host.drag_id==id or host.freefall_actors.has(id) or host._awareness_busy(id) or brain.actions.has(id) or recovery.action_states.has(id) or host.taxi_holds.has(id) or (host.fire_system!=null and host.fire_system.active(id)) or host.gta_task_holds.has(id) or (host.injuries!=null and host.injuries.owns(id)) or runtime.is_severed(id,1) or runtime.is_severed(id,4):interrupt(id);return
	if not owned:
		if not recovery.feet_supported(id) or runtime.is_fallen(id) or runtime.velocity(id).length()>1.4 or float(recovery.cooldown.get(id,0))>0:return
		var current:PackedFloat32Array=runtime.part_frames(id)
		if current.size()!=147:return
		host._release_native_authority(id);recovery.cancel(id);runtime.follow_mask(id,PackedFloat32Array(),0.0,0.0,0.0);runtime.task(id,"stop");runtime.animated(id,1)
		var hip:Vector3=world(recovery._p(current,0));feet=Vector3(hip.x,recovery._floor(current),hip.z)
		clear_stance();pivot_clock=-1.0;core=Core.new();core.yaw=wrapf(recovery._body_heading(current)+PI,-PI,PI);previous_pose=current;enter_pose=current;age=0;owned=true;last_clip="";look=Vector2.ZERO
		recovery.states[id]={"kind":"offboard","prev":current}
	for prop in host.props:
		if not is_instance_valid(prop) or prop==host.drag_prop:continue
		var delta:Vector3=feet+Vector3.UP*0.9-prop.global_position
		var relative:Vector3=prop.linear_velocity-core.velocity
		if relative.length_squared()>9.0 and delta.length()<4.0:
			var time:float=clampf(delta.dot(relative)/relative.length_squared(),0,0.22)
			if time>0 and (delta-relative*time).length()<0.6:
				interrupt(id);return
	var armed:bool=host.sandbox.equipped in ["Physgun","Gun","Toolgun"]
	if host.sandbox.equipped!="Gun":brain.player_fire_pending=false;brain.player_fire_at=Vector3.INF
	var forward:=Vector3(-sin(host.yaw),0,-cos(host.yaw));var right:=Vector3(cos(host.yaw),0,-sin(host.yaw))
	var direction:Vector3=(forward*move.y+right*move.x).limit_length(1)
	var melee_facing:bool=not armed and (gta_queued or not gta_strike.is_empty() or melee_queued or not melee_action.is_empty() or host.sandbox.fighter_loadout not in ["Fighter","Sheriff"])
	var reverse:bool=move.y< -0.12 and absf(move.y)>=absf(move.x)*0.6
	var ground:Dictionary=query(feet+Vector3.UP*0.22,feet-Vector3.UP*0.12,0.0)
	var grounded:bool=core.ledge.is_empty() and not ground.is_empty() and ground.normal.y>0.5 and core.velocity.y<=0.01
	if grounded:feet.y=ground.position.y
	var normal:Vector3=ground.normal if grounded else Vector3.UP
	var wall:Dictionary=query(feet+Vector3.UP*0.8,feet+Vector3.UP*0.8+direction.normalized()*0.42,0.16) if direction.length_squared()>0.001 else {}
	# Inspect both lateral supports rather than treating every surface as flat.
	core.ground_thin=false;core.surface_stairs=false;core.stairs_down=false
	if grounded:
		var side:Vector3=Vector3(cos(core.yaw),0,-sin(core.yaw))
		var left:Dictionary=query(feet+side*0.32+Vector3.UP*0.25,feet+side*0.32-Vector3.UP*0.22,0.0)
		var right_hit:Dictionary=query(feet-side*0.32+Vector3.UP*0.25,feet-side*0.32-Vector3.UP*0.22,0.0)
		core.ground_thin=left.is_empty() and right_hit.is_empty()
		if direction.length_squared()>0.01:
			var ahead:Vector3=feet+direction.normalized()*0.35
			var step_hit:Dictionary=query(ahead+Vector3.UP*0.35,ahead-Vector3.UP*0.35,0.0)
			if not step_hit.is_empty():
				core.surface_stairs=absf(step_hit.position.y-feet.y)>0.07 and absf(step_hit.position.y-feet.y)<0.31 and normal.y>0.95
				core.stairs_down=step_hit.position.y<feet.y
	var was_air:bool=core.mode=="Air";var fall_speed:float=maxf(0,-core.velocity.y)
	core.sandbox_turn=true
	core.combat_facing=true
	var old_yaw:float=core.yaw
	var out:Dictionary=core.step(direction,grounded,normal,host.sandbox.sprint or PCBindings.down("sprint"),jump_requested,reverse,armed,wrapf(host.yaw+PI,-PI,PI),wall.get("normal",Vector3.ZERO),feet,query,climb_requested,release_requested,dt)
	jump_requested=false;climb_requested=false;release_requested=false
	var target_velocity:Vector3=out.velocity
	var next:Vector3=out.root if out.attached else feet+target_velocity*dt
	if grounded and not out.attached and ground.get("collider") is RigidBody3D:
		var platform:RigidBody3D=ground.collider
		next+=platform.linear_velocity*dt
	if grounded and out.mode!="Air" and not out.attached:
		var support:Dictionary=query(next+Vector3.UP*0.35,next-Vector3.UP*0.36,0.0)
		if not support.is_empty() and support.normal.y>0.5:next.y=support.position.y
		elif support.is_empty():core.velocity.y=0;core.begin_air(feet,query,core.horizontal(core.velocity).length()>=3.0)
	if out.mode=="Air" and core.velocity.y<0 and not out.attached:
		var landing:Dictionary=query(feet+Vector3.UP*0.02,next-Vector3.UP*0.025,0.0)
		if not landing.is_empty() and landing.normal.y>0.5:next.y=landing.position.y;core.begin_land()
	if out.attached and (runtime.is_severed(id,16) or runtime.is_severed(id,20)):
		core.ledge.clear();core.velocity=Vector3.ZERO;core.reach=0.0;core.cooldown=0.3;core.begin_air(feet,query,false)
		out.attached=false;out.hand_weight=0.0;out.palms=[];out.mode="Air";out.clip=core.jump_clip;out.time=0.0;out.loop=false;next=feet
	if not out.attached:next=_actor_slide(feet,next,dt)
	var motion:Vector3=next-feet
	if motion.length_squared()>0.000001:
		var body_hit:Dictionary=query(feet+Vector3.UP*0.75,next+Vector3.UP*0.75,0.16)
		var head_hit:Dictionary=query(feet+Vector3.UP*1.55,next+Vector3.UP*1.55,0.12)
		if not body_hit.is_empty() or not head_hit.is_empty():
			if out.attached:
				core.ledge.clear();core.velocity=Vector3.ZERO;core.reach=0.0;core.cooldown=0.3;core.begin_air(feet,query,false)
				out.attached=false;out.hand_weight=0.0;out.palms=[];out.mode="Air";out.clip=core.jump_clip;out.time=0.0;out.loop=false
			if not body_hit.is_empty():
				var hit_normal:Vector3=body_hit.normal
				var collider:Variant=body_hit.get("collider")
				if collider is RigidBody3D and not collider.freeze and not bool(collider.get_meta("map_geometry",false)):
					var approach:float=maxf(0.0,-core.velocity.dot(hit_normal))
					var reduced_mass:float=(65.0*collider.mass)/(65.0+collider.mass)
					collider.apply_impulse(-hit_normal*minf(approach*reduced_mass*0.28,collider.mass*0.35),Vector3(body_hit.position)-collider.global_position)
				if core.velocity.dot(hit_normal)<0.0:core.velocity-=hit_normal*core.velocity.dot(hit_normal)
				var tangent:Vector3=motion-hit_normal*minf(motion.dot(hit_normal),0.0)
				next=feet+tangent if query(feet+Vector3.UP*0.75,feet+tangent+Vector3.UP*0.75,0.16).is_empty() else feet
			else:next=feet
			if motion.y>0.0 and not head_hit.is_empty():core.velocity.y=0;next.y=feet.y
	var root_step:Vector3=next-feet
	feet=next
	if was_air and core.mode=="Land" and fall_speed>6.5:
		host.agents[id]["health"]=maxf(0,float(host.agents[id]["health"])-(fall_speed-6.5)*8.0)
		if float(host.agents[id]["health"])<=0:runtime.set_dead(id,1)
		if fall_speed>9.0 or not host.sandbox._alive(id):interrupt(id);return
	var clip:String=out.clip;var t:float=out.time;var loop:bool=out.loop
	if core.mode=="Land" and out.mode=="Air":
		clip=core.land_clip;t=0.0;loop=false
	var layer:="";var layer_time:=0.0;var layer_weight:=0.0
	if gesture.begins_with("GESTURE_"):
		if armed or direction.length()>0.08 or core.mode!="Stand" or out.attached:
			gesture=""
		else:
			var c:Dictionary=index[gesture]
			var gesture_duration:float=float(c.frames-1)/float(c.fps)
			if gesture_time<=gesture_duration:
				clip=gesture;t=gesture_time;loop=false;gesture_time+=dt
			else:gesture=""
	elif not gesture.is_empty():
		if core.mode=="Air":
			var intro:String=gesture.replace("_CYC_","_INTO_")
			var intro_duration:float=core.duration(intro) if index.has(intro) else 0.0
			layer=intro if gesture_time<intro_duration else gesture
			layer_time=gesture_time if gesture_time<intro_duration else gesture_time-intro_duration
			layer_weight=minf(clampf(gesture_time/0.15,0.0,1.0),clampf((core.predicted_air-core.air_time)/0.3,0.0,1.0))
			gesture_time+=dt
		elif out.mode!="Catch":gesture=""
	var channel:Dictionary=emotes.tick(dt,not armed and not out.attached and core.mode in ["Stand","Walk","Run","Sprint","Land"],direction.length()>0.08)
	if clip.begins_with("GESTURE_"):channel={}
	var f:=retarget(clip,t,loop,layer,layer_time,layer_weight,channel)
	if f.size()!=147:interrupt(id);return
	if core.mode!="Air" and not out.attached:f=recovery._ground_clip(f,feet.y)
	if not clip.begins_with("GESTURE_") and not out.attached and (channel.is_empty() or armed):f=overlay(f,armed,false,[],0.0,dt)
	# Lock the procedural hand targets after transition blending, not before it.
	if clip!=last_clip:
		blend_pose=previous_pose;clip_blend=0;last_clip=clip
		current_blend_duration=0.05 if clip.begins_with("NB_LAND_") else 0.1 if clip.begins_with("JNB_") or clip.contains("_INTO_") else 0.2
		if float(out.get("blend_override",-1.0))>=0.0:current_blend_duration=float(out.blend_override)
	clip_blend+=dt;age+=dt
	# Blend orientation/relative positions, not absolute old root, to avoid dragging behind the controller.
	var blend_duration:float=current_blend_duration
	if blend_pose.size()==147 and clip_blend<blend_duration:
		var shifted:=blend_pose.duplicate();var shift:Vector3=recovery._p(f,0)-recovery._p(shifted,0)
		for k in range(21):recovery._write(shifted,k,recovery._p(shifted,k)+shift,recovery._q(shifted,k))
		f=blend(shifted,f,smoothstep(0,blend_duration,clip_blend))
		var rig:Array=host.agents[id]["rig"]
		for k in range(1,21):host.sandbox.player_tools._reattach(f,f,rig,k,true)
	if out.attached and str(out.get("mode","")) in ["Catch","Mantle"]:
		f=mixamo_air(f,"jump",clampf(float(out.get("parkour_phase",0.0)),0.0,1.0),0.16)
	if out.attached or (not armed and float(out.hand_weight)>0.05):f=parkour_pose(f,out)
	# Normal locomotion remains on its existing authored clips and stance solver.
	var stride_eligible:bool=grounded and loop and core.mode in ["Walk","Run","Sprint"] and not out.attached and not core.surface_stairs and not core.ground_thin and normal.y>0.90 and core.slide.length()<1.1 and wall.is_empty() and clip_blend>=blend_duration and root_step.length()>0.001
	f=directional_stride(f,core.velocity,armed,stride_eligible)
	f=stabilize_stride(f,root_step,stride_eligible,dt)
	if not out.attached and core.mode=="Air" and core.velocity.y>0.0:f=mixamo_air(f,"jump",clampf(core.air_time/0.24,0.0,1.0),0.33)
	if was_air and core.mode=="Land":
		landing_motion="roll" if fall_speed>5.5 and core.horizontal(core.velocity).length()>2.5 else ("land" if fall_speed>2.5 else "")
		landing_age=0.0
	if not out.attached and core.mode=="Land" and not landing_motion.is_empty():
		landing_age+=dt
		var landing_phase:float=clampf(landing_age/maxf(0.2,mixamo_bank.duration(landing_motion)),0.0,1.0)
		f=mixamo_air(f,landing_motion,landing_phase,0.30*sin(landing_phase*PI))
	else:landing_motion=""
	var yaw_step:float=wrapf(core.yaw-old_yaw,-PI,PI)
	var leg_grounded:bool=grounded and not out.attached and core.mode in ["Stand","Walk","Run","Sprint","Land"]
	f=lower_body_ik(f,leg_grounded,normal,root_step,dt,yaw_step)
	f=pivot_feet(f,leg_grounded and core.mode=="Stand" and core.horizontal(core.velocity).length()<0.6 and not core.ground_thin and not core.surface_stairs,yaw_step,dt)
	if armed and not out.attached:f=aim_weapon_pose(f)
	f=gta_punch_tick(f,dt,not armed and not out.attached and host.sandbox.fighter_loadout=="Fighter" and core.mode in ["Stand","Walk","Run","Sprint","Land"])
	f=melee_pose_tick(f,dt,not armed and not out.attached and core.mode in ["Stand","Walk","Run","Sprint","Land"])
	if bool(channel.get("strike",false)):f=steer_punch(f,channel)
	if bool(channel.get("strike",false)) and emotes.action.has("contact_plane"):
		f=respect_strike_plane(f,emotes.action.contact_plane)
	if bool(channel.get("strike",false)) and bool(channel.get("contact",false)) and not bool(emotes.action.get("hit",true)):
		f=strike_contact(id,previous_pose,f,dt,str(channel.get("family","")))
	if not recovery._apply(id,f,previous_pose,dt):interrupt(id);return
	previous_pose=f;recovery.states[id]["prev"]=f
	fire_delay=maxf(0,fire_delay-dt)
	if armed and host.sandbox.equipped=="Gun" and brain.player_fire_pending and fire_delay<=0 and not out.attached:
		# Fire from the same final arm pose used by the model, never from the pointer ray.
		if not host.runtime.is_severed(id,20) and not host.runtime.is_severed(id,19):
			brain._shoot_ray(id,host.weapon_idx,f,weapon_direction(f))
		brain.player_fire_pending=false;brain.player_fire_at=Vector3.INF;fire_delay=host.sandbox.weapon_interval(host.weapon_idx)

func respect_strike_plane(f:PackedFloat32Array,plane:Dictionary)->PackedFloat32Array:
	var part:int=int(plane.part)
	if part not in [15,16,19,20]:return f
	var brain=host.sandbox.brain
	var upper:int=14 if part<=16 else 18
	var center:Vector3=brain._p(f,part)
	var normal:Vector3=plane.normal
	var point:Vector3=plane.point
	var depth:float=float(plane.radius)-(center-point).dot(normal)
	if depth<=0.0:return f
	var hand:Vector3=brain._p(f,upper+2)
	var bias:Vector3=brain._p(f,upper+1)-brain._p(f,upper)
	return arm(f,upper,hand+normal*minf(depth,0.25),bias)
func punch_view()->Vector3:
	if host.cam!=null:return -host.cam.global_basis.z.normalized()
	return Vector3(-sin(host.yaw)*cos(host.pitch),-sin(host.pitch),-cos(host.yaw)*cos(host.pitch)).normalized()

func steer_punch(f:PackedFloat32Array,channel:Dictionary)->PackedFloat32Array:
	if not str(channel.get("family","")).contains("PUNCH"):return f
	var brain=host.sandbox.brain
	var rig:Array=host.agents[actor]["rig"]
	var facing:float=wrapf(core.yaw+PI,-PI,PI)
	var yaw_delta:float=clampf(wrapf(host.yaw-facing,-PI,PI),-1.25,1.25)
	var weight:float=float(channel.get("weight",0.0))
	for part in [7,9]:f=subtree(f,part,Quaternion(Vector3(0,0,1),yaw_delta*0.42*weight),rig)
	var want:Vector3=punch_view()
	var hand:int=int(emotes.action.get("punch_hand",-1))
	if hand<0:
		var l:float=(brain._p(f,16)-brain._p(f,14)).dot(want)
		var r:float=(brain._p(f,20)-brain._p(f,18)).dot(want)
		hand=20 if r>=l else 16
		if float(channel.get("phase",0.0))>0.10:emotes.action["punch_hand"]=hand
	if host.runtime.is_severed(actor,hand):return f
	var upper:int=hand-2
	var shoulder:Vector3=brain._p(f,upper);var elbow:Vector3=brain._p(f,upper+1);var palm:Vector3=brain._p(f,hand)
	var phase:float=float(channel.get("phase",0.0))
	var envelope:float=smoothstep(0.04,0.29,phase)*(1.0-smoothstep(0.42,0.80,phase))*weight
	var reach:float=shoulder.distance_to(elbow)+elbow.distance_to(palm)
	var goal:Vector3=shoulder+want*reach*0.92
	return arm(f,upper,palm.lerp(goal,envelope),elbow-shoulder)

func strike_contact(id:int,previous:PackedFloat32Array,current:PackedFloat32Array,dt:float,family:String)->PackedFloat32Array:
	if previous.size()!=147 or current.size()!=147:return current
	var brain=host.sandbox.brain
	var parts:Array[int]=[16,20]
	if family.contains("PUNCH") and emotes.action.has("punch_hand"):parts=[int(emotes.action.punch_hand)]
	if family.contains("BODYCHECK"):parts=[7,9,13,17]
	elif family.contains("CLOTHESLINE"):parts=[15,16,19,20]
	var root_motion:Vector3=brain._p(current,0)-brain._p(previous,0)
	var rig:Array=host.agents[id]["rig"]
	var best:Dictionary={};var earliest:float=INF
	for part in parts:
		if host.runtime.is_severed(id,part):continue
		var a:Vector3=brain._p(previous,part);var b:Vector3=brain._p(current,part)
		var motion:Vector3=b-a
		var swing:Vector3=motion-root_motion
		var speed:float=swing.length()/maxf(dt,0.001)
		if motion.length()<0.005 or speed<0.4:continue
		var direction:Vector3=motion.normalized()
		var radius:float=clampf(float(rig[part]["radius"]),0.035,0.13)
		var end:Vector3=b+direction*radius
		var length:float=a.distance_to(end)
		# Approximate a swept hand/forearm volume by seven parallel rays. Nearest hit wins,
		# including static walls and rigid props, so a punch cannot hit through a wall.
		var side:Vector3=direction.cross(Vector3.UP).normalized()
		if side.length_squared()<0.01:side=Vector3.RIGHT
		var up:Vector3=side.cross(direction).normalized()
		var offsets:Array[Vector3]=[Vector3.ZERO,side*radius,-side*radius,up*radius,-up*radius,(side+up).normalized()*radius,(-side-up).normalized()*radius]
		var nearby:Array[int]=[]
		for other in host.agents:
			if other!=id and host.runtime.center(other).distance_to(a)<2.2:nearby.append(int(other))
		for offset in offsets:
			var start:Vector3=a+offset;var finish:Vector3=end+offset
			var wall:Dictionary=host.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start,finish))
			var limit:float=length
			if not wall.is_empty():
				limit=start.distance_to(wall.position)
				var fraction:float=limit/maxf(length,0.001)
				if fraction<earliest:
					earliest=fraction;best={"victim":-1,"part":-1,"source_part":part,"point":wall.position,"normal":wall.normal,"collider":wall.collider,"direction":direction,"speed":speed,"center":wall.position-offset-direction*radius}
			if limit<=0.001:continue
			for other in nearby:
				var pick:PackedFloat32Array=host.runtime.ray_pick(other,start,start+direction*limit)
				if pick.size()!=4:continue
				var point:=Vector3(pick[1],pick[2],pick[3]);var distance:float=start.distance_to(point)
				var fraction:float=distance/maxf(length,0.001)
				if fraction<earliest and distance<=limit+0.001:
					earliest=fraction;best={"victim":other,"part":int(pick[0]),"source_part":part,"point":point,"normal":-direction,"direction":direction,"speed":speed,"center":point-offset-direction*radius}
	if best.is_empty():return current
	emotes.action["hit"]=true
	var hit_dir:Vector3=best.direction
	# The impulse follows the actual striking sweep; bias toward the view only
	# when the fist is moving forward, never on an opposite/retracting stroke.
	if family.contains("PUNCH") and hit_dir.dot(punch_view())>0.25:hit_dir=hit_dir.lerp(punch_view(),0.35).normalized()
	var impulse:Vector3=hit_dir*clampf(float(best.speed)*6.5,5.0,62.0)
	if int(best.victim)>=0:
		if host.sandbox._alive(int(best.victim)):
			brain._melee_contact(int(best.victim),int(best.part),best.point,impulse,float(best.speed),6.0,id,0.65)
		else:
			host.runtime.impulse(int(best.victim),int(best.part),best.point,impulse)
			if host.impact_fx!=null:host.impact_fx.emit_blunt(best.point,best.normal,float(best.speed))
	else:
		var collider:Variant=best.get("collider")
		if is_instance_valid(collider) and collider.has_meta("monster_spider"):
			host.monsters.damage(int(collider.get_meta("monster_spider")),8.0,impulse)
		if collider is RigidBody3D and not collider.freeze:
			collider.apply_impulse(impulse,best.point-collider.global_position)
		elif collider is StaticBody3D or (collider is RigidBody3D and collider.freeze):
			var hit_part:int=int(best.source_part)
			emotes.action["contact_plane"]={"part":hit_part,"point":best.point,"normal":best.normal,"radius":clampf(float(rig[hit_part]["radius"]),0.035,0.13)}
		if host.impact_fx!=null:host.impact_fx.emit_blunt(best.point,best.normal,float(best.speed))
	# Stop the striking hand at contact and blend out only the upper-body strike.
	# Never cancel the walking controller or reset cadence on a hit.
	var part:int=int(best.source_part)
	if part in [15,16,19,20]:
		var upper:int=14 if part<=16 else 18
		var hand:Vector3=brain._p(current,upper+2)
		var correction:Vector3=best.center-brain._p(current,part)
		var elbow_bias:Vector3=brain._p(current,upper+1)-brain._p(current,upper)
		current=arm(current,upper,hand+correction.limit_length(0.25),elbow_bias)
	if emotes.action.has("contact_plane"):current=respect_strike_plane(current,emotes.action.contact_plane)
	emotes.finish_contact()
	return current
