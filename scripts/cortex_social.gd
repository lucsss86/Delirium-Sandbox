extends RefCounted
## Role-aware social cognition. Native protection, grief and aid retain ownership.
var cortex
var brain
var host
var sandbox
var exchanges:Dictionary={}
var next_scan:float=0.0
func _init(owner)->void:
	cortex=owner;brain=owner.brain;host=owner.host;sandbox=owner.sandbox
func clear()->void:
	exchanges.clear();next_scan=0.0
func forget(id:int)->void:
	for a in exchanges.keys():
		if a==id or int(exchanges[a].peer)==id:exchanges.erase(a)
func role(id:int)->String:
	var r:String=str(sandbox.roles.get(id,"Civilian"))
	if r in ["Cop","SWAT","Sheriff"]:return "officer"
	if r in ["Bandit","Criminal","Terrorist","Bomber"]:return "bandit"
	if r in ["Fighter","Fighter Homer","Berserk","Ninja","Swordsman","Lancer"]:return "fighter"
	return "civilian"
func witness(victim:int,source:int,point:Vector3,dead:bool=false)->void:
	if not sandbox.ai_enabled or not brain.witness_reactions:return
	for id in sandbox.brains:
		if id in [victim,source] or not cortex.eligible(id):continue
		var p:Vector3=host.runtime.center(id)
		if p.distance_squared_to(point)>100.0 or not sandbox._visible(p+Vector3.UP*.35,point+Vector3.UP*.15):continue
		var m:Dictionary=cortex.mind(id);var key:String="%s:%s"%[brain.identities.get(victim,-1),dead]
		if m.get("witness_key","")==key and cortex.clock<float(m.get("witness_at",0)):continue
		m.witness_key=key;m.witness_at=cortex.clock+4.0
		var known:int=source if sandbox._alive(source) and sandbox._visible(p+Vector3.UP*.35,host.runtime.center(source)+Vector3.UP*.25) else -1
		var personality:Dictionary=brain._personality(id);var empathy:float=float(personality.get("empathy",.5));var courage:float=float(m.courage)
		m["sadness"]=maxf(float(m.get("sadness",0)),empathy*(1.0 if dead else .55));m.fear=maxf(float(m.fear),.68 if dead else .43)
		m["incident"]={"victim":victim,"identity":brain.identities.get(victim,-1),"source":known,"dead":dead,"point":point,"until":cortex.clock+18.0};m.topic="witness"
		cortex._remember(m,"I saw someone get shot" if not dead else "I saw someone fall and die")
		var line:String
		match role(id):
			"officer":line="Someone's down! I need assistance!" if dead else "Someone's been hit! Stay back!"
			"bandit":line="Oh, hell. This is getting out of hand." if courage<.55 else "Damn. Keep your head down."
			"fighter":line="Hey! Somebody's hurt!"
			_:line="No... no, please be okay!" if empathy>.65 else ("OH MY GOD!" if courage<.35 else "Somebody help! He's been hit!")
		cortex.speak(id,"sound",line,true);forget(id)
		var b:Dictionary=sandbox.brains[id]
		if not dead and empathy>.60 and courage>.52 and role(id)!="bandit" and not brain.hostile(id,victim) and not b.has("aid") and not b.has("protect"):
			b["aid"]={"victim":victim,"identity":brain.identities.get(victim,-1),"until":brain.time+12.0,"phase":"Approach","started":brain.time,"voice_at":0.0}
		if dead and empathy>.65 and role(id)!="bandit" and not brain.hostile(id,victim) and not b.has("grief"):
			brain.emotions.on_loss(id,victim,known,point)
func _safe(id:int)->bool:
	return cortex.eligible(id) and not brain.blocked(id) and (not brain.actions.has(id) or str(brain.actions[id].get("kind",""))=="Gesture") and not cortex.chatting(id) and not sandbox.brains[id].has("protect") and not sandbox.brains[id].has("grief") and not sandbox.brains[id].has("aid") and not sandbox.brains[id].has("danger_response") and float(cortex.mind(id).fear)<.72
