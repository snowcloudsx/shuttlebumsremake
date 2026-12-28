shader_type spatial;
render_mode cull_disabled;
varying vec3 pos;
void vertex(){pos=VERTEX;}
float box(vec2 p,vec2 size){vec2 d=abs(p)-size;return length(max(d,vec2(0.0)))+min(max(d.x,d.y),0.0);}
float logo(vec2 p){
	float d=2.0;
	for(int i=0;i<3;i++){
		vec2 q=p-vec2(float(i-1)*1.12,0.0);
		float ring=abs(box(q,vec2(0.19,0.17))-0.21)-0.098;
		if(i==0) ring=min(ring,box(q-vec2(-0.40,0.43),vec2(0.097,0.44)));
		if(i==2) ring=max(ring,min(0.18-abs(q.y),q.x));
		d=min(d,ring);
	}
	float aa=max(0.008,fwidth(d));
	return 1.0-smoothstep(-aa,aa,d);
}
void fragment(){
	vec3 c=vec3(0.88,0.91,0.94)*pow(UV.x,2.0);
	if(UV.x>0.95){
		vec2 v=vec2(pos.z-0.040,0.048-pos.y);
		vec2 p=vec2(dot(v,vec2(0.46,0.888)),dot(v,vec2(-0.888,0.46)))/0.030;

		if(pos.x>0.0) p.y=-p.y;
		float ink=logo(p);
		if(abs(pos.x)>0.073) c=mix(c,vec3(0.009,0.013,0.019),ink);
		if(pos.z>0.105 && abs(pos.x)<0.012 && abs(pos.y+0.033)<0.002) c=vec3(0.7,0.012,0.01);
		if(abs(pos.x)>0.065 && length(vec2(pos.z-0.078,pos.y+0.037))<0.007) c=vec3(1.0,0.71,0.01);
	}
	ALBEDO=c;
	ROUGHNESS=UV.x>0.6 ? 0.42 : 0.86;
}
