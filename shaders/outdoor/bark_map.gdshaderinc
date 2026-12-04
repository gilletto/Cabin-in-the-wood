// One bark mapping for the whole tree (docs/design/destructible_trees.md, section 3).
// Every bark vertex carries, from tools/eztree/skeleton.mjs (and from the felling band, which
// computes the same values from the .skel file):
//   UV  = (px, pz)    position around the pith of its branch, in model units
//   UV2 = (s, r_nom)  arc length along the branch and its nominal radius, in model units
// The photo is wrapped around each branch: U = angle * r_nom (metres around), V = s (metres
// along). Two projections half a turn apart hide the seam where the angle wraps: the second
// one is sampled only near the wrap (w_b > 0), with explicit gradients so the branch is safe.
// The tree, the felling band and the pieces all use this file: the bark looks the same on all.

uniform float bark_tile = 0.6;     // metres of bark per repetition
uniform float single_below = 0.0;  // metres: thinner branches use one projection (hairline seam)

// m = (px, pz, s, r_nom) in model units, scale = real metres per model unit
struct BarkMap {
	vec2 ua;
	vec2 ub;
	float wb;
	vec2 dax;
	vec2 day;
	vec2 dbx;
	vec2 dby;
};

BarkMap bark_map(vec4 m, float scale) {
	BarkMap b;
	float k = scale / bark_tile;
	float th = atan(m.y, m.x);
	float thb = atan(-m.y, -m.x);
	b.ua = vec2(th * m.w * k, m.z * k);
	b.ub = vec2(thb * m.w * k + 0.37, m.z * k + 0.21);
	b.wb = smoothstep(0.78, 0.95, abs(th) / 3.14159265);
	if (m.w * scale < single_below) {
		b.wb = 0.0;
	}
	// gradients outside any branch (the jump of ua is where wb = 1, of ub where wb = 0)
	b.dax = dFdx(b.ua);
	b.day = dFdy(b.ua);
	b.dbx = dFdx(b.ub);
	b.dby = dFdy(b.ub);
	return b;
}

// (a macro and not a function: Godot does not accept the same function with textures that
// have different filters or "hints", such as colour, normal map and ARM)
#define BARK_SAMPLE(tex, b) ((b).wb > 0.0 ? mix(textureGrad(tex, (b).ua, (b).dax, (b).day), textureGrad(tex, (b).ub, (b).dbx, (b).dby), (b).wb) : textureGrad(tex, (b).ua, (b).dax, (b).day))
// the same at a scaled tiling (k): used for the moss pattern
#define BARK_SAMPLE_K(tex, b, k) ((b).wb > 0.0 ? mix(textureGrad(tex, (b).ua * (k), (b).dax * (k), (b).day * (k)), textureGrad(tex, (b).ub * (k), (b).dbx * (k), (b).dby * (k)), (b).wb) : textureGrad(tex, (b).ua * (k), (b).dax * (k), (b).day * (k)))
