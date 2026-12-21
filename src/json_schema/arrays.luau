--!strict

local context = require("./context")
local issue = require("../issue")
local types = require("../types")
local value = require("./value")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local function compileArrays(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local minItems, minItemsLoc = context.compileNonNegativeInt(doc.minItems, "minItems", ctx)
	local maxItems, maxItemsLoc = context.compileNonNegativeInt(doc.maxItems, "maxItems", ctx)

	local uniqueItems = false
	local uniqueItemsLoc = ""
	if doc.uniqueItems ~= nil then
		uniqueItemsLoc = ctx.kwLocation("uniqueItems")
		if type(doc.uniqueItems) ~= "boolean" then
			context.schemaError(uniqueItemsLoc, "uniqueItems must be a boolean")
		end
		uniqueItems = doc.uniqueItems :: boolean
	end

	local prefixNodes: { CompiledNode }? = nil
	if doc.prefixItems ~= nil then
		prefixNodes = context.compileSubschemaArray(doc.prefixItems, "prefixItems", ctx)
	end

	local itemsBool, itemsNode, itemsLoc = context.compileBoolOrSchema(doc.items, "items", ctx)

	local containsNode: CompiledNode? = nil
	local containsLoc = ""
	if doc.contains ~= nil then
		containsLoc = ctx.kwLocation("contains")
		containsNode =
			ctx.compileSchema(doc.contains, ctx.resource, ctx.kwSegments("contains"), ctx.state)
	end

	local hasChecks = minItems ~= nil
		or maxItems ~= nil
		or uniqueItems
		or prefixNodes ~= nil
		or itemsBool == false
		or itemsNode ~= nil
		or containsNode ~= nil

	if not hasChecks then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		local arrayCount = value.inspectArray(input)
		if arrayCount == nil then
			return
		end

		local arr = input :: { [number]: unknown }

		if minItems ~= nil and arrayCount < minItems then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_small",
					"minItems",
					minItemsLoc,
					"must contain at least " .. context.formatCount(minItems, "item", "items")
				)
			)
		end

		if maxItems ~= nil and arrayCount > maxItems then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_big",
					"maxItems",
					maxItemsLoc,
					"must contain at most " .. context.formatCount(maxItems, "item", "items")
				)
			)
		end

		if uniqueItems and arrayCount > 1 then
			local dupFirst: number? = nil
			local dupSecond: number? = nil
			for i = 1, arrayCount - 1 do
				for j = i + 1, arrayCount do
					if value.jsonEqual(arr[i], arr[j]) then
						dupFirst = i
						dupSecond = j
						break
					end
				end
				if dupFirst ~= nil then
					break
				end
			end
			if dupFirst ~= nil and dupSecond ~= nil then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"not_unique",
						"uniqueItems",
						uniqueItemsLoc,
						"must contain unique items (duplicate at indices "
							.. tostring(dupFirst)
							.. " and "
							.. tostring(dupSecond)
							.. ")"
					)
				)
			end
		end

		local prefixCount = 0
		if prefixNodes ~= nil then
			prefixCount = #prefixNodes
			local limit = math.min(arrayCount, prefixCount)
			for idx = 1, limit do
				context.appendIssues(
					issues,
					context.runNode(
						prefixNodes[idx],
						arr[idx],
						context.appendPath(path, idx),
						activeDepth
					)
				)
			end
		end

		if itemsBool == false or itemsNode ~= nil then
			for idx = prefixCount + 1, arrayCount do
				if itemsBool == false then
					table.insert(
						issues,
						issue.makeIssue(
							context.appendPath(path, idx),
							"invalid_type",
							"items",
							itemsLoc,
							"is not allowed"
						)
					)
				elseif itemsNode ~= nil then
					context.appendIssues(
						issues,
						context.runNode(
							itemsNode,
							arr[idx],
							context.appendPath(path, idx),
							activeDepth
						)
					)
				end
			end
		end

		if containsNode ~= nil then
			local foundMatch = false
			for idx = 1, arrayCount do
				local itemIssues = context.runNode(
					containsNode,
					arr[idx],
					context.appendPath(path, idx),
					activeDepth
				)
				if #itemIssues == 0 then
					foundMatch = true
					break
				end
			end
			if not foundMatch then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_contains",
						"contains",
						containsLoc,
						"must contain at least one matching item"
					)
				)
			end
		end
	end
end

local family: KeywordFamily = {
	keywords = { "minItems", "maxItems", "uniqueItems", "prefixItems", "items", "contains" },
	subschemas = {
		prefixItems = "array",
		items = "single",
		contains = "single",
	},
	compile = compileArrays,
}

return family
