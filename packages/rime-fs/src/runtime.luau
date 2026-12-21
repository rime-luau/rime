--!strict

-- Runtime detection lives solely here so no other module in this package names a runtime.
type LuneFsModule = {
	readFile: (path: string) -> string,
	writeFile: (path: string, contents: string) -> (),
	isFile: (path: string) -> boolean,
	removeFile: (path: string) -> (),
}

type LuneSerdeModule = {
	decode: (format: string, encoded: string) -> unknown,
	encode: (format: string, value: unknown) -> string,
}

type LuteFsModule = {
	readFileToString: (path: string) -> string,
	writeStringToFile: ((path: string, contents: string) -> ())?,
	open: ((path: string, mode: string) -> unknown)?,
	write: ((handle: unknown, contents: string) -> ())?,
	close: ((handle: unknown) -> ())?,
	exists: ((path: string) -> boolean)?,
	type: ((path: string) -> string)?,
	remove: ((path: string) -> ())?,
}

type LuteJsonModule = {
	deserialize: (encoded: string) -> unknown,
	serialize: (value: unknown) -> string,
	null: unknown,
}

local dynamicRequire: (path: string) -> unknown = require :: any

local function tryRequire(moduleName: string): unknown
	local ok, loaded = pcall(dynamicRequire, moduleName)
	if ok then
		return loaded
	end
	return nil
end

local luneFs = tryRequire("@lune/fs") :: LuneFsModule?
local luneSerde = tryRequire("@lune/serde") :: LuneSerdeModule?
local luteFs = tryRequire("@std/fs") :: LuteFsModule?
local luteJson = tryRequire("@std/json") :: LuteJsonModule?

-- Normalizes Lute JSON output to match Lune's plain-table representation:
-- JSON null becomes nil (rime.null()'s value) and userdata marker keys are stripped.
local function normalizeLuteJson(value: unknown, sentinel: unknown): unknown
	if value == sentinel then
		return nil
	end
	if type(value) ~= "table" then
		return value
	end
	local tbl = value :: { [any]: unknown }
	local out: { [any]: unknown } = {}
	for key, entry in pairs(tbl) do
		if type(key) == "string" or type(key) == "number" then
			local normalized = normalizeLuteJson(entry, sentinel)
			if normalized ~= nil then
				out[key] = normalized
			end
		end
	end
	return out
end

local function readFile(path: string): string
	if luneFs ~= nil then
		return luneFs.readFile(path)
	end
	if luteFs ~= nil then
		return luteFs.readFileToString(path)
	end
	error("No supported filesystem runtime found", 0)
end

local function writeFile(path: string, contents: string): ()
	if luneFs ~= nil then
		luneFs.writeFile(path, contents)
		return
	end
	if luteFs ~= nil then
		local writeStringToFile = luteFs.writeStringToFile
		if writeStringToFile ~= nil then
			writeStringToFile(path, contents)
			return
		end
		local openFn = luteFs.open
		local writeFn = luteFs.write
		local closeFn = luteFs.close
		if openFn ~= nil and writeFn ~= nil and closeFn ~= nil then
			local handle = openFn(path, "w+")
			local ok, writeErr = pcall(writeFn, handle, contents)
			closeFn(handle)
			if not ok then
				error(writeErr, 0)
			end
			return
		end
	end
	error("No supported filesystem runtime found", 0)
end

local function isFile(path: string): boolean
	if luneFs ~= nil then
		return luneFs.isFile(path)
	end
	if luteFs ~= nil then
		local typeFn = luteFs.type
		if typeFn ~= nil then
			local ok, entryType = pcall(typeFn, path)
			return ok and entryType == "file"
		end
		local existsFn = luteFs.exists
		if existsFn ~= nil then
			return existsFn(path)
		end
	end
	error("No supported filesystem runtime found", 0)
end

local function removeFile(path: string): ()
	if luneFs ~= nil then
		luneFs.removeFile(path)
		return
	end
	if luteFs ~= nil then
		local removeFn = luteFs.remove
		if removeFn ~= nil then
			removeFn(path)
			return
		end
	end
	error("No supported filesystem runtime found", 0)
end

local function decode(content: string): unknown
	if luneSerde ~= nil then
		return luneSerde.decode("json", content)
	end
	if luteJson ~= nil then
		local decoded = luteJson.deserialize(content)
		return normalizeLuteJson(decoded, luteJson.null)
	end
	error("No supported JSON runtime found", 0)
end

local function encode(value: unknown): string
	if luneSerde ~= nil then
		return luneSerde.encode("json", value)
	end
	if luteJson ~= nil then
		return luteJson.serialize(value)
	end
	error("No supported JSON runtime found", 0)
end

local runtime = {
	readFile = readFile,
	writeFile = writeFile,
	isFile = isFile,
	removeFile = removeFile,
	decode = decode,
	encode = encode,
}

table.freeze(runtime)

return runtime
