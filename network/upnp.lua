local socket = require "socket"
local http = require "socket.http"
local url = require "socket.url"

-- Asking the home router to forward a port(UPnP, what most online games use): the router is found by a question to
-- the whole home network(SSDP), its description lists its services, and the one for its internet side takes the
-- requests(SOAP, small XML messages over http). Plain functions that wait for answers, so the game runs them on a
-- thread(see network/portForwardThread), never in a frame
-- What the router says is not trusted: only an address inside the home network is spoken to, the one that answered
local Upnp = {}

local ASK_ADDRESS, ASK_PORT = "239.255.255.250", 1900      -- Where every UPnP device on a network listens
local TARGETS = {       -- What to ask for, routers answer to one or another
    "urn:schemas-upnp-org:device:InternetGatewayDevice:1",
    "urn:schemas-upnp-org:device:InternetGatewayDevice:2",
    "urn:schemas-upnp-org:service:WANIPConnection:1",
    "urn:schemas-upnp-org:service:WANPPPConnection:1",
}
local ANSWER_WAIT = 3           -- Seconds to wait for routers to answer
local HTTP_TIMEOUT = 2          -- Seconds a router may take for one request
local MAX_BODY = 256 * 1024     -- Bytes read of an answer, a description is a few kilobytes

-- The router's error numbers that are handled
local ONLY_PERMANENT = 725      -- It cant close a port by itself after a time
local CONFLICT = 718            -- The port has a rule already. One made on the router's own page often isnt listed here


function Upnp.isPrivate(address)
    -- Whether an address is inside some network and not on the internet: a home's, or one an internet provider
    -- shares between many homes(100.64 to 100.127)
    local a, b, c, d = tostring(address):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    a, b = tonumber(a), tonumber(b)
    if a == nil then
        return false
    end
    return a == 10 or a == 127 or a == 0 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168)
        or (a == 169 and b == 254) or (a == 100 and b >= 64 and b <= 127)
end


