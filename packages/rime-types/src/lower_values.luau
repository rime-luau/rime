--!strict

local ir = require("./ir")
local pointer = require("./pointer")
local types = require("./types")

type JsonSchema = types.JsonSchema
type PropertyEntry = types.PropertyEntry
type TypeNode = types.TypeNode

export type LowerFn = (raw: unknown, segments: { string }) -> TypeNode

local function sortedKeys(tbl: { [string]: unknown }): { string }
	local keys: { string } = {}
	for key in pairs(tbl) do
		if type(key) == "string" then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	return keys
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

local function lowerLiteralValue(value: unknown): TypeNode
	local kind = type(value)
	if kind == "string" then
		return ir.stringLiteral(value :: string)
	elseif kind == "boolean" then
		return ir.booleanLiteral(value :: boolean)
	elseif kind == "number" then
		return ir.primitive("number")
	elseif kind == "nil" then
		return ir.primitive("nil")
	elseif kind == "table" then
		local count = inspectArray(value)
		if count ~= nil then
			if count == 0 then
				return ir.array(ir.primitive("unknown"))
			end
			local arr = value :: { [number]: unknown }
			local items: { TypeNode } = {}
			for idx = 1, count do
				table.insert(items, lowerLiteralValue(arr[idx]))
			end
			return ir.array(ir.makeUnion(items))
		end
		if isPlainObject(value) then
			local tbl = value :: { [string]: unknown }
			local props: { PropertyEntry } = {}
			for _, key in ipairs(sortedKeys(tbl)) do
				table.insert(props, {
					name = key,
					value = lowerLiteralValue(tbl[key]),
					optional = false,
				})
			end
			return ir.tableType(props, nil)
		end
	end
	return ir.primitive("unknown")
end

local function matchesDeclaredType(value: unknown, typeSet: { [string]: boolean }): boolean
	local kind = type(value)
	if kind == "string" then
		return typeSet.string == true
	elseif kind == "boolean" then
		return typeSet.boolean == true
	elseif kind == "number" then
		local num = value :: number
		if typeSet.number then
			return true
		end
		if typeSet.integer and math.floor(num) == num then
			return true
		end
		return false
	elseif kind == "nil" then
		return typeSet.null == true
	elseif kind == "table" then
		if typeSet.array and inspectArray(value) ~= nil then
			return true
		end
		if typeSet.object and isPlainObject(value) then
			return true
		end
		return false
	end
	return false
end

local function extractTypeList(rawType: unknown): { string }?
	if type(rawType) == "string" then
		return { rawType }
	end
	local count = inspectArray(rawType)
	if count ~= nil and count > 0 then
		local arr = rawType :: { [number]: unknown }
		local list: { string } = {}
		for idx = 1, count do
			if type(arr[idx]) == "string" then
				table.insert(list, arr[idx] :: string)
			end
		end
		if #list > 0 then
			return list
		end
	end
	return nil
end

local function lowerObject(
	doc: JsonSchema,
	segments: { string },
	forceOpenIndexer: boolean,
	lowerChild: LowerFn
): TypeNode
	local requiredSet: { [string]: boolean } = {}
	local requiredOrder: { string } = {}
	if doc.required ~= nil then
		local reqCount = inspectArray(doc.required)
		if reqCount ~= nil then
			local reqArr = doc.required :: { [number]: unknown }
			for idx = 1, reqCount do
				local entry = reqArr[idx]
				if type(entry) == "string" and not requiredSet[entry] then
					requiredSet[entry] = true
					table.insert(requiredOrder, entry)
				end
			end
		end
	end

	local hasProperties = doc.properties ~= nil and isPlainObject(doc.properties)
	local propsTbl: { [string]: unknown } = if hasProperties
		then doc.properties :: { [string]: unknown }
		else {}

	local rawAddl = doc.additionalProperties
	local indexer: TypeNode? = nil
	if forceOpenIndexer then
		indexer = ir.primitive("unknown")
	elseif rawAddl == true then
		indexer = ir.primitive("unknown")
	elseif rawAddl == false then
		indexer = nil
	elseif rawAddl ~= nil then
		indexer = lowerChild(rawAddl, pointer.appendSegment(segments, "additionalProperties"))
	elseif not hasProperties and #requiredOrder == 0 then
		indexer = ir.primitive("unknown")
	end

	local keySet: { [string]: boolean } = {}
	for key in pairs(propsTbl) do
		keySet[key] = true
	end
	for _, reqKey in ipairs(requiredOrder) do
		keySet[reqKey] = true
	end

	local allKeys: { string } = {}
	for key in pairs(keySet) do
		table.insert(allKeys, key)
	end
	table.sort(allKeys)

	local propEntries: { PropertyEntry } = {}
	local propSegs = pointer.appendSegment(segments, "properties")
	for _, propName in ipairs(allKeys) do
		local propNode: TypeNode
		if propsTbl[propName] ~= nil then
			propNode = lowerChild(propsTbl[propName], pointer.appendSegment(propSegs, propName))
		elseif rawAddl == false then
			propNode = ir.primitive("never")
		elseif indexer ~= nil then
			propNode = indexer
		else
			propNode = ir.primitive("unknown")
		end

		table.insert(propEntries, {
			name = propName,
			value = propNode,
			optional = not requiredSet[propName],
		})
	end

	return ir.tableType(propEntries, indexer)
end

local function lowerArray(doc: JsonSchema, segments: { string }, lowerChild: LowerFn): TypeNode
	local prefixTypes: { TypeNode } = {}
	local hasPrefix = false
	if doc.prefixItems ~= nil then
		local count = inspectArray(doc.prefixItems)
		if count ~= nil then
			hasPrefix = true
			local arr = doc.prefixItems :: { [number]: unknown }
			local prefixSegs = pointer.appendSegment(segments, "prefixItems")
			for idx = 1, count do
				table.insert(
					prefixTypes,
					lowerChild(arr[idx], pointer.appendSegment(prefixSegs, tostring(idx - 1)))
				)
			end
		end
	end

	local rawItems = doc.items
	if hasPrefix then
		if rawItems == false then
			if #prefixTypes == 0 then
				return ir.array(ir.primitive("never"))
			end
			return ir.array(ir.makeUnion(prefixTypes))
		end
		if rawItems ~= nil then
			table.insert(
				prefixTypes,
				lowerChild(rawItems, pointer.appendSegment(segments, "items"))
			)
		end
		if #prefixTypes == 0 then
			return ir.array(ir.primitive("unknown"))
		end
		return ir.array(ir.makeUnion(prefixTypes))
	end

	if rawItems ~= nil then
		return ir.array(lowerChild(rawItems, pointer.appendSegment(segments, "items")))
	end

	return ir.array(ir.primitive("unknown"))
end

return {
	sortedKeys = sortedKeys,
	isPlainObject = isPlainObject,
	inspectArray = inspectArray,
	lowerLiteralValue = lowerLiteralValue,
	matchesDeclaredType = matchesDeclaredType,
	extractTypeList = extractTypeList,
	lowerObject = lowerObject,
	lowerArray = lowerArray,
}