func _line(id:int,peer:int,topic:String,turn:int)->String:
	var m:Dictionary=cortex.mind(id);var n:Dictionary=cortex.mind(peer)
	if topic=="incident":
		if turn==0:return "Did you see what happened? Someone was shot."
		if turn==1:return "I saw it too. Are they alright?" if n.has("incident") and m.has("incident") else "What? Is somebody hurt?"
		if turn==2:return "I don't know. We should get help." if role(id)!="bandit" else "I don't know. I'm getting out of here."
		return "Okay. Be careful."
	if topic=="comfort":return ["Hey... are you doing okay?","I can't stop thinking about what happened.","I'm sorry. You're not alone.","Thanks for staying with me."][turn]
	if role(id)=="officer":return ["Everything alright here?","Alright. Stay safe.","Let me know if anything happens.","Take care."][turn]
	if topic=="role":return ["Hey, what are you up to?","Just keeping an eye on things.","Fair enough. Don't get into trouble.","Yeah, see you around."][turn]
	return ["Hey, "+str(n.name)+". How's it going?" if m.get("contacts",{}).has(str(brain.identities.get(peer,-1))) else "Hey, how's it going?","Not too bad. Just taking a walk.","Yeah, it's been a weird day, hasn't it?","Tell me about it. See you around."][turn]
func begin(id:int,peer:int)->bool:
	if id==peer or not _safe(id) or not _safe(peer) or brain.hostile(id,peer):return false
	if exchanges.has(id) or exchanges.has(peer):return false
	for x in exchanges.values():
		if int(x.peer) in [id,peer]:return false
	var m:Dictionary=cortex.mind(id);var n:Dictionary=cortex.mind(peer)
	var topic:String="incident" if cortex.clock<float(m.get("incident",{}).get("until",0)) else ("comfort" if float(n.get("sadness",0))>.4 else ("role" if role(id)!="civilian" or role(peer)!="civilian" else "casual"))
	exchanges[id]={"peer":peer,"a_identity":brain.identities.get(id,-1),"b_identity":brain.identities.get(peer,-1),"topic":topic,"turn":0,"at":cortex.clock};return true
func tick()->void:
	for id in exchanges.keys():
		var x:Dictionary=exchanges[id];var peer:int=x.peer
		if not _safe(id) or not _safe(peer) or brain.identities.get(id,-2)!=x.a_identity or brain.identities.get(peer,-2)!=x.b_identity or host.runtime.center(id).distance_squared_to(host.runtime.center(peer))>9.0 or not sandbox._visible(host.runtime.center(id),host.runtime.center(peer)):
			exchanges.erase(id);continue
		if cortex.clock<float(x.at):continue
		var turn:int=x.turn;var speaker:int=id if turn%2==0 else peer;var listener:int=peer if speaker==id else id
		var m:Dictionary=cortex.mind(speaker);var n:Dictionary=cortex.mind(listener)
		var line:String=_line(speaker,listener,x.topic,turn);cortex.speak(speaker,"hello",line,true);cortex._history(n,str(m.name),line)
		var contacts:Dictionary=m.get("contacts",{});contacts[str(brain.identities.get(listener,-1))]=str(n.name);m.contacts=contacts
		if x.topic=="incident" and m.has("incident") and not n.has("incident"):
			var report:Dictionary=m.incident.duplicate(true);report.source=-1;n["heard_incident"]=report;cortex._remember(n,str(m.name)+" told me someone was shot")
		brain._look(speaker,host.runtime.center(listener));brain._look(listener,host.runtime.center(speaker))
		if turn==0 or turn==2:brain.gesture(speaker,"Gesture",listener)
		x.turn=turn+1;x.at=cortex.clock+maxf(2.6,line.length()*.055)
		if int(x.turn)>=4:
			exchanges.erase(id);m.next_social=cortex.clock+20;n.next_social=cortex.clock+20
func talking(id:int)->bool:
	if exchanges.has(id):return true
	for x in exchanges.values():
		if int(x.peer)==id:return true
	return false
func alone(id:int)->void:
	var m:Dictionary=cortex.mind(id)
	if not _safe(id) or cortex.clock<float(m.get("next_thought",0)):return
	m.next_thought=cortex.clock+brain.rng.randf_range(25,55)
	if brain.rng.randf()>.45:return
	var line:String="Hmm... what should I do now?"
	if float(m.get("sadness",0))>.35:line="I still can't believe that happened..."
	elif role(id)=="officer":line="Alright. Back to work."
	elif role(id)=="bandit":line="Man, I need a break."
	elif float(m.fear)>.3:line="Okay... just breathe."
	cortex.speak(id,"hello",line)