function Upnp.value(xml, name)
    -- The text of the first <name> in an answer, nil when it isnt there
    xml = xml or ""
    local found = xml:match("<" .. name .. ">%s*(.-)%s*</" .. name .. ">")
        or xml:match("<" .. name .. "%s[^>]*>%s*(.-)%s*</" .. name .. ">")      -- Some routers put a type in the tag
    if found == nil then
        return nil
    end
    return (found:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end


function Upnp.location(answer, from)
    -- Where a router that answered keeps its description, nil when that isnt on the router itself
    local location = answer:match("\r?\n[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:%s*(%S+)")
    local parsed = location ~= nil and url.parse(location) or nil
    if parsed == nil or parsed.scheme ~= "http" or parsed.host ~= from or not Upnp.isPrivate(from) then
        return nil
    end
    return location
end


function Upnp.services(description, location)
    -- The services in a router's description that forward ports: {type, control(the address requests go to)}
    local found = {}
    local host = url.parse(location).host
    local base = Upnp.value(description, "URLBase")
    if base == nil or base == "" then
        base = location
    end
    for service in description:gmatch("<service>(.-)</service>") do
        local kind, control = Upnp.value(service, "serviceType"), Upnp.value(service, "controlURL")
        if kind ~= nil and control ~= nil and (kind:find(":WANIPConnection:", 1, true) or kind:find(":WANPPPConnection:", 1, true)) then
            local address = url.absolute(base, control)
            local parsed = url.parse(address)
            if parsed ~= nil and parsed.scheme == "http" and parsed.host == host then
                table.insert(found, {type = kind, control = address, host = host})
            end
        end
    end
    return found
end


function Upnp.message(service, action, fields)
    -- The XML of one request, fields is a list of {name, value} as routers want them in order
    local parts = {}
    for i, field in ipairs(fields or {}) do
        local value = tostring(field[2]):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
        table.insert(parts, "<" .. field[1] .. ">" .. value .. "</" .. field[1] .. ">")
    end
    return '<?xml version="1.0"?>\r\n'
        .. '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        .. "<s:Body><u:" .. action .. ' xmlns:u="' .. service.type .. '">' .. table.concat(parts)
        .. "</u:" .. action .. "></s:Body></s:Envelope>\r\n"
end


local function request(address, body, headers)
    -- One http request to the router, returns the answer's text and its code, nil when nothing answered
    http.TIMEOUT = HTTP_TIMEOUT
    local parts, size = {}, 0
    local sent = false
    local ok, code = http.request({
        url = address,
        method = body ~= nil and "POST" or "GET",
        headers = headers,
        redirect = false,
        source = body ~= nil and function()
            if sent then
                return nil
            end
            sent = true
            return body
        end or nil,
        sink = function(chunk)
            if chunk ~= nil then
                size = size + #chunk
                if size > MAX_BODY then
                    return nil, "too long"
                end
                table.insert(parts, chunk)
            end
            return 1
        end,
    })
    if not ok then
        return nil
    end
    return table.concat(parts), code
end


local function ask(service, action, fields)
    -- Asks a service to do something, returns its answer, or nil and the router's error number(nil when it was silent)
    local body = Upnp.message(service, action, fields)
    local answer, code = request(service.control, body, {
        ["content-type"] = 'text/xml; charset="utf-8"',
        ["content-length"] = tostring(#body),
        ["soapaction"] = '"' .. service.type .. "#" .. action .. '"',
    })
    if answer ~= nil and code == 200 then
        return answer
    end
    return nil, tonumber(Upnp.value(answer, "errorCode"))
end


function Upnp.localAddress(towards)
    -- This computer's address on the network that leads to an address, nil with no network. Nothing is sent: setting
    -- where a udp socket talks to only makes the system pick the way there
    local udp = socket.udp()
    local address = nil
    if udp:setpeername(towards or "8.8.8.8", 9) then
        address = udp:getsockname()
    end
    udp:close()
    if address == "0.0.0.0" then
        return nil
    end
    return address
end


function Upnp.discover(cancelled)
    -- Every port forwarding service of the routers that answer, cancelled() stops the wait early
    local own = Upnp.localAddress()
    if own == nil then
        return {}
    end
    local udp = socket.udp()
    -- Asked from the address that leads to the internet: a computer with virtual networks(VMware, Docker, a VPN)
    -- would otherwise often ask on one of those, where no router listens
    udp:setsockname(own, 0)
    pcall(udp.setoption, udp, "ip-multicast-if", own)
    udp:settimeout(0.2)
    for round = 1, 2 do         -- Twice, udp can lose one
        for i, target in ipairs(TARGETS) do
            udp:sendto("M-SEARCH * HTTP/1.1\r\nHOST: " .. ASK_ADDRESS .. ":" .. ASK_PORT
                .. '\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: ' .. target .. "\r\n\r\n", ASK_ADDRESS, ASK_PORT)
        end
    end

    local services, seen = {}, {}
    local giveUp = socket.gettime() + ANSWER_WAIT
    while socket.gettime() < giveUp and #services == 0 and not (cancelled ~= nil and cancelled()) do
        local answer, from = udp:receivefrom()
        local location = answer ~= nil and Upnp.location(answer, from) or nil
        if location ~= nil and not seen[location] then
            seen[location] = true
            local description, code = request(location)
            if description ~= nil and code == 200 then
                services = Upnp.services(description, location)
            end
        end
    end
    udp:close()
    return services
end


local function existing(service, port)
    -- The forwarding a router already has for a udp port: {client, description}, nil when there is none
    local answer = ask(service, "GetSpecificPortMappingEntry",
        {{"NewRemoteHost", ""}, {"NewExternalPort", port}, {"NewProtocol", "UDP"}})
    if answer == nil then
        return nil
    end
    return {client = Upnp.value(answer, "NewInternalClient"), description = Upnp.value(answer, "NewPortMappingDescription")}
end


function Upnp.unmap(service, port)
    return ask(service, "DeletePortMapping",
        {{"NewRemoteHost", ""}, {"NewExternalPort", port}, {"NewProtocol", "UDP"}}) ~= nil
end


function Upnp.map(service, port, name, lease)
    -- Forwards a udp port to this computer for lease seconds, name is what the router lists it as. Returns a table:
    --   ok       whether players on the internet can get through now
    --   ours     whether this made the forwarding, only then may it be removed(one the player set up by hand stays)
    --   address  the router's address on the internet, when it says
    --   reason   why not ok: "refused", "taken"(by: another computer has the port), "rule"(the router has a rule for
    --            the port and doesnt say where it leads, maybe here) or "shared"(the router has no
    --            internet address of its own, so nothing it forwards is reached from outside)
    local own = Upnp.localAddress(service.host)
    if own == nil then
        return {ok = false, reason = "refused"}
    end
    local address = Upnp.value(ask(service, "GetExternalIPAddress"), "NewExternalIPAddress")
    if address == "" or address == "0.0.0.0" then
        address = nil
    end
    if address ~= nil and Upnp.isPrivate(address) then
        return {ok = false, reason = "shared"}
    end

    local entry = existing(service, port)
    if entry ~= nil and entry.client ~= nil and entry.client ~= "" then
        if entry.client ~= own then
            return {ok = false, reason = "taken", by = entry.client}
        elseif entry.description ~= name then
            return {ok = true, ours = false, address = address}     -- Forwarded by hand before
        end
    end

    local function add(seconds)
        return ask(service, "AddPortMapping", {
            {"NewRemoteHost", ""}, {"NewExternalPort", port}, {"NewProtocol", "UDP"}, {"NewInternalPort", port},
            {"NewInternalClient", own}, {"NewEnabled", 1}, {"NewPortMappingDescription", name},
            {"NewLeaseDuration", seconds},
        })
    end
    local answer, problem = add(lease)
    if answer == nil and problem == ONLY_PERMANENT then
        answer, problem = add(0)
    end
    if answer == nil then
        return {ok = false, reason = problem == CONFLICT and "rule" or "refused", address = address}
    end
    return {ok = true, ours = true, address = address}
end


return Upnp
