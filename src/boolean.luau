--!strict

local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type Schema<T> = types.Schema<T>

local function toBoolean(value: unknown): boolean
	return value :: boolean
end

local function createBoolean(): Schema<boolean>
	return schemaBase.makeSchema({ type = "boolean" }, function(value: unknown): { Issue }
		if type(value) ~= "boolean" then
			return {
				issue.makeIssue(
					{},
					"invalid_type",
					"type",
					issue.makeSchemaPath({ "type" }),
					"must be a boolean"
				),
			}
		end
		return {}
	end, toBoolean)
end

return createBoolean
