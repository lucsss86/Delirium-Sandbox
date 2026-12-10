extends RefCounted
## Marching tetrahedra over the original persistent damage field.
## No decals: the surface is the boundary of remaining occupied cells.
const OFFSETS=[Vector3i(0,0,0),Vector3i(1,0,0),Vector3i(1,1,0),Vector3i(0,1,0),Vector3i(0,0,1),Vector3i(1,0,1),Vector3i(1,1,1),Vector3i(0,1,1)]
const TETS=[[0,5,1,6],[0,1,2,6],[0,2,3,6],[0,3,7,6],[0,7,4,6],[0,4,5,6]]
static func _cell(c:Vector3i,n:Vector3i)->int:
	if c.x<0 or c.y<0 or c.z<0 or c.x>=n.x or c.y>=n.y or c.z>=n.z:return -1
	return c.x+n.x*(c.y+n.y*c.z)
static func _triangle(surf:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,outward:Vector3,color:Color)->void:
	var normal:Vector3=(b-a).cross(c-a).normalized()
	if normal.length_squared()<0.01:return
	# Godot uses clockwise front faces.
	if normal.dot(outward)>0.0:
		var swap:Vector3=b;b=c;c=swap
		normal=-normal
	for v in [a,b,c]:
		surf.set_normal(-normal);surf.set_color(color);surf.add_vertex(v)
static func build(state:Dictionary,voxel:float,skin_color:Color)->ArrayMesh:
	var n:Vector3i=state.n;var lo:Vector3=state.lo
	var alive:PackedByteArray=state.alive;var dug:PackedByteArray=state.dug
	var surf:=SurfaceTool.new();surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(-1,n.z):
		for y in range(-1,n.y):
			for x in range(-1,n.x):
				var origin:=Vector3i(x,y,z);var ids:Array[int]=[];var solid:Array[bool]=[];var p:Array[Vector3]=[];var count:int=0
				for off in OFFSETS:
					var c:Vector3i=origin+Vector3i(off);var k:int=_cell(c,n);var occupied:bool=k>=0 and alive[k]!=0
					ids.append(k);solid.append(occupied);count+=int(occupied);p.append(lo+(Vector3(c)+Vector3.ONE*0.5)*voxel)
				if count==0 or count==8:continue
				for tet in TETS:
					var ins:Array[int]=[];var outs:Array[int]=[];var wound:bool=false
					for k in tet:
						if solid[k]:ins.append(k)
						else:
							outs.append(k)
							if ids[k]>=0 and dug[ids[k]]!=0:wound=true
					if ins.is_empty() or outs.is_empty():continue
					var a:=Vector3.ZERO;var b:=Vector3.ZERO
					for k in ins:a+=p[k]
					for k in outs:b+=p[k]
					var outward:Vector3=(b/float(outs.size())-a/float(ins.size())).normalized()
					var color:Color=skin_color
					if wound:color=Color(0.40,0.035,0.045).lerp(Color(0.63,0.095,0.10),0.5+0.5*sin(float(x*13+y*7+z*3)))
					if ins.size()==1 or outs.size()==1:
						var one:int=ins[0] if ins.size()==1 else outs[0];var rest:Array[int]=outs if ins.size()==1 else ins
						_triangle(surf,(p[one]+p[rest[0]])*0.5,(p[one]+p[rest[1]])*0.5,(p[one]+p[rest[2]])*0.5,outward,color)
					else:
						var q0:Vector3=(p[ins[0]]+p[outs[0]])*0.5;var q1:Vector3=(p[ins[0]]+p[outs[1]])*0.5
						var q2:Vector3=(p[ins[1]]+p[outs[1]])*0.5;var q3:Vector3=(p[ins[1]]+p[outs[0]])*0.5
						_triangle(surf,q0,q1,q2,outward,color);_triangle(surf,q0,q2,q3,outward,color)
	return surf.commit()
