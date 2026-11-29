extends CharacterBody3D
class_name Drone

## ===================================================================
## DRON CONTROLABLE CON BRAZO MECÁNICO Y LANZAMIENTO POR INERCIA REAL
## ===================================================================

@export_group("Cámara Fija Distante")
## Distancia fija constante de la cámara al dron
@export var camera_distance: float = 6.5
## Altura del anclaje de la cámara
@export var camera_height: float = 1.3

@export_group("Velocidades y Físicas de Vuelo")
## Velocidad máxima horizontal estándar (m/s)
@export var max_speed: float = 15.0
## Multiplicador con Turbo (Shift)
@export var boost_multiplier: float = 1.8
## Fuerza de aceleración horizontal
@export var acceleration: float = 26.0
## Fricción aerodinámica
@export var drag: float = 4.0
## Velocidad máxima vertical (ascenso rápido con Espacio)
@export var vertical_speed: float = 14.0
## Aceleración vertical
@export var vertical_acceleration: float = 28.0

@export_group("Control de Vuelo y Vista")
## Sensibilidad del ratón para girar dirección (Yaw) y cámara (Pitch)
@export var mouse_sensitivity: float = 0.003

@export_group("Brazo Mecánico Articulado")
## Suavizado de seguimiento del brazo hacia donde apuntas
@export var arm_follow_speed: float = 8.0
## Influencia de la inercia del vuelo sobre el balanceo del brazo
@export var arm_inertia_factor: float = 0.04

@export_group("Inclinación Visual del Chasis")
@export var max_tilt_angle_deg: float = 22.0
@export var tilt_lerp_speed: float = 8.0

@export_group("Hélices")
@export var propeller_spin_speed: float = 45.0

# Nodos internos
@onready var model_pivot: Node3D = get_node_or_null("ModelPivot")
@onready var spring_arm: SpringArm3D = get_node_or_null("SpringArm3D")
@onready var camera: Camera3D = get_node_or_null("SpringArm3D/Camera3D")

# Nodos del brazo articulado
@onready var shoulder_joint: Node3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint")
@onready var elbow_joint: Node3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint")
@onready var claw_wrist: Node3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint/ClawWrist")
@onready var finger_l: Node3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint/ClawWrist/FingerL")
@onready var finger_r: Node3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint/ClawWrist/FingerR")
@onready var hold_point: Marker3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint/ClawWrist/HoldPoint")
@onready var grab_area: Area3D = get_node_or_null("ModelPivot/MechArmRoot/ShoulderJoint/ElbowJoint/ClawWrist/GrabArea")

# Hélices
var propellers: Array[Node3D] = []

# Orientación y estado
var current_yaw: float = 0.0
var camera_pitch: float = deg_to_rad(-15.0)

var current_tilt_pitch: float = 0.0
var current_tilt_roll: float = 0.0

var mouse_captured: bool = true

# Estado del brazo
var is_grabbing_input: bool = false
var arm_current_pitch: float = deg_to_rad(-45.0)
var arm_current_yaw: float = 0.0
var arm_current_elbow: float = deg_to_rad(30.0)

# Físicas de inercia real del objeto agarrado
var grabbed_body: RigidBody3D = null
var previous_hold_pos: Vector3 = Vector3.ZERO
var velocity_samples: Array[Vector3] = []


func _ready() -> void:
	current_yaw = rotation.y
	
	# Configurar cámara distante constante
	if spring_arm:
		spring_arm.position.y = camera_height
		spring_arm.spring_length = camera_distance
		spring_arm.collision_mask = 0
		spring_arm.rotation.x = camera_pitch
		if camera:
			camera.position = Vector3(0.0, 0.0, camera_distance)
	
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_find_propellers()
	
	if hold_point:
		previous_hold_pos = hold_point.global_position


func _find_propellers() -> void:
	propellers.clear()
	var search_root: Node = model_pivot if model_pivot else self
	for child in search_root.find_children("*Propeller*", "Node3D", true, false):
		if child is Node3D:
			propellers.append(child)


func _unhandled_input(event: InputEvent) -> void:
	# Alternar captura con ESC
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			mouse_captured = false
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			mouse_captured = true
		return
	
	# Recapturar con clic
	if not mouse_captured and event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		mouse_captured = true
		return
	
	# AGARRE Y LANZAMIENTO: Clic Izquierdo activa garra; al soltar se lanza con inercia
	if event is InputEventMouseButton:
		var mouse_btn := event as InputEventMouseButton
		if mouse_btn.button_index == MOUSE_BUTTON_LEFT:
			is_grabbing_input = mouse_btn.pressed
			if not is_grabbing_input and grabbed_body != null:
				_release_grabbed_body()
	
	# CONTROL NATURAL: El ratón SIEMPRE orienta la vista y el rumbo del dron sin bloqueos
	if mouse_captured and event is InputEventMouseMotion:
		var mouse_event := event as InputEventMouseMotion
		
		# Movimiento horizontal gira el dron completo (Yaw)
		current_yaw -= mouse_event.relative.x * mouse_sensitivity
		rotation.y = current_yaw
		
		# Movimiento vertical ajusta la inclinación de la cámara (Pitch)
		camera_pitch -= mouse_event.relative.y * mouse_sensitivity
		camera_pitch = clampf(camera_pitch, deg_to_rad(-65.0), deg_to_rad(35.0))
		if spring_arm:
			spring_arm.rotation.x = camera_pitch


