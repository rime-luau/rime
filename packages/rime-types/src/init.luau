--!strict

local identifier = require("@self/identifier")
local lower = require("@self/lower")
local printMod = require("@self/print")
local types = require("@self/types")

export type JsonSchema = types.JsonSchema
export type JsonSchemaDocument = types.JsonSchemaDocument
export type GenerateOptions = types.GenerateOptions
export type WidenedEntry = types.WidenedEntry
export type GenerateResult = types.GenerateResult

local function assertDocument(document: unknown): JsonSchemaDocument
	if type(document) == "boolean" then
		return document
	end
	if lower.isPlainObject(document) then
		return document :: JsonSchema
	end
	error("generate expects a JSON Schema object table or boolean", 3)
end

local function assertOptions(options: unknown): string
	if not lower.isPlainObject(options) then
		error("generate expects an options table with a name string", 3)
	end
	local tbl = options :: { [string]: unknown }
	for key in pairs(tbl) do
		if key ~= "name" then
			error('generate received unknown option "' .. key .. '"', 3)
		end
	end
	local name = tbl.name
	if type(name) ~= "string" or not identifier.isValidTypeName(name) then
		error("generate options.name must be a valid Luau type identifier", 3)
	end
	return name
end

--[=[
	Generates a strict Luau type module from a decoded JSON Schema 2020-12 document.
	Takes `document` (a plain JSON Schema table or boolean) and `options` (`{ name = "<TypeName>" }`).
	Returns `{ source = string, widened = { { path = string, keyword = string } } }`, where `source`
	is a stable, tab-indented, LF-terminated Luau module exporting `<name>` and every referenced
	local `$defs` entry, and `widened` lists every schema construct widened to `unknown`.
	Refuses non-schema documents, missing or unknown options, and invalid Luau type names.
]=]
local function generate(document: JsonSchemaDocument, options: GenerateOptions): GenerateResult
	local checkedDoc = assertDocument(document)
	local rootName = assertOptions(options)

	local rootNode, defs, widened = lower.lowerDocument(checkedDoc, rootName)
	local source = printMod.printModule(rootName, rootNode, defs)

	return {
		source = source,
		widened = widened,
	}
end

local rimeTypes = {
	generate = generate,
}

table.freeze(rimeTypes)

return rimeTypes
