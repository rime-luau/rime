--!strict

local harness = require("../../../tests/harness")
harness.setBatchMode(true)

local edgeCasesSuite = require("./edge_cases")
local mappingScalarsSuite = require("./mapping_scalars")
local mappingStructuresSuite = require("./mapping_structures")
local wideningSuite = require("./widening")

local suites: { harness.TestSuite } = {
	mappingScalarsSuite,
	mappingStructuresSuite,
	wideningSuite,
	edgeCasesSuite,
}

harness.runSuites(suites)