func _physics_process(delta: float) -> void:
	# Asegurar lectura continua del botón de agarre
	is_grabbing_input = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if not is_grabbing_input and grabbed_body != null:
		_release_grabbed_body()
	
	_handle_flight_movement(delta)
	_handle_arm_kinematics(delta)
	_handle_visual_tilt(delta)
	_spin_propellers(delta)
	
	move_and_slide()
	_handle_collisions()


## Cinemática natural del brazo: sigue la orientación de la cámara e interactúa con inercia de vuelo
func _handle_arm_kinematics(delta: float) -> void:
	if not shoulder_joint:
		return
	
	# 1. El brazo apunta naturalmente en función de hacia dónde mira el jugador
	# Si miras hacia abajo para buscar pelotas, el brazo baja hacia el suelo.
	# Si miras hacia arriba o nivelado para lanzar, el brazo sube.
	var target_pitch: float = camera_pitch - deg_to_rad(25.0)
	
	# Añadir inercia física del vuelo: si aceleras o subes, el peso arrastra el brazo
	var local_vel: Vector3 = global_transform.basis.inverse() * velocity
	var inertial_lag_pitch: float = -local_vel.z * arm_inertia_factor
	var inertial_lag_vertical: float = -local_vel.y * arm_inertia_factor * 0.8
	
	target_pitch += deg_to_rad(inertial_lag_pitch + inertial_lag_vertical)
	target_pitch = clampf(target_pitch, deg_to_rad(-95.0), deg_to_rad(45.0))
	
	# Movimiento lateral suave compensando giros
	var target_yaw: float = clampf(-local_vel.x * arm_inertia_factor * 0.5, deg_to_rad(-35.0), deg_to_rad(35.0))
	
	arm_current_pitch = lerp_angle(arm_current_pitch, target_pitch, arm_follow_speed * delta)
	arm_current_yaw = lerp_angle(arm_current_yaw, target_yaw, arm_follow_speed * delta)
	
	shoulder_joint.rotation.x = arm_current_pitch
	shoulder_joint.rotation.y = arm_current_yaw
	
	# 2. Articulación del codo: se flexiona para mantener la garra orientada hacia el agarre/lanzamiento
	if elbow_joint:
		var target_elbow: float = clampf(-arm_current_pitch * 0.65, deg_to_rad(-20.0), deg_to_rad(75.0))
		arm_current_elbow = lerp_angle(arm_current_elbow, target_elbow, arm_follow_speed * delta)
		elbow_joint.rotation.x = arm_current_elbow
	
	if claw_wrist:
		var target_wrist: float = clampf(-arm_current_pitch * 0.35, deg_to_rad(-35.0), deg_to_rad(40.0))
		claw_wrist.rotation.x = lerp_angle(claw_wrist.rotation.x, target_wrist, arm_follow_speed * delta)
	
	# 3. Pinzas de la garra: se cierran al holdear clic para sujetar
	if finger_l and finger_r:
		var target_finger: float = deg_to_rad(32.0) if is_grabbing_input else deg_to_rad(-22.0)
		finger_l.rotation.z = lerp_angle(finger_l.rotation.z, target_finger, 15.0 * delta)
		finger_r.rotation.z = lerp_angle(finger_r.rotation.z, -target_finger, 15.0 * delta)
	
	# 4. Detección y enganche de balón
	if is_grabbing_input and grabbed_body == null and grab_area:
		var bodies := grab_area.get_overlapping_bodies()
		for b in bodies:
			if b is RigidBody3D and b != self:
				_grab_body(b as RigidBody3D)
				break
	
	# 5. Cálculo exacto de la velocidad física instantánea de la garra (para lanzamiento por inercia)
	if hold_point:
		var current_pos: Vector3 = hold_point.global_position
		if delta > 0.0001:
			var instant_vel: Vector3 = (current_pos - previous_hold_pos) / delta
			velocity_samples.append(instant_vel)
			if velocity_samples.size() > 6:
				velocity_samples.pop_front()
		previous_hold_pos = current_pos
		
		if grabbed_body != null and is_instance_valid(grabbed_body):
			grabbed_body.global_position = current_pos
			grabbed_body.global_rotation = hold_point.global_rotation


## Agarra el balón
func _grab_body(body: RigidBody3D) -> void:
	grabbed_body = body
	grabbed_body.freeze = true
	velocity_samples.clear()
	if grabbed_body.has_method("on_grabbed"):
		grabbed_body.call("on_grabbed")


