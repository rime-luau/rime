--!strict

local context = require("./context")
local issue = require("../issue")
local types = require("../types")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local function compileCombinators(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local allOfNodes: { CompiledNode }? = nil
	if doc.allOf ~= nil then
		allOfNodes = context.compileSubschemaArray(doc.allOf, "allOf", ctx)
	end

	local anyOfNodes: { CompiledNode }? = nil
	local anyOfLoc = ""
	if doc.anyOf ~= nil then
		anyOfLoc = ctx.kwLocation("anyOf")
		anyOfNodes = context.compileSubschemaArray(doc.anyOf, "anyOf", ctx)
	end

	local oneOfNodes: { CompiledNode }? = nil
	local oneOfLoc = ""
	if doc.oneOf ~= nil then
		oneOfLoc = ctx.kwLocation("oneOf")
		oneOfNodes = context.compileSubschemaArray(doc.oneOf, "oneOf", ctx)
	end

	local notNode: CompiledNode? = nil
	local notLoc = ""
	if doc["not"] ~= nil then
		notLoc = ctx.kwLocation("not")
		notNode = ctx.compileSchema(doc["not"], ctx.resource, ctx.kwSegments("not"), ctx.state)
	end

	if allOfNodes == nil and anyOfNodes == nil and oneOfNodes == nil and notNode == nil then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		if allOfNodes ~= nil then
			for _, branchNode in ipairs(allOfNodes) do
				context.appendIssues(issues, context.runNode(branchNode, input, path, activeDepth))
			end
		end

		if anyOfNodes ~= nil then
			local matchedAny = false
			local branchErrors: { { Issue } } = {}
			for idx, branchNode in ipairs(anyOfNodes) do
				local branchIssues = context.runNode(branchNode, input, path, activeDepth)
				if #branchIssues == 0 then
					matchedAny = true
					break
				end
				branchErrors[idx] = branchIssues
			end
			if not matchedAny then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"anyOf",
						anyOfLoc,
						"did not match any union option",
						branchErrors
					)
				)
			end
		end

		if oneOfNodes ~= nil then
			local matchedLocations: { string } = {}
			local branchErrors: { { Issue } } = {}
			for idx, branchNode in ipairs(oneOfNodes) do
				local branchIssues = context.runNode(branchNode, input, path, activeDepth)
				if #branchIssues == 0 then
					table.insert(matchedLocations, branchNode.location)
				else
					branchErrors[idx] = branchIssues
				end
			end
			if #matchedLocations == 0 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"oneOf",
						oneOfLoc,
						"did not match any oneOf option",
						branchErrors
					)
				)
			elseif #matchedLocations > 1 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"oneOf",
						oneOfLoc,
						"must match exactly one option, but matched "
							.. table.concat(matchedLocations, ", ")
					)
				)
			end
		end

		if notNode ~= nil then
			local notIssues = context.runNode(notNode, input, path, activeDepth)
			if #notIssues == 0 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_not",
						"not",
						notLoc,
						"must not match disallowed schema"
					)
				)
			end
		end
	end
end

local family: KeywordFamily = {
	keywords = { "allOf", "anyOf", "oneOf", "not" },
	subschemas = {
		allOf = "array",
		anyOf = "array",
		oneOf = "array",
		["not"] = "single",
	},
	compile = compileCombinators,
}

return family
