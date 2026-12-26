shader_type sky;

uniform vec3 sun_direction;

float hash(vec3 p) {
	p = fract(p * vec3(.1031,.1030,.0973));
	p += dot(p,p.yxz + 33.33);
	return fract((p.x+p.y)*p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = smoothstep(vec3(0.),vec3(1.),fract(p));
	return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),
		mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
		mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),
		mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);
}

void sky() {
	float height = max(EYEDIR.y,0.);
	float day = smoothstep(-.17,.23,sun_direction.y);
	float sunset = 1.-smoothstep(.02,.38,abs(sun_direction.y));
	float towards = max(0.,dot(EYEDIR,sun_direction));
	vec3 top = mix(vec3(.003,.007,.025),vec3(.021,.127,.328),day);
	vec3 horizon = mix(vec3(.038,.072,.135),vec3(.347,.591,.745),day);
	horizon = mix(horizon,vec3(1.25,.405,.155),sunset*(.35+.65*towards));
	vec3 sky_color = mix(top,horizon,exp(-height*4.3));
	if (day < 1.) {
		vec3 stars = EYEDIR*350.;
		float point = 1.-smoothstep(.05,.32,length(fract(stars)-.5));
		sky_color += point*step(.995,hash(floor(stars)))*(1.-day)*smoothstep(.03,.4,height);
	}
	float sun_dist = distance(EYEDIR,sun_direction);
	float moon_dist = distance(EYEDIR,-sun_direction);
	vec3 sunlight = mix(vec3(1.,.37,.09),vec3(1.,.94,.74),day);
	sky_color += sunlight*(.38*exp(-sun_dist*8.)+1.65*exp(-sun_dist*30.));
	sky_color += sunlight*6.*(1.-smoothstep(.021,.023,sun_dist));
	sky_color += vec3(.11,.18,.31)*exp(-moon_dist*14.);
	if (moon_dist < .031) {
		float detail = noise(EYEDIR*145.)*.6+noise(EYEDIR*370.)*.4;
		vec3 moon = vec3(1.3,1.55,1.92)*(.48+detail);
		sky_color = mix(moon,sky_color,smoothstep(.028,.031,moon_dist));
	}
	COLOR = sky_color;
}
