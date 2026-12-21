--!strict

local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type Schema<T> = types.Schema<T>

local function formatItem(value: unknown): string
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

local function createEnum<T>(values: { T }): Schema<T>
	if type(values) ~= "table" or #values == 0 then
		error("enum expects a non-empty list of allowed values", 2)
	end

	local copied: { T } = {}
	local formatted: { string } = {}
	for idx, entry in ipairs(values) do
		local entryType = type(entry)
		if entryType == "number" then
			local num = entry :: any
			if num ~= num or num == math.huge or num == -math.huge then
				error("enum values must be strings, finite numbers, or booleans", 2)
			end
		elseif entryType ~= "string" and entryType ~= "boolean" then
			error("enum values must be strings, finite numbers, or booleans", 2)
		end
		copied[idx] = entry
		formatted[idx] = formatItem(entry)
	end

	local allowedText = table.concat(formatted, ", ")
	local schemaPath = issue.makeSchemaPath({ "enum" })

	return schemaBase.makeSchema({ enum = copied }, function(value: unknown): { Issue }
		for _, candidate in ipairs(copied) do
			if value == candidate and type(value) == type(candidate) then
				return {}
			end
		end

		return {
			issue.makeIssue(
				{},
				"invalid_enum_value",
				"enum",
				schemaPath,
				"must be one of " .. allowedText
			),
		}
	end, function(value: unknown): T
		return value :: T
	end)
end

return createEnum
