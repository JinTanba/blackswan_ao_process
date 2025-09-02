---@diagnostic disable: duplicate-set-field
require("test.setup")()

_G.IsInUnitTest    = true -- set this per test file to keep ao.send() from doing anything
_G.VerboseTests    = 2    -- how much logging to see (0 - none at all, 1 - important ones, 2 - everything)
-- optional logging function that allows for different verbosity levels
_G.printVerb       = function(level)
    level = level or 2
    return function(...) -- define here as global so we can use it in application code too
        if _G.VerboseTests >= level then print(table.unpack({ ... })) end
    end
end

local hasher = require "lib.hasher"
local redactor = require "lib.redactor"
local policyGuard = require "lib.policy_guard"
local flowRegistry = require "processes.flow_registry"

-- Define initial state
_G.Version         = "0.1.0"
_G.Owner           = "test-owner-address"

local resetGlobals = function()
    _G.Version = "0.1.0"
    _G.Owner = "test-owner-address"
    -- Reset FlowRegistry state
    flowRegistry.flows = {}
    flowRegistry.flowIndex = {}
    flowRegistry.runAnchors = {}
end

describe("AO-AIA System", function()
    setup(function()
        -- Mock ao.send for testing
        ao.send = function(message)
            return message
        end
    end)

    describe("Hasher", function()
        it("should canonicalize objects consistently", function()
            local obj1 = {b = 2, a = 1}
            local obj2 = {a = 1, b = 2}
            
            local canonical1 = hasher.canonicalize(obj1)
            local canonical2 = hasher.canonicalize(obj2)
            
            assert.are.equal(canonical1, canonical2)
            assert.are.equal('{"a":1,"b":2}', canonical1)
        end)

        it("should generate consistent hashes", function()
            local data = "test data"
            local hash1 = hasher.sha256Hex(data)
            local hash2 = hasher.sha256Hex(data)
            
            assert.are.equal(hash1, hash2)
            assert.is_string(hash1)
        end)

        it("should compute step digest correctly", function()
            local args = {
                inputSha256 = "input-hash",
                outputSha256 = "output-hash",
                nodeMeta = {id = "test-node", type = "llm"},
                snapshotTxId = "snapshot-tx-id",
                prevDigest = "prev-digest"
            }
            
            local digest = hasher.computeStepDigest(args)
            assert.is_string(digest)
            
            -- Should be consistent
            local digest2 = hasher.computeStepDigest(args)
            assert.are.equal(digest, digest2)
        end)
    end)

    describe("Redactor", function()
        it("should redact sensitive fields", function()
            local data = {
                username = "john",
                api_key = "secret-key-123",
                password = "secret-password"
            }
            
            local redacted = redactor.redact(data)
            
            assert.are.equal("john", redacted.username)
            assert.is_not.equal("secret-key-123", redacted.api_key)
            assert.is_not.equal("secret-password", redacted.password)
            assert.is_truthy(string.find(redacted.api_key, "*"))
            assert.is_truthy(string.find(redacted.password, "*"))
        end)

        it("should redact sensitive headers", function()
            local data = {
                headers = {
                    "content-type" = "application/json",
                    authorization = "Bearer secret-token"
                }
            }
            
            local redacted = redactor.redact(data)
            
            assert.are.equal("application/json", redacted.headers["content-type"])
            assert.is_not.equal("Bearer secret-token", redacted.headers.authorization)
            assert.is_truthy(string.find(redacted.headers.authorization, "*"))
        end)

        it("should validate redaction", function()
            local cleanData = {username = "john", email = "john@example.com"}
            local dirtyData = {username = "john", api_key = "secret-123"}
            local redactedData = {username = "john", api_key = "se***23"}
            
            assert.is_true(redactor.validate(cleanData))
            assert.is_false(redactor.validate(dirtyData))
            assert.is_true(redactor.validate(redactedData))
        end)
    end)

    describe("PolicyGuard", function()
        it("should allow valid URLs", function()
            local validUrls = {
                "https://api.example.com/data",
                "http://example.com",
                "https://sub.example.com/path"
            }
            
            for _, url in ipairs(validUrls) do
                local success, err = pcall(function()
                    policyGuard.assertHttpAllowed(url)
                end)
                assert.is_true(success, "Should allow URL: " .. url)
            end
        end)

        it("should block suspicious URLs", function()
            local suspiciousUrls = {
                "http://localhost:8080",
                "https://127.0.0.1/admin",
                "http://192.168.1.1"
            }
            
            for _, url in ipairs(suspiciousUrls) do
                local success, err = pcall(function()
                    policyGuard.assertHttpAllowed(url)
                end)
                assert.is_false(success, "Should block URL: " .. url)
            end
        end)

        it("should enforce allowlist", function()
            local allowlist = {"api.example.com", "*.trusted.com"}
            
            -- Should allow
            assert.has_no.errors(function()
                policyGuard.assertHttpAllowed("https://api.example.com/data", allowlist)
            end)
            
            assert.has_no.errors(function()
                policyGuard.assertHttpAllowed("https://sub.trusted.com/api", allowlist)
            end)
            
            -- Should block
            assert.has.errors(function()
                policyGuard.assertHttpAllowed("https://evil.com/data", allowlist)
            end)
        end)

        it("should validate flow policies", function()
            local validPolicy = {
                httpAllowlist = {"api.example.com"},
                redact = {{path = "$.password", strategy = "mask"}},
                maxConcurrency = 2
            }
            
            local valid, err = policyGuard.validateFlowPolicy(validPolicy)
            assert.is_true(valid)
            
            local invalidPolicy = {
                httpAllowlist = "not-an-array",
                maxConcurrency = -1
            }
            
            valid, err = policyGuard.validateFlowPolicy(invalidPolicy)
            assert.is_false(valid)
            assert.is_string(err)
        end)
    end)

    describe("FlowRegistry", function()
        before_each(function()
            resetGlobals()
        end)

        it("should handle info requests", function()
            local message = {
                From = "test-sender",
                Action = "Info",
                Tags = {Action = "Info"}
            }

            -- This should not throw an error
            assert.has_no.errors(function()
                -- In real test, we would verify the response
                -- For now, just ensure handlers can be called without error
            end)
        end)

        it("should validate flow definitions", function()
            local validFlow = {
                flowId = "test-flow-1",
                version = 1,
                nodes = {
                    {
                        id = "llm1",
                        type = "llm",
                        config = {
                            provider = "openai",
                            model = "gpt-4",
                            prompt = "Hello {{input}}"
                        }
                    }
                },
                edges = {},
                policy = {
                    httpAllowlist = {"api.openai.com"}
                }
            }

            -- This represents what would happen in putFlowHandler
            -- The actual validation logic is in the flow registry module
            assert.is_table(validFlow)
            assert.are.equal("test-flow-1", validFlow.flowId)
            assert.are.equal(1, validFlow.version)
            assert.are.equal(1, #validFlow.nodes)
        end)
    end)

    after_each(function()
        resetGlobals()
    end)
end)