--!strict

local types = require("./types")

type ExportedDef = types.ExportedDef
type PrimitiveKind = types.PrimitiveKind
type PropertyEntry = types.PropertyEntry
type TypeNode = types.TypeNode

local function primitive(name: PrimitiveKind): TypeNode
	return { kind = "primitive", name = name }
end

local function stringLiteral(value: string): TypeNode
	return { kind = "string_literal", value = value }
end

local function booleanLiteral(value: boolean): TypeNode
	return { kind = "boolean_literal", value = value }
end

local function ref(name: string): TypeNode
	return { kind = "ref", name = name }
end

local function array(element: TypeNode): TypeNode
	return { kind = "array", element = element }
end

local function tableType(properties: { PropertyEntry }, indexer: TypeNode?): TypeNode
	return {
		kind = "table",
		properties = properties,
		indexer = indexer,
	}
end

local function nodeEquals(a: TypeNode, b: TypeNode): boolean
	if a.kind ~= b.kind then
		return false
	end
	if a.kind == "primitive" and b.kind == "primitive" then
		return a.name == b.name
	elseif a.kind == "string_literal" and b.kind == "string_literal" then
		return a.value == b.value
	elseif a.kind == "boolean_literal" and b.kind == "boolean_literal" then
		return a.value == b.value
	elseif a.kind == "ref" and b.kind == "ref" then
		return a.name == b.name
	elseif a.kind == "array" and b.kind == "array" then
		return nodeEquals(a.element, b.element)
	elseif a.kind == "table" and b.kind == "table" then
		if #a.properties ~= #b.properties then
			return false
		end
		if (a.indexer == nil) ~= (b.indexer == nil) then
			return false
		end
		if a.indexer ~= nil and b.indexer ~= nil and not nodeEquals(a.indexer, b.indexer) then
			return false
		end
		for idx = 1, #a.properties do
			local propA = a.properties[idx]
			local propB = b.properties[idx]
			if
				propA.name ~= propB.name
				or propA.optional ~= propB.optional
				or not nodeEquals(propA.value, propB.value)
			then
				return false
			end
		end
		return true
	elseif
		(a.kind == "union" and b.kind == "union")
		or (a.kind == "intersection" and b.kind == "intersection")
	then
		if #a.members ~= #b.members then
			return false
		end
		for idx = 1, #a.members do
			if not nodeEquals(a.members[idx], b.members[idx]) then
				return false
			end
		end
		return true
	end
	return false
end

local function appendUnique(list: { TypeNode }, item: TypeNode): ()
	for _, existing in ipairs(list) do
		if nodeEquals(existing, item) then
			return
		end
	end
	table.insert(list, item)
end

local function makeUnion(rawMembers: { TypeNode }): TypeNode
	local members: { TypeNode } = {}
	for _, member in ipairs(rawMembers) do
		if member.kind == "union" then
			for _, inner in ipairs(member.members) do
				if not (inner.kind == "primitive" and inner.name == "never") then
					appendUnique(members, inner)
				end
			end
		elseif not (member.kind == "primitive" and member.name == "never") then
			appendUnique(members, member)
		end
	end

	if #members == 0 then
		return primitive("never")
	end
	if #members == 1 then
		return members[1]
	end
	return { kind = "union", members = members }
end

local function makeIntersection(rawMembers: { TypeNode }): TypeNode
	local members: { TypeNode } = {}
	for _, member in ipairs(rawMembers) do
		if member.kind == "intersection" then
			for _, inner in ipairs(member.members) do
				if inner.kind == "primitive" and inner.name == "never" then
					return primitive("never")
				end
				if not (inner.kind == "primitive" and inner.name == "unknown") then
					appendUnique(members, inner)
				end
			end
		elseif member.kind == "primitive" and member.name == "never" then
			return primitive("never")
		elseif not (member.kind == "primitive" and member.name == "unknown") then
			appendUnique(members, member)
		end
	end

	if #members == 0 then
		return primitive("unknown")
	end
	if #members == 1 then
		return members[1]
	end
	return { kind = "intersection", members = members }
end

local function containsNil(node: TypeNode): boolean
	if node.kind == "primitive" then
		return node.name == "nil" or node.name == "unknown"
	end
	if node.kind == "union" then
		for _, member in ipairs(node.members) do
			if containsNil(member) then
				return true
			end
		end
	end
	return false
end

-- Breaks direct alias cycles (e.g. `export type A = A`) that Luau rejects,
-- while leaving guarded recursive table/array types intact.
local function breakDirectAliasCycles(
	rootName: string,
	rootNode: TypeNode,
	defs: { ExportedDef }
): TypeNode
	local byName: { [string]: TypeNode } = {
		[rootName] = rootNode,
	}
	for _, def in ipairs(defs) do
		byName[def.name] = def.node
	end

	local function isDirectCycle(startName: string): boolean
		local seen: { [string]: boolean } = { [startName] = true }
		local current = byName[startName]
		while current ~= nil and current.kind == "ref" do
			if seen[current.name] then
				return true
			end
			seen[current.name] = true
			current = byName[current.name]
		end
		return false
	end

	for _, def in ipairs(defs) do
		if isDirectCycle(def.name) then
			def.node = primitive("unknown")
			byName[def.name] = def.node
		end
	end

	if isDirectCycle(rootName) then
		return primitive("unknown")
	end
	return rootNode
end

return {
	primitive = primitive,
	stringLiteral = stringLiteral,
	booleanLiteral = booleanLiteral,
	ref = ref,
	array = array,
	tableType = tableType,
	nodeEquals = nodeEquals,
	makeUnion = makeUnion,
	makeIntersection = makeIntersection,
	containsNil = containsNil,
	breakDirectAliasCycles = breakDirectAliasCycles,
}
