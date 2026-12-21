--!strict

local runtime = require("./runtime")

export type TestCase = {
	name: string,
	run: () -> (),
}

export type TestSuite = {
	name: string,
	cases: { TestCase },
}

local batchMode = false

local function setBatchMode(enabled: boolean): ()
	batchMode = enabled
end

local function isBatchMode(): boolean
	return batchMode
end

local function runSuites(suites: { TestSuite }): ()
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
end

local function formatValue(value: unknown): string
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

local function deepEquals(a: unknown, b: unknown): boolean
	if a == b then
		return type(a) == type(b)
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end

	local tableA = a :: { [any]: any }
	local tableB = b :: { [any]: any }

	for key, valA in pairs(tableA) do
		if not deepEquals(valA, tableB[key]) then
			return false
		end
	end
	for key in pairs(tableB) do
		if tableA[key] == nil then
			return false
		end
	end
	return true
end

local function assertTrue(condition: boolean, message: string?): ()
	if not condition then
		error(message or "Expected condition to be true", 2)
	end
end

local function assertFalse(condition: boolean, message: string?): ()
	if condition then
		error(message or "Expected condition to be false", 2)
	end
end

local function assertEqual(actual: unknown, expected: unknown, label: string?): ()
	if actual ~= expected or type(actual) ~= type(expected) then
		local prefix = if label ~= nil then label .. ": " else ""
		error(prefix .. "expected " .. formatValue(expected) .. ", got " .. formatValue(actual), 2)
	end
end

local function assertDeepEqual(actual: unknown, expected: unknown, label: string?): ()
	if not deepEquals(actual, expected) then
		local prefix = if label ~= nil then label .. ": " else ""
		error(prefix .. "tables are not deeply equal", 2)
	end
end

local function assertThrows(fn: () -> (), expectedSubstring: string?): unknown
	local ok, err = pcall(fn)
	if ok then
		error("Expected function to raise an error, but it succeeded", 2)
	end
	if expectedSubstring ~= nil then
		local text = tostring(err)
		if string.find(text, expectedSubstring, 1, true) == nil then
			error(
				"Expected error containing "
					.. formatValue(expectedSubstring)
					.. ", got "
					.. formatValue(text),
				2
			)
		end
	end
	return err
end

return {
	assertTrue = assertTrue,
	assertFalse = assertFalse,
	assertEqual = assertEqual,
	assertDeepEqual = assertDeepEqual,
	assertThrows = assertThrows,
	setBatchMode = setBatchMode,
	isBatchMode = isBatchMode,
	runSuites = runSuites,
}
