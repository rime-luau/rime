--!strict

local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type Schema<T> = types.Schema<T>

local function toAny(value: unknown): any
	return value
end

local function createAny(): Schema<any>
	return schemaBase.makeSchema({}, function(_value: unknown): { Issue }
		return {}
	end, toAny)
end

return createAny
