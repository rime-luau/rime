--!strict

local rime = require("../../../src")
local harness = require("../../../tests/harness")
local rimeFs = require("../src")
local runtime = require("../src/runtime")

local assertEqual = harness.assertEqual
local assertFalse = harness.assertFalse
local assertTrue = harness.assertTrue

local FIXTURES_DIR = "packages/rime-fs/tests/fixtures"
local EXPECTED_USER_PATH = FIXTURES_DIR .. "/expected-user.json"
local MISSING_PATH = FIXTURES_DIR .. "/does-not-exist.json"

local function withTempFile(filePath: string, fn: (path: string) -> ()): ()
	local ok, err = pcall(fn, filePath)
	if runtime.isFile(filePath) then
		pcall(runtime.removeFile, filePath)
	end
	if not ok then
		error(err, 0)
	end
end

local function makeExpectedUserSchema(): rime.ObjectSchema
	return rime.object({
		username = rime.string():min(3):max(20),
		age = rime.integer():min(0),
		score = rime.number():multipleOf(0.25),
		active = rime.boolean():default(true),
		tags = rime.array(rime.string()):min(1),
		meta = rime.any():optional(),
	}):strict()
end

local suite: harness.TestSuite = {
	name = "rime-fs-emit",
	cases = {
		{
			name = "emit writes canonical JSON that reads back with matching validation",
			run = function()
				local original = rime.object({
					name = rime.string():min(1):regex('^[A-Za-z0-9_\\\\"]+$'),
					count = rime.integer():min(0):max(100),
					ratio = rime.number():gt(0):lt(1),
					kind = rime.enum({ "alpha", "beta" }),
					note = rime.string():nullable():optional(),
					empty = rime.never():optional(),
				}):strict()

				local tempPath = FIXTURES_DIR .. "/.tmp-roundtrip.json"
				withTempFile(tempPath, function(path: string)
					rimeFs.emit(original, path)

					local raw = runtime.readFile(path)
					assertEqual(raw, rimeFs.encode(original), "emitted bytes equal encode")
					assertEqual(string.find(raw, "\r", 1, true), nil, "no CR bytes in emitted file")
					assertEqual(string.sub(raw, -1), "\n", "single trailing LF")

					local reloaded = rimeFs.load(path)
					local samples: { { label: string, value: unknown } } = {
						{
							label = "valid complete",
							value = {
								name = "item_1",
								count = 10,
								ratio = 0.5,
								kind = "alpha",
								note = "ok",
							},
						},
						{
							label = "valid optional omitted",
							value = {
								name = "item_2",
								count = 0,
								ratio = 0.25,
								kind = "beta",
							},
						},
						{
							label = "invalid enum",
							value = {
								name = "item_3",
								count = 1,
								ratio = 0.5,
								kind = "gamma",
							},
						},
						{
							label = "unknown property",
							value = {
								name = "item_4",
								count = 1,
								ratio = 0.5,
								kind = "alpha",
								extra = true,
							},
						},
					}

					for _, sample in ipairs(samples) do
						local expectedOk = #original:check(sample.value) == 0
						local actualOk = #reloaded:check(sample.value) == 0
						assertEqual(actualOk, expectedOk, "roundtrip mismatch for " .. sample.label)
					end
				end)
			end,
		},
		{
			name = "encode and emit are byte-stable across runtimes and repeated writes",
			run = function()
				local userSchema = makeExpectedUserSchema()
				local expectedBytes = runtime.readFile(EXPECTED_USER_PATH)
				local encoded = rimeFs.encode(userSchema)

				assertEqual(encoded, expectedBytes, "encode matches committed expected file")

				local tempA = FIXTURES_DIR .. "/.tmp-stable-a.json"
				local tempB = FIXTURES_DIR .. "/.tmp-stable-b.json"
				withTempFile(tempA, function(pathA: string)
					withTempFile(tempB, function(pathB: string)
						rimeFs.emit(userSchema, pathA)
						rimeFs.emit(userSchema, pathB)

						local bytesA = runtime.readFile(pathA)
						local bytesB = runtime.readFile(pathB)
						assertEqual(bytesA, bytesB, "emitting twice gives identical bytes")
						assertEqual(bytesA, expectedBytes, "emitted bytes match committed fixture")
					end)
				end)
			end,
		},
		{
			name = "encode formats integers without decimals and preserves float and string precision",
			run = function()
				local zeroMinus = -0.0
				local largeInt = 9007199254740991
				local sumFloat = 0.1 + 0.2
				local third = 1 / 3
				local tiny = 1e-7
				local hugeInt = 1e20
				local specialText = 'quote"slash\\tab\tline\ncr\rbs\bff\fctrl\1unit\31utf8-\206\187'

				local nulEncoded = rimeFs.encode(rime.literal("\0"))
				assertTrue(
					string.find(nulEncoded, '"\\u0000"', 1, true) ~= nil,
					"NUL byte escaped as \\u0000"
				)

				local schema = rime.fromJsonSchema({
					type = "object",
					default = {
						zero = zeroMinus,
						whole = 42.0,
						negative = -7.0,
						largeInt = largeInt,
						tenth = 0.1,
						sumFloat = sumFloat,
						third = third,
						tiny = tiny,
						hugeInt = hugeInt,
						text = specialText,
					},
				})

				local encoded = rimeFs.encode(schema)
				assertTrue(
					string.find(encoded, '"zero": 0\n', 1, true) ~= nil,
					"negative zero written as 0"
				)
				assertTrue(
					string.find(encoded, '"zero": -0', 1, true) == nil,
					"negative zero has no minus sign"
				)
				assertTrue(
					string.find(encoded, '"whole": 42', 1, true) ~= nil,
					"whole number written without decimal point"
				)
				assertTrue(
					string.find(encoded, '"whole": 42.0', 1, true) == nil,
					"whole number has no .0 suffix"
				)
				assertTrue(
					string.find(encoded, '"negative": -7,', 1, true) ~= nil,
					"negative integer written without decimal point"
				)
				assertTrue(
					string.find(encoded, '"largeInt": 9007199254740991,', 1, true) ~= nil,
					"2^53-1 written as exact integer"
				)
				assertTrue(
					string.find(encoded, '"tenth": 0.1,', 1, true) ~= nil,
					"0.1 written cleanly"
				)
				assertTrue(
					string.find(encoded, "\\u0001", 1, true) ~= nil,
					"control char 0x01 escaped as \\u0001"
				)
				assertTrue(
					string.find(encoded, "\\u001f", 1, true) ~= nil,
					"control char 0x1f escaped as \\u001f"
				)

				local decoded = runtime.decode(encoded) :: { [string]: any }
				local def = decoded.default :: { [string]: any }
				assertEqual(def.zero, 0, "zero round-trips")
				assertEqual(def.whole, 42, "42 round-trips")
				assertEqual(def.negative, -7, "-7 round-trips")
				assertEqual(def.largeInt, largeInt, "largeInt round-trips")
				assertEqual(def.tenth, 0.1, "0.1 round-trips")
				assertEqual(def.sumFloat, sumFloat, "0.1 + 0.2 round-trips exactly")
				assertEqual(def.third, third, "1/3 round-trips exactly")
				assertEqual(def.tiny, tiny, "1e-7 round-trips exactly")
				assertEqual(def.hugeInt, hugeInt, "1e20 round-trips exactly")
				assertEqual(def.text, specialText, "escaped string round-trips exactly")
			end,
		},
		{
			name = "matches returns true on exact match and false on drift, formatting differences, or missing file",
			run = function()
				local userSchema = makeExpectedUserSchema()
				assertTrue(
					rimeFs.matches(userSchema, EXPECTED_USER_PATH),
					"matches committed expected file"
				)

				local driftedSchema = rime.object({
					username = rime.string():min(4):max(20),
					age = rime.integer():min(0),
					score = rime.number():multipleOf(0.25),
					active = rime.boolean():default(true),
					tags = rime.array(rime.string()):min(1),
					meta = rime.any():optional(),
				}):strict()
				assertFalse(
					rimeFs.matches(driftedSchema, EXPECTED_USER_PATH),
					"detects schema drift"
				)

				assertFalse(rimeFs.matches(userSchema, MISSING_PATH), "missing file returns false")

				local tempPath = FIXTURES_DIR .. "/.tmp-matches.json"
				withTempFile(tempPath, function(path: string)
					rimeFs.emit(userSchema, path)
					assertTrue(rimeFs.matches(userSchema, path), "matches freshly emitted file")

					local expected = rimeFs.encode(userSchema)

					local crlfVersion = string.gsub(expected, "\n", "\r\n")
					runtime.writeFile(path, crlfVersion)
					assertFalse(rimeFs.matches(userSchema, path), "rejects CRLF line endings")

					local withoutTrailingNewline = string.sub(expected, 1, #expected - 1)
					runtime.writeFile(path, withoutTrailingNewline)
					assertFalse(
						rimeFs.matches(userSchema, path),
						"rejects missing trailing newline"
					)

					local unsorted = '{\n\t"type": "string",\n\t"minLength": 2\n}\n'
					local simpleSchema = rime.string():min(2)
					runtime.writeFile(path, unsorted)
					assertFalse(rimeFs.matches(simpleSchema, path), "rejects unsorted keys")
				end)
			end,
		},
		{
			name = "runtime module exposes unified file and JSON interface",
			run = function()
				local tempPath = FIXTURES_DIR .. "/.tmp-runtime.json"
				withTempFile(tempPath, function(path: string)
					local encoded = runtime.encode({ ok = true, n = 3 })
					runtime.writeFile(path, encoded)
					assertTrue(runtime.isFile(path), "written file exists")
					local content = runtime.readFile(path)
					local decoded = runtime.decode(content) :: { [string]: any }
					assertEqual(decoded.ok, true, "decoded boolean")
					assertEqual(decoded.n, 3, "decoded number")
				end)
				assertFalse(runtime.isFile(tempPath), "temp file cleaned up")
			end,
		},
	},
}

return suite
