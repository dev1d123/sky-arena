extends RigidBody3D
class_name Ball

@export var ball_color: Color = Color(1.0, 0.45, 0.1, 1.0)
@onready var mesh_instance: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	add_to_group("grabbable")
	add_to_group("ball")
	
	if mesh_instance:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = ball_color
		mat.roughness = 0.3
		mat.metallic = 0.2
		mesh_instance.material_override = mat
