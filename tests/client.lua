-- Run client.lua with a deterministic FiveM clock and delayed ESX replies.
local checks = 0
local function eq(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ': ' .. tostring(actual) .. ' ~= ' .. tostring(expected))
end

local vec = {}
local function vector3(x, y, z) return setmetatable({x = x, y = y, z = z}, vec) end
vec.__sub = function(a,b) return vector3(a.x-b.x, a.y-b.y, a.z-b.z) end
vec.__len = function(a) return math.sqrt(a.x*a.x + a.y*a.y + a.z*a.z) end

local function client()
    local events, callbacks, commands, timers = {}, {}, {}, {}
    local c = setmetatable({
        now = 0, source = 65535, loaded = true, foot = true, focused = false,
        replies = {}, messages = {}, events = events, vector3 = vector3,
        signals = {}, frozen = false, freezeCount = 0, rider = 7,
        position = vector3(0, 0, 0), scans = 0, blips = 0, removed = 0, faded = false,
    }, {__index = _G})
    local function ignore() end
    c.ESX = {
        IsPlayerLoaded = function() return c.loaded end,
        ShowNotification = function(text) c.notice = text end,
        TriggerServerCallback = function(name, answer, action, payload)
            assert(name == 'jonathan_tp:request')
            c.replies[#c.replies + 1] = { answer = answer, action = action, payload = payload }
        end,
    }
    c.RegisterCommand = function(name, fn) commands[name] = fn end
    c.RegisterNetEvent = function(name, fn) events[name] = fn end
    c.AddEventHandler = c.RegisterNetEvent
    c.RegisterNUICallback = function(name, fn) callbacks[name] = fn end
    c.CreateThread = function(fn) c.poll = coroutine.wrap(fn) end
    c.Wait = coroutine.yield
    c.GetGameTimer = function() return c.now end
    c.SetTimeout = function(delay, fn) timers[#timers+1] = { at = c.now + delay, run = fn } end
    c.GetCurrentResourceName = function() return 'jonathan_tp' end
    c.IsControlJustPressed = function(_, key) return key == 38 and c.pressed end
    c.IsPauseMenuActive = function() return false end
    c.IsNuiFocused = function() return c.focused end
    c.SetNuiFocus = function(mouse, keys) assert(mouse == keys) c.focused = mouse end
    c.SendNUIMessage = function(msg) c.messages[#c.messages + 1] = msg end
    c.PlayerPedId = function() return c.rider end
    c.DoesEntityExist = function(id) return id == 7 end
    c.IsEntityDead = function() return false end
    c.IsPedOnFoot = function() return c.foot end
    c.GetEntityCoords = function() c.scans = c.scans + 1 return c.position end
    c.SetNewWaypoint = function(x, y) c.pin = vector3(x, y, 0) end
    c.AddBlipForCoord = function() c.blips = c.blips + 1 return c.blips end
    for _, key in ipairs({'SetBlipSprite', 'SetBlipDisplay', 'SetBlipScale', 'SetBlipColour',
        'SetBlipAsShortRange', 'BeginTextCommandSetBlipName', 'AddTextComponentSubstringPlayerName',
        'EndTextCommandSetBlipName', 'PlaySoundFrontend'}) do c[key] = ignore end
    c.DoesBlipExist = function(id) return id > 0 end
    c.RemoveBlip = function() c.removed = c.removed + 1 end
    c.RequestCollisionAtCoord = function(x) c.collision = x end
    c.TriggerServerEvent = function(event, ticket, phase)
        assert(event == 'jonathan_tp:progress')
        c.signals[#c.signals+1] = phase .. ':' .. ticket
    end
    c.IsEntityPositionFrozen = function() return c.frozen end
    c.FreezeEntityPosition = function(id, state)
        assert(id == 7)
        c.freezeCount = c.freezeCount + 1
        c.frozen = state
    end
    c.HasCollisionLoadedAroundEntity = function() return c.loadedCollision end
    c.IsEntityWaitingForWorldCollision = function() return c.waitingCollision end
    c.IsPedUsingScenario = function() return c.sitting end
    c.IsPedUsingAnyScenario = c.IsPedUsingScenario
    c.TaskStartScenarioInPlace = function() c.sitting = true end
    c.ClearPedTasks = function() c.sitting = false end
    c.IsScreenFadedIn = function() return not c.faded end
    c.DoScreenFadeOut = function() c.faded = true end
    c.DoScreenFadeIn = function() c.faded = false end
    c.AnimpostfxIsRunning = function() return c.effect end
    c.AnimpostfxPlay = function() c.effect = true end
    c.AnimpostfxStop = function() c.effect = false end
    function c.advance(ms)
        c.now = c.now + ms
        for i = #timers, 1, -1 do
            if timers[i].at <= c.now then table.remove(timers, i).run() end
        end
    end
    function c.nui(name, data)
        local response
        callbacks[name](data or {}, function(reply) assert(response == nil) response = reply.ok end)
        assert(type(response) == 'boolean')
        return response
    end
    function c.last() return c.messages[#c.messages] end
    function c.net(name, ...) events['jonathan_tp:' .. name](...) end
    assert(loadfile('config.lua', 't', c))()
    assert(loadfile('client.lua', 't', c))()
    c.admin = commands.zonemenu
    return c
end

do
    local c = client()
    eq(c.poll(), 800, 'idle sleep')
    eq(c.blips, 3, 'one entrance plus both directions')
    c.position = c.Config.Teleports[2].to.coords
    eq(c.poll(), 0, 'listen for E beside terminal')
    eq(c.last().text, c.Config.Teleports[2].from.name, 'reverse trip hint')
    c.poll()
    eq(c.scans, 2, 'no scan on each frame')
    c.pressed = true
    c.poll()
    local v = c.last()
    eq(v.mode, 'gate', 'terminal view')
    eq(v.side, 'to', 'reverse route')
    eq(c.focused, false, 'no focus before render')
    eq(c.nui('rendered', {id = v.id + 1}), false, 'unknown view')
    eq(c.nui('rendered', {id = v.id}), true, 'render confirmed')
    eq(c.focused, true, 'focused after render')
    local travel = {id = v.id, action = 'travel', gate = 1, side = 'from', changeJob = {}}
    eq(c.nui('submit', travel), true, 'confirm trip')
    eq(c.nui('submit', travel), false, 'double click')
    eq(c.nui('close', v), false, 'cannot dismiss transfer')
    local req = c.replies[1]
    eq(req.payload.gate, 2, 'original gate')
    eq(req.payload.side, 'to', 'original side')
    eq(req.payload.changeJob, nil, 'discard page settings')
    eq(req.payload.session, v.id, 'departure correlation')
    c.nui('ready')
    eq(c.last().travel, true, 'pending travel survives reload')
    c.net('depart', 3, c.position, v.id + 1, 44)
    eq(c.collision, nil, 'stale departure')
    local target = c.Config.Teleports[2].from.coords
    c.net('depart', 3, target, v.id, 45)
    eq(c.collision, target.x, 'preload geometry')
    eq(c.focused, true, 'keep cancellation available')
    eq(c.sitting, true, 'departure animation')
    eq(c.last().action, 'depart', 'countdown')
    c.nui('ready')
    eq(c.last().action, 'depart', 'replay countdown on reload')
    eq(c.messages[#c.messages-1].travel, true, 'travelling view remains locked')
    eq(c.focused, true, 'reload still allows cancellation')
    c.advance(2999)
    eq(#c.signals, 0, 'no early handoff')
    c.advance(1)
    eq(c.signals[1], 'ready:45', 'departure ticket')
    eq(c.focused, false, 'release focus before crossing')
    eq(c.frozen, true, 'hold position while streaming')
    eq(c.faded, true, 'fade near arrival')
    eq(c.sitting, false, 'scenario ended')
    c.nui('ready')
    eq(c.last().crossing, true, 'reload preserves loading state')
    eq(c.nui('close', v), false, 'no cancellation after handoff')
    c.loadedCollision = true
    c.net('arriving', 44)
    c.net('arriving', 45)
    c.advance(100)
    eq(#c.signals, 1, 'origin is not a loaded destination')
    c.position, c.loadedCollision = target, false
    c.advance(100)
    eq(#c.signals, 1, 'wait for local geometry')
    c.loadedCollision, c.waitingCollision = true, true
    c.advance(100)
    eq(#c.signals, 1, 'wait for world collision')
    c.waitingCollision = false
    c.advance(100)
    eq(c.signals[2], 'loaded:45', 'report actual arrival')
    c.net('arriving', 45)
    eq(#c.signals, 2, 'no repeated acknowledgements')
    req.answer({ok = true, message = 'arrived'})
    eq(c.frozen, false, 'released on success')
    eq(c.faded, false, 'screen restored')
    eq(c.effect, false, 'effect stopped')
    eq(c.notice, 'arrived', 'server result')
    eq(c.last().action, 'hide', 'view dismissed')
    c.advance(20000)
    eq(#c.replies, 1, 'no retries')
end

do
    local c = client()
    c.source = 0
    c.net('item', 1)
    eq(#c.messages, 0, 'ignore locally raised item event')
    c.source = 65535
    c.net('waypoint', 2)
    eq(c.pin.x, c.Config.RestrictedZones[2].center.x, 'pass waypoint')
    c.foot = false
    c.net('item', 1)
    eq(#c.messages, 0, 'item on foot only')
    c.foot = true
    c.net('item', 1)
    local v = c.last()
    eq(v.mode, 'item', 'portable item')
    c.nui('rendered', v)
    eq(c.nui('submit', {id=v.id, action='eject', player=9, zone=1}), false, 'roster is read-only')
    eq(c.nui('submit', {id=v.id, action='roster'}), true, 'view roster')
    eq(c.replies[1].payload.item, 1, 'item authority')
    c.nui('ready')
    eq(c.last().pending, 'roster', 'roster request survives reload')
    c.replies[1].answer({ok=true, zones={{id=1}}})
    eq(c.last().zones[1].id, 1, 'roster delivered')
    local trip = {id=v.id, action='travel', destination=0}
    eq(c.nui('submit', trip), false, 'reject zero index')
    trip.destination = 3
    eq(c.nui('submit', trip), true, 'valid destination')
    eq(c.replies[2].payload.destination, 3, 'one-based index')
    c.nui('ready')
    eq(c.last().destination, 3, 'a reload retains the paid destination during confirmation')
    eq(c.last().travel, true, 'the restored choice remains locked')
    eq(#c.replies, 2, 'a reload never submits the trip again')
    c.net('depart', 5, c.position, v.id, 11)
    c.advance(5000)
    eq(c.faded, true, 'item fade')
    c.advance(2200)
    eq(c.faded, false, 'fade deadline')
    c.advance(9000)
    eq(c.last().action, 'hide', 'server timeout')
    eq(c.frozen, false, 'timeout releases player')
    c.net('item', 1)
    local fresh = c.last()
    eq(fresh.destination, nil, 'the next item opens without a stale destination')
    c.replies[2].answer({ok=true})
    eq(c.last(), fresh, 'late response ignored')
    c.advance(5000)
    eq(c.last().action, 'hide', 'render timeout')
end

for _, cause in ipairs({'cancel','stop','logout','ped','failed','external'}) do
    local c = client()
    c.net('item', 1)
    local v = c.last()
    c.nui('rendered', v)
    c.nui('submit', {id = v.id, action = 'travel', destination = 1})
    c.net('depart', 5, c.position, v.id, 34)
    c.advance(4999)
    if cause == 'cancel' then
        eq(c.nui('close', {id = v.id + 1}), false, 'ignore stale menu close')
        eq(c.nui('close', v), true, 'cancel before handoff')
    elseif cause == 'ped' then c.rider = 8
    elseif cause == 'external' then c.frozen = true end
    c.advance(1)
    if cause == 'cancel' or cause == 'ped' then
        eq(c.signals[1], 'cancel:34', 'cancelled before crossing')
        eq(c.freezeCount, 0, 'cancel leaves player in control')
    else
        c.net('arriving', 34)
        if cause == 'stop' then c.events.onClientResourceStop('jonathan_tp')
        elseif cause == 'logout' then c.events['esx:onPlayerLogout']()
        else c.replies[1].answer({ok=false}) end
    end
    c.loadedCollision = true
    c.advance(20000)
    eq(#c.signals, 1, 'no late updates on ' .. cause)
    eq(c.frozen, cause == 'external', 'release only own freeze on ' .. cause)
    eq(c.focused, false, 'release focus on ' .. cause)
    eq(c.faded, false, 'restore screen on ' .. cause)
    eq(c.last().action, 'hide', 'dismiss on ' .. cause)
end

do
    local c = client()
    c.poll()
    c.admin()
    c.replies[1].answer({ok=false, message='denied'})
    eq(c.notice, 'denied', 'admin denial')
    eq(c.focused, false, 'denial never focused')
    c.admin()
    c.replies[2].answer({ok=true, zones={{id=1}}})
    local v = c.last()
    eq(v.mode, 'admin', 'admin roster')
    c.nui('rendered', v)
    eq(c.nui('submit', {id=v.id, action='eject', zone=1, player=14}), true, 'eject request')
    eq(c.replies[3].payload.player, 14, 'player ID')
    c.replies[3].answer({ok=false, message='left'})
    eq(c.last().ok, false, 'eject rejection')
    eq(c.last().zones[1].id, 1, 'keep previous roster')
    eq(c.nui('submit', {id=v.id, action='zones'}), true, 'refresh roster')
    c.events['esx:onPlayerLogout']()
    eq(c.focused, false, 'logout releases focus')
    c.replies[4].answer({ok=true, zones={}})
    eq(c.last().action, 'hide', 'logout discards old roster')
    c.events.onResourceStop('other')
    eq(c.removed, 0, 'ignore unrelated stop')
    c.events.onClientResourceStop('jonathan_tp')
    c.events.onResourceStop('jonathan_tp')
    eq(c.removed, 3, 'blips removed once')
end
print(('%d client checks passed'):format(checks))
