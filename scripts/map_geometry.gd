## Collision for a converted map mesh (assets/maps/*.glb).
## The glTF is a plain visual mesh, so give every MeshInstance3D under this node a static trimesh
## collider. world.gd bakes the map's NavigationMesh from those colliders (parsed geometry type =
## static colliders) right after the map scene is added, so this must run first - it does, because
## _ready fires on add_child(), before load_map() asks the region to bake.
extends Node3D


func _ready() -> void:
	for mi in find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mi as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		if mesh_instance.get_node_or_null(NodePath(String(mesh_instance.name) + "_Body")) != null:
			continue
		var body := StaticBody3D.new()
		body.name = String(mesh_instance.name) + "_Body"
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		shape.shape = mesh_instance.mesh.create_trimesh_shape()
		body.add_child(shape)
		add_child(body)
		body.global_transform = mesh_instance.global_transform