## Suelta el balón transfiriendo ÚNICAMENTE SU INERCIA FÍSICA REAL
func _release_grabbed_body() -> void:
	if grabbed_body == null or not is_instance_valid(grabbed_body):
		grabbed_body = null
		return
	
	grabbed_body.freeze = false
	
	# Obtener la velocidad física real del punto de anclaje durante la maniobra
	var best_velocity: Vector3 = Vector3.ZERO
	if velocity_samples.size() > 0:
		# Tomamos la velocidad promedio/pico más reciente para reflejar el impulso exacto del movimiento
		for sample in velocity_samples:
			if sample.length_squared() > best_velocity.length_squared():
				best_velocity = sample
	else:
		best_velocity = velocity
	
	# La pelota hereda la velocidad física real del vuelo y balanceo
	grabbed_body.linear_velocity = best_velocity
	grabbed_body.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	
	if grabbed_body.has_method("on_released"):
		grabbed_body.call("on_released")
	
	grabbed_body = null
	velocity_samples.clear()


## Controles de Vuelo: WASD + Espacio/Ctrl + Turbo
func _handle_flight_movement(delta: float) -> void:
	var input_dir := Vector2.ZERO
	
	if Input.is_action_pressed("drone_forward") or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_dir.y += 1.0
	if Input.is_action_pressed("drone_backward") or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_dir.y -= 1.0
	if Input.is_action_pressed("drone_left") or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_dir.x -= 1.0
	if Input.is_action_pressed("drone_right") or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_dir.x += 1.0
	
	input_dir = input_dir.normalized()
	
	var is_boosting: bool = Input.is_action_pressed("drone_boost") or Input.is_key_pressed(KEY_SHIFT)
	var active_max_speed: float = max_speed * (boost_multiplier if is_boosting else 1.0)
	
	var forward: Vector3 = -global_transform.basis.z
	var right: Vector3 = global_transform.basis.x
	var target_horizontal_dir: Vector3 = (forward * input_dir.y + right * input_dir.x).normalized()
	
	var horizontal_vel := Vector3(velocity.x, 0.0, velocity.z)
	if target_horizontal_dir.length_squared() > 0.001:
		var target_vel := target_horizontal_dir * active_max_speed
		horizontal_vel = horizontal_vel.move_toward(target_vel, acceleration * delta)
	else:
		horizontal_vel = horizontal_vel.move_toward(Vector3.ZERO, drag * acceleration * delta * 0.4)
	
	velocity.x = horizontal_vel.x
	velocity.z = horizontal_vel.z
	
	# Ascenso y Descenso ágil (Espacio impulsa hacia arriba con fuerza)
	var vertical_input: float = 0.0
	if Input.is_action_pressed("drone_ascend") or Input.is_key_pressed(KEY_SPACE):
		vertical_input += 1.0
	if Input.is_action_pressed("drone_descend") or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C):
		vertical_input -= 1.0
	
	var target_y_vel: float = vertical_input * (vertical_speed * (boost_multiplier if is_boosting else 1.0))
	if vertical_input != 0.0:
		velocity.y = move_toward(velocity.y, target_y_vel, vertical_acceleration * delta)
	else:
		velocity.y = move_toward(velocity.y, 0.0, vertical_acceleration * delta * 0.8)


## Inclinación estética (Pitch y Roll) del fuselaje
func _handle_visual_tilt(delta: float) -> void:
	if not model_pivot:
		return
	
	var local_vel: Vector3 = global_transform.basis.inverse() * velocity
	var speed_ratio_forward: float = clampf(-local_vel.z / max_speed, -1.2, 1.2)
	var speed_ratio_right: float = clampf(local_vel.x / max_speed, -1.2, 1.2)
	
	var max_tilt_rad: float = deg_to_rad(max_tilt_angle_deg)
	var target_pitch: float = -speed_ratio_forward * max_tilt_rad
	var target_roll: float = -speed_ratio_right * max_tilt_rad
	
	current_tilt_pitch = lerp_angle(current_tilt_pitch, target_pitch, tilt_lerp_speed * delta)
	current_tilt_roll = lerp_angle(current_tilt_roll, target_roll, tilt_lerp_speed * delta)
	
	model_pivot.rotation.x = current_tilt_pitch
	model_pivot.rotation.z = current_tilt_roll


## Rotación continua de las hélices
func _spin_propellers(delta: float) -> void:
	var total_speed: float = velocity.length()
	var spin_rate: float = propeller_spin_speed * (1.0 + (total_speed / max_speed) * 0.8)
	
	for i in range(propellers.size()):
		var prop := propellers[i]
		var direction: float = 1.0 if (i % 2 == 0) else -1.0
		prop.rotate_y(direction * spin_rate * delta)


## Amortiguación en impactos
func _handle_collisions() -> void:
	var collision_count := get_slide_collision_count()
	if collision_count > 0:
		for i in range(collision_count):
			var col := get_slide_collision(i)
			var normal := col.get_normal()
			var normal_component := velocity.dot(normal)
			if normal_component < 0.0:
				velocity -= normal * normal_component * 1.2
