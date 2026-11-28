shader_type canvas_item;
// The darkening iPhone OS 3 draws over the whole screen behind an alert: black, lightest around
// the alert and darker towards the corners. `fall_off` maps distance from `centre` (as a fraction
// of `reach`) to the black's alpha. Works in game pixels over a `screen_size` rectangle.

uniform vec2 centre = vec2(240.0, 156.5);
uniform float reach = 290.0;
uniform vec2 screen_size = vec2(480.0, 320.0);
uniform sampler2D fall_off : repeat_disable;

void fragment() {
	float r = length(UV * screen_size - centre) / reach;
	COLOR = vec4(0.0, 0.0, 0.0, texture(fall_off, vec2(clamp(r, 0.0, 1.0), 0.5)).a);
}
