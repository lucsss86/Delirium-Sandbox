extends Control
var animator
const LABEL_WIDTH=104.0
const ROW=20.0
var scroll_row:=0
var resize_key:Dictionary={}
var resize_track:String=""
var edge:int=0
var touch_index:int=-1
func _ready()->void:
	mouse_filter=Control.MOUSE_FILTER_STOP;custom_minimum_size.y=68
func _rows()->Array:
	if animator==null:return []
	return animator.bindings.keys()
func _width()->float:return maxf(1.0,size.x-LABEL_WIDTH-8.0)
func _x(t:float)->float:return LABEL_WIDTH+_width()*t/maxf(animator.length,1.0)
func _time(x:float)->float:return clampf((x-LABEL_WIDTH)/_width(),0.0,1.0)*animator.length
func _draw()->void:
	if animator==null:return
	var keys:Array=_rows();var font:Font=ThemeDB.fallback_font
	var n:int=maxi(1,floori(size.y/ROW));scroll_row=clampi(scroll_row,0,maxi(0,keys.size()-n))
	for i in range(mini(n,keys.size()-scroll_row)):
		var k:String=keys[scroll_row+i];var y:float=i*ROW
		draw_rect(Rect2(0,y,size.x,ROW-1),Color(0.55,0.75,0.91,0.34 if k==animator.target_key else 0.10))
		draw_string(font,Vector2(4,y+14),str(animator.tracks[k]["name"]),HORIZONTAL_ALIGNMENT_LEFT,LABEL_WIDTH-8,11,Color(0.17,0.23,0.29))
		for j in range(11):
			var x:float=_x(animator.length*j/10.0);draw_line(Vector2(x,y),Vector2(x,y+ROW-1),Color(0.30,0.44,0.54,0.18))
		for f in animator.tracks[k]["keys"]:
			if not animator._is_range(f):continue
			var x:float=_x(float(f["t"]));var end:float=_x(animator._range_end(k,f))
			draw_rect(Rect2(x,y+2,maxf(1,end-x),ROW-4),Color(0.95,0.57,0.18,0.38))
			for handle in [x,end]:draw_rect(Rect2(handle-3,y+1,6,ROW-2),Color(1,0.68,0.24))
		for f in animator.tracks[k]["keys"]:
			if not animator._is_pose(f):continue
			var x:float=_x(float(f["t"]));draw_colored_polygon(PackedVector2Array([Vector2(x,y+3),Vector2(x+5,y+10),Vector2(x,y+17),Vector2(x-5,y+10)]),Color(0.62,0.30,0.86) if f["kind"]=="muscle" else Color(0.50,0.82,1.0))
	var x:float=_x(animator.playhead);draw_line(Vector2(x,0),Vector2(x,size.y),Color(0.23,0.48,0.69,0.95),2)
func _begin(p:Vector2)->void:
	if animator.recording:return
	var keys:Array=_rows();var i:int=scroll_row+floori(p.y/ROW)
	if i>=0 and i<keys.size():
		var k:String=keys[i];animator.target_key=k;animator._refresh_tracks()
		if p.x>=LABEL_WIDTH-7:
			var best:float=10.0
			for key in animator.tracks[k]["keys"]:
				if not animator._is_range(key):continue
				for e in [0,1]:
					var dist:float=absf(p.x-_x(float(key["t"]) if e==0 else animator._range_end(k,key)))
					if dist<best:best=dist;resize_key=key;resize_track=k;edge=e
			if not resize_key.is_empty():animator.stop();return
	if p.x>=LABEL_WIDTH:animator.seek(_time(p.x))
func _drag(p:Vector2)->void:
	if not resize_key.is_empty():animator.resize_range(resize_track,resize_key,edge,_time(p.x))
func _end()->void:
	if not resize_key.is_empty():animator.seek(float(resize_key["t"]) if edge==0 else float(resize_key["end"]))
	resize_key={};resize_track="";touch_index=-1;queue_redraw()
func _gui_input(event:InputEvent)->void:
	if animator==null:return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		scroll_row+=1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1;queue_redraw();accept_event();return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:_begin(event.position)
		else:_end()
		accept_event()
	elif event is InputEventMouseMotion and not resize_key.is_empty():_drag(event.position);accept_event()
	elif event is InputEventScreenTouch:
		if event.pressed and touch_index<0:touch_index=event.index;_begin(event.position)
		elif event.index==touch_index:_end()
		accept_event()
	elif event is InputEventScreenDrag and event.index==touch_index:_drag(event.position);accept_event()
	queue_redraw()
