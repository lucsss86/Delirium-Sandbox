extends RefCounted
## Persistent frontend preferences. No gameplay simulation or animation data is owned here.
const PATH="user://delirium-presentation.cfg"
const GROUPS={
	"Graphics": [
		["ui_blur","Frosted UI background blur",true],
		["ambient","Ambient fill",0.46,0.0,1.0,0.01], ["sun","Key light intensity",0.77,0.0,2.0,0.01], ["fill","Fill light intensity",0.17,0.0,0.8,0.01], ["elevation","Sun elevation",48.0,15.0,80.0,1.0], ["azimuth","Sun azimuth",-38.0,-180.0,180.0,1.0],
		["floor","Floor lightness",0.80,0.35,1.0,0.01], ["background","Background lightness",0.94,0.4,1.0,0.01], ["roughness","Body roughness",0.90,0.1,1.0,0.01], ["specular","Body specular",0.15,0.0,1.0,0.01],
		["shadows","Projected shadows",true], ["contact","Contact shadows",true], ["shadow_blur","Shadow softness",1.8,0.0,5.0,0.1], ["shadow_bias","Shadow bias",0.045,0.0,0.2,0.005], ["normal_bias","Shadow normal bias",0.35,0.0,2.0,0.05], ["shadow_distance","Shadow distance",24.0,10.0,100.0,1.0], ["contact_opacity","Contact shadow opacity",0.88,0.0,1.0,0.01], ["contact_body","Body contact size",1.0,0.25,2.5,0.05], ["contact_foot","Foot contact size",1.0,0.25,2.5,0.05], ["contact_prop","Prop contact size",1.0,0.25,2.5,0.05], ["contact_fade","Contact height fade",1.0,0.1,2.0,0.05], ["contact_offset","Contact shadow offset",1.0,0.0,2.0,0.05], ["contact_height","Contact height range",1.0,0.25,2.0,0.05], ["grid","Floor grid",true],["clouds","Sky cloud coverage",0.55,0.0,1.0,0.01],["outdoor_sky","Blue gradient sky",true], ["fog","Distance fog",false], ["ssao","Screen-space ambient occlusion",true], ["msaa","4x MSAA",false], ["render_scale","3D resolution scale",1.0,0.6,1.0,0.05], ["fps","Frame limit",60.0,30.0,120.0,15.0], ["vsync","VSync",true]],
	"Controls": [["camera_sensitivity","Camera sensitivity",1.0,0.25,2.0,0.01],["invert_camera_x","Invert horizontal camera",false],["invert_camera_y","Invert vertical camera",false],["freecam_speed","Freecam speed",4.5,0.5,20.0,0.1],["fov","Field of view",55.0,35.0,90.0,1.0],["mobile_controls_enabled","Touch controls",true],["touch_size","Touch button size",1.0,0.8,1.35,0.01],["touch_opacity","Touch opacity",0.72,0.35,1.0,0.01],["touch_left","Left-handed controls",false],["dock_width","In-game dock width",340.0,340.0,480.0,5.0]],
	"Physics": [["strength","Push impulse",35.0,5.0,180.0,1.0],["strength_scale","Muscle strength",1.0,0.3,2.5,0.01],["speed","Simulation time scale",1.0,0.0625,4.0,0.0625],["prop_traction","Prop foot grip",1.0,0.0,1.5,0.05],["grab_spring","Prop grab spring",40.0,5.0,150.0,1.0],["grab_damping","Prop grab damping",9.0,0.0,40.0,1.0],["grab_max","Grab force cap",25.0,5.0,100.0,1.0],["homer_grab_force","Homer grab force",420.0,50.0,1000.0,10.0],["homer_grab_response","Homer grab response",18.0,2.0,45.0,1.0],["homer_grab_damping","Homer grab damping",24.0,2.0,60.0,1.0],["morpheme_mode","Runtime ownership (0 Delirium / 1 D-M / 2 M-D / 3 Morpheme)",0.0,0.0,3.0,1.0],["morpheme_weight","Morpheme upper-body blend",0.55,0.0,1.0,0.01],["morpheme_leg_weight","Morpheme leg blend",0.48,0.0,1.0,0.01],["native_balance_assist","Native balance feedback",true],["native_hazard_assist","Native hazard assistance",true],["native_recovery_assist","Native recovery assistance",true],["morpheme_gaze","Native gaze",true],["morpheme_budget","Morpheme actor budget",4.0,1.0,8.0,1.0],["grab_length","Homer leash slack",0.045,0.015,0.5,0.005],["grab_soft","Compliant Homer grab",true],["taxi_hold_strength","Taxi grip strength",600.0,80.0,1200.0,10.0],["taxi_hold_reach","Taxi grip reach",1.0,0.45,1.35,0.01],["taxi_hold_duration","Taxi hold time",15.0,2.0,30.0,0.5],["native_hazard_only","Morpheme hazards only",false]],
	"Reactions": [["auto_recovery","Automatic animated get-up",true],["auto_hazard","Moving hazard awareness",true],["hazard_look","Look toward hazards",true],["hazard_brace","Extended wall protection",true],["hazard_dodge","Legacy dodge",false],["automatic_freefall","Automatic freefall",true],["freefall_height","Freefall height",1.75,0.5,8.0,0.05],["freefall_speed","Freefall speed",2.2,0.5,10.0,0.1],["injuries","AI native muscle recovery / pain",true],["gta_tase_time","Electrocution duration",2.0,0.5,10.0,0.1],["extra_flags","Native reaction flags (bitmask)",447.0,0.0,511.0,1.0]],
	"AI": [["ai_enabled","Autonomous AI",true],["social","Social interactions",true],["fear_enabled","Fear and fleeing",true],["threats_enabled","Dynamic threat responses",true],["hearing","Hear gunfire",true],["surrender","Surrender and pleading",true],["threat_reactions","Emotional gestures",true],["gun_pickup","Weapon pickups",true],["aggression","Team aggression",0.65,0.0,1.0,0.01],["walk_pace","Physical walking pace",1.0,0.35,1.0,0.01],["emotional_memory","Emotional memories",true],["witness_reactions","Witness personalities",true],["bandit_threats","Bandit witness conflicts",true],["use_learned","Use optional walk.net",false]],
	"Gameplay": [["blood_enabled","Blood effects",true],["voxel_enabled","Voxel damage",true],["damage_mode","Damage enabled",true],["gun_two_hands","Two-handed weapons",true],["gun_aim_strength","Weapon aim strength",0.94,0.0,1.0,0.01],["combat_pace","Combat animation pace",2.0,0.8,3.5,0.05],["shot_force","Shot impulse",140.0,10.0,800.0,5.0],["reduced_shot_force","Reduced native shot force",false],["fire_voxel","Voxel fire",true],["fire_smoke","Fire smoke",true],["fire_radius","Fire radius",1.2,0.2,1.5,0.05],["fire_duration","Burn time",6.0,2.0,30.0,0.5]],
	"Audio": [["master_volume","Master volume",1.0,0.0,1.0,0.01],["gun_audio_db","Gun audio (dB)",-12.0,-40.0,0.0,1.0],["voice_enabled","Homer voices",true],["voice_volume","Voice volume (dB)",-12.0,-30.0,0.0,1.0]],
	"General": [["menu_animation","Menu entrance animations",true],["homer_animation","Menu Homer wave",true]]}
