--!strict

local MAX_EXACT_INTEGER = 9007199254740992

local ESCAPE_MAP: { [string]: string } = {
	['"'] = '\\"',
	["\\"] = "\\\\",
	["\b"] = "\\b",
	["\f"] = "\\f",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

for code = 0, 31 do
	local ch = string.char(code)
	if ESCAPE_MAP[ch] == nil then
		ESCAPE_MAP[ch] = string.format("\\u%04x", code)
	end
end

local function encodeString(text: string): string
	local escaped = string.gsub(text, '[\0-\31\\"]', ESCAPE_MAP)
	return '"' .. escaped .. '"'
end

local function normalizeExponent(formatted: string): string
	local normalized = string.gsub(formatted, "([eE][+-]?)0+(%d)", "%1%2")
	return normalized
end

local function encodeNumber(num: number): string
	if num ~= num or num == math.huge or num == -math.huge then
		error("Cannot encode non-finite number as JSON", 0)
	end
	if num == 0 then
		return "0"
	end
	if math.floor(num) == num and math.abs(num) <= MAX_EXACT_INTEGER then
		return string.format("%.0f", num)
	end

	local short15 = normalizeExponent(string.format("%.15g", num))
	if tonumber(short15) == num then
		return short15
	end

	local short16 = normalizeExponent(string.format("%.16g", num))
	if tonumber(short16) == num then
		return short16
	end

	return normalizeExponent(string.format("%.17g", num))
end

local function classifyTable(tbl: { [any]: unknown }): ("empty" | "array" | "object", number)
	local count = 0
	local maxIndex = 0
	local hasStringKey = false
	local hasIndexKey = false

	for key in pairs(tbl) do
		local keyType = type(key)
		if
			keyType == "number"
			and (key :: number) >= 1
			and math.floor(key :: number) == key
			and key ~= math.huge
		then
			hasIndexKey = true
			count += 1
			if (key :: number) > maxIndex then
				maxIndex = key :: number
			end
		elseif keyType == "string" then
			hasStringKey = true
			count += 1
		else
			error("Cannot encode table with unsupported key type " .. keyType .. " as JSON", 0)
		end
	end

	if count == 0 then
		return "empty", 0
	end
	if hasIndexKey and hasStringKey then
		error("Cannot encode table with mixed string and array keys as JSON", 0)
	end
	if hasIndexKey then
		if count < maxIndex then
			error("Cannot encode sparse array with holes as JSON", 0)
		end
		return "array", count
	end
	return "object", count
end

local function encodeValue(
	value: unknown,
	depth: number,
	visiting: { [{ [any]: unknown }]: boolean }
): string
	if value == nil then
		return "null"
	end

	local kind = type(value)
	if kind == "boolean" then
		return if value then "true" else "false"
	end
	if kind == "number" then
		return encodeNumber(value :: number)
	end
	if kind == "string" then
		return encodeString(value :: string)
	end
	if kind ~= "table" then
		error("Cannot encode value of type " .. kind .. " as JSON", 0)
	end

	local tbl = value :: { [any]: unknown }
	if visiting[tbl] then
		error("Cannot encode cyclic table as JSON", 0)
	end

	local tableKind, count = classifyTable(tbl)
	if tableKind == "empty" then
		return "{}"
	end

	visiting[tbl] = true

	local childIndent = string.rep("\t", depth + 1)
	local closingIndent = string.rep("\t", depth)

	if tableKind == "array" then
		local items: { string } = {}
		for idx = 1, count do
			items[idx] = childIndent .. encodeValue(tbl[idx], depth + 1, visiting)
		end
		visiting[tbl] = nil
		return "[\n" .. table.concat(items, ",\n") .. "\n" .. closingIndent .. "]"
	end

	local keys: { string } = {}
	for key in pairs(tbl) do
		table.insert(keys, key :: string)
	end
	table.sort(keys)

	local entries: { string } = {}
	for idx, key in ipairs(keys) do
		entries[idx] = childIndent
			.. encodeString(key)
			.. ": "
			.. encodeValue(tbl[key], depth + 1, visiting)
	end

	visiting[tbl] = nil
	return "{\n" .. table.concat(entries, ",\n") .. "\n" .. closingIndent .. "}"
end

local function encode(value: unknown): string
	return encodeValue(value, 0, {}) .. "\n"
end

return {
	encode = encode,
}
