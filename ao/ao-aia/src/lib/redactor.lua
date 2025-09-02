---
-- Redactor module for AO-AIA system  
-- Removes or masks sensitive information from data before storage
---

local json = require('json')

local Redactor = {}

-- Sensitive field patterns to redact
local SENSITIVE_PATTERNS = {
    "api[_-]?key",
    "auth",
    "token", 
    "password",
    "secret",
    "private",
    "credential"
}

-- Sensitive header patterns
local SENSITIVE_HEADERS = {
    "authorization",
    "cookie",
    "set-cookie",
    "x-api-key",
    "x-auth-token"
}

---
-- Check if a key matches sensitive patterns
-- @param key string - The key to check
-- @return boolean - True if the key is sensitive
---
local function isSensitiveKey(key)
    if not key then return false end
    
    local lowerKey = string.lower(tostring(key))
    for _, pattern in ipairs(SENSITIVE_PATTERNS) do
        if string.match(lowerKey, pattern) then
            return true
        end
    end
    return false
end

---
-- Check if a header is sensitive
-- @param header string - The header name to check
-- @return boolean - True if the header is sensitive
---
local function isSensitiveHeader(header)
    if not header then return false end
    
    local lowerHeader = string.lower(tostring(header))
    for _, sensitiveHeader in ipairs(SENSITIVE_HEADERS) do
        if lowerHeader == sensitiveHeader or string.match(lowerHeader, sensitiveHeader) then
            return true
        end
    end
    return false
end

---
-- Mask a value
-- @param value any - The value to mask
-- @return string - The masked value
---
local function maskValue(value)
    local str = tostring(value)
    if #str <= 4 then
        return "****"
    else
        return string.sub(str, 1, 2) .. string.rep("*", #str - 4) .. string.sub(str, -2)
    end
end

---
-- Apply redaction rules to a table recursively
-- @param data table - The data to redact
-- @param rules table - Array of redaction rules with path and strategy
-- @return table - The redacted data
---
local function applyRedactionRules(data, rules)
    if not rules or type(rules) ~= "table" then
        return data
    end
    
    local result = {}
    for k, v in pairs(data) do
        result[k] = v
    end
    
    for _, rule in ipairs(rules) do
        if rule.path and rule.strategy then
            -- Simple JSONPath-like implementation for common cases
            local path = rule.path
            if string.match(path, "^%$%.(.+)$") then
                local field = string.match(path, "^%$%.(.+)$")
                if result[field] ~= nil then
                    if rule.strategy == "mask" then
                        result[field] = maskValue(result[field])
                    elseif rule.strategy == "drop" then
                        result[field] = nil
                    end
                end
            end
        end
    end
    
    return result
end

---
-- Redact sensitive information from data
-- @param body any - The data to redact
-- @param rules table - Optional redaction rules
-- @return any - The redacted data
---
function Redactor.redact(body, rules)
    if not body then return body end
    
    local result = body
    
    -- Apply custom rules first
    if rules then
        result = applyRedactionRules(result, rules)
    end
    
    -- Apply default sensitive field redaction
    if type(result) == "table" then
        local redacted = {}
        for k, v in pairs(result) do
            if isSensitiveKey(k) then
                redacted[k] = maskValue(v)
            elseif k == "headers" and type(v) == "table" then
                -- Special handling for HTTP headers
                local redactedHeaders = {}
                for headerName, headerValue in pairs(v) do
                    if isSensitiveHeader(headerName) then
                        redactedHeaders[headerName] = maskValue(headerValue)
                    else
                        redactedHeaders[headerName] = headerValue
                    end
                end
                redacted[k] = redactedHeaders
            elseif type(v) == "table" then
                redacted[k] = Redactor.redact(v, rules)
            else
                redacted[k] = v
            end
        end
        return redacted
    end
    
    return result
end

---
-- Validate that redaction has been applied
-- @param body any - The data to validate
-- @return boolean - True if the data is safe to store
---
function Redactor.validate(body)
    if not body or type(body) ~= "table" then
        return true
    end
    
    for k, v in pairs(body) do
        if isSensitiveKey(k) and not string.match(tostring(v), "%*") then
            -- Found unredacted sensitive data
            return false
        end
        
        if k == "headers" and type(v) == "table" then
            for headerName, headerValue in pairs(v) do
                if isSensitiveHeader(headerName) and not string.match(tostring(headerValue), "%*") then
                    return false
                end
            end
        end
        
        if type(v) == "table" and not Redactor.validate(v) then
            return false
        end
    end
    
    return true
end

return Redactor