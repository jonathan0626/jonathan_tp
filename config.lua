-- Durations are in seconds. Coordinates and job grades are exact.
Config = {
    dist = 2.0,
    TravelSeconds = 3,
    ZoneGraceSeconds = 5,
    AdminGroup = 'admin',
    AllowedJobs = { 'police' }, -- bypasses job gates in restricted zones only
    SitAnimation = 'WORLD_HUMAN_PICNIC',
    ScreenEffect = 'Rampage',
    EffectDuration = 3,
    SoundEffect = '5_SEC_WARNING',
    SoundSet = 'HUD_MINI_GAME_SOUNDSET',
}

local function blip()
    return {
        enable = true, sprite = 357, color = 3, scale = 0.6,
        display = 4, shortRange = true, name = '協會｜空間穿梭',
    }
end

local base = vector3(2422.5102539062, 3104.5246582031, 48.153034210205)
local city = vector3(-601.56231689453, -163.99624633789, 37.987812042236)

Config.Teleports = {
    {
        twoWay = false,
        from = {
            name = '新手保護島嶼',
            info = '離開後將結束新手保護，請先領取島上限定物資。',
            coords = vector3(-3629.8408203125, -4040.74609375, 57.539730072021),
            heading = 90.0,
        },
        to = {
            name = '隨機營地',
            locations = {
                { name = '生存者協會｜主營地', chance = 60, heading = 91.0,
                  coords = vector3(2421.8513183594, 3104.9501953125, 48.153015136719) },
                { name = '生存者協會｜市區營地', chance = 40, heading = 223.0,
                  coords = vector3(-601.36212158203, -164.7989654541, 37.979198455811) },
            },
        },
        requiredJob = { name = 'unemployed', grade = 0, jobLabel = '生存者協會', gradeLabel = '新手保護期' },
        requiredItem = 'money', requiredItemLabel = '生存點數', itemCount = 3000,
        removeItem = false,
        changeJob = { name = 'unemployed', grade = 1 },
        blip = blip(),
    },
    {
        twoWay = true,
        from = {
            name = '生存者協會｜主營地', coords = base, heading = 317.11312866211,
            info = '從主營地前往市區營地。',
        },
        to = {
            name = '生存者協會｜市區營地', coords = city, heading = 102.62408447265624,
            info = '從市區營地返回主營地。',
        },
        requiredItem = 'transport_item', requiredItemLabel = '異域能量', itemCount = 10,
        removeItem = true,
        blip = blip(),
    },
}

-- Either the pass or the invitation is enough. Using one places a waypoint.
local function passes(key)
    return {
        { name = key, label = '通行證', count = 1, waypoint = true },
        { name = key .. '_invite', label = '邀請卡', count = 1, waypoint = true },
    }
end

Config.RestrictedZones = {
    {
        name = '新手保護島嶼',
        center = vector3(-3733.0043945312, -4054.5778808594, 70.764297485352),
        radius = 350.0,
        requiredJob = { name = 'unemployed', grade = 0 },
        bypassitem = 'newbie_transport',
        exitCoords = vector3(-1736.9157714844, -3289.5759277344, 5.5229620933533),
    },
    {
        name = '大型島嶼 A',
        center = vector3(4033.9875488281, -1170.2960205078, 1.5110079050064),
        radius = 110.0, requiredItems = passes('island_a'),
        exitCoords = vector3(2858.9995117188, -1312.5505371094, 10.091148376465),
    },
    {
        name = '小型島嶼 B',
        center = vector3(5177.2436523438, 3393.4985351562, -0.057437241077423),
        radius = 80.0, requiredItems = passes('island_b'),
        exitCoords = vector3(3949.8955078125, 3545.1879882812, 4.018114566803),
    },
    {
        name = '大型島嶼 C',
        center = vector3(5495.078125, 1467.4128417969, 0.91395193338394),
        radius = 110.0, requiredItems = passes('island_c'),
        exitCoords = vector3(3392.30078125, 2639.3718261719, 1.3310106992722),
    },
}

Config.TeleportItems = {
    {
        itemName = 'newbie_transport', displayName = '指導員傳送器',
        teleportDuration = 5, consumeItem = false, rosterZone = 1,
        destinations = {
            { name = '新手保護島嶼', info = '協助剛抵達島嶼的生存者。', icon = 'island',
              coords = vector3(-3626.7932128906, -4040.9118652344, 57.53971862793), heading = 270.0 },
            { name = '主營地', info = '返回生存者協會的主要據點。', icon = 'camp',
              coords = base, heading = 317 },
            { name = '市區營地', info = '前往市區內的協會據點。', icon = 'city',
              coords = city, heading = 180.0 },
        },
    },
}
