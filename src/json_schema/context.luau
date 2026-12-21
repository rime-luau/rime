--!strict

local pointer = require("./pointer")
local types = require("../types")
local value = require("./value")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument
type PathSegment = types.PathSegment

export type SchemaResource = {
	root: JsonSchemaDocument,
	baseUri: string,
	isRoot: boolean,
}

export type SchemaRegistry = {
	rootResource: SchemaResource,
	byUri: { [string]: SchemaResource },
	byTable: { [{ [any]: any }]: SchemaResource },
}

export type ActiveDepth = { [CompiledNode]: number }

export type CompiledNode = {
	location: string,
	validate: ((value: unknown, path: { PathSegment }, activeDepth: ActiveDepth) -> { Issue })?,
}

export type CompilerState = {
	registry: SchemaRegistry,
	nodeCache: { [SchemaResource]: { [string]: CompiledNode } },
}

export type CheckFn = (
	input: unknown,
	path: { PathSegment },
	activeDepth: ActiveDepth,
	issues: { Issue }
) -> ()

export type CompileSchemaFn = (
	rawSchema: unknown,
	resource: SchemaResource,
	segments: { string },
	state: CompilerState
) -> CompiledNode

export type CompileContext = {
	doc: JsonSchema,
	resource: SchemaResource,
	segments: { string },
	state: CompilerState,
	kwSegments: (keyword: string) -> { string },
	kwLocation: (keyword: string) -> string,
	compileSchema: CompileSchemaFn,
}

export type SubschemaKind = "single" | "map" | "array"

export type SubschemaLayout = {
	single: { string },
	map: { string },
	array: { string },
}

export type KeywordFamily = {
	keywords: { string },
	subschemas: { [string]: SubschemaKind }?,
	compile: (ctx: CompileContext) -> CheckFn?,
}

local function schemaError(location: string, detail: string): never
	error("Schema error at " .. location .. ": " .. detail, 0)
end

local function sortedKeys(tbl: { [string]: any }): { string }
	local keys: { string } = {}
	for key in pairs(tbl) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function appendPath(path: { PathSegment }, segment: PathSegment): { PathSegment }
	local nextPath: { PathSegment } = {}
	for idx, existing in ipairs(path) do
		nextPath[idx] = existing
	end
	table.insert(nextPath, segment)
	return nextPath
end

local function appendIssues(target: { Issue }, items: { Issue }): ()
	for _, item in ipairs(items) do
		table.insert(target, item)
	end
end

local function formatCount(count: number, singular: string, plural: string): string
	if count == 1 then
		return "1 " .. singular
	end
	return tostring(count) .. " " .. plural
end

local function runNode(
	node: CompiledNode,
	input: unknown,
	path: { PathSegment },
	activeDepth: ActiveDepth
): { Issue }
	local validator = node.validate
	if validator == nil then
		return {}
	end
	return validator(input, path, activeDepth)
end

local function compileSubschemaArray(
	rawList: unknown,
	keyword: string,
	ctx: CompileContext
): { CompiledNode }
	local kwLoc = ctx.kwLocation(keyword)
	local count = value.inspectArray(rawList)
	if count == nil or count == 0 then
		error(
			"Schema error at "
				.. kwLoc
				.. ": "
				.. keyword
				.. " must be a non-empty array of schemas",
			0
		)
	end

	local kwSegs = ctx.kwSegments(keyword)
	local arr = rawList :: { [number]: unknown }
	local nodes: { CompiledNode } = {}
	for idx = 1, count do
		local itemSegments = pointer.appendSegment(kwSegs, tostring(idx - 1))
		nodes[idx] = ctx.compileSchema(arr[idx], ctx.resource, itemSegments, ctx.state)
	end
	return nodes
end

local function compileNonNegativeInt(
	raw: unknown,
	keyword: string,
	ctx: CompileContext
): (number?, string)
	if raw == nil then
		return nil, ""
	end
	local loc = ctx.kwLocation(keyword)
	if not value.isNonNegativeInteger(raw) then
		schemaError(loc, keyword .. " must be a non-negative integer")
	end
	return raw :: number, loc
end

local function compileBoolOrSchema(
	raw: unknown,
	keyword: string,
	ctx: CompileContext
): (boolean?, CompiledNode?, string)
	if raw == nil then
		return nil, nil, ""
	end
	local loc = ctx.kwLocation(keyword)
	if type(raw) == "boolean" then
		return raw, nil, loc
	elseif value.isPlainObject(raw) then
		return nil, ctx.compileSchema(raw, ctx.resource, ctx.kwSegments(keyword), ctx.state), loc
	end
	error("Schema error at " .. loc .. ": " .. keyword .. " must be a boolean or an object", 0)
end

return {
	schemaError = schemaError,
	sortedKeys = sortedKeys,
	appendPath = appendPath,
	appendIssues = appendIssues,
	formatCount = formatCount,
	runNode = runNode,
	compileSubschemaArray = compileSubschemaArray,
	compileNonNegativeInt = compileNonNegativeInt,
	compileBoolOrSchema = compileBoolOrSchema,
}
