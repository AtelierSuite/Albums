import MCP

extension MCPToolHandler {

    static let tools: [Tool] = [
        Tool(
            name: "list_libraries",
            description: "List all libraries in Albums, including the active library ID.",
            inputSchema: schema(properties: [:]),
            annotations: .init(title: "List Libraries", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "list_albums",
            description: "List albums in a library. Omit parent_album_id to list root albums, or set recursive=true to list all albums with their parent IDs.",
            inputSchema: schema(properties: [
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "parent_album_id": stringProp("Parent album ID to list children of. Omit for root albums."),
                "recursive": boolProp("If true, returns all albums in the library (or all descendants of parent_album_id)."),
                "sort": enumProp("Sort order.", values: ["name_asc", "name_desc", "size_asc", "size_desc"])
            ]),
            annotations: .init(title: "List Albums", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "list_pics",
            description: "List pics in the root collection or a specific album with pagination.",
            inputSchema: schema(properties: [
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "album_id": stringProp("Album ID to list pics from. Omit for uncategorized root pics."),
                "offset": intProp("Pagination offset (default 0)."),
                "limit": intProp("Maximum pics to return (default 60, max 200)."),
                "sort": enumProp("Sort order (default date_desc).", values: ["date_desc", "date_asc", "name_asc", "name_desc"])
            ]),
            annotations: .init(title: "List Pics", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "search_library",
            description: "Search album and pic names in a library.",
            inputSchema: schema(properties: [
                "query": stringProp("Case-insensitive substring to search for."),
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "album_limit": intProp("Maximum matching albums to return (default 50)."),
                "pic_limit": intProp("Maximum matching pics to return (default 100).")
            ], required: ["query"]),
            annotations: .init(title: "Search Library", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "list_recently_deleted",
            description: "List pics currently in Recently Deleted (recoverable for 30 days).",
            inputSchema: schema(properties: [
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "offset": intProp("Pagination offset (default 0)."),
                "limit": intProp("Maximum pics to return (default 60, max 200).")
            ]),
            annotations: .init(title: "List Recently Deleted", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "get_pic_thumbnail",
            description: "Fetch a pic's thumbnail as an image content block along with metadata. Prefer this over get_pic_image when inspecting many pics.",
            inputSchema: schema(properties: [
                "pic_id": stringProp("ID of the pic."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_id"]),
            annotations: .init(title: "Get Pic Thumbnail", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "get_pic_image",
            description: "Fetch a pic's image as an image content block. Optionally downscaled via max_dimension (default 1024; pass 0 for full original).",
            inputSchema: schema(properties: [
                "pic_id": stringProp("ID of the pic."),
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "max_dimension": intProp("Maximum pixel width/height for resizing (default 1024, 0 for original).")
            ], required: ["pic_id"]),
            annotations: .init(title: "Get Pic Image", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "import_pic",
            description: "Import an image from base64 data (or data URL) into Albums.",
            inputSchema: schema(properties: [
                "data_base64": stringProp("Base64-encoded image bytes or data URL."),
                "name": stringProp("Optional pic name without extension."),
                "album_id": stringProp("Destination album ID. Omit to place in the root collection."),
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "skip_duplicates": boolProp("Skip import if a perceptually similar pic already exists in the library.")
            ], required: ["data_base64"]),
            annotations: .init(title: "Import Pic", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)
        ),
        Tool(
            name: "import_from_path",
            description: "Import an image or video (up to 50 MB for images, 2 GB for videos) from a local path inside ~/Pictures or a folder authorized in Albums Settings > MCP.",
            inputSchema: schema(properties: [
                "path": stringProp("Absolute local file path."),
                "name": stringProp("Optional pic name without extension. Defaults to the filename."),
                "album_id": stringProp("Destination album ID. Omit to place in the root collection."),
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "skip_duplicates": boolProp("Skip import if a perceptually similar pic or video already exists in the library.")
            ], required: ["path"]),
            annotations: .init(title: "Import From Path", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)
        ),
        Tool(
            name: "import_folder",
            description: "Batch import images and videos from a local folder inside ~/Pictures or an authorized MCP import folder.",
            inputSchema: schema(properties: [
                "path": stringProp("Absolute local folder path."),
                "album_id": stringProp("Destination album ID. Omit to import into root."),
                "library_id": stringProp("Target library ID. Defaults to the current library."),
                "recursive": boolProp("Recurse into subdirectories (default false)."),
                "create_subalbums": boolProp("When recursive=true, mirror subdirectories as nested albums, reusing existing albums with the same name (default true)."),
                "skip_duplicates": boolProp("Skip images and videos that perceptually match existing pics in the library.")
            ], required: ["path"]),
            annotations: .init(title: "Import Folder", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)
        ),
        Tool(
            name: "create_album",
            description: "Create a new album at root or nested inside a parent album.",
            inputSchema: schema(properties: [
                "name": stringProp("Album name."),
                "parent_album_id": stringProp("Optional parent album ID."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["name"]),
            annotations: .init(title: "Create Album", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)
        ),
        Tool(
            name: "rename_album",
            description: "Rename an existing album.",
            inputSchema: schema(properties: [
                "album_id": stringProp("ID of the album to rename."),
                "name": stringProp("New album name."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["album_id", "name"]),
            annotations: .init(title: "Rename Album", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "move_album",
            description: "Move an album under another parent album, or to root when parent_album_id is omitted or null.",
            inputSchema: schema(properties: [
                "album_id": stringProp("ID of the album to move."),
                "parent_album_id": stringProp("Destination parent album ID. Omit or pass null to move to root."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["album_id"]),
            annotations: .init(title: "Move Album", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "move_pics",
            description: "Move one or more pics into an album, or to root when album_id is omitted or null.",
            inputSchema: schema(properties: [
                "pic_ids": stringArrayProp("IDs of pics to move."),
                "album_id": stringProp("Destination album ID. Omit or pass null to move to root."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_ids"]),
            annotations: .init(title: "Move Pics", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "rename_pic",
            description: "Rename an existing pic.",
            inputSchema: schema(properties: [
                "pic_id": stringProp("ID of the pic to rename."),
                "name": stringProp("New pic name."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_id", "name"]),
            annotations: .init(title: "Rename Pic", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "pin_pics",
            description: "Pin or unpin one or more pics.",
            inputSchema: schema(properties: [
                "pic_ids": stringArrayProp("IDs of pics to update."),
                "pinned": boolProp("True to pin, false to unpin."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_ids", "pinned"]),
            annotations: .init(title: "Pin Pics", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "set_album_cover",
            description: "Set a pic as the cover image of its containing album.",
            inputSchema: schema(properties: [
                "pic_id": stringProp("ID of the pic to use as its album cover."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_id"]),
            annotations: .init(title: "Set Album Cover", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "trash_pics",
            description: "Move one or more pics to Recently Deleted (soft delete, recoverable for 30 days).",
            inputSchema: schema(properties: [
                "pic_ids": stringArrayProp("IDs of pics to move to Recently Deleted."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_ids"]),
            annotations: .init(title: "Trash Pics", readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "restore_pics",
            description: "Restore one or more pics from Recently Deleted.",
            inputSchema: schema(properties: [
                "pic_ids": stringArrayProp("IDs of pics to restore."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["pic_ids"]),
            annotations: .init(title: "Restore Pics", readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
        ),
        Tool(
            name: "delete_album",
            description: "Delete an album. By default preserves its pics and child albums by moving them to the parent album; set trash_contents=true to move its pics to Recently Deleted instead.",
            inputSchema: schema(properties: [
                "album_id": stringProp("ID of the album to delete."),
                "trash_contents": boolProp("If true, moves pics in the album subtree to Recently Deleted (default false)."),
                "library_id": stringProp("Target library ID. Defaults to the current library.")
            ], required: ["album_id"]),
            annotations: .init(title: "Delete Album", readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false)
        )
    ]

    private static func schema(properties: [String: Value], required: [String] = []) -> Value {
        var obj: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties)
        ]
        if !required.isEmpty {
            obj["required"] = .array(required.map { .string($0) })
        }
        return .object(obj)
    }

    private static func stringProp(_ description: String) -> Value {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func intProp(_ description: String) -> Value {
        .object(["type": .string("integer"), "description": .string(description)])
    }

    private static func boolProp(_ description: String) -> Value {
        .object(["type": .string("boolean"), "description": .string(description)])
    }

    private static func enumProp(_ description: String, values: [String]) -> Value {
        .object([
            "type": .string("string"),
            "description": .string(description),
            "enum": .array(values.map { .string($0) })
        ])
    }

    private static func stringArrayProp(_ description: String) -> Value {
        .object([
            "type": .string("array"),
            "description": .string(description),
            "items": .object(["type": .string("string")])
        ])
    }
}
