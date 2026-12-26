-- The client presents routes and effects. Only the server moves players.
local view, stopped, hint
local serial = GetGameTimer() & 0x7fffffff
local gates, blips = {}, {}

local function positive(n)
    return type(n) == 'number' and math.tointeger(n) and n > 0 and n <= 0x7fffffff
end

local function prompt(text)
    if hint == text then return end
    hint = text
    SendNUIMessage({ action = 'hint', text = text or false })
end

local function onFoot()
    local ped = PlayerPedId()
    return DoesEntityExist(ped) and not IsEntityDead(ped) and IsPedOnFoot(ped)
end

local function releaseFocus(v)
    if v.focused then
        v.focused = false
        SetNuiFocus(false, false)
    end
end

local function endAnimation(v)
    if v.ped and DoesEntityExist(v.ped) and IsPedUsingScenario(v.ped, Config.SitAnimation) then
        ClearPedTasks(v.ped)
    end
    v.ped = nil
end

local function restoreScreen(v)
    if v.faded then
        v.faded = false
        DoScreenFadeIn(280)
    end
end

local function close()
    local v = view
    if not v then return end
    view = nil
    releaseFocus(v)
    if v.frozen and DoesEntityExist(v.rider) then FreezeEntityPosition(v.rider, false) end
    restoreScreen(v)
    endAnimation(v)
    if v.effect then AnimpostfxStop(v.effect) end
    SendNUIMessage({ action = 'hide' })
end

local function render(v)
    SendNUIMessage({
        action = 'view', id = v.id, mode = v.mode, index = v.index, side = v.side,
        gate = v.gate, item = v.item, duration = v.duration, zones = v.zones, destination = v.destination,
        travel = v.travel == true, pending = v.pending and v.pending.action,
    })
    if v.departed then
        local elapsed = (GetGameTimer() - v.departed) & 0xffffffff
        SendNUIMessage({ action = 'depart', id = v.id, duration = math.max(0, v.duration - elapsed / 1000),
            crossing = v.crossing == true })
    end
end

local function show(v)
    v.visible = true
    render(v)
    SetTimeout(5000, function()
        if view == v and not v.focused and not v.travel then close() end
    end)
end

local function begin(mode, index, side)
    serial = serial % 0x7fffffff + 1
    prompt(nil)
    view = { id = serial, mode = mode, index = index, side = side }
    if mode == 'admin' then return view end
    if mode == 'gate' then
        view.gate = Config.Teleports[index]
        view.duration = Config.TravelSeconds
    else
        view.item = Config.TeleportItems[index]
        view.duration = view.item.teleportDuration
    end
    show(view)
end

local function request(v, action, payload)
    local ticket = { action = action }
    v.pending = ticket
    v.travel = action == 'travel'
    if v.travel then
        v.rider = PlayerPedId()
        -- A document reload may happen between confirming a paid route and departure.
        v.destination = payload.destination
    end
    local function finish(reply)
        if view ~= v or v.pending ~= ticket then return end
        v.pending = nil
        if type(reply) ~= 'table' then
            reply = { ok = false, message = '連線逾時，請先確認目前狀態。' }
        end
        if v.travel or (not v.visible and not reply.ok) then
            close()
            if reply.message then ESX.ShowNotification(reply.message) end
        elseif not v.visible then
            v.zones = reply.zones or {}
            show(v)
        else
            if reply.ok and reply.zones then v.zones = reply.zones end
            SendNUIMessage({
                action = 'zones', id = v.id, ok = reply.ok == true,
                zones = v.zones or {}, message = reply.message,
            })
        end
    end
    -- Never resubmit a paid trip automatically, even on a lost reply.
    SetTimeout(8000 + (v.travel and v.duration * 1000 or 0), function() finish(nil) end)
    ESX.TriggerServerCallback('jonathan_tp:request', finish, action, payload)
end

RegisterNUICallback('ready', function(_, cb)
    cb({ ok = true })
    if view and view.visible then render(view) end
    if hint then SendNUIMessage({ action = 'hint', text = hint }) end
end)

RegisterNUICallback('rendered', function(data, cb)
    local valid = view and view.visible and data.id == view.id and not view.travel
    if valid and not view.focused then
        view.focused = true
        SetNuiFocus(true, true)
    end
    cb({ ok = valid or false })
end)

