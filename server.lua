local access = TeleportAccess
local pending, recent = {}, {}
local serial = GetGameTimer() & 0x7fffffff

local function reject(message)
    return { ok = false, message = message }
end

local function current(trip)
    if pending[trip.id] ~= trip or GetPlayerRoutingBucket(trip.id) ~= trip.bucket
        or GetPlayerPed(trip.id) ~= trip.ped or not DoesEntityExist(trip.ped) then return false end
    local live = ESX.GetPlayerFromId(trip.id)
    if not access.same(live, trip.player) then return false end
    trip.player = live
    return true
end

-- Debit only after OneSync observes arrival. A failed move never touches the
-- inventory. ESX mutates some inventory tables in place, so snapshot the count.
local function pay(trip, route)
    if not route.spend then return true end
    local player, key, amount = trip.player, route.item, route.quantity
    local before, cash = access.count(player, key)
    if before < amount then return false end
    if cash then
        player.removeMoney(amount)
    else
        player.removeInventoryItem(key, amount)
    end
    if access.count(player, key) ~= before - amount then return false end
    trip.refund = function()
        if cash then
            player.addMoney(amount)
        else
            player.addInventoryItem(key, amount)
        end
    end
    return true
end

local function rollback(trip)
    if not trip.origin or pending[trip.id] ~= trip then return end
    if current(trip) then
        local pos = trip.origin
        SetEntityCoords(trip.ped, pos.x, pos.y, pos.z, false, false, false, false)
        SetEntityHeading(trip.ped, trip.heading)
    end
    if trip.refund and access.same(ESX.GetPlayerFromId(trip.id), trip.player) then
        local refund = trip.refund
        trip.refund = nil
        refund()
    end
end

-- A reply can only advance the sender's active trip, never set its terms.
-- Delayed replies from a closed menu cannot authorize another crossing.
RegisterNetEvent('jonathan_tp:progress', function(ticket, phase)
    local trip = pending[source]
    if not trip or not trip.ticket or trip.ticket ~= ticket then return end
    if trip.phase == 'countdown' and (phase == 'ready' or phase == 'cancel') then
        trip.phase = phase
    elseif trip.phase == 'moving' and phase == 'loaded' then
        trip.phase = 'loaded'
    end
end)

local function countdown(trip, route, session)
    serial = serial % 0x7fffffff + 1
    trip.ticket, trip.phase = serial, 'countdown'
    local start, duration = GetGameTimer(), route.seconds * 1000
    TriggerClientEvent('jonathan_tp:depart', trip.id, route.seconds, route.target.coords, session, trip.ticket)
    while pending[trip.id] == trip do
        if trip.phase == 'cancel' then return '已取消傳送。' end
        local elapsed = (GetGameTimer() - start) & 0xffffffff
        if elapsed > duration + 2000 then return '出發確認逾時，已取消傳送。' end
        if elapsed >= duration and trip.phase == 'ready' then return end
        Wait(100)
    end
    return '角色狀態已變更。'
end

local function travel(trip, args)
    local id, player = trip.id, trip.player
    local route = access.route(args)
    if not route or not route.target or not route.target.coords or not access.index(route.seconds)
        or route.seconds > 60 or not access.index(args.session) then
        return reject('傳送路線無效。')
    end
    local ped = GetPlayerPed(id)
    trip.ped, trip.bucket = ped, GetPlayerRoutingBucket(id)
    local denied = access.denied(id, player, ped, route)
    if denied then return reject(denied) end

    local to = route.target.coords
    denied = countdown(trip, route, args.session)
    if denied then return reject(denied) end
    if not current(trip) then return reject('角色狀態已變更。') end
    denied = access.denied(id, trip.player, ped, route)
    if denied then return reject(denied) end

    trip.origin, trip.heading = GetEntityCoords(ped), GetEntityHeading(ped)
    trip.phase = 'moving'
    SetEntityCoords(ped, to.x, to.y, to.z, false, false, false, false)
    TriggerClientEvent('jonathan_tp:arriving', id, trip.ticket)
    local moved = GetGameTimer()
    while true do
        Wait(100)
        if ((GetGameTimer() - moved) & 0xffffffff) > 4000 then break end
        if not current(trip) then return reject('角色狀態已變更。') end
        if trip.phase == 'loaded' and access.near(GetEntityCoords(ped), to, 4.0) then
            denied = access.denied(id, trip.player, ped, route, true)
            if denied then return reject(denied) end
            SetEntityHeading(ped, route.target.heading or 0.0)
            if not pay(trip, route) then return reject('道具扣除失敗，已取消傳送。') end
            if not current(trip) then return reject('角色狀態已變更。') end
            if route.newJob then
                local job = route.newJob
                trip.player.setJob(job.name, job.grade)
                if not current(trip) or trip.player.job.name ~= job.name or trip.player.job.grade ~= job.grade then
                    return reject('職業變更失敗，已取消傳送。')
                end
            end
            trip.origin, trip.refund = nil, nil
            return {ok = true, message = '已抵達' .. (route.target.name or '目的地') .. '。'}
        end
    end
    return reject('目的地載入或抵達確認逾時，已取消傳送。')
end

local function request(trip, action, args)
    if type(args) == 'table' then
        if action == 'travel' then return travel(trip, args) end
        if action == 'zones' or action == 'roster' or action == 'eject' then
            return TeleportZones.request(trip.id, trip.player, action, args)
        end
    end
    return reject('無效的操作。')
end

ESX.RegisterServerCallback('jonathan_tp:request', function(id, cb, action, args)
    local player = ESX.GetPlayerFromId(id)
    if not player then return cb(reject('尚未載入角色。')) end
    local last, now = recent[id], GetGameTimer()
    if pending[id] or (last and ((now - last) & 0xffffffff) < 350) then
        return cb(reject('操作處理中，請稍候。'))
    end
    local trip = { id = id, player = player }
    pending[id], recent[id] = trip, now
    local ok, reply = pcall(request, trip, action, args)
    if pending[id] ~= trip then return end
    if not ok or not reply.ok then
        local restored = pcall(rollback, trip)
        if not ok or not restored then
            print('[jonathan_tp] Request failed. Check the inventory and job configuration.')
            reply = reject('操作未完成，請聯絡管理員。')
        end
    end
    pending[id] = nil
    if access.same(ESX.GetPlayerFromId(id), player) then cb(reply) end
end)

local registered = {}
local function usable(name, amount, event, index)
    if registered[name] then return end
    registered[name] = true
    ESX.RegisterUsableItem(name, function(id)
        local player = ESX.GetPlayerFromId(id)
        if player and not pending[id] and access.count(player, name) >= amount then
            TriggerClientEvent(event, id, index)
        end
    end)
end

for index, device in ipairs(Config.TeleportItems) do
    usable(device.itemName, 1, 'jonathan_tp:item', index)
end
for index, zone in ipairs(Config.RestrictedZones) do
    for _, item in ipairs(zone.requiredItems or {}) do
        if item.waypoint then usable(item.name, item.count or 1, 'jonathan_tp:waypoint', index) end
    end
end

AddEventHandler('playerDropped', function()
    local id = source
    pending[id], recent[id] = nil, nil
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for _, trip in pairs(pending) do pcall(rollback, trip) end
    pending, recent = {}, {}
end)
