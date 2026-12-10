// 映画のような画面の仕上げ（試走場の EXモード）。色の調子（影は青緑、明るい所は橙へ寄せる）・周辺を暗くする・細かい粒（フィルムの粒子）と、
// 強い当たりで一瞬入る色ずれ（赤と青が外へずれる）・放射状のぶれ・明るさの跳ね（punch 0〜1）、暴走の赤い熱（rage 0〜1）
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float punch = 0.0;
uniform float rage = 0.0;
uniform float vignette = 0.32;
uniform float grade = 1.0;
uniform float grain = 0.035;
uniform float aberration = 0.006;
uniform float radial_blur = 0.035;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5;
	float r = length(d);
	// 色ずれ（いつも端でわずかに、当たりで強く）
	float ca = aberration * (0.25 + punch * 1.6) * r * 2.0;
	vec3 col;
	col.r = textureLod(screen_tex, uv + d * ca, 0.0).r;
	col.g = textureLod(screen_tex, uv, 0.0).g;
	col.b = textureLod(screen_tex, uv - d * ca, 0.0).b;
	// 放射状のぶれ（当たりの瞬間だけ）
	float rb = radial_blur * punch;
	if (rb > 0.0005) {
		vec3 acc = col;
		for (int k = 1; k <= 6; k++) {
			acc += textureLod(screen_tex, uv - d * rb * float(k) / 6.0, 0.0).rgb;
		}
		col = acc / 7.0;
	}
	// 色の調子：影を青緑、明るい所を橙へ少し寄せ、少しだけ鮮やかに
	float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
	vec3 graded = col + mix(vec3(-0.012, 0.01, 0.03), vec3(0.035, 0.012, -0.025), smoothstep(0.1, 0.8, lum));
	graded = mix(vec3(lum), graded, 1.12);
	col = mix(col, graded, grade);
	// 当たりの明るさの跳ね
	col *= 1.0 + punch * 0.25;
	// 暴走の熱：周りから赤く焼ける
	float heat = rage * smoothstep(0.25, 0.85, r);
	col = mix(col, col * vec3(1.25, 0.6, 0.5) + vec3(0.06, 0.0, 0.0), heat * 0.35);
	// 周辺を暗く
	col *= 1.0 - vignette * smoothstep(0.35, 0.95, r * 1.4) - rage * 0.15 * smoothstep(0.3, 0.9, r);
	// フィルムの粒子
	col += (hash(uv * vec2(1920.0, 1080.0) + fract(TIME * 13.0)) - 0.5) * grain;
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
