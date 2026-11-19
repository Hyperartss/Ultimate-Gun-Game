## Sends custom (map-editor) maps from the host to clients that don't have them:
## the map folder is zipped, sent in chunks over the reliable channel, and unpacked into
## user://maps_received/<id>/ on the client.
extends RefCounted

const CHUNK := 60000

var _info: Dictionary = {}
var _buffer := PackedByteArray()
var _received := 0

static func _folder_hash(dir: String) -> String:
	var parts := PackedStringArray()
	var files := DirAccess.get_files_at(dir)
	files.sort()
	for f in files:
		parts.append(f + ":" + FileAccess.get_md5(dir.path_join(f)))
	for sub in DirAccess.get_directories_at(dir):
		parts.append(sub + "/" + _folder_hash(dir.path_join(sub)))
	return ",".join(parts).md5_text()

func map_info(path: String) -> Dictionary:
	if not Game.is_custom_map(path):
		return {"custom": false, "path": path}
	var dir := path.get_base_dir()
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return {"custom": true, "id": dir.get_file(), "name": d.get("name", dir.get_file()) if d is Dictionary else dir.get_file(), "hash": _folder_hash(dir)}

## Returns a local path for the map described by info, or "" if it must be downloaded.
func find_local(info: Dictionary) -> String:
	_info = info
	if not info.get("custom", false):
		return info["path"] if ResourceLoader.exists(info["path"]) else ""
	for root in [Game.CUSTOM_MAPS_DIR, Game.RECEIVED_MAPS_DIR]:
		var dir: String = root.path_join(info["id"])
		if FileAccess.file_exists(dir.path_join("map.json")) and _folder_hash(dir) == info["hash"]:
			return dir.path_join("map.json")
	return ""

func pack_chunks(path: String) -> Array:
	var dir := path.get_base_dir()
	var zip_path := "user://_send_map.zip"
	var zp := ZIPPacker.new()
	zp.open(zip_path)
	_add_dir(zp, dir, "")
	zp.close()
	var bytes := FileAccess.get_file_as_bytes(zip_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(zip_path))
	var out := []
	var i := 0
	while i < bytes.size():
		out.append(bytes.slice(i, mini(i + CHUNK, bytes.size())))
		i += CHUNK
	if out.is_empty():
		out.append(PackedByteArray())
	return out

func _add_dir(zp: ZIPPacker, dir: String, rel: String) -> void:
	for f in DirAccess.get_files_at(dir):
		zp.start_file(rel.path_join(f) if rel != "" else f)
		zp.write_file(FileAccess.get_file_as_bytes(dir.path_join(f)))
		zp.close_file()
	for sub in DirAccess.get_directories_at(dir):
		_add_dir(zp, dir.path_join(sub), rel.path_join(sub) if rel != "" else sub)

## Returns the map.json path once every chunk has arrived, else "".
func receive_chunk(index: int, total: int, data: PackedByteArray) -> String:
	if index == 0:
		_buffer = PackedByteArray()
		_received = 0
	_buffer.append_array(data)
	_received += 1
	if _received < total:
		return ""
	var dir := Game.RECEIVED_MAPS_DIR.path_join(String(_info.get("id", "received")))
	DirAccess.make_dir_recursive_absolute(dir)
	var zip_path := "user://_recv_map.zip"
	var f := FileAccess.open(zip_path, FileAccess.WRITE)
	f.store_buffer(_buffer)
	f.close()
	var zr := ZIPReader.new()
	if zr.open(zip_path) == OK:
		for name in zr.get_files():
			if name.ends_with("/"):
				continue
			var out := dir.path_join(name)
			DirAccess.make_dir_recursive_absolute(out.get_base_dir())
			var wf := FileAccess.open(out, FileAccess.WRITE)
			wf.store_buffer(zr.read_file(name))
			wf.close()
		zr.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(zip_path))
	return dir.path_join("map.json")
