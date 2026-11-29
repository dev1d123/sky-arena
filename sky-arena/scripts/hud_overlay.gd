extends CanvasLayer

const DroneScript = preload("res://scripts/drone.gd")

@export var drone_path: NodePath
var drone: CharacterBody3D

@onready var telemetry_label: Label = $TelemetryLabel
@onready var controls_label: Label = $ControlsPanel/ControlsLabel


func _ready() -> void:
	if not drone_path.is_empty():
		drone = get_node_or_null(drone_path) as CharacterBody3D
	elif get_tree().get_nodes_in_group("drone").size() > 0:
		drone = get_tree().get_nodes_in_group("drone")[0] as CharacterBody3D


func _process(_delta: float) -> void:
	if not telemetry_label:
		return
		
	if drone:
		var speed: float = drone.velocity.length()
		var altitude: float = drone.global_position.y
		var arm_status: String = "Reposo"
		if drone.get("grabbed_body") != null:
			arm_status = "¡PELOTA SUJETA! (Suelta clic para lanzar)"
		elif drone.get("is_grabbing_input"):
			arm_status = "Garra activa (Buscando agarre...)"
		
		telemetry_label.text = "TELEMETRÍA DRON\n" \
			+ "Velocidad: %.1f m/s\n" % speed \
			+ "Altitud: %.1f m\n" % altitude \
			+ "Brazo mecánico: %s\n" % arm_status \
			+ "Colisiones activas: %d" % drone.get_slide_collision_count()
	else:
		telemetry_label.text = "Dron no detectado"
