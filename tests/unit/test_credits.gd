extends GutTest
## У каждого файла в assets/ есть упоминание в CREDITS.md (дизайн: лицензии всех ассетов записаны).


func test_every_asset_listed_in_credits() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	var dirs: Array[String] = ["res://assets"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for file: String in DirAccess.get_files_at(dir):
			if file.get_extension() in ["import", "uid"] or file == "CREDITS.md":
				continue
			assert_string_contains(credits, file)
