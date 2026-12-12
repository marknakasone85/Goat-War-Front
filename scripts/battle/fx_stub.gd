extends Node3D
## Stand-in with the same methods as effects.gd, used only if effects.gd is missing (it draws nothing).

var wind := Vector3(2, 0, 1)
var biome := "temperate"

func explosion(_pos: Vector3, _normal: Vector3, _size: float, _kind: String = "he", _surface: String = "") -> void: pass
func impact(_pos: Vector3, _normal: Vector3, _surface: String, _size: float) -> void: pass
func ricochet(_pos: Vector3, _normal: Vector3, _dir: Vector3) -> void: pass
func muzzle_flash(_muzzle: Node3D, _size: float) -> void: pass
func attach_trail(_node: Node3D, _kind: String) -> Node: return null
func detach_trail(_trail: Node) -> void: pass
func track_mark(_pos: Vector3, _normal: Vector3, _forward: Vector3, _width: float, _kind: String, _mud: float, _surface: String = "") -> void: pass
func scorch(_pos: Vector3, _normal: Vector3, _size: float) -> void: pass
func spray_emitter(_parent: Node3D) -> Node: return null
func set_spray(_em: Node, _amount: float, _surface: String) -> void: pass
func exhaust_emitter(_parent: Node3D) -> Node: return null
func set_exhaust(_em: Node, _throttle: float, _damage: float) -> void: pass
func wake_emitter(_parent: Node3D) -> Node: return null
func set_wake(_em: Node, _amount: float) -> void: pass
func rotor_wash(_pos: Vector3, _strength: float, _surface: String) -> void: pass
func wreck_fire(_pos: Vector3, _size: float, _seconds: float = 60.0) -> void: pass
func flares(_node: Node3D) -> void: pass
func tracer_material() -> Material: return null
