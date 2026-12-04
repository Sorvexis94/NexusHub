if game.GameId ~= 10485201326 then
    warn("[NEXUS] Unsupported experience")
    return
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

-- Stop previous NEXUS session.
if _G.NEXUS_POWERCLICK_STOP then
    pcall(_G.NEXUS_POWERCLICK_STOP)
end

local running = true

local Config = {
    Master = false,
    Train = false,
    Cave = false,
    Upgrades = false,
    Rebirth = false,
    Hatch = false,
    Equip = false,
    Merge = false,
    Spins = false,
    Daily = false,
    Potions = false,

    TrainInterval = 0.1,
    CaveInterval = 0.25,
    SpendInterval = 10,
    EggReserve = 3,
    RebirthLimit = 0
}

local State = {
    Activity = "Idle",
    Strength = 0,
    Wins = 0,
    Level = 0,
    Rebirths = 0,
    World = 1,
    Wall = 1,
    Sword = 1,
    LastAction = "Ready"
}

local function stopAll()
    Config.Master = false
    Config.Train = false
    Config.Cave = false
    Config.Upgrades = false
    Config.Rebirth = false
    Config.Hatch = false
    Config.Equip = false
    Config.Merge = false
    Config.Spins = false
    Config.Daily = false
    Config.Potions = false
    State.Activity = "Stopped"
end

_G.NEXUS_POWERCLICK_STOP = function()
    running = false
    stopAll()
end

local function enabled(key)
    return running and Config[key]
end

local function note(message)
    State.LastAction = tostring(message)
    print("[NEXUS]", message)
end

local function value(name, default)
    local object = player:FindFirstChild(name)

    if object and object:IsA("ValueBase") then
        return object.Value
    end

    return default
end

local function invoke(name, ...)
    local remote = RS:FindFirstChild(name)

    if not remote or not remote:IsA("RemoteFunction") then
        return nil
    end

    local args = table.pack(...)

    local success, result = pcall(function()
        return remote:InvokeServer(
            table.unpack(args, 1, args.n)
        )
    end)

    if success then
        return result
    end

    warn("[NEXUS]", name, result)
    return nil
end

local function fire(name)
    local remote = RS:FindFirstChild(name)

    if remote and remote:IsA("RemoteEvent") then
        local success, err = pcall(function()
            remote:FireServer()
        end)

        if not success then
            warn("[NEXUS]", name, err)
        end
    end
end

local function short(n)
    n = tonumber(n) or 0

    if n >= 1e12 then
        return string.format("%.2fT", n / 1e12)
    elseif n >= 1e9 then
        return string.format("%.2fB", n / 1e9)
    elseif n >= 1e6 then
        return string.format("%.2fM", n / 1e6)
    elseif n >= 1e3 then
        return string.format("%.2fK", n / 1e3)
    end

    return tostring(math.floor(n))
end

local function refresh()
    State.Strength = value("Strength", 0)
    State.Wins = value("Wins", 0)
    State.Level = value("Level", 0)
    State.Sword = value("EquippedDumbbellPower", 1)

    local suffix = State.World > 1
        and tostring(State.World) or ""

    State.Wall = player:GetAttribute(
        "CaveWall" .. suffix
    ) or 1
end

local function refreshRemoteState()
    local world = invoke(
        "WorldTeleportRemote",
        "GetState"
    )

    if type(world) == "table" then
        State.World = tonumber(world.world)
            or State.World
    end

    local rebirth = invoke(
        "RebirthFunction",
        "GetState"
    )

    if type(rebirth) == "table" then
        State.Rebirths = tonumber(rebirth.Rebirths)
            or State.Rebirths
    end

    refresh()
end

--------------------------------------------------
-- SPENDING PROTECTION
--------------------------------------------------

local function swordReserve(wins)
    local root = workspace

    if State.World > 1 then
        root = workspace:FindFirstChild(
            "World" .. State.World
        ) or workspace
    end

    local folder = root:FindFirstChild(
        "ShopStands",
        true
    )

    if not folder then
        return 0
    end

    local cheapest

    for _, stand in ipairs(folder:GetChildren()) do
        local cost = tonumber(
            stand:GetAttribute("SwordCost")
        )

        local power = tonumber(
            stand:GetAttribute("SwordPower")
        )

        if cost and power
            and cost > 0
            and power > State.Sword
            and not stand:GetAttribute("GamepassId")
        then
            if not cheapest or cost < cheapest then
                cheapest = cost
            end
        end
    end

    if cheapest and cheapest <= wins * 1.25 then
        return cheapest
    end

    return 0
end

local function canSpend(cost, wins)
    if cost <= 0 or cost > wins then
        return false
    end

    if cost <= wins * 0.05 then
        return true
    end

    return cost <= math.max(
        0,
        wins - swordReserve(wins)
    )
end

--------------------------------------------------
-- UPGRADES
--------------------------------------------------

local UpgradeRank = {
    damage = 1,
    clickPower = 1,
    wins = 1,
    attackSpeed = 2
}

