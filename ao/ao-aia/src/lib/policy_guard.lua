---
-- PolicyGuard module for AO-AIA system
-- Enforces HTTP allowlist policies and security checks
---

local PolicyGuard = {}

---
-- Extract hostname from URL
-- @param url string - The URL to extract hostname from
-- @return string - The hostname
---
local function extractHostname(url)
    if not url or type(url) ~= "string" then
        return nil
    end
    
    -- Remove protocol
    local withoutProtocol = string.gsub(url, "^https?://", "")
    
    -- Extract hostname (before first slash or port)
    local hostname = string.match(withoutProtocol, "^([^/:%?]+)")
    
    return hostname and string.lower(hostname) or nil
end

---
-- Check if hostname matches allowlist patterns
-- @param hostname string - The hostname to check
-- @param allowlist table - Array of allowed hostname patterns
-- @return boolean - True if hostname is allowed
---
local function isHostnameAllowed(hostname, allowlist)
    if not allowlist or type(allowlist) ~= "table" then
        return true -- No allowlist means everything is allowed
    end
    
    if not hostname then
        return false
    end
    
    for _, pattern in ipairs(allowlist) do
        if type(pattern) == "string" then
            local lowerPattern = string.lower(pattern)
            
            -- Exact match
            if hostname == lowerPattern then
                return true
            end
            
            -- Wildcard match (*.example.com matches api.example.com)
            if string.sub(lowerPattern, 1, 2) == "*." then
                local domain = string.sub(lowerPattern, 3)
                if string.sub(hostname, -(#domain)) == domain then
                    -- Check that it's a subdomain, not just a suffix match
                    local prefix = string.sub(hostname, 1, #hostname - #domain)
                    if prefix == "" or string.sub(prefix, -1) == "." then
                        return true
                    end
                end
            end
            
            -- Domain match (example.com matches api.example.com)
            if string.sub(hostname, -(#lowerPattern + 1)) == "." .. lowerPattern then
                return true
            end
        end
    end
    
    return false
end

---
-- Validate URL against security policies
-- @param url string - The URL to validate
-- @return boolean, string - True if valid, error message if not
---
local function validateUrl(url)
    if not url or type(url) ~= "string" then
        return false, "Invalid URL"
    end
    
    -- Check protocol
    if not string.match(url, "^https?://") then
        return false, "Only HTTP and HTTPS protocols are allowed"
    end
    
    -- Check for suspicious patterns
    local suspiciousPatterns = {
        "localhost",
        "127%.%d+%.%d+%.%d+",
        "192%.168%.",
        "10%.",
        "172%.%d+%.",
        "169%.254%.",
        "::1",
        "file://",
        "ftp://",
        "data:",
        "javascript:"
    }
    
    local lowerUrl = string.lower(url)
    for _, pattern in ipairs(suspiciousPatterns) do
        if string.match(lowerUrl, pattern) then
            return false, "URL contains suspicious pattern: " .. pattern
        end
    end
    
    return true
end

---
-- Assert that HTTP request is allowed according to policy
-- @param url string - The URL to check
-- @param allowlist table - Optional allowlist of allowed hostnames
-- @return nil - Throws error if not allowed
---
function PolicyGuard.assertHttpAllowed(url, allowlist)
    -- Validate URL format and security
    local valid, errorMsg = validateUrl(url)
    if not valid then
        error("Policy violation: " .. errorMsg)
    end
    
    -- Extract hostname
    local hostname = extractHostname(url)
    if not hostname then
        error("Policy violation: Unable to extract hostname from URL")
    end
    
    -- Check against allowlist
    if not isHostnameAllowed(hostname, allowlist) then
        error("Policy violation: Hostname '" .. hostname .. "' is not in allowlist")
    end
end

---
-- Check if URL is allowed (non-throwing version)
-- @param url string - The URL to check
-- @param allowlist table - Optional allowlist of allowed hostnames
-- @return boolean, string - True if allowed, error message if not
---
function PolicyGuard.isHttpAllowed(url, allowlist)
    local success, errorMsg = pcall(function()
        PolicyGuard.assertHttpAllowed(url, allowlist)
    end)
    
    return success, errorMsg
end

---
-- Validate flow policy structure
-- @param policy table - The flow policy to validate
-- @return boolean, string - True if valid, error message if not
---
function PolicyGuard.validateFlowPolicy(policy)
    if not policy then
        return true
    end
    
    if type(policy) ~= "table" then
        return false, "Policy must be a table"
    end
    
    -- Validate httpAllowlist
    if policy.httpAllowlist then
        if type(policy.httpAllowlist) ~= "table" then
            return false, "httpAllowlist must be an array"
        end
        
        for i, item in ipairs(policy.httpAllowlist) do
            if type(item) ~= "string" then
                return false, "httpAllowlist[" .. i .. "] must be a string"
            end
        end
    end
    
    -- Validate redaction rules
    if policy.redact then
        if type(policy.redact) ~= "table" then
            return false, "redact must be an array"
        end
        
        for i, rule in ipairs(policy.redact) do
            if type(rule) ~= "table" then
                return false, "redact[" .. i .. "] must be a table"
            end
            
            if not rule.path or type(rule.path) ~= "string" then
                return false, "redact[" .. i .. "].path must be a string"
            end
            
            if not rule.strategy or (rule.strategy ~= "mask" and rule.strategy ~= "drop") then
                return false, "redact[" .. i .. "].strategy must be 'mask' or 'drop'"
            end
        end
    end
    
    -- Validate maxConcurrency
    if policy.maxConcurrency then
        if type(policy.maxConcurrency) ~= "number" or policy.maxConcurrency < 1 then
            return false, "maxConcurrency must be a positive number"
        end
    end
    
    return true
end

return PolicyGuard