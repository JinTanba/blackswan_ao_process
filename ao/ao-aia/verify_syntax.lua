#!/usr/bin/env lua

-- Simple syntax verification for AO-AIA modules
-- This checks if the Lua files can be parsed without dependencies

print("Verifying AO-AIA Lua syntax...")

-- Mock dependencies for syntax checking
local mockAo = {
    id = "test-process",
    send = function() end,
    crypto = {
        utils = {
            digest = {
                sha256 = function() return "mock-hash" end
            }
        }
    }
}

local mockHandlers = {
    add = function() end,
    utils = {
        hasMatchingTag = function() return function() return true end end
    }
}

-- Create global environment
_G.ao = mockAo
_G.Handlers = mockHandlers
_G.Owner = "test-owner"

-- Mock JSON module
local json = {
    encode = function(obj) return "encoded" end,
    decode = function(str) return {} end
}
package.loaded['json'] = json

-- List of files to check
local files = {
    "src/lib/hasher.lua",
    "src/lib/redactor.lua", 
    "src/lib/policy_guard.lua",
    "src/processes/flow_registry.lua",
    "src/processes/run_process.lua",
    "src/processes/llm_adapter.lua",
    "src/processes/http_adapter.lua",
    "src/main.lua",
    "src/run_main.lua",
    "src/llm_adapter_main.lua",
    "src/http_adapter_main.lua"
}

local errors = 0

for _, file in ipairs(files) do
    print("Checking " .. file .. "...")
    
    local f = io.open(file, "r")
    if not f then
        print("  ERROR: Could not open " .. file)
        errors = errors + 1
    else
        local content = f:read("*all")
        f:close()
        
        local chunk, err = load(content, file)
        if not chunk then
            print("  SYNTAX ERROR: " .. err)
            errors = errors + 1
        else
            print("  OK")
            -- Try to execute for basic runtime checks
            local success, runtime_err = pcall(chunk)
            if not success and not string.match(runtime_err, "module") then
                print("  RUNTIME WARNING: " .. runtime_err)
            end
        end
    end
end

print("\nSyntax verification complete.")
print("Files checked: " .. #files)
print("Errors found: " .. errors)

if errors == 0 then
    print("✅ All files pass syntax check!")
    os.exit(0)
else
    print("❌ Found " .. errors .. " errors")
    os.exit(1)
end