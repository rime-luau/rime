--!strict

local rime = require("../src")
local harness = require("./harness")
local runtime = require("./runtime")

local SUITE_DIR = "conformance-suite/tests"

-- JSON null decodes to Luau nil (rime.null()'s value) in tests/runtime.luau so both Lune and
-- Lute present identical Luau values to rime.

local DRAFT_ORDER: { [string]: number } = {
	["3"] = 1,
	["4"] = 2,
	["6"] = 3,
	["7"] = 4,
	["2019"] = 5,
	["2020"] = 6,
	["9999"] = 7,
}

local TARGET_DRAFT = 6

local REFUSED_KEYWORDS: { [string]: boolean } = {
	format = true,
	dependentRequired = true,
	dependentSchemas = true,
	unevaluatedProperties = true,
	unevaluatedItems = true,
	["$anchor"] = true,
	["$dynamicRef"] = true,
	["$dynamicAnchor"] = true,
	["$vocabulary"] = true,
	contentMediaType = true,
	contentEncoding = true,
	contentSchema = true,
	minContains = true,
	maxContains = true,
}

local REASON_NULL = "Luau tables cannot store nil (JSON null decodes to nil)"
local REASON_EMPTY_TABLE = "empty JSON object {} and empty JSON array [] share Luau {}"
local REASON_UNICODE_PROP = "regex subset refuses Unicode property escapes (\\p{...}) by design"

-- Tests that cannot pass due to deliberate Luau representation or regex subset design choices.
local EXCLUDED: { [string]: string } = {
	["allOf.json | allOf with base schema | valid"] = REASON_NULL,
	["const.json | const with null | not null is invalid"] = REASON_NULL,
	["contains.json | contains with null instance elements | allows null items"] = REASON_NULL,
	["enum.json | heterogeneous enum-with-null validation | null is valid"] = REASON_NULL,
	["items.json | items and subitems | valid items"] = REASON_NULL,
	["items.json | items and subitems | fewer items is valid"] = REASON_NULL,
	["patternProperties.json | regexes are not anchored by default and are case sensitive | recognized members are accounted for"] = REASON_NULL,
	["uniqueItems.json | uniqueItems validation | non-unique heterogeneous types are invalid"] = REASON_NULL,
	["uniqueItems.json | uniqueItems with prefixItems and items=false | extra items are invalid even if unique"] = REASON_NULL,
	["uniqueItems.json | uniqueItems=false with prefixItems and items=false | extra items are invalid even if unique"] = REASON_NULL,

	["contains.json | contains keyword validation | not array is valid"] = REASON_EMPTY_TABLE,
	["contains.json | contains keyword with boolean schema false | non-arrays are valid - object"] = REASON_EMPTY_TABLE,
	["minProperties.json | minProperties validation | ignores arrays"] = REASON_EMPTY_TABLE,
	["required.json | required validation | ignores arrays"] = REASON_EMPTY_TABLE,
	["required.json | required properties whose names are Javascript object property names | ignores arrays"] = REASON_EMPTY_TABLE,
	["type.json | object type matches objects | an array is not an object"] = REASON_EMPTY_TABLE,
	["type.json | array type matches arrays | an object is not an array"] = REASON_EMPTY_TABLE,

	["pattern.json | pattern with Unicode property escape requires unicode mode | ASCII letters match"] = REASON_UNICODE_PROP,
	["pattern.json | pattern with Unicode property escape requires unicode mode | Non-ASCII letters match"] = REASON_UNICODE_PROP,
	["pattern.json | pattern with Unicode property escape requires unicode mode | Digits do not match"] = REASON_UNICODE_PROP,
	["pattern.json | pattern with Unicode property escape | a valid case with a Unicode letter"] = REASON_UNICODE_PROP,
	["pattern.json | pattern with Unicode property escape | another valid case with multiple Unicode letters"] = REASON_UNICODE_PROP,
	["pattern.json | pattern with Unicode property escape | an invalid case where the string contains digits"] = REASON_UNICODE_PROP,
	["patternProperties.json | patternProperties with Unicode property escape | Unicode letter property name matches"] = REASON_UNICODE_PROP,
	["patternProperties.json | patternProperties with Unicode property escape | Unicode letter property name matches but value type is incorrect"] = REASON_UNICODE_PROP,
	["patternProperties.json | patternProperties with Unicode property escape | Non-letter property name does not match pattern"] = REASON_UNICODE_PROP,
}

type ConformanceTotals = {
	passed: number,
	refused: number,
	excluded: number,
	failed: number,
	refusedByKeyword: { [string]: number },
	failures: { string },
}

local function testKey(fileName: string, caseDesc: string, testDesc: string): string
	return fileName .. " | " .. caseDesc .. " | " .. testDesc
end

local function isCompatible2020(compat: string?): boolean
	if compat == nil or compat == "" then
		return true
	end

	local tokens: { string } = {}
	for part in string.gmatch(compat, "[^,]+") do
		local trimmed = string.match(part, "^%s*(.-)%s*$") or part
		table.insert(tokens, trimmed)
	end

	local idx = 1
	while idx <= #tokens do
		local tok = tokens[idx]
		local eqVer = string.match(tok, "^=(.+)$")
		local leVer = string.match(tok, "^<=(.+)$")
		if eqVer ~= nil then
			if DRAFT_ORDER[eqVer] == TARGET_DRAFT then
				return true
			end
			idx += 1
		elseif leVer ~= nil then
			local ord = DRAFT_ORDER[leVer]
			if ord ~= nil and TARGET_DRAFT <= ord then
				return true
			end
			idx += 1
		else
			local lowOrd = DRAFT_ORDER[tok]
			local nextTok = tokens[idx + 1]
			local nextLe = if nextTok ~= nil then string.match(nextTok, "^<=(.+)$") else nil
			if nextLe ~= nil then
				local highOrd = DRAFT_ORDER[nextLe]
				if
					lowOrd ~= nil
					and highOrd ~= nil
					and TARGET_DRAFT >= lowOrd
					and TARGET_DRAFT <= highOrd
				then
					return true
				end
				idx += 2
			else
				if lowOrd ~= nil and TARGET_DRAFT >= lowOrd then
					return true
				end
				idx += 1
			end
		end
	end

	return false
end

local function extractRefusedKeyword(errText: string): string?
	local unknownKw = string.match(errText, 'unknown keyword "([^"]+)"')
	if unknownKw ~= nil and REFUSED_KEYWORDS[unknownKw] then
		return unknownKw
	end
	if string.find(errText, '"$anchor"', 1, true) ~= nil then
		return "$anchor"
	end
	if string.find(errText, '"$vocabulary"', 1, true) ~= nil then
		return "$vocabulary"
	end
	return nil
end

local function buildOptions(externalSchemas: { [string]: any }?): rime.FromJsonSchemaOptions?
	if externalSchemas == nil then
		return nil
	end
	local docs: { [string]: rime.JsonSchemaDocument } = {}
	for uri, extSchema in pairs(externalSchemas) do
		if type(extSchema) == "table" then
			local copy: { [string]: any } = {}
			for key, val in pairs(extSchema) do
				if type(key) == "string" then
					copy[key] = val
				end
			end
			if copy["$id"] == nil then
				copy["$id"] = uri
			end
			docs[uri] = copy
		elseif type(extSchema) == "boolean" then
			docs[uri] = extSchema
		end
	end
	return { documents = docs }
end

local function runConformance(verbose: boolean): ConformanceTotals
	local files = runtime.listFiles(SUITE_DIR)
	local totalPassed = 0
	local totalRefused = 0
	local totalExcluded = 0
	local totalFailed = 0
	local refusedByKeyword: { [string]: number } = {}
	local failures: { string } = {}
	local matchedExcluded: { [string]: boolean } = {}

	for _, fileName in ipairs(files) do
		if string.sub(fileName, -5) == ".json" then
			local content = runtime.readFile(SUITE_DIR .. "/" .. fileName)
			local parsed = runtime.decodeJson(content) :: { [string]: any }
			local cases = parsed.tests :: { { [string]: any } }

			local filePassed = 0
			local fileRefused = 0
			local fileExcluded = 0
			local fileFailed = 0

			for _, caseItem in ipairs(cases) do
				if isCompatible2020(caseItem.compatibility :: string?) then
					local caseDesc = tostring(caseItem.description)
					local tests = caseItem.tests :: { { [string]: any } }
					local options = buildOptions(caseItem.externalSchemas :: { [string]: any }?)
					local ok, schemaOrErr = pcall(rime.fromJsonSchema, caseItem.schema, options)

					if not ok then
						local errStr = tostring(schemaOrErr)
						local refusedKw = extractRefusedKeyword(errStr)
						for _, testItem in ipairs(tests) do
							local testDesc = tostring(testItem.description)
							local key = testKey(fileName, caseDesc, testDesc)
							if EXCLUDED[key] ~= nil then
								matchedExcluded[key] = true
								fileExcluded += 1
							elseif refusedKw ~= nil then
								fileRefused += 1
								refusedByKeyword[refusedKw] = (refusedByKeyword[refusedKw] or 0) + 1
							else
								fileFailed += 1
								table.insert(failures, key .. " => load error: " .. errStr)
							end
						end
					else
						local schema = schemaOrErr :: rime.Schema<any>
						for _, testItem in ipairs(tests) do
							local testDesc = tostring(testItem.description)
							local key = testKey(fileName, caseDesc, testDesc)
							if EXCLUDED[key] ~= nil then
								matchedExcluded[key] = true
								fileExcluded += 1
							else
								local checkOk, issuesOrErr = pcall(function()
									return schema:check(testItem.data)
								end)
								if not checkOk then
									fileFailed += 1
									table.insert(
										failures,
										key .. " => runtime error: " .. tostring(issuesOrErr)
									)
								else
									local actualValid = #(issuesOrErr :: { rime.Issue }) == 0
									if actualValid == testItem.valid then
										filePassed += 1
									else
										fileFailed += 1
										table.insert(
											failures,
											string.format(
												"%s => expected valid=%s, got valid=%s",
												key,
												tostring(testItem.valid),
												tostring(actualValid)
											)
										)
									end
								end
							end
						end
					end
				end
			end

			totalPassed += filePassed
			totalRefused += fileRefused
			totalExcluded += fileExcluded
			totalFailed += fileFailed

			if verbose and (filePassed + fileRefused + fileExcluded + fileFailed > 0) then
				runtime.writeLine(
					string.format(
						"%-34s passed=%-4d refused=%-4d excluded=%-3d failed=%d",
						fileName,
						filePassed,
						fileRefused,
						fileExcluded,
						fileFailed
					)
				)
			end
		end
	end

	for key in pairs(EXCLUDED) do
		if not matchedExcluded[key] then
			totalFailed += 1
			table.insert(failures, "stale exclusion entry: " .. key)
		end
	end

	if verbose then
		local total = totalPassed + totalRefused + totalExcluded + totalFailed
		runtime.writeLine("")
		runtime.writeLine("Refused by keyword:")
		local kwList: { string } = {}
		for kw in pairs(refusedByKeyword) do
			table.insert(kwList, kw)
		end
		table.sort(kwList)
		for _, kw in ipairs(kwList) do
			runtime.writeLine(string.format("  %-24s %d", kw, refusedByKeyword[kw] or 0))
		end

		runtime.writeLine("")
		runtime.writeLine(
			string.format(
				"Total: %d passed, %d refused, %d excluded, %d failed (%d total)",
				totalPassed,
				totalRefused,
				totalExcluded,
				totalFailed,
				total
			)
		)

		if #failures > 0 then
			runtime.writeLine("")
			runtime.writeLine("Failed tests:")
			for _, line in ipairs(failures) do
				runtime.writeLine("  " .. line)
			end
		end
	end

	return {
		passed = totalPassed,
		refused = totalRefused,
		excluded = totalExcluded,
		failed = totalFailed,
		refusedByKeyword = refusedByKeyword,
		failures = failures,
	}
end

local suite: harness.TestSuite = {
	name = "conformance",
	cases = {
		{
			name = "JSON Schema Draft 2020-12 test suite has zero unexpected failures",
			run = function()
				local totals = runConformance(false)
				if totals.failed > 0 then
					error(
						string.format(
							"%d conformance test(s) failed:\n%s",
							totals.failed,
							table.concat(totals.failures, "\n")
						),
						2
					)
				end
			end,
		},
	},
}

if not harness.isBatchMode() then
	local totals = runConformance(true)
	if totals.failed > 0 then
		runtime.exit(1)
	end
	runtime.exit(0)
end

return suite
