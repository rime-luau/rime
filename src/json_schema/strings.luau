--!strict

local context = require("./context")
local issue = require("../issue")
local regexMatcher = require("../regex_matcher")
local types = require("../types")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledRegex = regexMatcher.CompiledRegex
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local function compileStrings(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local minLength, minLengthLoc = context.compileNonNegativeInt(doc.minLength, "minLength", ctx)
	local maxLength, maxLengthLoc = context.compileNonNegativeInt(doc.maxLength, "maxLength", ctx)

	local compiledPattern: CompiledRegex? = nil
	local patternLoc = ""
	if doc.pattern ~= nil then
		patternLoc = ctx.kwLocation("pattern")
		if type(doc.pattern) ~= "string" then
			context.schemaError(patternLoc, "pattern must be a string")
		end
		local ok, result = pcall(regexMatcher.compile, doc.pattern)
		if not ok then
			context.schemaError(patternLoc, tostring(result))
		end
		compiledPattern = result :: CompiledRegex
	end

	if minLength == nil and maxLength == nil and compiledPattern == nil then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		_activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		if type(input) ~= "string" then
			return
		end

		local strVal = input :: string
		local charLength = utf8.len(strVal) or #strVal

		if minLength ~= nil and charLength < minLength then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_small",
					"minLength",
					minLengthLoc,
					"must be at least " .. context.formatCount(minLength, "character", "characters")
				)
			)
		end

		if maxLength ~= nil and charLength > maxLength then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_big",
					"maxLength",
					maxLengthLoc,
					"must be at most " .. context.formatCount(maxLength, "character", "characters")
				)
			)
		end

		if compiledPattern ~= nil and not regexMatcher.test(compiledPattern, strVal) then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"invalid_string",
					"pattern",
					patternLoc,
					"must match pattern /" .. compiledPattern.pattern .. "/"
				)
			)
		end
	end
end

local family: KeywordFamily = {
	keywords = { "minLength", "maxLength", "pattern" },
	compile = compileStrings,
}

return family
