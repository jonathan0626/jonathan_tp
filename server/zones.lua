local access = TeleportAccess
local warnings = {}

local function inside(pos, zone)
    return access.near(pos, zone.center, zone.radius)
end

local function moveOut(ped, zone)
    local exit = zone.exitCoords
    SetEntityCoords(ped, exit.x, exit.y, exit.z, false, false, false, false)
end

-- One pass for all players per tick. Read inventory only inside a zone.
-- Each deadline belongs to one character, ped, bucket and violated zone.
local function inspect(id)
    local player = ESX.GetPlayerFromId(id)
    local ped = GetPlayerPed(id)
    if not player or ped == 0 or not DoesEntityExist(ped) or GetEntityHealth(ped) <= 100 then return end
    local pos = GetEntityCoords(ped)
    for _, zone in ipairs(Config.RestrictedZones) do
        if inside(pos, zone) and not access.allowed(player, zone) then
            local bucket = GetPlayerRoutingBucket(id)
            local warning = warnings[id]
            if not warning or not access.same(warning.player, player) or warning.ped ~= ped
                or warning.bucket ~= bucket or warning.zone ~= zone then
                player.showNotification(('缺少通行資格，請在 %d 秒內離開%s。'):format(Config.ZoneGraceSeconds, zone.name))
                return {start = GetGameTimer(), zone = zone, player = player, ped = ped, bucket = bucket}
            end
            if ((GetGameTimer() - warning.start) & 0xffffffff) < Config.ZoneGraceSeconds * 1000 then
                return warning
            end
            -- The current tick just verified the exact zone and access again.
            moveOut(ped, zone)
            player.showNotification('已移出限制區域：' .. zone.name)
            return
        end
    end
end

AddEventHandler('playerDropped', function() warnings[source] = nil end)

if #Config.RestrictedZones > 0 then
    CreateThread(function()
        while true do
            Wait(1000)
            for _, raw in ipairs(GetPlayers()) do
                local id = tonumber(raw)
                warnings[id] = inspect(id)
            end
        end
    end)
end

local function roster(bucket, zoneId)
    local zones = {}
    for index, zone in ipairs(Config.RestrictedZones) do
        if not zoneId or index == zoneId then
            zones[#zones + 1] = { id = index, name = zone.name, players = {} }
        end
    end
    for _, raw in ipairs(GetPlayers()) do
        local id = tonumber(raw)
        local player = ESX.GetPlayerFromId(id)
        local ped = GetPlayerPed(id)
        if player and GetPlayerRoutingBucket(id) == bucket and ped ~= 0 and DoesEntityExist(ped) then
            local pos = GetEntityCoords(ped)
            for _, entry in ipairs(zones) do
                if inside(pos, Config.RestrictedZones[entry.id]) then
                    local job = player.job or {}
                    entry.players[#entry.players + 1] = {
                        id = id, name = player.getName() or '未知',
                        job = (job.label or '無職業') .. ' · ' .. (job.grade_label or '無階級'),
                    }
                end
            end
        end
    end
    return zones
end

local function eject(bucket, args)
    local zone = access.index(args.zone) and Config.RestrictedZones[args.zone]
    if not zone or not access.index(args.player) then return '無效的區域或玩家。' end
    local id = args.player
    local target = ESX.GetPlayerFromId(id)
    local ped = GetPlayerPed(id)
    if not target or not access.current(id, target, ped) or GetPlayerRoutingBucket(id) ~= bucket
        or not inside(GetEntityCoords(ped), zone) then
        return '玩家已離開這個區域。'
    end
    moveOut(ped, zone)
    warnings[id] = nil
    target.showNotification('管理員已將你移出：' .. zone.name)
    for _ = 1, 10 do
        if not access.current(id, target, ped) or not inside(GetEntityCoords(ped), zone) then return end
        Wait(100)
    end
    return '尚未確認玩家已離開，請重新整理。'
end

TeleportZones = {}

function TeleportZones.request(id, player, action, args)
    local bucket = GetPlayerRoutingBucket(id)
    if action == 'roster' then
        local device = access.index(args.item) and Config.TeleportItems[args.item]
        if not device or not device.rosterZone or not Config.RestrictedZones[device.rosterZone]
            or access.count(player, device.itemName) < 1 then
            return {ok = false, message = '需要持有指導員傳送器。'}
        end
        return {ok = true, zones = roster(bucket, device.rosterZone)}
    end
    if player.getGroup() ~= Config.AdminGroup then return {ok = false, message = '需要管理員權限。'} end
    if action == 'eject' then
        local failure = eject(bucket, args)
        if failure then return {ok = false, message = failure} end
        local fresh = ESX.GetPlayerFromId(id)
        if not access.same(fresh, player) or GetPlayerRoutingBucket(id) ~= bucket
            or fresh.getGroup() ~= Config.AdminGroup then
            return {ok = false, message = '請重新開啟管理選單。'}
        end
    end
    return {ok = true, zones = roster(bucket)}
end
