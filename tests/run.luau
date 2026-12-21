--!strict

local checksSuite = require("./checks")
local harness = require("./harness")
local parsingSuite = require("./parsing")
local primitivesSuite = require("./primitives")
local regexSuite = require("./regex")
local runtime = require("./runtime")

local suites: { harness.TestSuite } = {
	primitivesSuite,
	checksSuite,
	parsingSuite,
	regexSuite,
}

local passed = 0
local failed = 0

for _, suite in ipairs(suites) do
	for _, caseItem in ipairs(suite.cases) do
		local label = suite.name .. ": " .. caseItem.name
		local ok, err = pcall(caseItem.run)
		if ok then
			passed += 1
			runtime.writeLine("pass " .. label)
		else
			failed += 1
			runtime.writeLine("FAIL " .. label .. " -- " .. tostring(err))
		end
	end
end

local total = passed + failed
runtime.writeLine(string.format("%d passed, %d failed (%d total)", passed, failed, total))

if failed > 0 then
	runtime.exit(1)
end
runtime.exit(0)
