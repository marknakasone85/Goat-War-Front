extends Node
## Which graphics does the game draw? --list-graphics=<file.json> watches a running battle (or menu, or ending) and writes
## down every different kind of surface it sees: the material's settings or shader, the mesh's format, and how it's drawn.
## tools/make_graphics_list.sh plays every level with this and merges the lists into res://data/graphics.json, which
## scripts/menu/get_ready.gd gets ready after an install. Works without a window. Dev only (not in the exported game).

var out := ""
var seen := {}          # key -> entry
var _new: Array = []
var _scan_t := 0.0
var _save_t := 5.0
var odd := {}


func _ready() -> void:
	out = Settings.arg("list-graphics", "")
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node)


func _on_node(n: Node) -> void:
	if n is VisualInstance3D or n is WorldEnvironment or n is CanvasItem:
		_new.append(weakref(n))


func _process(dt: float) -> void:
	var fresh := _new
	_new = []
	for w: WeakRef in fresh:
		var n = w.get_ref()
		if n and is_instance_valid(n):
			_look(n)
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 1.0
		_walk(get_tree().root)
	_save_t -= dt
	if _save_t <= 0.0:
		_save_t = 5.0
		_save()


func _exit_tree() -> void:
	_save()


func _walk(n: Node) -> void:
	_look(n)
	for c in n.get_children():
		_walk(c)


func _look(n: Node) -> void:
	if n is WorldEnvironment:
		if n.environment and n.environment.sky and n.environment.sky.sky_material:
			_add({"kind": "sky", "mat": material(n.environment.sky.sky_material)})
	elif n is CanvasItem:
		if n.material:
			_add({"kind": "canvas", "mat": material(n.material)})
	elif n is GPUParticles3D:
		var g := n as GPUParticles3D
		for i in g.draw_passes:
			_mesh(g, g.get_draw_pass_mesh(i), "particles", {"process": material(g.process_material), "trail": g.trail_enabled})
	elif n is MultiMeshInstance3D:
		if n.multimesh:
			_mesh(n, n.multimesh.mesh, "multi", {"colors": n.multimesh.use_colors, "custom": n.multimesh.use_custom_data})
	elif n is MeshInstance3D:
		_mesh(n, n.mesh, "skin" if n.skin else "mesh", {})
	elif n is Label3D:
		var l := n as Label3D
		_add({"kind": "label", "props": {"billboard": int(l.billboard), "shaded": l.shaded, "double_sided": l.double_sided, "no_depth_test": l.no_depth_test, "fixed_size": l.fixed_size, "alpha_cut": int(l.alpha_cut)}})
	elif n is GeometryInstance3D:
		odd[n.get_class()] = n.get_path()


func _mesh(n: GeometryInstance3D, mesh: Mesh, kind: String, more: Dictionary) -> void:
	if mesh == null:
		return
	for i in mesh.get_surface_count():
		var m: Material = n.material_override
		if m == null and n is MeshInstance3D:
			m = n.get_surface_override_material(i)
		if m == null:
			m = mesh.surface_get_material(i)
		var fmt := -1          # a ready-made shape (box, sphere...)
		var prim := Mesh.PRIMITIVE_TRIANGLES
		if mesh is ArrayMesh:
			fmt = mesh.surface_get_format(i)
			prim = mesh.surface_get_primitive_type(i)
		elif mesh is ImmediateMesh:
			fmt = -2
		var fade := n.transparency > 0.0 or (n.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF and n.visibility_range_end > 0.0)
		for mm: Material in [m, n.material_overlay]:
			while mm:
				var e := {"kind": kind, "mat": material(mm), "format": fmt, "prim": prim, "shadow": n.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "fade": fade}
				e.merge(more)
				_add(e)
				mm = mm.next_pass


## A material as plain data: what decides its shader, not its colours or pictures.
static func material(m: Material) -> Dictionary:
	if m == null:
		return {}
	if m is ShaderMaterial:
		var s: Shader = m.shader
		if s == null:
			return {}
		return {"path": s.resource_path} if s.resource_path.begins_with("res://") and not s.resource_path.contains("::") else {"code": s.code}
	var props := {}
	for p: Dictionary in m.get_property_list():
		if not (int(p["usage"]) & PROPERTY_USAGE_STORAGE) or not int(p["type"]) in [TYPE_BOOL, TYPE_INT]:
			continue
		var name: String = p["name"]
		if name.begins_with("resource_") or name == "render_priority":
			continue
		var v = m.get(name)
		if v != ClassDB.class_get_property_default_value(m.get_class(), name):
			props[name] = v
	return {"class": m.get_class(), "props": props}


func _add(e: Dictionary) -> void:
	var k := JSON.stringify(e, "", true)
	if not seen.has(k):
		seen[k] = e


func _save() -> void:
	if out == "" or seen.is_empty():
		return
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(seen.values(), "\t", true, true))
		f.close()
	if not odd.is_empty():
		print("GRAPHICSLIST not covered: ", odd)
