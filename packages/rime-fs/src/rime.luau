--!strict

local types = require("./types")

type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type JsonSchemaDocument = types.JsonSchemaDocument
type Schema<T> = types.Schema<T>

type RimeModule = {
	fromJsonSchema: (
		document: JsonSchemaDocument,
		options: FromJsonSchemaOptions?
	) -> Schema<any>,
}

-- Prefer pesde's installed dependency when consumed as a package,
-- falling back to the workspace root inside this repository.
local dynamicRequire: (path: string) -> unknown = require :: any

local function loadRime(): RimeModule
	local ok, installed = pcall(dynamicRequire, "../luau_packages/rime")
	if ok and type(installed) == "table" then
		return installed :: RimeModule
	end
	return require("../../../src") :: any
end

return loadRime()
