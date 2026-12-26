--!strict
-- Loads every schema in tests/fixtures/limen with the others registered as
-- documents, and exits nonzero naming each one rime refuses.
--
--   lune run tests/limen-fixture.luau

local rime = require("../src")
local runtime = require("./runtime")

local ROOT = "tests/fixtures/limen"
local FOLDERS = { ROOT, ROOT .. "/handoffs" }

local names: { string } = {}
local documents: { any } = {}
for _, folder in FOLDERS do
	for _, name in runtime.listFiles(folder) do
		if string.sub(name, -5) == ".json" then
			table.insert(names, folder .. "/" .. name)
			table.insert(documents, runtime.decodeJson(runtime.readFile(folder .. "/" .. name)))
		end
	end
end

local loaded, refused = 0, 0
for index, document in documents do
	local others: { any } = {}
	for other, otherDocument in documents do
		if other ~= index then
			table.insert(others, otherDocument)
		end
	end
	local ok, err = pcall(function()
		return rime.fromJsonSchema(document, { documents = others })
	end)
	if ok then
		loaded += 1
	else
		refused += 1
		runtime.writeLine(`refused {names[index]}: {err}`)
	end
end

runtime.writeLine(`loaded {loaded} of {loaded + refused}`)
if refused > 0 or loaded == 0 then
	runtime.exit(1)
end
