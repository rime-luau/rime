--!strict

local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type Schema<T> = types.Schema<T>

local function toNil(_value: unknown): nil
	return nil
end

-- JSON's null has no distinct Luau value, so rime.null() validates Luau nil.
local function createNull(): Schema<nil>
	return schemaBase.makeSchema({ type = "null" }, function(value: unknown): { Issue }
		if value ~= nil then
			return {
				issue.makeIssue(
					{},
					"invalid_type",
					"type",
					issue.makeSchemaPath({ "type" }),
					"must be null"
				),
			}
		end
		return {}
	end, toNil)
end

return createNull