RegisterNUICallback('close', function(data, cb)
    local valid = view and data.id == view.id and (not view.travel or (view.ticket and not view.crossing))
    if valid then
        if view.travel then TriggerServerEvent('jonathan_tp:progress', view.ticket, 'cancel') end
        close()
    end
    cb({ ok = valid or false })
end)

-- Route and item identity come from the live session, never from the page.
local function submitPayload(v, data)
    if v.mode == 'admin' then
        if data.action == 'zones' then return {} end
        if data.action == 'eject' and positive(data.zone) and positive(data.player) then
            return { zone = data.zone, player = data.player }
        end
    elseif data.action == 'roster' and v.item and v.item.rosterZone then
        return { item = v.index }
    elseif data.action == 'travel' and onFoot() then
        if v.gate then return { gate = v.index, side = v.side, session = v.id } end
        if v.item and positive(data.destination) and v.item.destinations[data.destination] then
            return { item = v.index, destination = data.destination, session = v.id }
        end
    end
end

RegisterNUICallback('submit', function(data, cb)
    local v = view
    if not v or data.id ~= v.id or not v.focused or v.pending then return cb({ ok = false }) end
    local payload = submitPayload(v, data)
    if not payload then return cb({ ok = false }) end
    cb({ ok = true })
    request(v, data.action, payload)
end)

RegisterCommand('zonemenu', function()
    if stopped or not ESX.IsPlayerLoaded() then return end
    if not view then
        request(begin('admin'), 'zones', {})
    elseif view.mode == 'admin' then
        close()
    end
end, false)

RegisterNetEvent('jonathan_tp:item', function(index)
    if source ~= 65535 or view or stopped or not ESX.IsPlayerLoaded() then return end
    if not positive(index) or not Config.TeleportItems[index] then return end
    if not onFoot() then return ESX.ShowNotification('請在步行狀態下使用傳送器。') end
    begin('item', index)
end)

RegisterNetEvent('jonathan_tp:waypoint', function(index)
    if source ~= 65535 or stopped or not positive(index) or not ESX.IsPlayerLoaded() then return end
    local zone = Config.RestrictedZones[index]
    if not zone then return end
    SetNewWaypoint(zone.center.x, zone.center.y)
    ESX.ShowNotification('已設定導航：' .. zone.name)
end)

RegisterNetEvent('jonathan_tp:depart', function(seconds, coords, session, ticket)
    local v = view
    if source ~= 65535 or not v or v.id ~= session or not v.travel or v.departed or not positive(ticket) then return end
    if PlayerPedId() ~= v.rider or not ESX.IsPlayerLoaded() then
        TriggerServerEvent('jonathan_tp:progress', ticket, 'cancel')
        return close()
    end
    v.ticket, v.target = ticket, vector3(coords.x, coords.y, coords.z)
    v.duration, v.departed = seconds, GetGameTimer()
    SendNUIMessage({ action = 'depart', id = v.id, duration = seconds })
    RequestCollisionAtCoord(coords.x, coords.y, coords.z)
    if v.gate and Config.SitAnimation and onFoot() and not IsPedUsingAnyScenario(PlayerPedId()) then
        v.ped = PlayerPedId()
        TaskStartScenarioInPlace(v.ped, Config.SitAnimation, seconds * 1000, true)
    end

    -- The player can cancel up to this transition. Closing the view invalidates
    -- this timer, even if the cancellation message never reaches the server.
    SetTimeout(seconds * 1000, function()
        if view ~= v then return end
        if PlayerPedId() ~= v.rider or not ESX.IsPlayerLoaded() or not DoesEntityExist(v.rider)
            or IsEntityDead(v.rider) then
            TriggerServerEvent('jonathan_tp:progress', ticket, 'cancel')
            return close()
        end
        v.crossing = true
        releaseFocus(v)
        endAnimation(v)
        SendNUIMessage({ action = 'crossing', id = v.id })
        if not IsEntityPositionFrozen(v.rider) then
            FreezeEntityPosition(v.rider, true)
            v.frozen = true
        end
        RequestCollisionAtCoord(coords.x, coords.y, coords.z)
        if Config.SoundEffect then PlaySoundFrontend(-1, Config.SoundEffect, Config.SoundSet, false) end
        if Config.ScreenEffect and not AnimpostfxIsRunning(Config.ScreenEffect) then
            v.effect = Config.ScreenEffect
            AnimpostfxPlay(v.effect, Config.EffectDuration * 1000, false)
        end
        if IsScreenFadedIn() then
            v.faded = true
            DoScreenFadeOut(280)
            SetTimeout(2200, function() restoreScreen(v) end)
        end
        TriggerServerEvent('jonathan_tp:progress', ticket, 'ready')
    end)
end)

