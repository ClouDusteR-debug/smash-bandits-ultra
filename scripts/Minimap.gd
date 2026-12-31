extends Control

# Circular heading-up arcade GPS radar using a ONE-TIME baked ImageTexture + GPU circle shader.
# Zero per-frame Geometry2D polygon clipping or triangulation on CPU.
@export var radar_size: float = 156.0
@export var view_radius_world: float = 190.0 # meters shown from center to rim

const TEX_SIZE: int = 512
const WORLD_RECT := Rect2(-420.0, -440.0, 840.0, 840.0)

const RADAR_SHADER := """
shader_type canvas_item;
uniform sampler2D map_tex : filter_linear, repeat_disable;
uniform vec2 map_origin = vec2(-420.0, -440.0);
uniform vec2 map_size = vec2(840.0, 840.0);
uniform vec2 player_xz = vec2(0.0, 0.0);
uniform vec2 fwd_xz = vec2(0.0, 1.0);
uniform vec2 right_xz = vec2(-1.0, 0.0);
uniform float view_radius = 190.0;
uniform float radius_frac = 0.9487;
uniform vec4 bg_col : source_color = vec4(0.05, 0.07, 0.10, 0.56);

void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float dist = length(d);
	float mask = smoothstep(radius_frac + 0.015, radius_frac - 0.008, dist);
	float shadow = smoothstep(radius_frac + 0.055, radius_frac - 0.01, length(d - vec2(0.0, 0.035))) * 0.45;
	vec2 rel_local = d / max(radius_frac, 0.001);
	vec2 wxz = player_xz + fwd_xz * (-rel_local.y * view_radius) + right_xz * (rel_local.x * view_radius);
	vec2 muv = (wxz - map_origin) / map_size;
	vec4 col = bg_col;
	if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
		vec4 tex_c = texture(map_tex, muv);
		col = mix(bg_col, tex_c, tex_c.a);
	}
	vec4 base = vec4(0.0, 0.0, 0.0, shadow);
	COLOR = mix(base, vec4(col.rgb, col.a), mask);
}
"""

var _player: Node3D
var _world: Node
var _flash_t: float = 0.0
var _fwd_xz: Vector2 = Vector2(0.0, 1.0)
var _right_xz: Vector2 = Vector2(-1.0, 0.0)
var _map_rect: TextureRect
var _map_mat: ShaderMaterial
var _baked: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(radar_size, radar_size)
	size = Vector2(radar_size, radar_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world = get_tree().current_scene
	if _world:
		_player = _world.get_node_or_null("PlayerCar/CarVisual") as Node3D
		if not _player:
			_player = _world.get_node_or_null("PlayerCar") as Node3D

	var sh := Shader.new()
	sh.code = RADAR_SHADER
	_map_mat = ShaderMaterial.new()
	_map_mat.shader = sh
	_map_mat.set_shader_parameter("map_origin", WORLD_RECT.position)
	_map_mat.set_shader_parameter("map_size", WORLD_RECT.size)
	_map_mat.set_shader_parameter("view_radius", view_radius_world)
	var radius := minf(radar_size, radar_size) * 0.5 - 4.0
	_map_mat.set_shader_parameter("radius_frac", (radius * 2.0) / radar_size)

	_map_rect = TextureRect.new()
	_map_rect.show_behind_parent = true
	_map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_rect.modulate.a = 0.72
	_map_rect.size = Vector2(radar_size, radar_size)
	_map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var placeholder := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	placeholder.fill(Color(0.0, 0.0, 0.0, 0.0))
	_map_rect.texture = ImageTexture.create_from_image(placeholder)
	_map_rect.material = _map_mat
	add_child(_map_rect)


func _bake_map_texture() -> void:
	_baked = true
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	if _world.get("map_water") != null:
		for wr: Rect2 in _world.map_water:
			_fill_world_rect(img, wr, Color(0.10, 0.38, 0.68, 0.96))
	if _world.get("map_blocks") != null:
		for br: Rect2 in _world.map_blocks:
			_fill_world_rect(img, br, Color(0.24, 0.27, 0.31, 0.94))
	if _world.get("map_parks") != null:
		for pr: Rect2 in _world.map_parks:
			_fill_world_rect(img, pr, Color(0.22, 0.52, 0.26, 0.94))
	if _world.get("map_roads") != null:
		for rr: Rect2 in _world.map_roads:
			_fill_world_rect(img, rr, Color(0.56, 0.60, 0.66, 0.98))

	var tex := ImageTexture.create_from_image(img)
	_map_rect.texture = tex
	_map_mat.set_shader_parameter("map_tex", tex)


func _fill_world_rect(img: Image, r: Rect2, col: Color) -> void:
	var sx := float(TEX_SIZE) / WORLD_RECT.size.x
	var sy := float(TEX_SIZE) / WORLD_RECT.size.y
	var x0 := clampi(int(floor((r.position.x - WORLD_RECT.position.x) * sx)), 0, TEX_SIZE)
	var y0 := clampi(int(floor((r.position.y - WORLD_RECT.position.y) * sy)), 0, TEX_SIZE)
	var x1 := clampi(int(ceil((r.end.x - WORLD_RECT.position.x) * sx)), 0, TEX_SIZE)
	var y1 := clampi(int(ceil((r.end.y - WORLD_RECT.position.y) * sy)), 0, TEX_SIZE)
	if x1 > x0 and y1 > y0:
		img.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0), col)


