shader_type spatial;
render_mode cull_disabled;
uniform vec3 dye : source_color = vec3(0.35);
uniform float air_speed : hint_range(0.0,30.0) = 8.0;
uniform float compliance = 1.0;
uniform bool show_anchors = false;
uniform vec3 flow_local = vec3(0.,0.,1.);
varying float pin;
void vertex(){
 pin = COLOR.a;
 float travel = clamp(air_speed/20.0,0.0,1.5);
 float t = TIME*(5.0+air_speed*0.52);
 float wave = sin(27.0*VERTEX.y-17.0*VERTEX.z+t+7.0*VERTEX.x)
   + 0.41*sin(46.0*VERTEX.x+32.0*VERTEX.y-1.6*t);
 float k = travel*compliance*(1.0-pin);
 VERTEX += k*(flow_local*(0.012+0.004*wave)+NORMAL*(0.004+0.006*wave)+vec3(0.,0.004*wave,0.));
}
void fragment(){
 if(!FRONT_FACING){NORMAL = -NORMAL;}
 ALBEDO = show_anchors ? mix(vec3(0.02,0.18,0.85),vec3(1.,0.18,0.025),pin) : dye;
 ROUGHNESS = 0.84;
}
