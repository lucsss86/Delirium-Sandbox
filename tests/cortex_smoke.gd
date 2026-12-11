extends "res://scripts/studio.gd"
var failures:=0
func _ready()->void:
	super._ready();frontend_active=false;call_deferred("run_test")
func check(ok:bool,label:String)->void:
	print("CHECK ",label," ",ok)
	if not ok:failures+=1
func run_test()->void:
	_set_stage("Empty");_set_session(0);running=false
	for id in agents.keys():selected=id;_remove_homer()
	var hero:int=sandbox.spawn("Controlled Homer",Vector3(0,0,0))
	var npc:int=sandbox.spawn("Smart Civilian",Vector3(1.4,0,0))
	var b=sandbox.brain;var c=b.cortex
	check(hero>=0 and npc>=0 and c.eligible(npc) and not c.eligible(hero),"eligible NPC, player excluded")
	c._ui();await get_tree().process_frame
	c.open(npc);check(c.active(),"interaction panel opens")
	check(c.category.item_count==10 and c.phrases.item_count>5,"premade phrase chooser")
	var variations:int=c.Language.variant_count();check(variations>=10000,"unique contextual phrase variants: "+str(variations))
	c.reply(npc,"I like pizza.");c.reply(npc,"What do I like?");check(str(c.mind(npc).last).contains("pizza"),"remembers a personal fact")
	c.reply(npc,"My name is Lucas.");check(c.mind(npc).player_name=="Lucas","remembers player name")
	c.reply(npc,"What is my name?");check(str(c.mind(npc).last).contains("Lucas"),"contextual name recall")
	c.reply(npc,"You're an idiot.");var trust:float=c.mind(npc).trust;check(trust<0,"insults change trust")
	c.reply(npc,"I'm sorry.");check(float(c.mind(npc).trust)>trust,"apology changes trust")
	c.reply(npc,"Why?");check(not str(c.mind(npc).last).is_empty(),"followup reply")
	c.reply(npc,"Follow me.");check(c.mind(npc).request=="follow","command accepted")
	c.close();check(not c.active(),"chat closes")
	# Test representative personalities with the same actual gameplay damage event.
	var found:Dictionary={};var examples:Dictionary={}
	for i in range(30):
		var id:int=sandbox.spawn("Smart Civilian",Vector3(4+float(i%6)*1.5,0,3+float(i/6)*1.5))
		if id<0:continue
		var m:Dictionary=c.mind(id);m.courage=float(i%5)/4.0;m.aggression=float((i*3)%7)/6.0;m.resilience=float((i*5)%11)/10.0;m.humor=float((i*7)%13)/12.0;m.patience=float((i*2)%9)/8.0
		b._damage(id,4.0,hero,runtime.center(id),false,10,true)
		found[m.reaction]=true;examples[m.reaction]=id
	check(found.size()==5,"same punch yields diverse behavior: "+str(found.keys()))
	check(float(agents[npc].health)==200.0,"chat never damages NPC")
	check(float(agents[int(examples.get("tank",npc))].health)<200.0,"tank response does not disable physical damage")
	c.danger(npc,{"direct":true,"source":hero,"pressure":0.6});var first:String=c.mind(npc).last
	c.danger(npc,{"direct":true,"source":hero,"pressure":1.0,"forced":true});check(c.mind(npc).last!=first and str(c.mind(npc).topic)=="danger","threat escalation")
	c.motor_result(npc,"Lift prop",true);check(float(c.mind(npc).skill["Lift prop"])>.5,"motor skill feedback")
	c.motor_result(npc,"Lift prop",false);check(float(c.mind(npc).skill["Lift prop"])<.61,"failed attempts update memory")
	# Witness and role cognition on actual native actors.
	var witness:int=sandbox.spawn("Smart Civilian",Vector3(0,0,2.5))
	var cop:int=sandbox.spawn("Cop",Vector3(1.0,0,2.5))
	var bandit:int=sandbox.spawn("Bandit",Vector3(-1.0,0,2.5))
	check(c.social.role(cop)=="officer" and c.social.role(bandit)=="bandit","role-specific cognition")
	c.social.witness(npc,hero,runtime.center(npc),false)
	check(c.mind(witness).has("incident") and c.mind(cop).has("incident"),"visible witnesses remember shot")
	check(str(c.mind(cop).last).contains("hit"),"officer-specific witness speech")
	check(not c.mind(hero).has("incident"),"player excluded from witness AI")
	var a:int=sandbox.spawn("Smart Civilian",Vector3(-3,0,0))
	var peer:int=sandbox.spawn("Smart Civilian",Vector3(-2,0,0))
	check(c.social.begin(a,peer),"autonomous conversation starts")
	for turn in range(4):
		if b.actions.has(a):b.finish(a)
		if b.actions.has(peer):b.finish(peer)
		c.clock+=5.0;c.social.tick()
	check(c.mind(a).history.size()>=4 and c.mind(peer).history.size()>=4,"four turn conversation stored by both")
	check(c.mind(a).get("contacts",{}).size()>0,"NPC remembers conversation partner")
	# Ensure real scene runs with NPCs and native controllers without script exceptions.
	running=true
	for i in range(90):await get_tree().physics_frame
	check(c.minds.size()>0,"Cortex survives live physics")
	check(c.role_skills.has("Civilian"),"motor skill generalizes to role")
	selected=npc;_remove_homer();check(not c.minds.has(npc),"removed actor memory cleaned")
	print("RESULT ",failures," failures");get_tree().quit(1 if failures else 0)