RegisterNetEvent('jonathan_tp:arriving', function(ticket)
    local v = view
    if source ~= 65535 or not v or not v.crossing or ticket ~= v.ticket or v.loading then return end
    v.loading = true
    local function check()
        if view ~= v or PlayerPedId() ~= v.rider or not DoesEntityExist(v.rider) then return end
        local to = v.target
        RequestCollisionAtCoord(to.x, to.y, to.z)
        if #(GetEntityCoords(v.rider) - to) <= 4.0 and HasCollisionLoadedAroundEntity(v.rider)
            and not IsEntityWaitingForWorldCollision(v.rider) then
            TriggerServerEvent('jonathan_tp:progress', ticket, 'loaded')
        else
            SetTimeout(100, check)
        end
    end
    -- Give streaming a tick to invalidate the previous area's collision state.
    SetTimeout(100, check)
end)

local function addGate(index, route, side)
    local point, blip = route[side], route.blip
    local target = side == 'from' and route.to or route.from
    local pos = point.coords
    gates[#gates + 1] = { index = index, side = side, pos = pos, label = target.name or '隨機營地' }
    if not blip or not blip.enable then return end
    local handle = AddBlipForCoord(pos.x, pos.y, pos.z)
    if not handle or handle == 0 then return end
    blips[#blips + 1] = handle
    SetBlipSprite(handle, blip.sprite or 357)
    SetBlipDisplay(handle, blip.display or 4)
    SetBlipScale(handle, (blip.scale or 0.8) + 0.0)
    SetBlipColour(handle, blip.color or 3)
    SetBlipAsShortRange(handle, blip.shortRange ~= false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(blip.name or point.name)
    EndTextCommandSetBlipName(handle)
end

local function nearest()
    local pos = GetEntityCoords(PlayerPedId())
    local gate, best = nil, math.huge
    for _, entry in ipairs(gates) do
        local distance = #(entry.pos - pos)
        if distance < best then gate, best = entry, distance end
    end
    return gate, best
end

-- Only poll the key each frame near a usable terminal. Zone access is server-side.
CreateThread(function()
    if stopped then return end
    for i, route in ipairs(Config.Teleports) do
        addGate(i, route, 'from')
        if route.twoWay then addGate(i, route, 'to') end
    end
    local gate, scanned
    while not stopped do
        local delay = 800
        if view or IsNuiFocused() or IsPauseMenuActive() then
            gate = nil
        elseif not gate or ((GetGameTimer() - scanned) & 0xffffffff) >= 120 then
            gate = nil
            if ESX.IsPlayerLoaded() and onFoot() then
                local current, distance = nearest()
                scanned = GetGameTimer()
                if distance <= Config.dist then gate = current end
                if distance < 20 then delay = 120 end
            end
        end
        prompt(gate and gate.label)
        if gate then
            delay = 0
            if IsControlJustPressed(0, 38) and ESX.IsPlayerLoaded() and onFoot() then
                local current, distance = nearest()
                if current and distance <= Config.dist then
                    begin('gate', current.index, current.side)
                    gate = nil
                end
            end
        end
        Wait(delay)
    end
end)

local function reset()
    prompt(nil)
    close()
end

AddEventHandler('esx:onPlayerLogout', reset)
local function cleanup(name)
    if name ~= GetCurrentResourceName() or stopped then return end
    stopped = true
    reset()
    for _, handle in ipairs(blips) do
        if DoesBlipExist(handle) then RemoveBlip(handle) end
    end
end
AddEventHandler('onResourceStop', cleanup)
AddEventHandler('onClientResourceStop', cleanup)
