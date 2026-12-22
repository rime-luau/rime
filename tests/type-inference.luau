--!strict

local harness = require("./harness")
local runtime = require("./runtime")

local REJECTED_DIR = "tests/types/rejected"

local function parseExpectedDiagnostic(content: string, filePath: string): string
	local firstLine = string.match(content, "^([^\r\n]*)")
	if firstLine == nil then
		error("Missing first line in " .. filePath, 0)
	end
	local expected = string.match(firstLine, "^%-%-%s*expect:%s*(.+)$")
	if expected == nil or expected == "" then
		error("First line must start with '-- expect: <diagnostic>' in " .. filePath, 0)
	end
	return expected
end

local function normalizePath(path: string): string
	return (string.gsub(path, "\\", "/"))
end

local function collapseWhitespace(text: string): string
	local collapsed = string.gsub(text, "%s+", " ")
	return (string.match(collapsed, "^%s*(.-)%s*$") or collapsed)
end

local function isLogLine(line: string): boolean
	return string.sub(line, 1, 6) == "[INFO]"
		or string.sub(line, 1, 6) == "[WARN]"
		or string.sub(line, 1, 8) == "WARNING:"
end

local function collectDiagnosticsByFile(output: string): { [string]: { string } }
	local byFile: { [string]: { string } } = {}
	local currentFile: string? = nil

	for rawLine in string.gmatch(output .. "\n", "([^\n]*)\n") do
		local line = (string.gsub(rawLine, "\r$", ""))
		local matchedPath = string.match(line, "^(.-)%(%d+,%d+%):%s*(.+)$")
		if matchedPath ~= nil then
			local normalized = normalizePath(matchedPath)
			currentFile = normalized
			local bucket = byFile[normalized]
			if bucket == nil then
				bucket = {}
				byFile[normalized] = bucket
			end
			table.insert(bucket, line)
		elseif currentFile ~= nil and line ~= "" and not isLogLine(line) then
			local bucket = byFile[currentFile]
			if bucket ~= nil then
				bucket[#bucket] = bucket[#bucket] .. "\n" .. line
			end
		else
			currentFile = nil
		end
	end

	return byFile
end

local function checkRejectedFiles(): ()
	local files = runtime.listFiles(REJECTED_DIR)
	if #files == 0 then
		error("No rejection case files found in " .. REJECTED_DIR, 2)
	end

	local args: { string } = { "analyze", "--flag:LuauSolverV2=true" }
	local expectedByFile: { [string]: string } = {}
	local filePaths: { string } = {}

	for _, fileName in ipairs(files) do
		local filePath = REJECTED_DIR .. "/" .. fileName
		local content = runtime.readFile(filePath)
		expectedByFile[filePath] = parseExpectedDiagnostic(content, filePath)
		table.insert(filePaths, filePath)
		table.insert(args, filePath)
	end

	local res = runtime.runCommand("luau-lsp", args)
	local output = res.stdout .. "\n" .. res.stderr
	local diagnosticsByFile = collectDiagnosticsByFile(output)

	local failures: { string } = {}
	for _, filePath in ipairs(filePaths) do
		local expected = expectedByFile[filePath]
		local fileDiagnostics = diagnosticsByFile[filePath]
		if fileDiagnostics == nil or #fileDiagnostics == 0 then
			table.insert(
				failures,
				string.format(
					"%s: expected %q, but luau-lsp reported no diagnostics",
					filePath,
					expected
				)
			)
		else
			local joined = table.concat(fileDiagnostics, "\n")
			if string.find(collapseWhitespace(joined), expected, 1, true) == nil then
				table.insert(
					failures,
					string.format("%s: expected %q, got:\n%s", filePath, expected, joined)
				)
			end
		end
	end

	if res.ok and #failures == 0 then
		table.insert(failures, "luau-lsp exited 0 despite rejected inference cases")
	end

	if #failures > 0 then
		error(
			string.format(
				"%d rejected inference case(s) failed:\n%s",
				#failures,
				table.concat(failures, "\n")
			),
			2
		)
	end
end

local suite: harness.TestSuite = {
	name = "type-inference",
	cases = {
		{
			name = "rejected inference cases produce expected luau-lsp diagnostics",
			run = checkRejectedFiles,
		},
	},
}

if not harness.isBatchMode() then
	harness.runSuites({ suite })
end

return suite
