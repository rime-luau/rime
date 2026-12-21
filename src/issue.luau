--!strict

local types = require("./types")

type Issue = types.Issue
type IssueCode = types.IssueCode
type ParseError = types.ParseError
type PathSegment = types.PathSegment

local function escapePointerToken(token: string): string
	local escapedTilde = string.gsub(token, "~", "~0")
	local escapedSlash = string.gsub(escapedTilde, "/", "~1")
	return escapedSlash
end

local function makeSchemaPath(segments: { string }): string
	if #segments == 0 then
		return "#"
	end

	local parts: { string } = {}
	for idx, segment in ipairs(segments) do
		parts[idx] = escapePointerToken(segment)
	end
	return "#/" .. table.concat(parts, "/")
end

local function formatField(path: { PathSegment }): string
	if #path == 0 then
		return "Value"
	end

	local parts: { string } = {}
	for idx, segment in ipairs(path) do
		if type(segment) == "number" then
			table.insert(parts, "[" .. tostring(segment) .. "]")
		elseif idx == 1 then
			table.insert(parts, segment)
		else
			table.insert(parts, "." .. segment)
		end
	end
	return 'Field "' .. table.concat(parts) .. '"'
end

local function makeIssue(
	path: { PathSegment },
	code: IssueCode,
	keyword: string,
	schemaPath: string,
	rule: string,
	errors: { { Issue } }?
): Issue
	local copiedPath: { PathSegment } = {}
	for idx, segment in ipairs(path) do
		copiedPath[idx] = segment
	end

	local fieldLabel = formatField(copiedPath)
	local result: Issue = {
		path = copiedPath,
		code = code,
		keyword = keyword,
		schemaPath = schemaPath,
		message = fieldLabel .. " " .. rule .. ".",
	}
	if errors ~= nil then
		result.errors = errors
	end
	return result
end

local function prependSchemaPath(prefixSegments: { string }, childSchemaPath: string): string
	if #prefixSegments == 0 then
		return childSchemaPath
	end

	local suffix = if string.sub(childSchemaPath, 1, 1) == "#"
		then string.sub(childSchemaPath, 2)
		else childSchemaPath
	return makeSchemaPath(prefixSegments) .. suffix
end

local function prefixIssue(
	item: Issue,
	pathPrefix: { PathSegment },
	schemaPathPrefix: { string }
): Issue
	local newPath: { PathSegment } = {}
	for _, segment in ipairs(pathPrefix) do
		table.insert(newPath, segment)
	end
	for _, segment in ipairs(item.path) do
		table.insert(newPath, segment)
	end

	local oldLabel = formatField(item.path)
	local newLabel = formatField(newPath)
	local newMessage = item.message
	if oldLabel ~= newLabel and string.sub(item.message, 1, #oldLabel) == oldLabel then
		newMessage = newLabel .. string.sub(item.message, #oldLabel + 1)
	end

	local prefixedErrors: { { Issue } }? = nil
	if item.errors ~= nil then
		local copiedBranches: { { Issue } } = {}
		for branchIdx, branchIssues in ipairs(item.errors) do
			local copiedBranch: { Issue } = {}
			for issueIdx, branchIssue in ipairs(branchIssues) do
				copiedBranch[issueIdx] = prefixIssue(branchIssue, pathPrefix, schemaPathPrefix)
			end
			copiedBranches[branchIdx] = copiedBranch
		end
		prefixedErrors = copiedBranches
	end

	local result: Issue = {
		path = newPath,
		code = item.code,
		keyword = item.keyword,
		schemaPath = prependSchemaPath(schemaPathPrefix, item.schemaPath),
		message = newMessage,
	}
	if prefixedErrors ~= nil then
		result.errors = prefixedErrors
	end
	return result
end

local function prefixIssues(
	items: { Issue },
	pathPrefix: { PathSegment },
	schemaPathPrefix: { string }
): { Issue }
	local out: { Issue } = {}
	for idx, item in ipairs(items) do
		out[idx] = prefixIssue(item, pathPrefix, schemaPathPrefix)
	end
	return out
end

local parseErrorMetatable = {
	__tostring = function(self: ParseError): string
		return self.message
	end,
}

local function makeParseError(issues: { Issue }): ParseError
	local messages: { string } = {}
	for idx, item in ipairs(issues) do
		messages[idx] = item.message
	end

	local err: ParseError = {
		name = "RimeError",
		issues = issues,
		message = table.concat(messages, " "),
	}
	setmetatable(err :: any, parseErrorMetatable)
	return err
end

return {
	escapePointerToken = escapePointerToken,
	makeSchemaPath = makeSchemaPath,
	formatField = formatField,
	makeIssue = makeIssue,
	prefixIssue = prefixIssue,
	prefixIssues = prefixIssues,
	makeParseError = makeParseError,
}
