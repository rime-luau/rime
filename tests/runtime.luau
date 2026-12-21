--!strict

-- Runtime detection lives solely here so src/ remains runtime-agnostic.
type ProcessModule = {
	exit: ((code: number) -> ())?,
}

type WriterModule = {
	write: ((text: string) -> ())?,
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
local luteProcess = (tryRequire("@std/process") or tryRequire("@lute/process")) :: ProcessModule?
local luteIo = (tryRequire("@std/io") or tryRequire("@lute/io")) :: WriterModule?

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
}
