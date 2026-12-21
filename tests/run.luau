--!strict

local harness = require("./harness")
harness.setBatchMode(true)

local checksSuite = require("./checks")
local parsingSuite = require("./parsing")
local primitivesSuite = require("./primitives")
local regexSuite = require("./regex")
local structureSuite = require("./structure")

local suites: { harness.TestSuite } = {
	primitivesSuite,
	checksSuite,
	parsingSuite,
	regexSuite,
	structureSuite,
}

harness.runSuites(suites)
