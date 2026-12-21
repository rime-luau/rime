--!strict

local identifier = require("./identifier")
local ir = require("./ir")
local lowerValues = require("./lower_values")
local pointer = require("./pointer")
local types = require("./types")

type ExportedDef = types.ExportedDef
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument
type TypeNode = types.TypeNode
type WidenedEntry = types.WidenedEntry

type LowerState = {
	rootDoc: JsonSchemaDocument,
	rootName: string,
	defsMap: { [string]: unknown },
	defExportNames: { [string]: string },
	referencedDefs: { [string]: boolean },
	pendingDefs: { string },
	widened: { WidenedEntry },
	inlineStack: { [string]: boolean },
}

local function recordWidened(state: LowerState, segments: { string }, keyword: string): ()
	table.insert(state.widened, {
		path = pointer.formatPath(pointer.appendSegment(segments, keyword)),
		keyword = keyword,
	})
end

local function lowerRef(
	state: LowerState,
	refStr: string,
	segments: { string },
	lowerChild: lowerValues.LowerFn
): TypeNode
	local parsed = pointer.parseLocalRef(refStr)
	if parsed.kind == "root" then
		return ir.ref(state.rootName)
	elseif parsed.kind == "def" then
		local defName = parsed.name
		if state.defsMap[defName] ~= nil then
			if not state.referencedDefs[defName] then
				state.referencedDefs[defName] = true
				table.insert(state.pendingDefs, defName)
			end
			return ir.ref(state.defExportNames[defName])
		end
		recordWidened(state, segments, "$ref")
		return ir.primitive("unknown")
	elseif parsed.kind == "pointer" then
		local targetPath = pointer.formatPath(parsed.segments)
		if state.inlineStack[targetPath] then
			recordWidened(state, segments, "$ref")
			return ir.primitive("unknown")
		end
		local ok, target = pointer.resolveSegments(state.rootDoc, parsed.segments)
		if ok and (type(target) == "boolean" or lowerValues.isPlainObject(target)) then
			state.inlineStack[targetPath] = true
			local lowered = lowerChild(target, parsed.segments)
			state.inlineStack[targetPath] = nil
			return lowered
		end
		recordWidened(state, segments, "$ref")
		return ir.primitive("unknown")
	end

	recordWidened(state, segments, "$ref")
	return ir.primitive("unknown")
end

local function lowerCombinatorArray(
	rawArray: unknown,
	keyword: string,
	segments: { string },
	lowerChild: lowerValues.LowerFn
): { TypeNode }?
	local count = lowerValues.inspectArray(rawArray)
	if count == nil then
		return nil
	end
	local arr = rawArray :: { [number]: unknown }
	local kwSegs = pointer.appendSegment(segments, keyword)
	local out: { TypeNode } = {}
	for idx = 1, count do
		table.insert(out, lowerChild(arr[idx], pointer.appendSegment(kwSegs, tostring(idx - 1))))
	end
	return out
end

