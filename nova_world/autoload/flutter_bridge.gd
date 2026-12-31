extends Node

signal booted(options: Dictionary)
signal suspended(paused: bool)
signal back_requested
signal token_received(token: String)
signal status_message(text: String)
signal badges_changed

var profile_badges: Array[Dictionary] = []
var _member := false

var _plugin: Object
var _started := false
var _last_haptic := -100

func begin() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Engine.has_singleton("NovaHost"):
		_plugin = Engine.get_singleton("NovaHost")
		_plugin.connect(&"message", _receive)
		send("ready")
	else:
		_started = true
		booted.emit({"uid": "guest", "guest": true, "online": {}, "save": null})

func _receive(text: String) -> void:
	var msg = JSON.parse_string(text)
	if not msg is Dictionary:
		return
	match msg.get("type"):
		"boot":
			if not _started and msg.get("uid") is String and not msg.uid.is_empty():
				_started = true
				_member = msg.get("guest", true) == false
				booted.emit(msg)
		"badges":
			if _member and msg.get("badges") is Array:
				_set_badges(msg.badges)
		"back": back_requested.emit()
		"pause", "resume": suspended.emit(msg.type == "pause")
		"token": token_received.emit(msg.get("token", ""))
		"status": status_message.emit(msg.get("message", ""))

func _set_badges(rows: Array) -> void:
	profile_badges.clear()
	for row in rows.slice(0, 5):
		if not row is Dictionary or not row.get("name") is String or not row.get("webp") is String:
			continue
		var image := Image.new()
		if image.load_webp_from_buffer(Marshalls.base64_to_raw(row.webp)) != OK:
			continue
		if image.get_size() == Vector2i(96, 96):
			profile_badges.append({"name": row.name, "texture": ImageTexture.create_from_image(image)})
	badges_changed.emit()

func send(kind: String, payload: Dictionary = {}) -> void:
	if _plugin == null:
		return
	var message := payload.duplicate()
	message.type = kind
	_plugin.call(&"postMessage", JSON.stringify(message, "", false, true))

func haptic(heavy: bool = false) -> void:
	var stamp := Time.get_ticks_msec()
	if stamp - _last_haptic >= 90:
		_last_haptic = stamp
		send("haptic", {"heavy": heavy})

func snapshot(p: Dictionary, network: bool) -> void:
	if not _plugin:
		return
	send("profile", {"name": p.name, "level": p.level, "xp": p.xp, "character": p.get("character", 0)})
	send("inventory", {"items": p.items, "equipment": p.equipment})
	send("save", {"version": 2, "world": p.world, "online": network})
