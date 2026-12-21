--!strict

local context = require("./context")
local pointer = require("./pointer")
local types = require("../types")
local uri = require("./uri")
local value = require("./value")

type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type JsonSchema = types.JsonSchema
type KeywordFamily = context.KeywordFamily

local function compileAnnotations(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	if doc["$schema"] ~= nil then
		if type(doc["$schema"]) ~= "string" then
			context.schemaError(ctx.kwLocation("$schema"), '"$schema" must be a string')
		end
		local uriPart = uri.splitRef(doc["$schema"] :: string)
		local resolvedSchemaUri = uri.resolveUri(ctx.resource.baseUri, uriPart)
		local metaResource = ctx.state.registry.byUri[resolvedSchemaUri]
		if metaResource ~= nil and type(metaResource.root) == "table" then
			local metaDoc = metaResource.root :: JsonSchema
			if metaDoc["$vocabulary"] ~= nil then
				context.schemaError(
					ctx.kwLocation("$schema"),
					'custom metaschema "$vocabulary" is not supported'
				)
			end
		end
	end
	if doc["$id"] ~= nil then
		local rawId = doc["$id"]
		if type(rawId) ~= "string" or #rawId == 0 or string.find(rawId, "#", 1, true) ~= nil then
			context.schemaError(
				ctx.kwLocation("$id"),
				'"$id" must be a non-empty string without "#"'
			)
		end
	end
	if doc["$comment"] ~= nil and type(doc["$comment"]) ~= "string" then
		context.schemaError(ctx.kwLocation("$comment"), '"$comment" must be a string')
	end
	if doc.title ~= nil and type(doc.title) ~= "string" then
		context.schemaError(ctx.kwLocation("title"), "title must be a string")
	end
	if doc.description ~= nil and type(doc.description) ~= "string" then
		context.schemaError(ctx.kwLocation("description"), "description must be a string")
	end
	if doc.default ~= nil and not value.isJsonValue(doc.default) then
		context.schemaError(ctx.kwLocation("default"), "default must be a valid JSON value")
	end
	if doc.examples ~= nil then
		local exCount = value.inspectArray(doc.examples)
		if exCount == nil then
			error(
				"Schema error at " .. ctx.kwLocation("examples") .. ": examples must be an array",
				0
			)
		end
		local exArr = doc.examples :: { [number]: unknown }
		local exSegs = ctx.kwSegments("examples")
		for idx = 1, exCount do
			if not value.isJsonValue(exArr[idx]) then
				local entryLoc = pointer.formatLocation(
					ctx.resource.baseUri,
					ctx.resource.isRoot,
					pointer.appendSegment(exSegs, tostring(idx - 1))
				)
				context.schemaError(entryLoc, "example entry must be a valid JSON value")
			end
		end
	end
	if doc.deprecated ~= nil and type(doc.deprecated) ~= "boolean" then
		context.schemaError(ctx.kwLocation("deprecated"), "deprecated must be a boolean")
	end
	if doc.readOnly ~= nil and type(doc.readOnly) ~= "boolean" then
		context.schemaError(ctx.kwLocation("readOnly"), "readOnly must be a boolean")
	end
	if doc.writeOnly ~= nil and type(doc.writeOnly) ~= "boolean" then
		context.schemaError(ctx.kwLocation("writeOnly"), "writeOnly must be a boolean")
	end

	return nil
end

local family: KeywordFamily = {
	keywords = {
		"$schema",
		"$id",
		"$comment",
		"title",
		"description",
		"default",
		"examples",
		"deprecated",
		"readOnly",
		"writeOnly",
	},
	compile = compileAnnotations,
}

return family
