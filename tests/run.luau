--!strict

local harness = require("./harness")
harness.setBatchMode(true)

local checksSuite = require("./checks")
local compositionSuite = require("./composition")
local conformanceSuite = require("./conformance")
local fromJsonSchemaSuite = require("./from-json-schema")
local parsingSuite = require("./parsing")
local primitivesSuite = require("./primitives")
local regexSuite = require("./regex")
local structureSuite = require("./structure")
local typeInferenceSuite = require("./type-inference")

local suites: { harness.TestSuite } = {
	primitivesSuite,
	checksSuite,
	parsingSuite,
	regexSuite,
	structureSuite,
	compositionSuite,
	fromJsonSchemaSuite,
	conformanceSuite,
	typeInferenceSuite,
}

harness.runSuites(suites)
