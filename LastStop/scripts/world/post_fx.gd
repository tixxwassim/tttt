class_name PostFX
extends CanvasLayer
## Full-screen "cinematic" shader: colour grading, vignette, film grain, chromatic
## aberration (level 1) plus bloom and rain-drops-on-the-lens (level 2).
## game.gd lowers the level automatically if the frame rate cannot be held.

const SHADER := """
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform int fx_level = 2;
uniform float rain_amount = 1.0;

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

// water drops on the lens: xy = refraction offset, z = glint
vec3 drops(vec2 uv, float t) {
    vec3 acc = vec3(0.0);
    for (int layer = 0; layer < 2; layer++) {
        float scale = layer == 0 ? 5.0 : 9.0;
        vec2 p = uv * scale * vec2(1.8, 1.0);
        vec2 id = floor(p);
        vec2 f = fract(p) - 0.5;
        float n = hash21(id + float(layer) * 17.0);
        if (n < 0.5 * rain_amount) {
            vec2 rnd = hash22(id + 3.1);
            vec2 c = (rnd - 0.5) * 0.45;
            float slide = fract(t * (0.03 + 0.04 * rnd.y) + n);
            c.y += (slide - 0.5) * 0.5;
            float fade = smoothstep(0.0, 0.15, slide) * smoothstep(1.0, 0.85, slide);
            float r = 0.10 + 0.07 * rnd.x;
            float d = length((f - c) * vec2(1.0, 0.85));
            float m = smoothstep(r, r * 0.35, d) * fade;
            acc.xy += (f - c) * m * 0.9;
            acc.z += pow(max(1.0 - d / r, 0.0), 4.0) * fade;
        }
    }
    return acc;
}

void fragment() {
    vec2 uv = SCREEN_UV;
    vec2 c = uv - 0.5;
    float r2 = dot(c, c);
    vec2 px = SCREEN_PIXEL_SIZE;
    float glint = 0.0;

    if (fx_level >= 2) {
        vec3 d = drops(uv, TIME);
        uv += d.xy * 0.03;
        glint = d.z;
    }

    // chromatic aberration grows toward the screen edges
    vec2 ab = c * r2 * 0.012;
    vec3 col;
    col.r = texture(screen_tex, uv + ab).r;
    col.g = texture(screen_tex, uv).g;
    col.b = texture(screen_tex, uv - ab).b;

    if (fx_level >= 2) {
        const vec2 K[8] = vec2[](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
                                 vec2(0.7, 0.7), vec2(-0.7, 0.7), vec2(0.7, -0.7), vec2(-0.7, -0.7));
        vec3 bloom = vec3(0.0);
        for (int i = 0; i < 8; i++) {
            vec3 s = texture(screen_tex, uv + K[i] * px * 14.0).rgb;
            bloom += max(s - 0.55, vec3(0.0));
        }
        col += bloom * 0.22 + vec3(glint) * 0.25;
    }

    // grade: cool shadows, warm highlights, a little extra saturation and contrast
    float luma = dot(col, vec3(0.299, 0.587, 0.114));
    col *= mix(vec3(0.9, 1.0, 1.12), vec3(1.08, 1.0, 0.9), smoothstep(0.1, 0.8, luma));
    col = mix(vec3(luma), col, 1.12);
    col = (col - 0.5) * 1.08 + 0.5;

    // vignette + film grain
    col *= 1.0 - smoothstep(0.3, 0.95, length(c) * 1.25) * 0.55;
    col += (hash21(FRAGCOORD.xy + fract(TIME) * 100.0) - 0.5) * 0.045;

    COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
"""

var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	layer = 5          # above the 3D view, below the HUD (layer 10)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect = ColorRect.new()
	_rect.material = _mat
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	set_level(GameState.fx_level)


## 0 = off, 1 = light (grade, vignette, grain, aberration), 2 = full (+ bloom, lens rain drops)
func set_level(l: int) -> void:
	visible = l > 0
	if _mat != null:
		_mat.set_shader_parameter("fx_level", maxi(l, 1))


func set_rain(amount: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("rain_amount", amount)
