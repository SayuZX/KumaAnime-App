extends Node

const Schema = preload("res://systems/world/save_schema.gd")
const Link = preload("res://systems/clan/link.gd")
var conflict := ""
var revision := 0
var writing := false
var _endpoint := OS.get_environment("NOVA_STORAGE")
var _secret := OS.get_environment("NOVA_AUTHORITY")

func _request(route: String, method: int, body := PackedByteArray(), prefix := 0) -> Array:
	if not _endpoint.begins_with("http://127.0.0.1:") or _secret.is_empty():
		return []
	var http := HTTPRequest.new()
	http.timeout = 12.0
	http.body_size_limit = 8388608
	add_child(http)
	var headers := PackedStringArray(["Authorization: " + _secret, "If-Match: " + str(revision), "Content-Type: application/octet-stream"])
	if prefix > 0:
		headers.append("X-Clan-Bytes: " + str(prefix))
	var status := http.request_raw(_endpoint + route,headers,method,body)
	var reply: Array = []
	if status == OK:
		reply = await http.request_completed
	http.queue_free()
	if reply.is_empty() or reply[0] != HTTPRequest.RESULT_SUCCESS or reply[1] not in [200, 422]:
		return []
	return reply

func authenticate(token: String) -> Dictionary:
	var response := await _request("/login",HTTPClient.METHOD_POST,token.to_utf8_buffer())
	if response.is_empty() or response[1] != 200: return {}
	var profile = JSON.parse_string(response[3].get_string_from_utf8())
	return profile if profile is Dictionary else {}

func clans(ids: Array, invited: Array) -> Dictionary:
	var body := JSON.stringify({"ids": ids, "invited": invited}).to_utf8_buffer()
	var response := await _request("/clans", HTTPClient.METHOD_POST, body)
	if response.is_empty() or response[1] != 200: return {}
	var data = JSON.parse_string(response[3].get_string_from_utf8())
	return data if data is Dictionary else {}

func message(id: String, uid: String, text: String) -> String:
	var body := {"id": id, "actor": uid, "text": text, "key": Crypto.new().generate_random_bytes(16).hex_encode()}
	var response := await _request("/clan-message", HTTPClient.METHOD_POST, JSON.stringify(body).to_utf8_buffer())
	if response.is_empty(): return "Gagal mengirim pesan. Periksa obrolan sebelum mencoba lagi."
	return "" if response[1] == 200 else response[3].get_string_from_utf8()

func restore() -> Dictionary:
	var response := await _request("/state",HTTPClient.METHOD_GET)
	if response.is_empty(): return {}
	var version := -1
	for header in response[2]:
		if header.to_lower().begins_with("x-revision:"):
			version = int(header.get_slice(":",1).strip_edges())
	if version < 0: return {}
	revision = version
	if version == 0 and response[3].is_empty(): return Schema.fresh()
	var state = bytes_to_var(response[3])
	return state if Schema.valid(state) else {}

func commit(state: Dictionary) -> bool:
	if writing or not Schema.valid(state): return false
	writing = true
	var snapshot := state.duplicate()
	snapshot.erase("present")
	snapshot.erase("clanRules")
	snapshot.erase("badgeChanges")
	conflict = ""
	for key: String in Link.TRANSIENT:
		snapshot.erase(key)
	var prefix := 0
	for id: String in state.get("clanChanges", {}):
		state.clans[id].journalRevision = revision + 1
	var body := var_to_bytes(snapshot)
	if state.has("badgeChanges") or not state.get("clanChanges", {}).is_empty():
		var projection := {"clans": Link.projection(state), "badges": state.get("badgeChanges", {})}
		var changes := JSON.stringify(projection, "", false).to_utf8_buffer()
		state.erase("badgeChanges")
		prefix = changes.size()
		changes.append_array(body)
		body = changes
	var response := await _request("/state", HTTPClient.METHOD_POST, body, prefix)
	writing = false
	if response.is_empty(): return false
	var text: String = response[3].get_string_from_utf8()
	if response[1] == 422:
		conflict = text
		return false
	if prefix > 0:
		var result = JSON.parse_string(text)
		if not result is Dictionary or int(result.revision) != revision + 1: return false
		if not result.groups.is_empty(): Link.committed(state, result.groups)
	elif int(text) != revision + 1:
		return false
	revision += 1
	return true
