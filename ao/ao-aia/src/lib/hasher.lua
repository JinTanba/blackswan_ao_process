---
-- Hasher module for AO-AIA system
-- Provides JCS canonicalization, SHA-256 hashing, and digest chain computation
---

local json = require('json')

local Hasher = {}

-- Constants
local APP_NAME = 'ao-aia'
local SPEC_VERSION = 'v1'

---
-- Canonicalize JSON using JSON Canonical Serialization (JCS) rules
-- @param input any - The input to canonicalize
-- @return string - The canonical JSON string
---
function Hasher.canonicalize(input)
    -- Simple implementation - in production, use proper JCS library
    -- This ensures consistent field ordering and formatting
    if type(input) == "table" then
        -- Sort keys for consistent output
        local sortedKeys = {}
        for k, _ in pairs(input) do
            table.insert(sortedKeys, k)
        end
        table.sort(sortedKeys)
        
        local result = {}
        for _, k in ipairs(sortedKeys) do
            local value = input[k]
            if type(value) == "table" then
                value = Hasher.canonicalize(value)
            elseif type(value) == "string" then
                value = '"' .. value .. '"'
            end
            table.insert(result, '"' .. k .. '":' .. tostring(value))
        end
        return '{' .. table.concat(result, ',') .. '}'
    elseif type(input) == "string" then
        return '"' .. input .. '"'
    else
        return tostring(input)
    end
end

---
-- Compute SHA-256 hash of data
-- @param data string|table - The data to hash
-- @return string - The hex-encoded SHA-256 hash
---
function Hasher.sha256Hex(data)
    local dataString = data
    if type(data) == "table" then
        dataString = json.encode(data)
    end
    
    -- In AO environment, use the crypto module
    if ao and ao.crypto then
        return ao.crypto.utils.digest.sha256(dataString)
    else
        -- Fallback for testing - use a simple hash function
        local hash = 0
        for i = 1, #dataString do
            hash = (hash * 31 + string.byte(dataString, i)) % (2^32)
        end
        return string.format("%08x", hash)
    end
end

---
-- Compute step digest for the digest chain
-- @param args table - Arguments containing inputSha256, outputSha256, nodeMeta, snapshotTxId, prevDigest
-- @return string - The computed step digest
---
function Hasher.computeStepDigest(args)
    local stepCore = {
        inputSha256 = args.inputSha256,
        outputSha256 = args.outputSha256,
        nodeMeta = args.nodeMeta,
        snapshotTxId = args.snapshotTxId
    }
    
    local stepCoreCanonical = Hasher.canonicalize(stepCore)
    local prevDigest = args.prevDigest or ""
    local combined = stepCoreCanonical .. prevDigest
    
    return Hasher.sha256Hex(combined)
end

---
-- Generate a ULID-like identifier
-- @return string - A unique identifier
---
function Hasher.generateId()
    local timestamp = os.time()
    local random = math.random(100000, 999999)
    return string.format("%d_%d", timestamp, random)
end

return Hasher