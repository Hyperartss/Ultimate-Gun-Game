## Editable level blockout box: a StaticBody3D whose mesh and collision follow `size`.
## Resize it in the inspector. Replace with real level models when they're ready
## (any StaticBody3D / mesh with collision works; re-bake the NavigationRegion3D after).
@tool
class_name BlockoutBox
extends StaticBody3D

@export var size := Vector3.ONE:
	set(v):
		size = v
		_sync()
@export var material: Material:
	set(v):
		material = v
		_sync()

var _mesh: MeshInstance3D
var _shape: CollisionShape3D

func _ready() -> void:
	_sync()

func _sync() -> void:
	if not is_inside_tree():
		return
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh.mesh = BoxMesh.new()
		add_child(_mesh, false, Node.INTERNAL_MODE_FRONT)
		_shape = CollisionShape3D.new()
		_shape.shape = BoxShape3D.new()
		add_child(_shape, false, Node.INTERNAL_MODE_FRONT)
	var bm: BoxMesh = _mesh.mesh
	bm.size = size
	# Subdivide big faces so PSX vertex snapping / affine warping stays sane.
	bm.subdivide_width = clampi(int(size.x / 2.5), 0, 24)
	bm.subdivide_height = clampi(int(size.y / 2.5), 0, 24)
	bm.subdivide_depth = clampi(int(size.z / 2.5), 0, 24)
	bm.material = material
	(_shape.shape as BoxShape3D).size = size
