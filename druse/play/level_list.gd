class_name LevelList
extends RefCounted
## The levels in the game: every chart in play/levels/, sorted by its "order". A level of one
## song only shows up when the song's file is there, because those files stay out of the repository.

const FOLDER := "res://play/levels/"

class Entry:
	## File name without ending, for --level=
	var id: String
	var path: String
	## One short word for the menu.
	var name: String
	var order: float
	var world: String


static func all(with_missing_songs := false) -> Array[Entry]:
	var found: Array[Entry] = []
	for file in DirAccess.get_files_at(FOLDER):
		if not file.ends_with(".json") or file.ends_with(".music.json"):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + file))
		if not data is Dictionary:
			push_error("Invalid level: %s" % file)
			continue
		if data.has("track") and not with_missing_songs and not ResourceLoader.exists(data.track):
			continue
		var entry := Entry.new()
		entry.id = file.get_basename()
		entry.path = FOLDER + file
		entry.name = data.name
		entry.order = data.get("order", 100)
		entry.world = data.world
		found.append(entry)
	found.sort_custom(func(a: Entry, b: Entry) -> bool: return a.order < b.order if a.order != b.order else a.id < b.id)
	return found