func _process(delta: float) -> void:
	_flash_t += delta
	if not _baked and _world and _world.get("map_roads") != null and not _world.map_roads.is_empty():
		_bake_map_texture()
	if _player:
		var fwd := -_player.global_basis.z if _player.name == "CarVisual" else _player.global_basis.z
		_fwd_xz = Vector2(fwd.x, fwd.z).normalized()
		if _fwd_xz.length_squared() < 0.001:
			_fwd_xz = Vector2(0.0, 1.0)
		_right_xz = Vector2(-_fwd_xz.y, _fwd_xz.x)
		_map_mat.set_shader_parameter("player_xz", Vector2(_player.global_position.x, _player.global_position.z))
		_map_mat.set_shader_parameter("fwd_xz", _fwd_xz)
		_map_mat.set_shader_parameter("right_xz", _right_xz)
	queue_redraw()


func _world_to_radar(world_pos: Vector3, center: Vector2, scale_px: float) -> Vector2:
	var rel := Vector2(world_pos.x - _player.global_position.x, world_pos.z - _player.global_position.z)
	return center + Vector2(rel.dot(_right_xz), -rel.dot(_fwd_xz)) * scale_px


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 4.0
	var scale_px := radius / view_radius_world

	# Police directional triangles (or pulsing rim indicators if outside radar range).
	if _player:
		var flash := int(_flash_t / 0.18) % 2 == 0
		var cop_col := Color(1.0, 0.22, 0.22) if flash else Color(0.22, 0.52, 1.0)
		for node in get_tree().get_nodes_in_group("police"):
			if not (node is Node3D):
				continue
			var mp := _world_to_radar(node.global_position, center, scale_px)
			var offset := mp - center
			if offset.length() <= radius - 9.0:
				var pfwd: Vector3 = (node as Node3D).global_basis.z
				var tip := (_world_to_radar(node.global_position + pfwd * 12.0, center, scale_px) - mp).normalized()
				var side := Vector2(-tip.y, tip.x)
				draw_colored_polygon(PackedVector2Array([
					mp + tip * 6.5,
					mp - tip * 4.5 + side * 4.5,
					mp - tip * 4.5 - side * 4.5,
				]), cop_col)
			else:
				var dir := offset.normalized()
				var rim_pt := center + dir * (radius - 7.0)
				var side := Vector2(-dir.y, dir.x)
				var pulse := 1.0 + 0.2 * sin(_flash_t * 10.0)
				draw_colored_polygon(PackedVector2Array([
					rim_pt + dir * (6.0 * pulse),
					rim_pt - dir * 3.5 + side * 4.5,
					rim_pt - dir * 3.5 - side * 4.5,
				]), cop_col)

	draw_arc(center, radius, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.16), 1.2, true)
	draw_arc(center, radius * 0.55, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.12), 1.0, true)

	# Bright player directional chevron at center pointing straight UP.
	var chevron := PackedVector2Array([
		center + Vector2(0.0, -9.0),
		center + Vector2(6.5, 6.0),
		center + Vector2(0.0, 2.5),
		center + Vector2(-6.5, 6.0),
	])
	draw_colored_polygon(chevron, Color(1.0, 0.92, 0.18))
	draw_polyline(PackedVector2Array([chevron[0], chevron[1], chevron[2], chevron[3], chevron[0]]), Color(0.1, 0.1, 0.1, 0.8), 1.4, true)