var values:Dictionary={}
var awareness_defaults:Dictionary={}
var mobile_profile:bool=OS.has_feature("mobile")
func _init(use_mobile:bool=OS.has_feature("mobile"))->void:
	mobile_profile=use_mobile
	reset()
	var cfg:=ConfigFile.new()
	if cfg.load(PATH)==OK:
		for key in values:
			var v:Variant=cfg.get_value("preferences",key,values[key])
			if typeof(v)==typeof(values[key]) or (v is float and values[key] is int):values[key]=v
		# Migrate only prior defaults, retaining intentional custom graphics settings.
		if int(cfg.get_value("meta","outdoor_revision",0))<1:
			for k in {"ambient":[0.48,0.57],"sun":[0.86,0.98],"floor":[0.84,0.91],"grid":[false,true]}:
				var pair:Array={"ambient":[0.48,0.57],"sun":[0.86,0.98],"floor":[0.84,0.91],"grid":[false,true]}[k]
				if values[k]==pair[0]:values[k]=pair[1]
		if int(cfg.get_value("meta","shadow_revision",0))<1:
			for k in {"shadow_blur":[2.2,1.6],"shadow_bias":[0.045,0.08],"normal_bias":[0.35,0.65],"shadow_distance":[32.0,24.0]}:
				var pair:Array={"shadow_blur":[2.2,1.6],"shadow_bias":[0.045,0.08],"normal_bias":[0.35,0.65],"shadow_distance":[32.0,24.0]}[k]
				if is_equal_approx(float(values[k]),float(pair[0])):values[k]=pair[1]
		if int(cfg.get_value("meta","contact_revision",0))<1:
			# Repair defaults introduced by Bright Combat; preserve other custom choices.
			var prior:int=int(cfg.get_value("meta","playroom_revision",0))
			if prior>0:
				for k in {"floor":[.70,.80],"background":[.86,.94],"grid":[false,true],"outdoor_sky":[false,true]}:
					var pair:Array={"floor":[.70,.80],"background":[.86,.94],"grid":[false,true],"outdoor_sky":[false,true]}[k]
					if values[k]==pair[0]:values[k]=pair[1]
			var defaults:Dictionary={"floor":[.91,.80],"ambient":[.50,.64,.57,.46],"sun":[.72,.86,.98,1.03,.77],"fill":[.18,.28,.22,.20,.17],"shadow_blur":[3.0,1.6,1.0,1.8],"shadow_bias":[.08,.045],"normal_bias":[.65,.35],"contact_opacity":[.52,.60,.88],"contact_body":[1.35,1.0]}
			for k in defaults:
				if values[k] in defaults[k]:values[k]=defaults[k][-1]
			values.ssao=true
		# Previous mobile builds forcibly disabled AO. Restore it once, then honor user toggles.
		if mobile_profile and int(cfg.get_value("meta","mobile_shading_revision",0))<1:
			values.ssao=true
			# Retune only inherited graphics defaults, not custom values.
			for k in {"ambient":[0.46,0.36],"sun":[0.77,0.60],"fill":[0.17,0.14],"shadow_bias":[0.045,0.09],"normal_bias":[0.35,0.65]}:
				var pair:Array={"ambient":[0.46,0.36],"sun":[0.77,0.60],"fill":[0.17,0.14],"shadow_bias":[0.045,0.09],"normal_bias":[0.35,0.65]}[k]
				if is_equal_approx(float(values[k]),float(pair[0])):values[k]=pair[1]
