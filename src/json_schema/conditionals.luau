--!strict

local context = require("./context")
local types = require("../types")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local function compileConditionals(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local ifNode: CompiledNode? = nil
	if doc["if"] ~= nil then
		ifNode = ctx.compileSchema(doc["if"], ctx.resource, ctx.kwSegments("if"), ctx.state)
	end

	local thenNode: CompiledNode? = nil
	if doc["then"] ~= nil then
		thenNode = ctx.compileSchema(doc["then"], ctx.resource, ctx.kwSegments("then"), ctx.state)
	end

	local elseNode: CompiledNode? = nil
	if doc["else"] ~= nil then
		elseNode = ctx.compileSchema(doc["else"], ctx.resource, ctx.kwSegments("else"), ctx.state)
	end

	if ifNode == nil or (thenNode == nil and elseNode == nil) then
		return nil
	end

	local conditionNode: CompiledNode = ifNode

	return function(
		input: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		local ifIssues = context.runNode(conditionNode, input, path, activeDepth)
		if #ifIssues == 0 then
			if thenNode ~= nil then
				context.appendIssues(issues, context.runNode(thenNode, input, path, activeDepth))
			end
		elseif elseNode ~= nil then
			context.appendIssues(issues, context.runNode(elseNode, input, path, activeDepth))
		end
	end
end

local family: KeywordFamily = {
	keywords = { "if", "then", "else" },
	subschemas = {
		["if"] = "single",
		["then"] = "single",
		["else"] = "single",
	},
	compile = compileConditionals,
}

return family
