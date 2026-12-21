--!strict

local LUAU_KEYWORDS: { [string]: boolean } = {
	["and"] = true,
	["break"] = true,
	["do"] = true,
	["else"] = true,
	["elseif"] = true,
	["end"] = true,
	["false"] = true,
	["for"] = true,
	["function"] = true,
	["if"] = true,
	["in"] = true,
	["local"] = true,
	["nil"] = true,
	["not"] = true,
	["or"] = true,
	["repeat"] = true,
	["return"] = true,
	["then"] = true,
	["true"] = true,
	["until"] = true,
	["while"] = true,
}

local BUILTIN_TYPE_NAMES: { [string]: boolean } = {
	any = true,
	boolean = true,
	buffer = true,
	never = true,
	["nil"] = true,
	number = true,
	string = true,
	thread = true,
	unknown = true,
	userdata = true,
}

local function isValidIdentifier(name: string): boolean
	if #name == 0 then
		return false
	end
	if LUAU_KEYWORDS[name] then
		return false
	end
	return string.match(name, "^[A-Za-z_][A-Za-z0-9_]*$") ~= nil
end

local function isValidTypeName(name: string): boolean
	if not isValidIdentifier(name) then
		return false
	end
	if BUILTIN_TYPE_NAMES[name] then
		return false
	end
	return true
end

local function escapeStringBody(text: string, quote: string): string
	local out: { string } = {}
	for idx = 1, #text do
		local byte = string.byte(text, idx)
		local ch = string.sub(text, idx, idx)
		if ch == "\\" then
			table.insert(out, "\\\\")
		elseif ch == quote then
			table.insert(out, "\\" .. quote)
		elseif byte == 7 then
			table.insert(out, "\\a")
		elseif byte == 8 then
			table.insert(out, "\\b")
		elseif byte == 12 then
			table.insert(out, "\\f")
		elseif byte == 10 then
			table.insert(out, "\\n")
		elseif byte == 13 then
			table.insert(out, "\\r")
		elseif byte == 9 then
			table.insert(out, "\\t")
		elseif byte == 11 then
			table.insert(out, "\\v")
		elseif byte < 32 or byte == 127 then
			table.insert(out, string.format("\\x%02x", byte))
		else
			table.insert(out, ch)
		end
	end
	return table.concat(out)
end

-- Matches StyLua's AutoPreferDouble quoting rule so generated modules stay format-clean.
local function formatStringLiteral(text: string): string
	local hasDouble = string.find(text, '"', 1, true) ~= nil
	local hasSingle = string.find(text, "'", 1, true) ~= nil
	local quote = if hasDouble and not hasSingle then "'" else '"'
	return quote .. escapeStringBody(text, quote) .. quote
end

local function formatPropertyKey(name: string): string
	if isValidIdentifier(name) then
		return name
	end
	return "[" .. formatStringLiteral(name) .. "]"
end

local function sanitizeDefName(rawName: string, usedNames: { [string]: boolean }): string
	local cleaned = string.gsub(rawName, "[^A-Za-z0-9_]", "_")
	if #cleaned == 0 or string.match(cleaned, "^[0-9]") ~= nil then
		cleaned = "_" .. cleaned
	end
	if not isValidTypeName(cleaned) then
		cleaned = cleaned .. "_"
	end
	if not usedNames[cleaned] then
		usedNames[cleaned] = true
		return cleaned
	end

	local suffix = 2
	while true do
		local candidate = cleaned .. "_" .. tostring(suffix)
		if not usedNames[candidate] then
			usedNames[candidate] = true
			return candidate
		end
		suffix += 1
	end
end

return {
	isValidIdentifier = isValidIdentifier,
	isValidTypeName = isValidTypeName,
	formatStringLiteral = formatStringLiteral,
	formatPropertyKey = formatPropertyKey,
	sanitizeDefName = sanitizeDefName,
}
