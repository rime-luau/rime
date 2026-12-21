--!strict

local json = require("@self/json")
local rime = require("@self/rime")
local runtime = require("@self/runtime")
local types = require("@self/types")

export type AnySchema = types.AnySchema
export type Schema<T> = types.Schema<T>
export type LoadOptions = types.LoadOptions

type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument

local function isSchema(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local tbl = value :: { [any]: unknown }
	return type(tbl.definition) == "table"
		and type(tbl.parse) == "function"
		and type(tbl.safeParse) == "function"
		and type(tbl.check) == "function"
end

local function assertSchema(schema: unknown, fnName: string): AnySchema
	if not isSchema(schema) then
		error(fnName .. " expects a Rime schema", 3)
	end
	return schema :: AnySchema
end

local function assertPath(path: unknown, fnName: string): string
	if type(path) ~= "string" or #path == 0 then
		error(fnName .. " expects a non-empty file path string", 3)
	end
	return path
end

local function isPlainObject(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for key in pairs(value :: { [any]: unknown }) do
		if type(key) ~= "string" then
			return false
		end
	end
	return true
end

local function inspectArray(value: unknown): number?
	if type(value) ~= "table" then
		return nil
	end
	local count = 0
	local maxIndex = 0
	for key in pairs(value :: { [any]: unknown }) do
		if type(key) == "number" and key >= 1 and math.floor(key) == key and key ~= math.huge then
			count += 1
			if key > maxIndex then
				maxIndex = key
			end
		else
			return nil
		end
	end
	if count < maxIndex then
		return nil
	end
	return count
end

local function readJsonFile(path: string): unknown
	local readOk, rawOrErr = pcall(runtime.readFile, path)
	if not readOk then
		error('Failed to read schema file "' .. path .. '": ' .. tostring(rawOrErr), 0)
	end

	local decodeOk, decodedOrErr = pcall(runtime.decode, rawOrErr :: string)
	if not decodeOk then
		error('Invalid JSON in schema file "' .. path .. '": ' .. tostring(decodedOrErr), 0)
	end

	return decodedOrErr
end

local function loadExternalDocuments(
	rawDocuments: unknown
): { JsonSchema } | { [string]: JsonSchemaDocument }
	local count = inspectArray(rawDocuments)
	if count ~= nil then
		local pathList = rawDocuments :: { unknown }
		local loaded: { JsonSchema } = {}
		for idx = 1, count do
			local docPath = pathList[idx]
			if type(docPath) ~= "string" or #docPath == 0 then
				error(
					"load options.documents[" .. tostring(idx) .. "] must be a non-empty file path",
					0
				)
			end
			loaded[idx] = readJsonFile(docPath) :: JsonSchema
		end
		return loaded
	end

	if not isPlainObject(rawDocuments) then
		error("load options.documents must be an array of paths or a URI-to-path map", 0)
	end

	local pathMap = rawDocuments :: { [string]: unknown }
	local keys: { string } = {}
	for uriKey in pairs(pathMap) do
		table.insert(keys, uriKey)
	end
	table.sort(keys)

	local loadedMap: { [string]: JsonSchemaDocument } = {}
	for _, uriKey in ipairs(keys) do
		local docPath = pathMap[uriKey]
		if type(docPath) ~= "string" or #docPath == 0 then
			error('load options.documents["' .. uriKey .. '"] must be a non-empty file path', 0)
		end
		loadedMap[uriKey] = readJsonFile(docPath) :: JsonSchemaDocument
	end
	return loadedMap
end

--[=[
	Reads a JSON Schema 2020-12 file from disk and compiles it with `rime.fromJsonSchema`.
	Takes `path` and optional `options` (`{ documents = ... }` as an array of file paths or a retrieval-URI-to-path map for cross-document `$ref` resolution).
	Returns a frozen Rime `Schema<any>`.
	Refuses invalid arguments, missing or unreadable files, malformed JSON, and schema compilation errors, naming the failing file path in each error.
]=]
local function load(path: string, options: LoadOptions?): Schema<any>
	local filePath = assertPath(path, "load")
	local document = readJsonFile(filePath)

	local fromOptions: FromJsonSchemaOptions? = nil
	if options ~= nil then
		if not isPlainObject(options) then
			error("load options must be an object", 2)
		end
		for key in pairs(options :: { [string]: any }) do
			if key ~= "documents" then
				error('load received unknown option "' .. key .. '"', 2)
			end
		end
		if options.documents ~= nil then
			fromOptions = {
				documents = loadExternalDocuments(options.documents),
			}
		end
	end

	local ok, schemaOrErr = pcall(rime.fromJsonSchema, document :: JsonSchemaDocument, fromOptions)
	if not ok then
		error('Invalid schema in "' .. filePath .. '": ' .. tostring(schemaOrErr), 0)
	end

	return schemaOrErr :: Schema<any>
end

--[=[
	Encodes a Rime schema's JSON Schema `definition` as deterministic canonical JSON text.
	Takes a Rime schema.
	Returns a string with lexicographically sorted object keys at every level, tab indentation, LF line endings, a single trailing newline, and whole numbers without a decimal point.
	Refuses non-schema values or definitions containing non-JSON values (such as non-finite numbers or cycles).
]=]
local function encode(schema: AnySchema): string
	local checked = assertSchema(schema, "encode")
	return json.encode(checked.definition)
end

--[=[
	Writes a Rime schema's JSON Schema `definition` to `path` in deterministic canonical JSON form.
	Takes a Rime schema and a non-empty file path string.
	Returns nothing; writes the exact bytes produced by `encode(schema)`.
	Refuses non-schema values, empty or non-string paths, non-JSON values, and write failures (naming `path`).
]=]
local function emit(schema: AnySchema, path: string): ()
	local checked = assertSchema(schema, "emit")
	local filePath = assertPath(path, "emit")
	local encoded = json.encode(checked.definition)

	local ok, writeErr = pcall(runtime.writeFile, filePath, encoded)
	if not ok then
		error('Failed to write schema file "' .. filePath .. '": ' .. tostring(writeErr), 0)
	end
end

--[=[
	Checks whether the file at `path` already holds the exact bytes that `emit(schema, path)` would write.
	Takes a Rime schema and a non-empty file path string.
	Returns `true` when `path` exists as a file with byte-identical contents, and `false` when the file is missing or differs.
	Refuses non-schema values, empty or non-string paths, non-JSON values, and read errors on an existing file (naming `path`).
]=]
local function matches(schema: AnySchema, path: string): boolean
	local checked = assertSchema(schema, "matches")
	local filePath = assertPath(path, "matches")
	local expected = json.encode(checked.definition)

	if not runtime.isFile(filePath) then
		return false
	end

	local ok, actualOrErr = pcall(runtime.readFile, filePath)
	if not ok then
		error('Failed to read schema file "' .. filePath .. '": ' .. tostring(actualOrErr), 0)
	end

	return (actualOrErr :: string) == expected
end

local rimeFs = {
	load = load,
	encode = encode,
	emit = emit,
	matches = matches,
}

table.freeze(rimeFs)

return rimeFs
