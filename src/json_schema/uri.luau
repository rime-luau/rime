--!strict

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

return {
	splitRef = splitRef,
	resolveUri = resolveUri,
}
