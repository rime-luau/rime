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
	rule: string
): Issue
	local copiedPath: { PathSegment } = {}
	for idx, segment in ipairs(path) do
		copiedPath[idx] = segment
	end

	local fieldLabel = formatField(copiedPath)
	return {
		path = copiedPath,
		code = code,
		keyword = keyword,
		schemaPath = schemaPath,
		message = fieldLabel .. " " .. rule .. ".",
	}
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
	makeParseError = makeParseError,
}
