--!strict

local harness = require("../../../tests/harness")
harness.setBatchMode(true)

local emitSuite = require("./emit")
local loadSuite = require("./load")

local suites: { harness.TestSuite } = {
	loadSuite,
	emitSuite,
}

harness.runSuites(suites)
