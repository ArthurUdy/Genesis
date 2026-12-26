shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D lawn_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leafy_grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_ground_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leafy_grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_ground_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leafy_grass_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_ground_arm : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 metres;

void vertex() {
	metres = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float hash2(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float patches(vec2 p) {
	vec2 base = floor(p);
	vec2 f = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(hash2(base),hash2(base+vec2(1,0)),f.x),
		mix(hash2(base+vec2(0,1)),hash2(base+vec2(1,1)),f.x),f.y);
}

void fragment() {
	vec2 p = metres;
	float field = patches(p*.075) * .63 + patches(p*.39) * .26 + patches(p*1.38) * .11;
	vec2 uv = p*.65;
	vec2 leaf_uv = p*.47+vec2(.32,.54);
	vec2 soil_uv = p*.37;
	vec3 grass = texture(lawn_arm,uv).rgb;
	vec3 leaves = texture(leafy_grass_arm,leaf_uv).rgb;
	vec3 soil = texture(grass_ground_arm,soil_uv).rgb;
	float edge = field + .17*(leaves.b-grass.b);
	float litter = .82*smoothstep(.59,.82,edge);
	float dry = .72*smoothstep(.72,.90,1.-field+.14*(soil.b-grass.b));
	vec3 orm = mix(mix(grass,leaves,litter),soil,dry);
	vec3 color = mix(mix(texture(lawn_color,uv).rgb,texture(leafy_grass_color,leaf_uv).rgb,litter),
		texture(grass_ground_color,soil_uv).rgb,dry);
	float variation = .79 + .34*patches(p*.13+4.) + .17*patches(p*.031);
	ALBEDO = color * vec3(.89,1.07,.87) * variation * mix(.65,1.,orm.r);
	NORMAL_MAP = mix(mix(texture(lawn_normal,uv).rgb,texture(leafy_grass_normal,leaf_uv).rgb,litter),
		texture(grass_ground_normal,soil_uv).rgb,dry);
	NORMAL_MAP_DEPTH = .76;
	ROUGHNESS = max(.65,orm.g);
	AO = orm.r;
	SPECULAR = .23;
}
