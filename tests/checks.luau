--!strict

local rime = require("../src")
local harness = require("./harness")

local assertDeepEqual = harness.assertDeepEqual
local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertThrows = harness.assertThrows
local assertTrue = harness.assertTrue

local suite: harness.TestSuite = {
	name = "checks",
	cases = {
		{
			name = "string min enforces minimum length and preserves original schema",
			run = function()
				local base = rime.string()
				local bounded = base:min(2)

				assertDeepEqual(base.definition, { type = "string" }, "base unchanged")
				assertDeepEqual(
					bounded.definition,
					{ type = "string", minLength = 2 },
					"bounded definition"
				)

				assertEqual(#base:check("a"), 0, "base still accepts 1-char string")
				assertEqual(bounded:parse("ab"), "ab", "2-char passes")

				local failRes = bounded:safeParse("a")
				assertFalse(failRes.success, "1-char fails")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "too_small", "code")
					assertEqual(failRes.issues[1].keyword, "minLength", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/minLength", "schemaPath")
				end
			end,
		},
		{
			name = "string max enforces maximum length",
			run = function()
				local schema = rime.string():max(3)
				assertDeepEqual(schema.definition, { type = "string", maxLength = 3 }, "definition")
				assertEqual(schema:parse("abc"), "abc", "3-char passes")

				local failRes = schema:safeParse("abcd")
				assertFalse(failRes.success, "4-char fails")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "too_big", "code")
					assertEqual(failRes.issues[1].keyword, "maxLength", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/maxLength", "schemaPath")
				end
			end,
		},
		{
			name = "string length enforces exact character count",
			run = function()
				local schema = rime.string():length(4)
				assertDeepEqual(
					schema.definition,
					{ type = "string", minLength = 4, maxLength = 4 },
					"definition"
				)
				assertEqual(schema:parse("abcd"), "abcd", "exact 4 passes")
				assertEqual(schema:parse("caf\u{00e9}"), "caf\u{00e9}", "UTF-8 4 codepoints passes")

				local shortRes = schema:safeParse("abc")
				assertFalse(shortRes.success, "too short fails")
				if not shortRes.success then
					assertEqual(shortRes.issues[1].code, "too_small", "short code")
					assertEqual(shortRes.issues[1].keyword, "minLength", "short keyword")
				end

				local longRes = schema:safeParse("abcde")
				assertFalse(longRes.success, "too long fails")
				if not longRes.success then
					assertEqual(longRes.issues[1].code, "too_big", "long code")
					assertEqual(longRes.issues[1].keyword, "maxLength", "long keyword")
				end
			end,
		},
		{
			name = "string regex exposes pattern and emits invalid_string on mismatch",
			run = function()
				local base = rime.string()
				local schema = base:regex("^[a-z]+$")

				assertDeepEqual(base.definition, { type = "string" }, "base unchanged")
				assertDeepEqual(
					schema.definition,
					{ type = "string", pattern = "^[a-z]+$" },
					"definition"
				)
				assertEqual(schema:parse("hello"), "hello", "matches")

				local failRes = schema:safeParse("Hello123")
				assertFalse(failRes.success, "mismatch rejected")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_string", "code")
					assertEqual(failRes.issues[1].keyword, "pattern", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/pattern", "schemaPath")
				end
			end,
		},
		{
			name = "number min and max enforce inclusive bounds without mutating original",
			run = function()
				local base = rime.number()
				local ranged = base:min(0):max(10)

				assertDeepEqual(base.definition, { type = "number" }, "base unchanged")
				assertDeepEqual(
					ranged.definition,
					{ type = "number", minimum = 0, maximum = 10 },
					"ranged definition"
				)
				assertEqual(ranged:parse(0), 0, "lower boundary passes")
				assertEqual(ranged:parse(10), 10, "upper boundary passes")

				local lowRes = ranged:safeParse(-0.1)
				assertFalse(lowRes.success, "below min fails")
				if not lowRes.success then
					assertEqual(lowRes.issues[1].code, "too_small", "code")
					assertEqual(lowRes.issues[1].keyword, "minimum", "keyword")
					assertEqual(lowRes.issues[1].schemaPath, "#/minimum", "schemaPath")
				end

				local highRes = ranged:safeParse(10.1)
				assertFalse(highRes.success, "above max fails")
				if not highRes.success then
					assertEqual(highRes.issues[1].code, "too_big", "code")
					assertEqual(highRes.issues[1].keyword, "maximum", "keyword")
					assertEqual(highRes.issues[1].schemaPath, "#/maximum", "schemaPath")
				end
			end,
		},
		{
			name = "number gt and lt enforce exclusive bounds",
			run = function()
				local schema = rime.number():gt(0):lt(10)
				assertDeepEqual(
					schema.definition,
					{ type = "number", exclusiveMinimum = 0, exclusiveMaximum = 10 },
					"definition"
				)
				assertEqual(schema:parse(0.01), 0.01, "strictly greater passes")
				assertEqual(schema:parse(9.99), 9.99, "strictly less passes")

				local eqLow = schema:safeParse(0)
				assertFalse(eqLow.success, "equal to gt fails")
				if not eqLow.success then
					assertEqual(eqLow.issues[1].code, "too_small", "code")
					assertEqual(eqLow.issues[1].keyword, "exclusiveMinimum", "keyword")
					assertEqual(eqLow.issues[1].schemaPath, "#/exclusiveMinimum", "schemaPath")
				end

				local eqHigh = schema:safeParse(10)
				assertFalse(eqHigh.success, "equal to lt fails")
				if not eqHigh.success then
					assertEqual(eqHigh.issues[1].code, "too_big", "code")
					assertEqual(eqHigh.issues[1].keyword, "exclusiveMaximum", "keyword")
					assertEqual(eqHigh.issues[1].schemaPath, "#/exclusiveMaximum", "schemaPath")
				end
			end,
		},
		{
			name = "number int switches definition type to integer and preserves original",
			run = function()
				local base = rime.number():min(1)
				local intSchema = base:int()

				assertDeepEqual(base.definition, { type = "number", minimum = 1 }, "base unchanged")
				assertDeepEqual(
					intSchema.definition,
					{ type = "integer", minimum = 1 },
					"int definition"
				)
				assertEqual(base:parse(1.5), 1.5, "base still accepts float")
				assertEqual(intSchema:parse(2.0), 2, "int accepts 2.0")

				local failRes = intSchema:safeParse(2.5)
				assertFalse(failRes.success, "int rejects 2.5")
				if not failRes.success then
					assertEqual(failRes.issues[1].code, "invalid_type", "code")
					assertEqual(failRes.issues[1].keyword, "type", "keyword")
					assertEqual(failRes.issues[1].schemaPath, "#/type", "schemaPath")
				end
			end,
		},
		{
			name = "number multipleOf handles integers and decimals",
			run = function()
				local intMult = rime.number():multipleOf(5)
				assertDeepEqual(
					intMult.definition,
					{ type = "number", multipleOf = 5 },
					"definition"
				)
				assertEqual(intMult:parse(0), 0, "0 is multiple")
				assertEqual(intMult:parse(15), 15, "15 is multiple")
				assertEqual(intMult:parse(-10), -10, "-10 is multiple")

				local failInt = intMult:safeParse(7)
				assertFalse(failInt.success, "7 is not multiple of 5")
				if not failInt.success then
					assertEqual(failInt.issues[1].code, "not_multiple_of", "code")
					assertEqual(failInt.issues[1].keyword, "multipleOf", "keyword")
					assertEqual(failInt.issues[1].schemaPath, "#/multipleOf", "schemaPath")
				end

				local decMult = rime.number():multipleOf(0.1)
				assertTrue(decMult:safeParse(0.3).success, "0.3 is multiple of 0.1")
				assertFalse(decMult:safeParse(0.35).success, "0.35 is not multiple of 0.1")

				local unitMult = rime.number():multipleOf(1)
				assertFalse(unitMult:safeParse(1e-20).success, "1e-20 is not a multiple of 1")
				assertFalse(unitMult:safeParse(-1e-20).success, "-1e-20 is not a multiple of 1")

				assertThrows(function()
					rime.number():multipleOf(0)
				end, "greater than 0")
				assertThrows(function()
					rime.number():multipleOf(-2)
				end, "greater than 0")
			end,
		},
		{
			name = "chained string and number checks validate all rules and reject bad bounds",
			run = function()
				local username = rime.string():min(3):max(12):regex("^[a-z]"):regex("^[a-z0-9_]+$")
				assertDeepEqual(username.definition, {
					type = "string",
					minLength = 3,
					maxLength = 12,
					allOf = {
						{ pattern = "^[a-z]" },
						{ pattern = "^[a-z0-9_]+$" },
					},
				}, "chained multi-pattern definition")
				assertEqual(username:parse("dev_42"), "dev_42", "valid username")

				local badIssues = username:check("9!")
				assertEqual(#badIssues, 3, "minLength + both patterns fail")
				assertEqual(badIssues[1].schemaPath, "#/minLength", "first schemaPath")
				assertEqual(badIssues[2].schemaPath, "#/allOf/0/pattern", "second schemaPath")
				assertEqual(badIssues[3].schemaPath, "#/allOf/1/pattern", "third schemaPath")

				local evenAge = rime.integer():min(0):max(120):multipleOf(2)
				assertDeepEqual(evenAge.definition, {
					type = "integer",
					minimum = 0,
					maximum = 120,
					multipleOf = 2,
				}, "chained integer definition")
				assertEqual(evenAge:parse(42), 42, "valid even age")
				assertEqual(#evenAge:check(43), 1, "odd rejected")

				assertThrows(function()
					rime.string():min(-1)
				end, "non-negative integer")
				assertThrows(function()
					rime.string():max(1.5)
				end, "non-negative integer")
				assertThrows(function()
					rime.number():min(0 / 0)
				end, "finite number")
			end,
		},
	},
}

return suite