local function buyUpgrades()
    for _ = 1, 12 do
        if not enabled("Upgrades") then
            return
        end

        local reply = invoke(
            "UpgradeFunction",
            "GetState"
        )

        if type(reply) ~= "table" then
            return
        end

        local state = reply.state or reply

        if type(state.upgrades) ~= "table" then
            return
        end

        local wins = tonumber(state.wins)
            or value("Wins", 0)

        local best

        for _, row in ipairs(state.upgrades) do
            local rank = UpgradeRank[row.id]
            local cost = tonumber(row.cost)

            if rank and cost
                and not row.maxed
                and canSpend(cost, wins)
            then
                if not best
                    or rank < best.rank
                    or (
                        rank == best.rank
                        and cost < best.cost
                    )
                then
                    best = {
                        id = row.id,
                        name = row.name or row.id,
                        rank = rank,
                        cost = cost
                    }
                end
            end
        end

        if not best then
            return
        end

        if not enabled("Upgrades") then
            return
        end

        local result = invoke(
            "UpgradeFunction",
            "Buy",
            best.id
        )

        if type(result) ~= "table"
            or not result.success
        then
            return
        end

        note("Purchased " .. best.name)
        task.wait(0.3)
    end
end

--------------------------------------------------
-- REBIRTH
--------------------------------------------------

local function rebirth()
    local state = invoke(
        "RebirthFunction",
        "GetState"
    )

    if type(state) ~= "table" then
        return
    end

    local count = tonumber(state.Rebirths) or 0

    if Config.RebirthLimit > 0
        and count >= Config.RebirthLimit
    then
        return
    end

    if not state.CanRebirth then
        return
    end

    if not enabled("Rebirth") then
        return
    end

    invoke("RebirthFunction", "Rebirth")
    task.wait(1)

    local after = invoke(
        "RebirthFunction",
        "GetState"
    )

    if type(after) == "table"
        and (tonumber(after.Rebirths) or 0) > count
    then
        State.Rebirths = after.Rebirths
        note("Rebirth successful")
    end
end

--------------------------------------------------
-- PETS
--------------------------------------------------

local function equipBest()
    invoke("PetFunction", "EquipBest")
end

local function hatchEgg()
    local state = invoke(
        "PetFunction",
        "GetState"
    )

    if type(state) ~= "table"
        or type(state.eggs) ~= "table"
    then
        return
    end

    local wins = value("Wins", 0)
    local bestIndex
    local bestCost = 0

    for index, egg in ipairs(state.eggs) do
        local cost = tonumber(egg.cost)

        if not egg.robux
            and cost
            and cost > bestCost
            and cost * Config.EggReserve <= wins
            and canSpend(cost, wins)
        then
            bestIndex = index
            bestCost = cost
        end
    end

    if not bestIndex or not enabled("Hatch") then
        return
    end

    local result = invoke(
        "PetFunction",
        "HatchEgg",
        bestIndex,
        1
    )

    if type(result) == "table"
        and result.success
    then
        note("Egg hatched")

        if enabled("Equip") then
            equipBest()
        end
    end
end

local function mergePets()
    if player:GetAttribute("MergeReady") then
        invoke("PetFunction", "ClaimMerge")
        return
    end

    local state = invoke(
        "PetFunction",
        "GetState"
    )

    if type(state) ~= "table"
        or type(state.owned) ~= "table"
    then
        return
    end

    local groups = {}

    for index, pet in ipairs(state.owned) do
        if not pet.locked and not pet.equipped then
            local key = tostring(pet.name)
                .. "|"
                .. tostring(pet.variant)

            groups[key] = groups[key] or {}

            table.insert(groups[key], index)
        end
    end

    for _, indices in pairs(groups) do
        if #indices >= 3 and enabled("Merge") then
            local result = invoke(
                "PetFunction",
                "StartMerge",
                indices[1],
                indices[2],
                indices[3]
            )

            if type(result) == "table"
                and not result.err
            then
                note("Merge requested")
            end

            return
        end
    end
end

--------------------------------------------------
-- REWARDS
--------------------------------------------------

local function claimSpins()
    local state = invoke(
        "SpinWheelFunction",
        "GetState"
    )

    if type(state) ~= "table" then
        return
    end

    local spins = math.min(
        tonumber(state.spins) or 0,
        10
    )

    for _ = 1, spins do
        if not enabled("Spins") then
            return
        end

        local result = invoke(
            "SpinWheelFunction",
            "Spin"
        )

        if type(result) ~= "table"
            or not result.ok
        then
            return
        end

        note("Wheel: " .. tostring(result.label))
        task.wait(2)
    end
end

local function claimDaily()
    local state = invoke(
        "DailyRewardFunction",
        "GetState"
    )

    if type(state) == "table"
        and state.canClaim
        and enabled("Daily")
    then
        local result = invoke(
            "DailyRewardFunction",
            "Claim"
        )

        if type(result) == "table"
            and result.success
        then
            note("Daily reward claimed")
        end
    end
end

