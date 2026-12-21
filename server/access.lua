-- Pure route selection and shared ESX access checks. Only configured entries
-- can supply a destination, price, job change or passenger requirement.
TeleportAccess = {}
local access = TeleportAccess

function access.index(value)
    return type(value) == 'number' and math.tointeger(value) and value > 0 and value <= 2147483647
end

function access.near(a, b, radius)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return x*x + y*y + z*z <= radius * radius
end

-- Some ESX exports return fresh xPlayer tables on each call.
function access.same(a, b)
    return a and b and (a == b or (a.identifier ~= nil and a.identifier == b.identifier))
end

function access.current(id, player, ped)
    return access.same(ESX.GetPlayerFromId(id), player)
        and GetPlayerPed(id) == ped and ped ~= 0 and DoesEntityExist(ped)
end

function access.count(player, key)
    local item = player.getInventoryItem(key)
    if item and type(item.count) == 'number' then return item.count end
    if key == 'money' and player.getMoney then return player.getMoney(), true end
    return 0
end

local function matches(job, required)
    return job and job.name == required.name and job.grade == required.grade
end

function access.allowed(player, zone)
    if zone.requiredJob and not matches(player.job, zone.requiredJob) then
        local exempt = false
        for _, name in ipairs(Config.AllowedJobs) do
            if player.job and name == player.job.name then exempt = true break end
        end
        if not exempt and not (zone.bypassitem and access.count(player, zone.bypassitem) > 0) then
            return false
        end
    end
    -- A job exemption never substitutes for a separate pass requirement.
    if zone.requiredItems and #zone.requiredItems > 0 then
        for _, item in ipairs(zone.requiredItems) do
            if access.count(player, item.name) >= (item.count or 1) then return true end
        end
        return false
    end
    return true
end

local function destination(point)
    if not point.locations then return point end
    local total = 0
    for _, location in ipairs(point.locations) do
        if not access.index(location.chance) then return end
        total = total + location.chance
    end
    if total == 0 then return end
    local roll = math.random(total)
    for _, location in ipairs(point.locations) do
        roll = roll - location.chance
        if roll <= 0 then return location end
    end
end

function access.route(args)
    if args.gate ~= nil and args.item == nil and access.index(args.gate) then
        local gate = Config.Teleports[args.gate]
        if not gate then return end
        local reverse = args.side == 'to'
        if args.side ~= 'from' and not (reverse and gate.twoWay) then return end
        local origin = reverse and gate.to or gate.from
        if not origin.coords then return end
        return {
            origin = origin.coords, target = destination(reverse and gate.from or gate.to),
            job = gate.requiredJob, newJob = gate.changeJob,
            item = gate.requiredItem, quantity = gate.itemCount or 1,
            spend = gate.removeItem, seconds = Config.TravelSeconds,
        }
    elseif args.gate == nil and access.index(args.item) and access.index(args.destination) then
        local device = Config.TeleportItems[args.item]
        if not device then return end
        return {
            target = device.destinations[args.destination], item = device.itemName,
            quantity = 1, spend = device.consumeItem, seconds = device.teleportDuration,
        }
    end
end

function access.denied(id, player, ped, route, arrived)
    if GetPlayerPed(id) ~= ped or ped == 0 or not DoesEntityExist(ped) or GetEntityHealth(ped) <= 100
        or GetVehiclePedIsIn(ped, false) ~= 0 then
        return '請在存活且徒步時傳送。'
    end
    if not arrived and route.origin and not access.near(GetEntityCoords(ped), route.origin, Config.dist) then
        return '已離開傳送點。'
    end
    if route.job and not matches(player.job, route.job) then return '職業或階級不符。' end
    if route.newJob and not ESX.DoesJobExist(route.newJob.name, route.newJob.grade) then
        return '目的地職業設定不完整，請聯絡管理員。'
    end
    if route.item and (not access.index(route.quantity) or access.count(player, route.item) < route.quantity) then
        return '所需道具或點數不足。'
    end
    for _, zone in ipairs(Config.RestrictedZones) do
        if access.near(route.target.coords, zone.center, zone.radius) and not access.allowed(player, zone) then
            return '你沒有目的地的通行資格。'
        end
    end
end
