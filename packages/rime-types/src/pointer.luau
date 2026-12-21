--!strict

local function escapeToken(token: string): string
	local escapedTilde = string.gsub(token, "~", "~0")
	local escapedSlash = string.gsub(escapedTilde, "/", "~1")
	return escapedSlash
end

local function formatPath(segments: { string }): string
	if #segments == 0 then
		return "#"
	end
	local parts: { string } = {}
	for idx, segment in ipairs(segments) do
		parts[idx] = escapeToken(segment)
	end
	return "#/" .. table.concat(parts, "/")
end

local function appendSegment(segments: { string }, segment: string): { string }
	local nextSegments: { string } = {}
	for idx, existing in ipairs(segments) do
		nextSegments[idx] = existing
	end
	table.insert(nextSegments, segment)
	return nextSegments
end

local function percentDecode(encoded: string): (boolean, string)
	local out: { string } = {}
	local len = #encoded
	local idx = 1

	while idx <= len do
		local ch = string.sub(encoded, idx, idx)
		if ch == "%" then
			local hex = string.sub(encoded, idx + 1, idx + 2)
			if #hex ~= 2 or string.match(hex, "^%x%x$") == nil then
				return false, ""
			end
			local code = tonumber(hex, 16)
			if code == nil then
				return false, ""
			end
			table.insert(out, string.char(code))
			idx += 3
		else
			table.insert(out, ch)
			idx += 1
		end
	end

	return true, table.concat(out)
end

local function unescapeToken(token: string): (boolean, string)
	local out: { string } = {}
	local len = #token
	local idx = 1

	while idx <= len do
		local ch = string.sub(token, idx, idx)
		if ch == "~" then
			local nextCh = string.sub(token, idx + 1, idx + 1)
			if nextCh == "0" then
				table.insert(out, "~")
				idx += 2
			elseif nextCh == "1" then
				table.insert(out, "/")
				idx += 2
			else
				return false, ""
			end
		else
			table.insert(out, ch)
			idx += 1
		end
	end

	return true, table.concat(out)
end

export type ParsedLocalRef =
	{ kind: "root" }
	| { kind: "def", name: string }
	| { kind: "pointer", segments: { string } }
	| { kind: "non_local" }

local function parseLocalRef(refStr: string): ParsedLocalRef
	if refStr == "#" then
		return { kind = "root" }
	end
	if string.sub(refStr, 1, 2) ~= "#/" then
		return { kind = "non_local" }
	end

	local rest = string.sub(refStr, 3)
	local segments: { string } = {}
	local pos = 1
	local len = #rest

	while true do
		local nextSlash = string.find(rest, "/", pos, true)
		local rawToken = if nextSlash ~= nil
			then string.sub(rest, pos, nextSlash - 1)
			else string.sub(rest, pos, len)

		local decodedOk, decoded = percentDecode(rawToken)
		if not decodedOk then
			return { kind = "non_local" }
		end
		local unescapedOk, token = unescapeToken(decoded)
		if not unescapedOk then
			return { kind = "non_local" }
		end

		table.insert(segments, token)
		if nextSlash == nil then
			break
		end
		pos = nextSlash + 1
	end

	if #segments == 2 and segments[1] == "$defs" then
		return { kind = "def", name = segments[2] }
	end
	return { kind = "pointer", segments = segments }
end

local function resolveSegments(root: unknown, segments: { string }): (boolean, unknown)
	local current: unknown = root
	for _, token in ipairs(segments) do
		if type(current) ~= "table" then
			return false, nil
		end
		local tbl = current :: { [any]: any }
		local nextVal: unknown = tbl[token]
		if
			nextVal == nil
			and (string.match(token, "^0$") ~= nil or string.match(token, "^[1-9]%d*$") ~= nil)
		then
			local zeroBased = tonumber(token)
			if zeroBased ~= nil then
				nextVal = tbl[zeroBased + 1]
			end
		end
		if nextVal == nil then
			return false, nil
		end
		current = nextVal
	end
	return true, current
end

return {
	formatPath = formatPath,
	appendSegment = appendSegment,
	parseLocalRef = parseLocalRef,
	resolveSegments = resolveSegments,
}