local function usePotions()
    local multipliers = {
        power = "PotionPowerMult",
        wins = "PotionWinsMult",
        luck = "PotionLuckMult"
    }

    for kind, multiplier in pairs(multipliers) do
        if not enabled("Potions") then
            return
        end

        local inventory = tonumber(
            player:GetAttribute("PotionInv_" .. kind)
        ) or 0

        local active = tonumber(
            value(multiplier, 1)
        ) or 1

        if inventory > 0 and active <= 1 then
            invoke("PotionFunction", "Use", kind)
            task.wait(0.5)
        end
    end
end

--------------------------------------------------
-- RAYFIELD
--------------------------------------------------

local Rayfield = loadstring(
    game:HttpGet("https://sirius.menu/gen2")
)()

local window = Rayfield:CreateWindow({
    name = "NEXUS HUB",
    subtitle = "+1 Power Per Click",
    sidebarLayout = true
})

local home = window:CreateTab({
    name = "Home",
    icon = 93364949241311
})

local training = window:CreateTab({
    name = "Training"
})

local cave = window:CreateTab({
    name = "Cave"
})

local upgrades = window:CreateTab({
    name = "Upgrades"
})

local pets = window:CreateTab({
    name = "Pets"
})

local rewards = window:CreateTab({
    name = "Rewards"
})

local settings = window:CreateTab({
    name = "Settings"
})

local controls = {}

local function toggle(tab, name, key)
    controls[key] = tab:CreateToggle({
        name = name,
        callback = function(v)
            Config[key] = v
            note(name .. (v and " enabled" or " disabled"))
        end
    })
end

local function slider(tab, name, key, minimum, maximum, step)
    tab:CreateSlider({
        name = name,
        range = {minimum, maximum},
        increment = step,
        currentValue = Config[key],
        callback = function(v)
            Config[key] = v
        end
    })
end

toggle(home, "Master Automation", "Master")

home:CreateButton({
    name = "Stop All",
    callback = function()
        stopAll()

        for _, control in pairs(controls) do
            pcall(function()
                control:Set(false)
            end)
        end

        note("All automation stopped")
    end
})

home:CreateButton({
    name = "Print Player Statistics",
    callback = function()
        refreshRemoteState()

        print("[NEXUS] Strength:", short(State.Strength))
        print("[NEXUS] Wins:", short(State.Wins))
        print("[NEXUS] Level:", State.Level)
        print("[NEXUS] Rebirths:", State.Rebirths)
        print("[NEXUS] World:", State.World)
        print("[NEXUS] Cave wall:", State.Wall)
        print("[NEXUS] Sword power:", State.Sword)
        print("[NEXUS] Last action:", State.LastAction)
    end
})

toggle(training, "Auto Train", "Train")

slider(
    training,
    "Train Interval",
    "TrainInterval",
    0.1,
    2,
    0.1
)

toggle(cave, "Auto Cave Hit", "Cave")

slider(
    cave,
    "Hit Interval",
    "CaveInterval",
    0.1,
    2,
    0.05
)

toggle(upgrades, "Auto Upgrade", "Upgrades")
toggle(upgrades, "Auto Rebirth", "Rebirth")

slider(
    upgrades,
    "Rebirth Limit (0 = Unlimited)",
    "RebirthLimit",
    0,
    300,
    1
)

toggle(pets, "Auto Hatch Best Egg", "Hatch")
toggle(pets, "Equip Best Pets", "Equip")
toggle(pets, "Auto Merge Pets", "Merge")

slider(
    pets,
    "Egg Spending Reserve",
    "EggReserve",
    1,
    10,
    1
)

toggle(rewards, "Auto Wheel Spins", "Spins")
toggle(rewards, "Auto Daily Reward", "Daily")
toggle(rewards, "Auto Potions", "Potions")

slider(
    settings,
    "Spending Interval",
    "SpendInterval",
    5,
    60,
    1
)

--------------------------------------------------
-- AUTOMATION WORKERS
--------------------------------------------------

task.spawn(function()
    while running do
        if enabled("Train") or enabled("Master") then
            fire("ClickTrainEvent")
        end

        task.wait(Config.TrainInterval)
    end
end)

task.spawn(function()
    while running do
        if enabled("Cave") then
            fire("CaveHitEvent")
        end

        task.wait(Config.CaveInterval)
    end
end)

local function runFeature(key, action)
    if not enabled(key) then
        return
    end

    local success, err = pcall(action)

    if not success then
        warn("[NEXUS]", key, err)
    end
end

task.spawn(function()
    while running do
        refresh()

        runFeature("Spins", claimSpins)
        runFeature("Daily", claimDaily)
        runFeature("Potions", usePotions)
        runFeature("Upgrades", buyUpgrades)
        runFeature("Hatch", hatchEgg)
        runFeature("Merge", mergePets)
        runFeature("Equip", equipBest)

        if not enabled("Cave") then
            runFeature("Rebirth", rebirth)
        end

        task.wait(Config.SpendInterval)
    end
end)

task.spawn(function()
    while running do
        pcall(refreshRemoteState)
        task.wait(15)
    end
end)

_G.NEXUS_POWERCLICK = {
    Config = Config,
    State = State,
    Stop = stopAll,
    Refresh = refreshRemoteState
}

print("[NEXUS] +1 Power Per Click loaded")