func load_awareness(defaults:Dictionary)->void:
	awareness_defaults=defaults.duplicate(true)
	var cfg:=ConfigFile.new();cfg.load(PATH)
	for key in awareness_defaults:
		var name:String="awareness_"+key
		values[name]=cfg.get_value("preferences",name,awareness_defaults[key])
		if int(cfg.get_value("meta","awareness_revision",0))<1:
			var old:Dictionary={"prediction":0.75,"brace_range":0.65,"protect_speed":1.2,"arm_release_time":0.26}
			if old.has(key) and is_equal_approx(float(values[name]),float(old[key])):values[name]=awareness_defaults[key]
func reset()->void:
	values={"map":"Room","mode":0}
	for key in awareness_defaults:values["awareness_"+key]=awareness_defaults[key]
	for group in GROUPS:
		for row in GROUPS[group]:values[row[0]]=row[2]
	if mobile_profile:
		values.fps=30.0;values.render_scale=0.65;values.ui_blur=false;values.shadow_distance=14.0;values.fire_smoke=false;values.contact_foot=1.0;values.ssao=true
		values.ambient=0.36;values.sun=0.60;values.fill=0.14;values.shadow_bias=0.09;values.normal_bias=0.65
func save()->void:
	var cfg:=ConfigFile.new()
	for key in values:cfg.set_value("preferences",key,values[key])
	cfg.set_value("meta","mobile_shading_revision",1);cfg.set_value("meta","contact_revision",1);cfg.set_value("meta","outdoor_revision",1);cfg.set_value("meta","shadow_revision",1);cfg.set_value("meta","awareness_revision",1);cfg.save(PATH)
func get_value(key:String)->Variant:return values.get(key)
func background()->Color:
	var x:float=float(values.background)
	return Color(x*0.97,x*0.99,x,1.0)
func floor_color()->Color:
	var x:float=float(values.floor)
	return Color(x*0.99,x,x*1.015,1.0)
func material(mat:StandardMaterial3D)->void:
	mat.roughness=float(values.roughness);mat.metallic=0.0;mat.metallic_specular=float(values.specular)
func lighting(env:Environment,key:DirectionalLight3D,fill:DirectionalLight3D,floor_mat:StandardMaterial3D)->void:
	env.background_color=background()
	if bool(values.outdoor_sky):
		if env.sky==null or not env.sky.sky_material is ShaderMaterial:
			var sky:=Sky.new();var new_material:=ShaderMaterial.new();new_material.shader=preload("res://assets/showcase/outdoor_sky.gdshader");sky.sky_material=new_material;env.sky=sky
		var sky_mat:ShaderMaterial=env.sky.sky_material
		sky_mat.set_shader_parameter("clouds",float(values.clouds));var tone:float=float(values.background)/0.94
		sky_mat.set_shader_parameter("horizon",Color(0.81*tone,0.88*tone,0.93*tone,1.0))
		env.background_mode=Environment.BG_SKY
	else:env.background_mode=Environment.BG_COLOR
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.ambient_light_color=Color(0.90,0.94,1.0);env.ambient_light_energy=float(values.ambient)
	env.fog_enabled=bool(values.fog);env.fog_light_color=background();env.fog_density=0.008
	env.ssao_enabled=bool(values.ssao) and RenderingServer.get_current_rendering_method()=="forward_plus"
	env.ssao_radius=0.40;env.ssao_intensity=0.85
	key.rotation_degrees=Vector3(-float(values.elevation),float(values.azimuth),0);key.light_color=Color(1.0,0.98,0.96);key.light_energy=float(values.sun)
	key.shadow_enabled=bool(values.shadows);key.shadow_blur=float(values.shadow_blur);key.shadow_bias=float(values.shadow_bias);key.shadow_normal_bias=float(values.normal_bias);key.directional_shadow_max_distance=float(values.shadow_distance)
	# A single stable shadow projection removes cascade seams and a second
	# shadow draw pass. Keep the range slider for larger custom maps.
	key.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_fade_start=0.85
	fill.rotation_degrees=Vector3(-25,135,0);fill.light_color=Color(0.82,0.90,1.0);fill.light_energy=float(values.fill)
	floor_mat.albedo_color=floor_color();floor_mat.roughness=0.98;floor_mat.metallic_specular=0.08
