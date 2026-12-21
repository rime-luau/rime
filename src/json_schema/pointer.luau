--!strict

local issue = require("../issue")

local function formatLocation(baseUri: string, isRoot: boolean, segments: { string }): string
	local pointer = issue.makeSchemaPath(segments)
	if isRoot or baseUri == "" then
		return pointer
	end
	return baseUri .. pointer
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

local function resolvePointer(
	root: unknown,
	fragment: string?
): (boolean, unknown, { string }, string?)
	if fragment == nil or fragment == "" then
		return true, root, {}, nil
	end

	if string.sub(fragment, 1, 1) ~= "/" then
		return false, nil, {}, "fragment must be a JSON Pointer starting with '/'"
	end

	local current: unknown = root
	local segments: { string } = {}
	local rest = string.sub(fragment, 2)
	local pos = 1
	local len = #rest

	while true do
		local nextSlash = string.find(rest, "/", pos, true)
		local rawToken: string
		if nextSlash ~= nil then
			rawToken = string.sub(rest, pos, nextSlash - 1)
		else
			rawToken = string.sub(rest, pos, len)
		end

		local decodedOk, decoded = percentDecode(rawToken)
		if not decodedOk then
			return false, nil, {}, "invalid percent-encoding in JSON Pointer"
		end

		local unescapedOk, token = unescapeToken(decoded)
		if not unescapedOk then
			return false, nil, {}, "invalid escape sequence in JSON Pointer"
		end

		if type(current) ~= "table" then
			return false, nil, {}, "cannot traverse non-table at pointer token " .. token
		end

		local tbl = current :: { [any]: any }
		local nextVal: unknown = tbl[token]
		if
			nextVal == nil and string.match(token, "^0$") ~= nil
			or (nextVal == nil and string.match(token, "^[1-9]%d*$") ~= nil)
		then
			local zeroBased = tonumber(token)
			if zeroBased ~= nil then
				nextVal = tbl[zeroBased + 1]
			end
		end

		if nextVal == nil then
			return false, nil, {}, "target does not exist"
		end

		table.insert(segments, token)
		current = nextVal

		if nextSlash == nil then
			break
		end
		pos = nextSlash + 1
	end

	return true, current, segments, nil
end

return {
	formatLocation = formatLocation,
	appendSegment = appendSegment,
	resolvePointer = resolvePointer,
}
