class_name ResourceDirectory
extends RefCounted
## Loads every .tres resource in a folder. Adding content = adding a file.


static func load_all(directory: String) -> Array[Resource]:
	var result: Array[Resource] = []
	for file_name in ResourceLoader.list_directory(directory):
		if not file_name.ends_with(".tres"):
			continue
		var resource := load(directory.path_join(file_name))
		if resource == null:
			push_warning("ResourceDirectory: couldn't load %s" % directory.path_join(file_name))
			continue
		result.append(resource)
	return result
