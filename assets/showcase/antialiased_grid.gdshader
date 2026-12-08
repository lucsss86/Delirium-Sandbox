shader_type spatial;
render_mode unshaded, shadows_disabled, specular_disabled, cull_disabled, depth_draw_never;
// Same one-metre layout as the original lines, with pixel coverage and distance fade.
uniform vec4 line_color : source_color = vec4(0.52,0.56,0.60,0.65);
varying vec3 world_pos;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
void fragment(){
 vec2 c=world_pos.xz;
 vec2 deriv=max(fwidth(c),vec2(0.0001));
 vec2 d=abs(fract(c+0.5)-0.5);
 vec2 coverage=1.0-smoothstep(vec2(0.008),vec2(0.008)+deriv,d);
 float fade=1.0-smoothstep(0.07,0.32,max(deriv.x,deriv.y));
 ALBEDO=line_color.rgb;
 ALPHA=max(coverage.x,coverage.y)*fade*line_color.a;
}
