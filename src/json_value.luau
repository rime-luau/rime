--!strict

local function isFiniteNumber(value: unknown): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isNonNegativeInteger(value: unknown): boolean
	return isFiniteNumber(value) and (value :: number) >= 0 and math.floor(value :: number) == value
end

local function isPlainObject(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for key in pairs(value :: { [any]: any }) do
		if type(key) ~= "string" then
			return false
		end
	end
	return true
end

local function inspectArray(value: unknown): (number?, string?)
	if type(value) ~= "table" then
		return nil, "must be an array"
	end

	local count = 0
	local maxIndex = 0
	local hasNonIndexKey = false

	for key in pairs(value :: { [any]: any }) do
		if type(key) == "number" and key >= 1 and math.floor(key) == key and key ~= math.huge then
			count += 1
			if key > maxIndex then
				maxIndex = key
			end
		else
			hasNonIndexKey = true
		end
	end

	if hasNonIndexKey then
		return nil, "must be an array"
	end
	if count < maxIndex then
		return nil, "must be a contiguous array without holes"
	end
	return count, nil
end

local function isJsonValueInner(value: unknown, visiting: { [{ [any]: any }]: boolean }): boolean
	local kind = type(value)
	if kind == "string" or kind == "boolean" or kind == "nil" then
		return true
	end
	if kind == "number" then
		return isFiniteNumber(value)
	end
	if kind ~= "table" then
		return false
	end

	local tbl = value :: { [any]: any }
	if visiting[tbl] then
		return false
	end
	visiting[tbl] = true

	local valid = true
	if isPlainObject(tbl) then
		for _, entry in pairs(tbl) do
			if not isJsonValueInner(entry, visiting) then
				valid = false
				break
			end
		end
	else
		local count = inspectArray(tbl)
		if count == nil then
			valid = false
		else
			for idx = 1, count do
				if not isJsonValueInner(tbl[idx], visiting) then
					valid = false
					break
				end
			end
		end
	end

	visiting[tbl] = nil
	return valid
end

local function isJsonValue(value: unknown): boolean
	return isJsonValueInner(value, {})
end

local function decimalPlaces(num: number): number
	local formatted = string.format("%.15g", math.abs(num))
	local mantissa, expStr = string.match(formatted, "^([^eE]+)[eE]([+-]?%d+)$")
	local exp = if expStr ~= nil then (tonumber(expStr) or 0) else 0
	local base = mantissa or formatted
	local frac = string.match(base, "%.(%d+)$")
	local fracLen = if frac ~= nil then #frac else 0
	return math.max(0, fracLen - exp)
end

local function isMultipleOf(value: number, step: number): boolean
	if value == 0 then
		return true
	end

	local places = math.max(decimalPlaces(value), decimalPlaces(step))
	if places == 0 then
		return (value % step) == 0
	end

	local factor = 10 ^ places
	local scaledValue = math.floor(math.abs(value) * factor + 0.5)
	local scaledStep = math.floor(step * factor + 0.5)
	if scaledStep > 0 and scaledValue <= 9007199254740991 and scaledStep <= 9007199254740991 then
		return (scaledValue % scaledStep) == 0
	end

	local quotient = value / step
	return math.abs(quotient - math.floor(quotient + 0.5)) <= 1e-9
end

local function jsonEqualInner(
	a: unknown,
	b: unknown,
	activeA: { [{ [any]: any }]: { [any]: any } }
): boolean
	local typeA = type(a)
	if typeA ~= type(b) then
		return false
	end
	if typeA == "number" then
		return isFiniteNumber(a) and isFiniteNumber(b) and a == b
	end
	if typeA ~= "table" then
		return a == b
	end

	local tblA = a :: { [any]: any }
	local tblB = b :: { [any]: any }
	if tblA == tblB then
		return true
	end
	if activeA[tblA] == tblB then
		return true
	end
	activeA[tblA] = tblB

	local equal = true
	for key, valA in pairs(tblA) do
		local valB = tblB[key]
		if valB == nil or not jsonEqualInner(valA, valB, activeA) then
			equal = false
			break
		end
	end

	if equal then
		for key in pairs(tblB) do
			if tblA[key] == nil then
				equal = false
				break
			end
		end
	end

	activeA[tblA] = nil
	return equal
end

local function jsonEqual(a: unknown, b: unknown): boolean
	return jsonEqualInner(a, b, {})
end

local function formatValue(value: unknown): string
	local kind = type(value)
	if kind == "string" then
		return string.format("%q", value :: string)
	elseif value == nil then
		return "null"
	elseif kind == "boolean" or kind == "number" then
		return tostring(value)
	elseif kind == "table" then
		local count = inspectArray(value)
		if count ~= nil then
			local parts: { string } = {}
			local tbl = value :: { [number]: unknown }
			for idx = 1, count do
				parts[idx] = formatValue(tbl[idx])
			end
			return "[" .. table.concat(parts, ", ") .. "]"
		end
		if isPlainObject(value) then
			local tbl = value :: { [string]: unknown }
			local keys: { string } = {}
			for key in pairs(tbl) do
				table.insert(keys, key)
			end
			table.sort(keys)
			local parts: { string } = {}
			for idx, key in ipairs(keys) do
				parts[idx] = string.format("%q", key) .. ": " .. formatValue(tbl[key])
			end
			return "{" .. table.concat(parts, ", ") .. "}"
		end
	end
	return tostring(value)
end

return {
	isFiniteNumber = isFiniteNumber,
	isNonNegativeInteger = isNonNegativeInteger,
	isPlainObject = isPlainObject,
	inspectArray = inspectArray,
	isJsonValue = isJsonValue,
	isMultipleOf = isMultipleOf,
	jsonEqual = jsonEqual,
	formatValue = formatValue,
}
