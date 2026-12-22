--!strict

-- Runtime detection lives solely here so src/ remains runtime-agnostic.
type LuneExecResult = {
	ok: boolean,
	code: number,
	stdout: string,
	stderr: string,
}

type LuteRunResult = {
	ok: boolean,
	exitcode: number,
	stdout: string,
	stderr: string,
}

type ProcessModule = {
	exit: ((code: number) -> ())?,
	exec: ((program: string, params: { string }?) -> LuneExecResult)?,
	run: ((args: { string }) -> LuteRunResult)?,
}

export type CommandResult = {
	ok: boolean,
	code: number,
	stdout: string,
	stderr: string,
}

type WriterModule = {
	write: ((text: string) -> ())?,
}

type LuneFsModule = {
	readDir: (path: string) -> { string },
	readFile: (path: string) -> string,
	isFile: (path: string) -> boolean,
}

type LuneSerdeModule = {
	decode: (format: string, encoded: string) -> unknown,
}

type LuteDirEntry = {
	name: string,
	type: string,
}

type LuteFsModule = {
	listDirectory: (path: string) -> { LuteDirEntry },
	readFileToString: (path: string) -> string,
}

type LuteJsonModule = {
	deserialize: (encoded: string) -> unknown,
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

local luneProcess = tryRequire("@lune/process") :: ProcessModule?
local luneStdio = tryRequire("@lune/stdio") :: WriterModule?
local luneFs = tryRequire("@lune/fs") :: LuneFsModule?
local luneSerde = tryRequire("@lune/serde") :: LuneSerdeModule?
local luteProcess = (tryRequire("@std/process") or tryRequire("@lute/process")) :: ProcessModule?
local luteIo = (tryRequire("@std/io") or tryRequire("@lute/io")) :: WriterModule?
local luteFs = tryRequire("@std/fs") :: LuteFsModule?
local luteJson = tryRequire("@std/json") :: LuteJsonModule?

-- Normalizes Lute JSON output to match Lune's plain-table representation:
-- JSON null becomes nil (rime.null()'s value) and Lute's userdata object marker keys are stripped.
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

local function listFiles(dirPath: string): { string }
	local files: { string } = {}
	if luneFs ~= nil then
		for _, name in ipairs(luneFs.readDir(dirPath)) do
			if luneFs.isFile(dirPath .. "/" .. name) then
				table.insert(files, name)
			end
		end
	elseif luteFs ~= nil then
		for _, entry in ipairs(luteFs.listDirectory(dirPath)) do
			if entry.type == "file" then
				table.insert(files, entry.name)
			end
		end
	else
		error("No supported filesystem runtime found", 0)
	end
	table.sort(files)
	return files
end

local function readFile(filePath: string): string
	if luneFs ~= nil then
		return luneFs.readFile(filePath)
	end
	if luteFs ~= nil then
		return luteFs.readFileToString(filePath)
	end
	error("No supported filesystem runtime found", 0)
end

local function decodeJson(content: string): unknown
	if luneSerde ~= nil then
		return luneSerde.decode("json", content)
	end
	if luteJson ~= nil then
		local decoded = luteJson.deserialize(content)
		return normalizeLuteJson(decoded, luteJson.null)
	end
	error("No supported JSON decoder runtime found", 0)
end

local function writeLine(text: string): ()
	if luneStdio ~= nil then
		local writeFn = luneStdio.write
		if writeFn ~= nil then
			writeFn(text .. "\n")
			return
		end
	end
	if luteIo ~= nil then
		local writeFn = luteIo.write
		if writeFn ~= nil then
			writeFn(text .. "\n")
			return
		end
	end
	print(text)
end

local function runCommand(program: string, args: { string }): CommandResult
	if luneProcess ~= nil then
		local execFn = luneProcess.exec
		if execFn ~= nil then
			local res = execFn(program, args)
			return {
				ok = res.ok,
				code = res.code,
				stdout = res.stdout,
				stderr = res.stderr,
			}
		end
	end
	if luteProcess ~= nil then
		local runFn = luteProcess.run
		if runFn ~= nil then
			local argv: { string } = { program }
			for _, arg in ipairs(args) do
				table.insert(argv, arg)
			end
			local res = runFn(argv)
			return {
				ok = res.ok,
				code = res.exitcode,
				stdout = res.stdout,
				stderr = res.stderr,
			}
		end
	end
	error("No supported process execution runtime found", 0)
end

local function exit(code: number): ()
	if luneProcess ~= nil then
		local exitFn = luneProcess.exit
		if exitFn ~= nil then
			exitFn(code)
			return
		end
	end
	if luteProcess ~= nil then
		local exitFn = luteProcess.exit
		if exitFn ~= nil then
			exitFn(code)
			return
		end
	end
	if code ~= 0 then
		error("Test run failed with exit code " .. tostring(code), 0)
	end
end

return {
	writeLine = writeLine,
	exit = exit,
	listFiles = listFiles,
	readFile = readFile,
	decodeJson = decodeJson,
	runCommand = runCommand,
}
