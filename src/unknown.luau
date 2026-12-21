--!strict

local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type Schema<T> = types.Schema<T>

local function toUnknown(value: unknown): unknown
	return value
end

local function createUnknown(): Schema<unknown>
	return schemaBase.makeSchema({}, function(_value: unknown): { Issue }
		return {}
	end, toUnknown)
end

return createUnknown
