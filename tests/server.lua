-- Exercise production routes through the ESX callback using a deterministic clock.
local checks = 0
local function eq(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, ('%s: expected %s, got %s'):format(label, tostring(expected), tostring(actual)))
end

local function vec(x, y, z) return {x = x, y = y or 0, z = z or 0} end
local function fixture()
    local f = {
        now = 0, players = {}, handlers = {}, devices = {}, outbound = {}, timers = {},
        moves = 0, scans = 0, roll = 1, jobExists = true,
        vector3 = vec, math = setmetatable({}, {__index = math}), ESX = {},
        GetCurrentResourceName = function() return 'jonathan_tp' end,
    }
    setmetatable(f, {__index = _G})
    f.math.random = function(n) assert(f.roll <= n) return f.roll end
    f.GetGameTimer = function() return f.now end
    f.CreateThread = function(fn) f.tick = coroutine.wrap(fn) end
    f.Wait = function(delay) return coroutine.yield(delay) end
    f.AddEventHandler = function(event, fn)
        f.handlers[event] = f.handlers[event] or {}
        table.insert(f.handlers[event], fn)
    end
    f.RegisterNetEvent = f.AddEventHandler
    f.fire = function(event, id, ...)
        f.source = id
        for _, fn in ipairs(f.handlers[event]) do fn(...) end
    end
    f.GetPlayers = function()
        f.scans = f.scans + 1
        local ids = {}
        for id in pairs(f.players) do ids[#ids + 1] = tostring(id) end
        return ids
    end
    f.GetPlayerPed = function(id) return f.players[id] and f.players[id].ped or 0 end
    f.DoesEntityExist = function(ped) return ped ~= 0 and not ped.missing end
    f.GetEntityCoords = function(ped) return ped.pos end
    f.GetEntityHealth = function(ped) return ped.health end
    f.GetVehiclePedIsIn = function(ped) return ped.vehicle end
    f.GetEntityHeading = function(ped) return ped.heading end
    f.GetPlayerRoutingBucket = function(id) return f.players[id].bucket end
    f.SetEntityCoords = function(ped, x, y, z)
        f.moves = f.moves + 1
        if not f.ignoreMove then ped.pos = vec(x, y, z) end
    end
    f.SetEntityHeading = function(ped, heading) ped.heading = heading end
    f.TriggerClientEvent = function(event, id, ...)
        f.outbound[#f.outbound + 1] = {event, id, ...}
        if f.manual then return end
        if event == 'jonathan_tp:depart' then
            f.fire('jonathan_tp:progress', id, select(4,...), 'ready')
        elseif event == 'jonathan_tp:arriving' then
            f.fire('jonathan_tp:progress', id, (...), 'loaded')
        end
    end
    f.ESX.RegisterServerCallback = function(name, fn)
        assert(name == 'jonathan_tp:request')
        f.callback = fn
    end
    f.ESX.GetPlayerFromId = function(id) return f.players[id] end
    f.ESX.DoesJobExist = function() return f.jobExists end
    f.ESX.RegisterUsableItem = function(name, fn)
        assert(not f.devices[name], 'duplicate usable item')
        f.devices[name] = fn
    end
    f.add = function(id, pos)
        local p = {
            ped = {pos = pos, health = 200, vehicle = 0, heading = 23}, bucket = 0,
            group = 'user', job = {name = 'unemployed', grade = 0}, notices = {},
            items = {}, cash = 3000, identifier = 'private', debits = 0,
        }
        p.getName = function() return '<Guest>' end
        p.getGroup = function() return p.group end
        p.getInventoryItem = function(key) return p.items[key] and {count = p.items[key]} end
        p.getMoney = function() return p.cash end
        p.removeInventoryItem = function(key, n)
            p.debits = p.debits + 1
            p.items[key] = p.items[key] - n
        end
        p.addInventoryItem = function(key, n) p.items[key] = p.items[key] + n end
        p.setJob = function(name, grade) p.job = {name = name, grade = grade} end
        p.showNotification = function(s) p.notices[#p.notices + 1] = s end
        f.players[id] = p
        return p
    end
    for _, file in ipairs({'config.lua', 'server/access.lua', 'server/zones.lua', 'server.lua'}) do
        assert(loadfile(file, 't', f))()
    end
    f.entry = f.Config.Teleports[1]
    f.link = f.Config.Teleports[2]
    f.device = f.Config.TeleportItems[1]
    f.zones = f.Config.RestrictedZones
    f.p = f.add(1, f.entry.from.coords)
    f.request = function(action, args, interrupt)
        f.now = f.now + 500
        local reply
        local thread = coroutine.create(function()
            f.callback(1, function(result) assert(not reply) reply = result end, action, args)
        end)
        local step = 0
        repeat
            local ok, delay = coroutine.resume(thread)
            assert(ok, delay)
            if delay then
                f.now = f.now + delay
                step = step + 1
                if interrupt then interrupt(step) end
            end
        until coroutine.status(thread) == 'dead'
        return reply
    end
    f.tick()
    f.advance = function(ms) f.now = f.now + ms f.tick() end
    return f
end

local graduation = { gate = 1, side = 'from', session = 7 }
local outbound = { gate = 2, side = 'from', session = 8 }
local inbound = { gate = 2, side = 'to', session = 9 }
local device = { item = 1, destination = 1, session = 10 }

do
    local f = fixture()
    local p, key, gate = f.p, f.link.requiredItem, f.link.from.coords
    p.ped.pos, p.items[key], f.manual = gate, 20, true
    local function signal(ticket, phase, id) f.fire('jonathan_tp:progress', id or 1, ticket, phase) end
    local silent = f.request('travel', outbound)
    eq(silent.ok, false, 'no client confirmation')
    eq(f.moves, 0, 'missing departure leaves player in place')
    local old = f.outbound[1][6]
    local cancelled = f.request('travel', outbound, function(step)
        if step == 1 then
            local ticket = f.outbound[2][6]
            signal(old, 'ready')
            signal(ticket, 'ready', 2)
            signal(ticket, 'cancel')
            signal(ticket, 'ready')
        end
    end)
    eq(cancelled.message, '已取消傳送。', 'only this player can cancel this departure')
    eq(f.moves, 0, 'cancelled before moving')
    local timedOut = f.request('travel', outbound, function(step)
        if step == 1 then
            local ticket = f.outbound[3][6]
            signal(ticket, 'ready')
            signal(ticket, 'loaded')
        end
    end)
    eq(timedOut.ok, false, 'premature loading acknowledgement ignored')
    eq(f.moves, 2, 'missing collision result triggers rollback')
    eq(p.ped.pos.x, gate.x, 'restored departure position')
    eq(p.ped.heading, 23, 'restored heading')
    eq(p.debits, 0, 'no charge for cancellation or timeout')

    local ticket, arrivals = nil, 0
    f.now = 0xffffffff - 2000
    local result = f.request('travel', outbound, function(step)
        if step == 1 then
            ticket = f.outbound[#f.outbound][6]
            signal(ticket, 'ready')
        end
        f.now = f.now & 0xffffffff
        if f.moves == 2 then return end
        eq(step > 30, true, 'server enforces full countdown across timer wrap')
        arrivals = arrivals + 1
        eq(p.debits, 0, 'loading never charges')
        if arrivals == 1 then
            signal(old, 'loaded')
            signal(ticket, 'loaded', 2)
        elseif arrivals == 3 then
            signal(ticket, 'loaded')
            signal(ticket, 'loaded')
        end
    end)
    eq(arrivals, 3, 'waited for matching load')
    eq(result.ok, true, 'loaded after a delay')
    eq(p.debits, 1, 'charged once')
    eq(p.items[key], 10, 'exact fare')
end

for _, interruption in ipairs({'stop', 'disconnect', 'lost job', 'lost fare', 'new bucket'}) do
    local f = fixture()
    local p, gate, key = f.p, f.link.from.coords, f.link.requiredItem
    p.ped.pos, p.items[key] = gate, 10
    f.link.requiredJob = {name = 'unemployed', grade = 0}
    local reply = f.request('travel', outbound, function()
        if f.moves ~= 1 then return end
        if interruption == 'stop' then f.fire('onResourceStop', 1, 'jonathan_tp')
        elseif interruption == 'disconnect' then
            f.fire('playerDropped', 1)
            f.add(1, vec(500))
        elseif interruption == 'lost job' then p.setJob('other', 1)
        elseif interruption == 'lost fare' then p.items[key] = 0
        else p.bucket = 9 end
    end)
    eq(p.debits, 0, 'no charge after ' .. interruption)
    if interruption == 'disconnect' then
        eq(reply, nil, 'no reply to replacement')
        eq(f.players[1].ped.pos.x, 500, 'never move a reused player ID')
    elseif interruption == 'new bucket' then
        eq(f.moves, 1, 'no rollback across buckets')
    else
        eq(p.ped.pos.x, gate.x, 'return to departure after ' .. interruption)
    end
end

do
    local f = fixture()
    for _, args in ipairs({
        {}, {gate = 1, side = 'to', session = 1}, {gate = '1', side = 'from', session = 1},
        {gate = 2, item = 1}, {gate = -1}, {gate = 1, side = 'from', session = {}},
        {item = 1, destination = 0, session = 5}, {item = 1.1, destination = 1, session = 5},
        {gate = {requiredItem = false, changeJob = {}}, side = 'from'},
    }) do eq(f.request('travel', args).ok, false, 'invalid route') end
    eq(f.request('unknown', {}).ok, false, 'unknown action')
    eq(f.request('travel', false).ok, false, 'malformed payload')
    eq(f.moves, 0, 'no movement from bad requests')
    local immediate
    f.callback(1, function(result) immediate = result end, 'travel', graduation)
    eq(immediate.ok, false, 'per-player throttle')
    f.p.cash = 2999
    eq(f.request('travel', graduation).ok, false, 'cash threshold')
    f.p.cash, f.p.job.grade = 3000, 1
    eq(f.request('travel', graduation).ok, false, 'wrong grade')
    f.p.job.grade, f.p.ped.vehicle = 0, 12
    eq(f.request('travel', graduation).ok, false, 'vehicle')
    f.p.ped.vehicle, f.p.ped.health = 0, 0
    eq(f.request('travel', graduation).ok, false, 'dead')
    f.p.ped.health, f.jobExists = 200, false
    eq(f.request('travel', graduation).ok, false, 'unregistered job')
    f.jobExists, f.p.ped.pos = true, vec(0)
    eq(f.request('travel', graduation).ok, false, 'out of range')
    eq(#f.outbound, 0, 'no denied departure effect')
end

for _, roll in ipairs({1, 60, 61, 100}) do
    local f = fixture()
    f.roll = roll
    local reply = f.request('travel', {
        gate = 1, side = 'from', session = 101, coords = vec(0), changeJob = {name = 'override'},
    })
    local dest = f.entry.to.locations[roll <= 60 and 1 or 2]
    eq(reply.ok, true, 'weighted route')
    eq(f.p.ped.pos.x, dest.coords.x, 'server-selected coordinates')
    eq(f.p.ped.heading, dest.heading, 'arrival heading')
    eq(f.p.cash, 3000, 'graduation checks only')
    eq(f.p.job.name, 'unemployed', 'server job')
    eq(f.p.job.grade, 1, 'grade after arrival')
    eq(f.outbound[1][1], 'jonathan_tp:depart', 'departure event')
    eq(f.outbound[1][5], 101, 'session echoed')
end

do
    local f = fixture()
    local p = f.p
    local key = f.link.requiredItem
    p.ped.pos, p.items[key] = f.link.from.coords, 9
    eq(f.request('travel', outbound).ok, false, 'insufficient item count')
    p.items[key] = 20
    local normal = f.request('travel', outbound, function(step)
        if step == 1 then
            eq(f.request('travel', outbound).ok, false, 'in-flight request rejected')
        end
        eq(p.debits, 0, 'no upfront charge')
    end)
    eq(normal.ok, true, 'forward trip')
    eq(p.items[key], 10, 'exact cost')
    eq(p.ped.pos.x, f.link.to.coords.x, 'forward endpoint')
    eq(f.request('travel', inbound).ok, true, 'return trip')
    eq(p.ped.pos.x, f.link.from.coords.x, 'reverse endpoint')
    eq(p.items[key], 0, 'return cost')
    eq(p.debits, 2, 'one debit per successful trip')
end

do
    local f = fixture()
    local p, key = f.p, f.link.requiredItem
    p.ped.pos, p.items[key] = f.link.from.coords, 10
    local function lost(step) if step == 1 then p.items[key] = 0 end end
    eq(f.request('travel', outbound, lost).ok, false, 'item lost before movement')
    eq(f.moves, 0, 'revalidation before moving')
    p.items[key], f.ignoreMove = 10, true
    eq(f.request('travel', outbound).ok, false, 'arrival timeout')
    eq(p.debits, 0, 'timeout never consumes fare')
    f.ignoreMove = false
    p.removeInventoryItem = function() end
    eq(f.request('travel', outbound).ok, false, 'inventory rejected')
    eq(p.ped.pos.x, f.link.from.coords.x, 'failed debit returns to origin')
    p.ped.pos = f.entry.from.coords
    f.ignoreMove = true
    eq(f.request('travel', graduation).ok, false, 'graduation movement timeout')
    eq(p.job.grade, 0, 'job retained on timeout')
end

do
    local f = fixture()
    local p, key = f.p, f.link.requiredItem
    p.ped.pos, p.items[key] = f.link.from.coords, 10
    f.link.changeJob = { name = 'custom', grade = 1 }
    p.setJob = function() end
    eq(f.request('travel', outbound).ok, false, 'job adapter rejected')
    eq(p.items[key], 10, 'failed job change returned item')
    eq(p.ped.pos.x, f.link.from.coords.x, 'failed job change restored position')
    local result = f.request('travel', outbound, function(step)
        if step == 1 then
            f.fire('playerDropped', 1)
            f.add(1, f.link.from.coords)
        end
    end)
    eq(result, nil, 'disconnect drops stale callback')
    eq(f.players[1].debits, 0, 'no debit on reused source')
    eq(f.players[1].ped.pos.x, f.link.from.coords.x, 'no move on reused source')
end

do
    local f = fixture()
    local p, key = f.p, f.device.itemName
    p.ped.pos, p.job.grade = vec(0), 1
    eq(f.request('travel', device).ok, false, 'item must be owned')
    eq(f.request('roster', {item = 1}).ok, false, 'roster authorization')
    f.devices[key](1)
    eq(#f.outbound, 0, 'device possession required to open')
    p.items[key] = 1
    f.devices[key](1)
    eq(f.outbound[1][1], 'jonathan_tp:item', 'usable device')
    eq(f.request('travel', device).ok, true, 'instructor can enter')
    eq(p.ped.pos.x, f.device.destinations[1].coords.x, 'instructor destination')
    eq(p.items[key], 1, 'reusable device preserved')
    local r = f.request('roster', {item = 1})
    eq(#r.zones, 1, 'read-only role sees one zone')
    eq(r.zones[1].players[1].identifier, nil, 'no persistent identifier')
    eq(f.request('zones', {}).ok, false, 'instructor cannot read all zones')
    eq(f.request('eject', {player = 1, zone = 1}).ok, false, 'instructor cannot eject')
    local item = f.zones[2].requiredItems[1].name
    p.items[item] = 1
    f.devices[item](1)
    eq(f.outbound[#f.outbound][1], 'jonathan_tp:waypoint', 'registered pass')
    eq(f.outbound[#f.outbound][3], 2, 'waypoint zone index')
    eq(p.items[item], 1, 'pass retained')
end

do
    local f = fixture()
    local p, zone = f.p, f.zones[2]
    p.ped.pos, p.group = vec(0), 'admin'
    local target = f.add(2, zone.center)
    f.add(3, zone.center).bucket = 77
    local reply = f.request('zones', {})
    eq(#reply.zones, #f.zones, 'all admin zones')
    eq(f.scans, 1, 'single roster scan')
    eq(#reply.zones[2].players, 1, 'routing bucket privacy')
    eq(f.request('eject', {player = 2, zone = 1}).ok, false, 'target outside selected zone')
    eq(f.request('eject', {player = 3, zone = 2}).ok, false, 'no cross-bucket movement')
    eq(f.request('eject', {player = 2, zone = 2}).ok, true, 'verified ejection')
    eq(target.ped.pos.x, zone.exitCoords.x, 'server exit coordinate')
end

do
    local f = fixture()
    local p, a, b = f.p, f.zones[2], f.zones[3]
    p.ped.pos = a.center
    f.advance(1000)
    eq(#p.notices, 1, 'one grace warning')
    f.advance(4999)
    eq(f.moves, 0, 'full grace period')
    p.items[a.requiredItems[2].name] = 1
    f.advance(1)
    eq(f.moves, 0, 'alternative invitation cancels removal')
    p.items = {}
    f.advance(1000)
    p.ped.pos = b.center
    f.advance(5000)
    eq(f.moves, 0, 'new zone receives new deadline')
    f.advance(5000)
    eq(p.ped.pos.x, b.exitCoords.x, 'exit matches current violation')
    p.ped.pos, p.job.name = f.zones[1].center, 'police'
    f.advance(1000)
    f.advance(5000)
    eq(f.moves, 1, 'configured job bypass')
    p.job.name = 'other'
    f.advance(1000)
    p.ped.pos = vec(0)
    f.advance(5000)
    eq(f.moves, 1, 'leaving cancels ejection')
end

do
    -- Model ESX imports that deserialize a new xPlayer snapshot on each call.
    local f = fixture()
    f.ESX.GetPlayerFromId = function(id)
        local snapshot = {}
        for k, v in pairs(f.players[id]) do snapshot[k] = v end
        return snapshot
    end
    local reply = f.request('travel', graduation, function(step)
        if step == 1 then f.p.setJob('other', 2) end
    end)
    eq(reply.ok, false, 'job changed during countdown')
    eq(f.moves, 0, 'stale eligibility does not move player')
    f.p.setJob('unemployed', 0)
    eq(f.request('travel', graduation).ok, true, 'fresh ESX snapshots preserve session')
    eq(f.p.job.grade, 1, 'fresh grade verified')
    f.p.ped.pos = f.zones[1].center
    f.advance(1000)
    f.advance(5000)
    eq(f.p.ped.pos.x, f.zones[1].exitCoords.x, 'new snapshot retains zone deadline')
end

do
    local f = fixture()
    local reply = f.request('travel', graduation, function(step)
        if step == 1 then f.p.bucket = 7 end
    end)
    eq(reply.ok, false, 'routing bucket changed during countdown')
    eq(f.moves, 0, 'no movement across instances')
    local p = f.p
    local stale = f.request('travel', graduation, function(step)
        if step == 1 then
            f.add(1, p.ped.pos).identifier = 'replacement'
        end
    end)
    eq(stale, nil, 'new character never receives prior callback')
    eq(f.moves, 0, 'new character never receives prior movement')
end

print(('%d teleport server checks passed'):format(checks))
