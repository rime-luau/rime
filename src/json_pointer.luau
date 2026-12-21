--!strict

local issue = require("./issue")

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

local function splitRef(ref: string): (string, string?)
	local hashPos = string.find(ref, "#", 1, true)
	if hashPos == nil then
		return ref, nil
	end
	return string.sub(ref, 1, hashPos - 1), string.sub(ref, hashPos + 1)
end

local function parseUri(uri: string): (string?, string?, string, string?)
	local remaining = uri
	local query: string? = nil

	local queryPos = string.find(remaining, "?", 1, true)
	if queryPos ~= nil then
		query = string.sub(remaining, queryPos + 1)
		remaining = string.sub(remaining, 1, queryPos - 1)
	end

	local scheme: string? = nil
	local schemeMatch, afterScheme = string.match(remaining, "^([A-Za-z][A-Za-z0-9+.-]*):(.*)$")
	if schemeMatch ~= nil and afterScheme ~= nil then
		scheme = schemeMatch
		remaining = afterScheme
	end

	local authority: string? = nil
	if string.sub(remaining, 1, 2) == "//" then
		local afterSlashes = string.sub(remaining, 3)
		local slashPos = string.find(afterSlashes, "/", 1, true)
		if slashPos ~= nil then
			authority = string.sub(afterSlashes, 1, slashPos - 1)
			remaining = string.sub(afterSlashes, slashPos)
		else
			authority = afterSlashes
			remaining = ""
		end
	end

	return scheme, authority, remaining, query
end

local function removeDotSegments(path: string): string
	local input = path
	local output: { string } = {}

	while #input > 0 do
		if string.sub(input, 1, 3) == "../" then
			input = string.sub(input, 4)
		elseif string.sub(input, 1, 2) == "./" then
			input = string.sub(input, 3)
		elseif string.sub(input, 1, 3) == "/./" then
			input = "/" .. string.sub(input, 4)
		elseif input == "/." then
			input = "/"
		elseif string.sub(input, 1, 4) == "/../" then
			input = "/" .. string.sub(input, 5)
			if #output > 0 then
				table.remove(output)
			end
		elseif input == "/.." then
			input = "/"
			if #output > 0 then
				table.remove(output)
			end
		elseif input == "." or input == ".." then
			input = ""
		else
			local startIdx = 1
			if string.sub(input, 1, 1) == "/" then
				startIdx = 2
			end
			local nextSlash = string.find(input, "/", startIdx, true)
			if nextSlash ~= nil then
				table.insert(output, string.sub(input, 1, nextSlash - 1))
				input = string.sub(input, nextSlash)
			else
				table.insert(output, input)
				input = ""
			end
		end
	end

	return table.concat(output)
end

local function mergePaths(baseAuthority: string?, basePath: string, relPath: string): string
	if baseAuthority ~= nil and basePath == "" then
		return "/" .. relPath
	end
	local lastSlash: number? = nil
	local searchFrom = 1
	while true do
		local found = string.find(basePath, "/", searchFrom, true)
		if found == nil then
			break
		end
		lastSlash = found
		searchFrom = found + 1
	end
	if lastSlash == nil then
		return relPath
	end
	return string.sub(basePath, 1, lastSlash) .. relPath
end

local function recomposeUri(
	scheme: string?,
	authority: string?,
	path: string,
	query: string?
): string
	local parts: { string } = {}
	if scheme ~= nil then
		table.insert(parts, scheme .. ":")
	end
	if authority ~= nil then
		table.insert(parts, "//" .. authority)
	end
	table.insert(parts, path)
	if query ~= nil then
		table.insert(parts, "?" .. query)
	end
	return table.concat(parts)
end

local function resolveUri(baseUri: string, relativeUri: string): string
	if relativeUri == "" then
		return baseUri
	end

	local rScheme, rAuth, rPath, rQuery = parseUri(relativeUri)
	if rScheme ~= nil then
		return recomposeUri(rScheme, rAuth, removeDotSegments(rPath), rQuery)
	end

	if baseUri == "" then
		return relativeUri
	end

	local bScheme, bAuth, bPath, bQuery = parseUri(baseUri)
	local tAuth: string?
	local tPath: string
	local tQuery: string?

	if rAuth ~= nil then
		tAuth = rAuth
		tPath = removeDotSegments(rPath)
		tQuery = rQuery
	else
		if rPath == "" then
			tPath = bPath
			tQuery = if rQuery ~= nil then rQuery else bQuery
		else
			if string.sub(rPath, 1, 1) == "/" then
				tPath = removeDotSegments(rPath)
			else
				tPath = removeDotSegments(mergePaths(bAuth, bPath, rPath))
			end
			tQuery = rQuery
		end
		tAuth = bAuth
	end

	return recomposeUri(bScheme, tAuth, tPath, tQuery)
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
	splitRef = splitRef,
	resolveUri = resolveUri,
	resolvePointer = resolvePointer,
}