local function makeLowerSchema(state: LowerState): lowerValues.LowerFn
	local function lowerSchema(raw: unknown, segments: { string }): TypeNode
		if type(raw) == "boolean" then
			return if raw then ir.primitive("unknown") else ir.primitive("never")
		end
		if not lowerValues.isPlainObject(raw) then
			return ir.primitive("unknown")
		end

		local doc = raw :: JsonSchema
		local conjuncts: { TypeNode } = {}

		if doc["$ref"] ~= nil then
			if type(doc["$ref"]) == "string" then
				table.insert(
					conjuncts,
					lowerRef(state, doc["$ref"] :: string, segments, lowerSchema)
				)
			else
				recordWidened(state, segments, "$ref")
				table.insert(conjuncts, ir.primitive("unknown"))
			end
		end

		local hasPatternProps = doc.patternProperties ~= nil
		local hasDependentSchemas = doc.dependentSchemas ~= nil
		local hasNot = doc["not"] ~= nil
		local hasIf = doc["if"] ~= nil

		if hasPatternProps then
			recordWidened(state, segments, "patternProperties")
		end
		if hasDependentSchemas then
			recordWidened(state, segments, "dependentSchemas")
		end
		if hasNot then
			recordWidened(state, segments, "not")
		end
		if hasIf then
			recordWidened(state, segments, "if")
		end

		local typeList = lowerValues.extractTypeList(doc.type)
		local typeSet: { [string]: boolean }? = nil
		if typeList ~= nil then
			local set: { [string]: boolean } = {}
			for _, typeName in ipairs(typeList) do
				set[typeName] = true
			end
			typeSet = set
		end

		local hasObjectStructure = doc.properties ~= nil
			or doc.required ~= nil
			or doc.additionalProperties ~= nil
		local hasArrayStructure = doc.items ~= nil or doc.prefixItems ~= nil
		local forceOpenObject = hasPatternProps or hasDependentSchemas or hasIf

		local hasConst = doc.const ~= nil
		local hasEnum = doc.enum ~= nil

		if hasConst then
			if typeSet == nil or lowerValues.matchesDeclaredType(doc.const, typeSet) then
				table.insert(conjuncts, lowerValues.lowerLiteralValue(doc.const))
			else
				table.insert(conjuncts, ir.primitive("never"))
			end
		end

		if hasEnum then
			local count = lowerValues.inspectArray(doc.enum)
			if count ~= nil then
				local arr = doc.enum :: { [number]: unknown }
				local enumMembers: { TypeNode } = {}
				for idx = 1, count do
					local entry = arr[idx]
					if typeSet == nil or lowerValues.matchesDeclaredType(entry, typeSet) then
						table.insert(enumMembers, lowerValues.lowerLiteralValue(entry))
					end
				end
				table.insert(conjuncts, ir.makeUnion(enumMembers))
			end
		end

		if typeList ~= nil and not hasConst and not hasEnum then
			local branches: { TypeNode } = {}
			for _, typeName in ipairs(typeList) do
				if typeName == "string" then
					table.insert(branches, ir.primitive("string"))
				elseif typeName == "number" or typeName == "integer" then
					table.insert(branches, ir.primitive("number"))
				elseif typeName == "boolean" then
					table.insert(branches, ir.primitive("boolean"))
				elseif typeName == "null" then
					table.insert(branches, ir.primitive("nil"))
				elseif typeName == "object" then
					table.insert(
						branches,
						lowerValues.lowerObject(doc, segments, forceOpenObject, lowerSchema)
					)
				elseif typeName == "array" then
					table.insert(branches, lowerValues.lowerArray(doc, segments, lowerSchema))
				end
			end
			if #branches > 0 then
				table.insert(conjuncts, ir.makeUnion(branches))
			end
		elseif typeList == nil then
			if hasObjectStructure then
				table.insert(
					conjuncts,
					lowerValues.lowerObject(doc, segments, forceOpenObject, lowerSchema)
				)
			end
			if hasArrayStructure then
				table.insert(conjuncts, lowerValues.lowerArray(doc, segments, lowerSchema))
			end
		end

		if doc.anyOf ~= nil then
			local branches = lowerCombinatorArray(doc.anyOf, "anyOf", segments, lowerSchema)
			if branches ~= nil then
				table.insert(conjuncts, ir.makeUnion(branches))
			end
		end

		if doc.oneOf ~= nil then
			local branches = lowerCombinatorArray(doc.oneOf, "oneOf", segments, lowerSchema)
			if branches ~= nil then
				table.insert(conjuncts, ir.makeUnion(branches))
			end
		end

		if doc.allOf ~= nil then
			local parts = lowerCombinatorArray(doc.allOf, "allOf", segments, lowerSchema)
			if parts ~= nil then
				table.insert(conjuncts, ir.makeIntersection(parts))
			end
		end

		if #conjuncts == 0 then
			return ir.primitive("unknown")
		end
		return ir.makeIntersection(conjuncts)
	end

	return lowerSchema
end

local function lowerDocument(
	document: JsonSchemaDocument,
	rootName: string
): (TypeNode, { ExportedDef }, { WidenedEntry })
	local defsMap: { [string]: unknown } = {}
	local defExportNames: { [string]: string } = {}
	local usedNames: { [string]: boolean } = { [rootName] = true }

	if type(document) == "table" then
		local rawDefs = (document :: JsonSchema)["$defs"]
		if rawDefs ~= nil and lowerValues.isPlainObject(rawDefs) then
			local defsTbl = rawDefs :: { [string]: unknown }
			for _, rawDefName in ipairs(lowerValues.sortedKeys(defsTbl)) do
				defsMap[rawDefName] = defsTbl[rawDefName]
				defExportNames[rawDefName] = identifier.sanitizeDefName(rawDefName, usedNames)
			end
		end
	end

	local state: LowerState = {
		rootDoc = document,
		rootName = rootName,
		defsMap = defsMap,
		defExportNames = defExportNames,
		referencedDefs = {},
		pendingDefs = {},
		widened = {},
		inlineStack = {},
	}

	local lowerSchema = makeLowerSchema(state)
	local rootNode = lowerSchema(document, {})

	local loweredDefs: { ExportedDef } = {}
	local processedDefs: { [string]: boolean } = {}
	while #state.pendingDefs > 0 do
		table.sort(state.pendingDefs)
		local defName = table.remove(state.pendingDefs, 1) :: string
		if not processedDefs[defName] then
			processedDefs[defName] = true
			local defNode = lowerSchema(defsMap[defName], { "$defs", defName })
			table.insert(loweredDefs, {
				name = defExportNames[defName],
				node = defNode,
			})
		end
	end

	table.sort(loweredDefs, function(a: ExportedDef, b: ExportedDef): boolean
		return a.name < b.name
	end)

	table.sort(state.widened, function(a: WidenedEntry, b: WidenedEntry): boolean
		if a.path ~= b.path then
			return a.path < b.path
		end
		return a.keyword < b.keyword
	end)

	rootNode = ir.breakDirectAliasCycles(rootName, rootNode, loweredDefs)

	return rootNode, loweredDefs, state.widened
end

return {
	lowerDocument = lowerDocument,
	isPlainObject = lowerValues.isPlainObject,
}
