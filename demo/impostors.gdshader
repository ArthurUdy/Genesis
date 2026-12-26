shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	vec4 texel = texture(atlas,UV);
	// Fade edge-on slices so the overhead view doesn't draw a line through the crown.
	ALPHA = texel.a * smoothstep(.07,.45,abs(dot(NORMAL,VIEW)));
	ALPHA_SCISSOR_THRESHOLD = .33;
	NORMAL = normalize(VIEW_MATRIX[1].xyz);
	ALBEDO = texel.rgb*.63;
	ROUGHNESS = 1.;
}
