shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert_wrap;
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
varying float height;
varying float tint;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	height = clamp(VERTEX.y / .112,0.,1.);
	tint = .5+.5*sin(base.x*1.3+sin(base.z*1.74)+base.z*.43);
	VERTEX.y *= 1.-smoothstep(9.,17.,distance(base,CAMERA_POSITION_WORLD));
}

void fragment() {
	vec4 blade = texture(atlas,UV);
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = .39;
	NORMAL = normalize(VIEW_MATRIX[1].xyz);
	vec3 green = mix(vec3(.072,.109,.022),vec3(.137,.173,.043),tint);
	ALBEDO = mix(green,blade.rgb*1.5,.49)*mix(.54,1.31,height);
	ROUGHNESS = 1.;
}
