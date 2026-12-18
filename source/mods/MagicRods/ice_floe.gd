extends Reference
# The Ice Rod's platforms over water: a slab of natural cracked ice (3.2.0, user: "give the ice rod platform over water
# a more natural ice platform look. like a cracked ice look").
# - Shape: an uneven, roughly round slab with sloped, melted-looking edges, a little larger than the square floor it
#   stands for (so the floor's edges are always under ice). Neighbors overlap like jumbled floes; each sits a hair
#   higher or lower so their tops never flicker into each other.
# - Look, all in the Ice Rod's color (3.2.1, user: "make the new ice platforms still change color though with the rod"):
#   clear ice in the color, frosted patches of the color washed toward white, near-white crack lines in two sizes with a
#   deeper shade of the color beside each crack, lighter see-through sides.
# - Everything comes from the platform's position, so every player with the mod sees the same slab.

const SHADER = """
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_alpha_prepass, specular_schlick_ggx;
uniform float fade = 1.0;
uniform vec4 tint : hint_color = vec4(0.6, 0.85, 1.0, 1.0);
uniform vec2 seed = vec2(0.0);
varying vec3 lp;

vec2 h2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = h2(i).x;
	float b = h2(i + vec2(1.0, 0.0)).x;
	float c = h2(i + vec2(0.0, 1.0)).x;
	float d = h2(i + vec2(1.0, 1.0)).x;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
// distance to the nearest crack: the edge between two cells (Voronoi, distance to the bisector)
float crack(vec2 p) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	vec2 mr = vec2(0.0);
	vec2 mg = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + h2(n + g) - f;
			float d = dot(r, r);
			if (d < md) { md = d; mr = r; mg = g; }
		}
	}
	md = 8.0;
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 r = g + h2(n + g) - f;
			if (dot(mr - r, mr - r) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}
	return md;
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float top = COLOR.r;
	vec2 p = lp.xz + seed;
	// wobble the crack lines so they are not straight
	vec2 w = vec2(vnoise(p * 3.1), vnoise(p * 3.1 + 17.0)) - 0.5;
	float big = crack(p * 1.1 + w * 0.45);
	float small = crack(p * 3.2 + w * 0.7 + 7.3);
	// the small cracks fade in and out, so they look like separate fractures, not a net
	float small_on = smoothstep(0.35, 0.65, vnoise(p * 1.3 + 31.0));
	float line_big = 1.0 - smoothstep(0.006, 0.02, big);
	float line_small = (1.0 - smoothstep(0.004, 0.014, small)) * 0.7 * small_on;
	float shade = (1.0 - smoothstep(0.01, 0.09, big)) * 0.35 + (1.0 - smoothstep(0.004, 0.04, small)) * 0.12 * small_on;
	float frost = smoothstep(0.35, 0.75, vnoise(p * 1.7) * 0.65 + vnoise(p * 5.3) * 0.35);
	// the ice takes the rod's color: clear ice is the color itself, frost is the color washed toward white,
	// cracks are almost white with a deeper shadow of the color beside them
	vec3 t = tint.rgb;
	vec3 clear_ice = t * 0.85;
	vec3 milky = mix(t, vec3(1.0), 0.62);
	vec3 col = mix(clear_ice, milky, frost * 0.8 + 0.12);
	col = mix(col, t * 0.5, shade);
	col = mix(col, mix(t, vec3(1.0), 0.85), clamp(line_big + line_small, 0.0, 1.0));
	vec3 side = mix(t, vec3(1.0), 0.35);
	col = mix(side, col, top);
	ALBEDO = col;
	ROUGHNESS = mix(0.12, 0.55, max(frost, line_big) * top);
	SPECULAR = 0.6;
	RIM = 0.25;
	RIM_TINT = 0.6;
	EMISSION = col * 0.08 + t * 0.10;
	float a = mix(0.70, mix(0.80, 0.97, max(frost, line_big)), top);
	ALPHA = a * fade;
}
"""

static func material(color, at, sh):
	var mat = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_param("tint", color)
	mat.set_shader_param("seed", Vector2(fmod(abs(at.x) * 0.731, 50.0), fmod(abs(at.z) * 0.917, 50.0)))
	return mat

# A slab about size.x across: an uneven, jagged outline (16 points), a flat top, sides sloping out to the bottom.
# Vertex color red: 1 on the top, 0 on the sides (the shader colors them differently).
static func mesh(size, at):
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(Vector3(stepify(at.x, 0.01), stepify(at.y, 0.01), stepify(at.z, 0.01)))
	var n = 16
	var half = size.x * 0.5
	var outer = []
	var a0 = rng.randf() * TAU
	for i in n:
		var a = a0 + TAU * (i + rng.randf_range(-0.3, 0.3)) / n
		var r = half * (rng.randf_range(1.28, 1.42) if i % 2 == 0 else rng.randf_range(1.16, 1.36))
		outer.append(Vector2(cos(a), sin(a)) * r)
	var lift = rng.randf_range(-0.015, 0.015)
	var y_top = size.y * 0.5 + lift
	var y_bot = -size.y * 0.5 - 0.05
	var inset = 0.12
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center = Vector3(0, y_top + 0.01, 0)
	for i in n:
		var p0 = outer[i]
		var p1 = outer[(i + 1) % n]
		var k0 = (p0.length() - inset) / p0.length()
		var k1 = (p1.length() - inset) / p1.length()
		var t0 = Vector3(p0.x * k0, y_top, p0.y * k0)
		var t1 = Vector3(p1.x * k1, y_top, p1.y * k1)
		var b0 = Vector3(p0.x, y_bot, p0.y)
		var b1 = Vector3(p1.x, y_bot, p1.y)
		# top (clockwise seen from above: Godot's front face)
		st.add_color(Color(1, 0, 0))
		st.add_normal(Vector3.UP)
		st.add_vertex(center)
		st.add_vertex(t0)
		st.add_vertex(t1)
		# sloped side
		var nrm = (t1 - t0).cross(b0 - t0).normalized()
		if nrm.dot(Vector3(p0.x + p1.x, 0, p0.y + p1.y)) < 0.0:
			nrm = -nrm
		st.add_color(Color(0, 0, 0))
		st.add_normal(nrm)
		st.add_vertex(t0)
		st.add_vertex(b1)
		st.add_vertex(t1)
		st.add_vertex(t0)
		st.add_vertex(b0)
		st.add_vertex(b1)
	return st.commit()
