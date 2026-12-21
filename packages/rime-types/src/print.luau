--!strict

local identifier = require("./identifier")
local ir = require("./ir")
local types = require("./types")

type ExportedDef = types.ExportedDef
type TypeNode = types.TypeNode
type PrintFn = (node: TypeNode, depth: number, linePrefixWidth: number) -> string

local COLUMN_WIDTH = 100
local TAB_WIDTH = 4

local function visualWidth(text: string): number
	local width = 0
	for idx = 1, #text do
		if string.sub(text, idx, idx) == "\t" then
			width += TAB_WIDTH
		else
			width += 1
		end
	end
	return width
end

local function hasNewline(text: string): boolean
	return string.find(text, "\n", 1, true) ~= nil
end

local function fitsColumnWidth(text: string, firstLinePrefixWidth: number): boolean
	local pos = 1
	local isFirst = true
	while true do
		local nl = string.find(text, "\n", pos, true)
		local line = if nl ~= nil then string.sub(text, pos, nl - 1) else string.sub(text, pos)
		local width = visualWidth(line) + if isFirst then firstLinePrefixWidth else 0
		if width > COLUMN_WIDTH then
			return false
		end
		if nl == nil then
			return true
		end
		pos = nl + 1
		isFirst = false
	end
end

local function printMember(
	member: TypeNode,
	parentKind: "union" | "intersection",
	depth: number,
	linePrefixWidth: number,
	printChild: PrintFn
): string
	local needsParens = (parentKind == "union" and member.kind == "intersection")
		or (parentKind == "intersection" and member.kind == "union")
	local rendered = printChild(member, depth, linePrefixWidth)
	if needsParens then
		return "(" .. rendered .. ")"
	end
	return rendered
end

local function printCombinator(
	kind: "union" | "intersection",
	members: { TypeNode },
	depth: number,
	linePrefixWidth: number,
	printChild: PrintFn
): string
	local sep = if kind == "union" then " | " else " & "
	local leadOp = if kind == "union" then "| " else "& "

	local inlineParts: { string } = {}
	for idx, member in ipairs(members) do
		inlineParts[idx] = printMember(member, kind, depth, linePrefixWidth, printChild)
	end

	local inline = table.concat(inlineParts, sep)
	if fitsColumnWidth(inline, linePrefixWidth) then
		return inline
	end

	local childIndent = string.rep("\t", depth + 1)
	local lines: { string } = {}
	for idx, member in ipairs(members) do
		local rendered =
			printMember(member, kind, depth + 1, (depth + 1) * TAB_WIDTH + 2, printChild)
		if idx == 1 then
			table.insert(lines, "\n" .. childIndent .. rendered)
		else
			table.insert(lines, childIndent .. leadOp .. rendered)
		end
	end
	return table.concat(lines, "\n")
end

local function printOptionalPropertyValue(
	value: TypeNode,
	depth: number,
	linePrefixWidth: number,
	printChild: PrintFn
): string
	if value.kind == "primitive" and value.name == "never" then
		return "nil"
	end
	if ir.containsNil(value) then
		return printChild(value, depth, linePrefixWidth)
	end

	local rendered = printChild(value, depth, linePrefixWidth)
	if value.kind == "union" or value.kind == "intersection" then
		if hasNewline(rendered) then
			return "(" .. rendered .. "\n" .. string.rep("\t", depth) .. ")?"
		end
		return "(" .. rendered .. ")?"
	end
	return rendered .. "?"
end

local function printTable(
	node: {
		kind: "table",
		properties: { types.PropertyEntry },
		indexer: TypeNode?,
	},
	depth: number,
	linePrefixWidth: number,
	printChild: PrintFn
): string
	local propCount = #node.properties
	local indexer = node.indexer

	if propCount == 0 and indexer == nil then
		return "{}"
	end

	if propCount == 0 and indexer ~= nil then
		local renderedVal = printChild(indexer, depth, linePrefixWidth + 13)
		if not hasNewline(renderedVal) then
			local singleLine = "{ [string]: " .. renderedVal .. " }"
			if linePrefixWidth + visualWidth(singleLine) <= COLUMN_WIDTH then
				return singleLine
			end
		end
	end

	local childIndent = string.rep("\t", depth + 1)
	local closingIndent = string.rep("\t", depth)
	local lines: { string } = { "{" }

	if indexer ~= nil then
		local prefix = childIndent .. "[string]:"
		local renderedVal = printChild(indexer, depth + 1, visualWidth(prefix) + 1)
		local sep = if string.sub(renderedVal, 1, 1) == "\n" then "" else " "
		table.insert(lines, prefix .. sep .. renderedVal .. ",")
	end

	for _, prop in ipairs(node.properties) do
		local prefix = childIndent .. identifier.formatPropertyKey(prop.name) .. ":"
		local renderedVal = if prop.optional
			then printOptionalPropertyValue(
				prop.value,
				depth + 1,
				visualWidth(prefix) + 1,
				printChild
			)
			else printChild(prop.value, depth + 1, visualWidth(prefix) + 1)
		local sep = if string.sub(renderedVal, 1, 1) == "\n" then "" else " "
		table.insert(lines, prefix .. sep .. renderedVal .. ",")
	end

	table.insert(lines, closingIndent .. "}")
	return table.concat(lines, "\n")
end

local function printNode(node: TypeNode, depth: number, linePrefixWidth: number): string
	if node.kind == "primitive" then
		return node.name
	elseif node.kind == "string_literal" then
		return identifier.formatStringLiteral(node.value)
	elseif node.kind == "boolean_literal" then
		return if node.value then "true" else "false"
	elseif node.kind == "ref" then
		return node.name
	elseif node.kind == "array" then
		local renderedElem = printNode(node.element, depth, linePrefixWidth + 4)
		if hasNewline(renderedElem) then
			local closingIndent = string.rep("\t", depth)
			if string.sub(renderedElem, 1, 1) == "\n" then
				return "{" .. renderedElem .. "\n" .. closingIndent .. "}"
			end
			local childIndent = string.rep("\t", depth + 1)
			local indentedElem = printNode(node.element, depth + 1, (depth + 1) * TAB_WIDTH)
			return "{\n" .. childIndent .. indentedElem .. "\n" .. closingIndent .. "}"
		end
		return "{ " .. renderedElem .. " }"
	elseif node.kind == "table" then
		return printTable(node, depth, linePrefixWidth, printNode)
	elseif node.kind == "union" then
		return printCombinator("union", node.members, depth, linePrefixWidth, printNode)
	elseif node.kind == "intersection" then
		return printCombinator("intersection", node.members, depth, linePrefixWidth, printNode)
	end
	return "unknown"
end

local function formatExport(name: string, node: TypeNode): string
	local header = "export type " .. name .. " ="
	local body = printNode(node, 0, #header + 1)
	if string.sub(body, 1, 1) == "\n" then
		return header .. body
	end
	return header .. " " .. body
end

local function printModule(rootName: string, rootNode: TypeNode, defs: { ExportedDef }): string
	local blocks: { string } = { "--!strict" }

	for _, def in ipairs(defs) do
		table.insert(blocks, formatExport(def.name, def.node))
	end

	table.insert(blocks, formatExport(rootName, rootNode))
	table.insert(blocks, "return nil")

	return table.concat(blocks, "\n\n") .. "\n"
end

return {
	printModule = printModule,
}