func apply(host)->void:
	GlassUI.set_blur_enabled(bool(values.ui_blur))
	lighting(host.environment,host.key_light,host.fill_light,host.floor_material)
	material(host.material_body)
	host.body_shader_overrides["roughness"]=float(values.roughness);host.body_shader_overrides["metallic_specular"]=float(values.specular)
	for id in host.agents:host._apply_body_palette(id)
	host.shadows=bool(values.shadows);host.contact_shadows=bool(values.contact);host.contact_shadow_opacity=float(values.contact_opacity)
	host.contact_shadow_body_size=float(values.contact_body);host.contact_shadow_foot_size=float(values.contact_foot);host.contact_shadow_prop_size=float(values.contact_prop)
	host.contact_shadow_fade=float(values.contact_fade);host.contact_shadow_offset=float(values.contact_offset);host.contact_shadow_height=float(values.contact_height)
	host.show_grid=bool(values.grid);host.grid_visual.visible=host.show_grid and host.stage not in ["Living City XXL","Radical Skate Park XL","Construct Complex XL"];host._refresh_contact_tuning();host._set_screen_ao(bool(values.ssao),mobile_profile)
	host.render_scale=float(values.render_scale);host.render_view.msaa_3d=Viewport.MSAA_4X if bool(values.msaa) else Viewport.MSAA_DISABLED;host._resize_render()
	Engine.max_fps=int(values.fps);DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(values.vsync) else DisplayServer.VSYNC_DISABLED)
	AudioServer.set_bus_volume_db(0,linear_to_db(maxf(0.0001,float(values.master_volume))));AudioServer.set_bus_mute(0,float(values.master_volume)<=0.0)
	for group in ["Controls","Physics","Reactions","Gameplay","Audio"]:
		for row in GROUPS[group]:
			var k:String=row[0]
			if k in ["fov","touch_size","touch_opacity","touch_left","injuries","master_volume","voice_enabled","voice_volume","morpheme_mode","morpheme_budget","fire_voxel","fire_smoke","fire_radius","fire_duration"]:continue
			host.set(k,int(values[k]) if k=="extra_flags" else values[k])
	host.cam.fov=float(values.fov)
	if host.mobile_hud!=null:
		host.mobile_hud.button_size=float(values.touch_size);host.mobile_hud.opacity=float(values.touch_opacity);host.mobile_hud.left_handed=bool(values.touch_left);host.mobile_hud.configure(host.player_mode)
	if host.runtime!=null and host.morpheme!=null:
		host.morpheme.budget=int(values.morpheme_budget)
		host.runtime.grab_length(host.grab_length)
		if int(values.morpheme_mode)!=host.morpheme_mode:host._set_runtime_mode(int(values.morpheme_mode))
		for id in host.agents:
			host.runtime.muscle_strength(id,host.strength_scale);host.runtime.reaction_flags(id,host._effective_reaction_flags())
	if host.injuries!=null:host.injuries.enabled=bool(values.injuries)
	if host.fire_system!=null:
		host.fire_system.voxel=bool(values.fire_voxel);host.fire_system.smoke=bool(values.fire_smoke);host.fire_system.radius=float(values.fire_radius);host.fire_system.duration=float(values.fire_duration)
	if host.sandbox!=null:
		var b=host.sandbox.brain
		host.sandbox.ai_enabled=bool(values.ai_enabled)
		for row in GROUPS.AI:
			var k:String=row[0]
			if k not in ["ai_enabled","threats_enabled","hearing","surrender","threat_reactions"]:b.set(k,values[k])
		b.threats.enabled=bool(values.threats_enabled);b.threats.hearing=bool(values.hearing);b.threats.surrender=bool(values.surrender);b.threats.reactions=bool(values.threat_reactions)
		b.voice.enabled=bool(values.voice_enabled);b.voice.volume=float(values.voice_volume)
	for k in host.awareness_options:
		var stored:String="awareness_"+k
		if values.has(stored):host._awareness_option(k,values[stored])
	host._update_layout()
