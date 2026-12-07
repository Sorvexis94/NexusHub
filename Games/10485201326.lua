if game.GameId ~= 10485201326 then
    warn("[NEXUS] Unsupported experience")
    return
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HS = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

--------------------------------------------------
-- SESSION MANAGEMENT
--------------------------------------------------

if _G.NEXUS_POWERCLICK_STOP then
    pcall(_G.NEXUS_POWERCLICK_STOP)
end

local running = true
local generation = 0
local controls = {}
local lastMessages = {}
local rebirthBusy = false
local activeTween
local tweenLoop = false
local loopGeneration = 0
local loopControl
local movementBusy = false
local movementGeneration = 0
local popConnection
local popGeneration = 0
local function cancelMovement()
    movementGeneration += 1
    movementBusy = false
    if activeTween then
        activeTween:Cancel()
        activeTween = nil
    end
end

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
    AutoPop = false,
    PopDelay = 0.15,

    UpgradeClick = true,
    UpgradeWins = true,
    UpgradeDamage = true,
    UpgradeAttackSpeed = true,
    UpgradeWalkSpeed = true,
    UpgradeLuck = true,
    UpgradeTitleLuck = false,
    UpgradeStorage = false,

    TrainInterval = 0.1,
    CaveInterval = 0.25,
    RebirthInterval = 0.15,
    WorldInterval = 1,
    SpendInterval = 5,

    EggReserve = 1,
    MinimumWins = 0,
    RebirthLimit = 0,
    Debug = true,
    TweenX = 3943.7548828125,
    TweenY = 5.100954532623291,
    TweenZ = 1943.8741455078125,
    StraightDuration = 10,
    SidewaysDuration = 0.15,
    TweenLoopDelay = 1
}

local State = {
    Strength = 0,
    Wins = 0,
    Level = 0,
    Rebirths = 0,
    World = 1,
    WorldReady = false,
    Wall = 1,
    Sword = 1,
    Activity = "Idle",
    LastAction = "Ready",
    CanRebirth = false,
    NextRequirement = 0,
    BubblesPopped = 0,
    LastBoost = 1,
    BoostUntil = 0
}

local CaveRemotes = {
    [1] = "CaveHitEvent"
}

for world = 2, 15 do
    CaveRemotes[world] = "CaveHitEvent" .. tostring(world)
end

local automationKeys = {
    "Master",
    "Train",
    "Cave",
    "Upgrades",
    "Rebirth",
    "Hatch",
    "Equip",
    "Merge",
    "Spins",
    "Daily",
    "Potions",
    "AutoPop"
}

local function stopTweenLoop()
    tweenLoop = false
    loopGeneration += 1
    cancelMovement()
    if loopControl then pcall(function() loopControl:Set(false) end) end
end

local function stopAll()
    stopTweenLoop()
    generation += 1
    popGeneration += 1

    for _, key in ipairs(automationKeys) do
        Config[key] = false
    end

    State.Activity = "Stopped"
end

_G.NEXUS_POWERCLICK_STOP = function()
    running = false
    stopAll()
    if popConnection then popConnection:Disconnect(); popConnection = nil end
end

local function enabled(key)
    return running and Config[key] == true
end

local function valid(token, key)
    return running
        and generation == token
        and enabled(key)
end

local function note(feature, message)
    message = tostring(message)

    State.LastAction = feature .. ": " .. message

    if lastMessages[feature] ~= message then
        lastMessages[feature] = message
        print("[NEXUS][" .. feature .. "]", message)
    end
end

local function encode(data)
    local ok, result = pcall(function()
        return HS:JSONEncode(data)
    end)

    return ok and result or tostring(data)
end

--------------------------------------------------
-- REMOTE HELPERS
--------------------------------------------------

local function invoke(name, ...)
    local remote = RS:FindFirstChild(name)

    if not remote or not remote:IsA("RemoteFunction") then
        note(name, "RemoteFunction missing")
        return nil
    end

    local args = table.pack(...)

    local success, result = pcall(function()
        return remote:InvokeServer(
            table.unpack(args, 1, args.n)
        )
    end)

    if not success then
        note(name, "Request failed: " .. tostring(result))
        return nil
    end

    if Config.Debug and args[1] ~= "GetState" then
        print(
            "[NEXUS][REMOTE]",
            name,
            tostring(args[1]),
            encode(result)
        )
    end

    return result
end

local function fire(name)
    local remote = RS:FindFirstChild(name)

    if not remote or not remote:IsA("RemoteEvent") then
        note(name, "RemoteEvent missing")
        return false
    end

    local ok, err = pcall(function()
        remote:FireServer()
    end)

    if not ok then
        note(name, tostring(err))
    end

    return ok
end

local function value(name, default)
    local object = player:FindFirstChild(name)

    if object and object:IsA("ValueBase") then
        return object.Value
    end

    local leaderstats = player:FindFirstChild("leaderstats")

    if leaderstats then
        object = leaderstats:FindFirstChild(name)

        if object and object:IsA("ValueBase") then
            return object.Value
        end
    end

    return default
end

--------------------------------------------------
-- PLAYER STATE
--------------------------------------------------

local function refresh()
    State.Strength = value("Strength", State.Strength)
    State.Wins = value("Wins", State.Wins)
    State.Level = value("Level", State.Level)

    State.Sword = value(
        "EquippedDumbbellPower",
        State.Sword
    )

    local suffix = State.World > 1
        and tostring(State.World) or ""

    State.Wall = player:GetAttribute(
        "CaveWall" .. suffix
    ) or 1
end

local function refreshRebirth()
    local state = invoke(
        "RebirthFunction",
        "GetState"
    )

    if type(state) ~= "table" then
        return nil
    end

    State.Rebirths = tonumber(state.Rebirths)
        or State.Rebirths

    State.Level = tonumber(state.CurrentLevel)
        or State.Level

    State.CanRebirth = state.CanRebirth == true

    State.NextRequirement = tonumber(
        state.NextRequirement
    ) or 0

    return state
end

local function refreshWorld()
    local state = invoke(
        "WorldTeleportRemote",
        "GetState"
    )

    if type(state) == "table" and tonumber(state.world) then
        local previousWorld = State.World

        State.World = tonumber(state.world)
        State.WorldReady = true

        State.Rebirths = tonumber(state.rebirths)
            or State.Rebirths

        if previousWorld ~= State.World then
            note(
                "World",
                "Changed to World " .. State.World
            )

            local remoteName = CaveRemotes[State.World]

            if remoteName then
                note("Cave", "Selected " .. remoteName)
            else
                note("Cave", "World not supported yet")
            end
        end
    else
        State.WorldReady = false
    end

    return state
end

--------------------------------------------------
-- SPENDING
--------------------------------------------------

local function getWins()
    local state = invoke(
        "UpgradeFunction",
        "GetState"
    )

    if type(state) == "table" then
        state = state.state or state

        local wins = tonumber(state.wins)

        if wins then
            State.Wins = wins
            return wins
        end
    end

    return tonumber(value("Wins", State.Wins)) or 0
end

local function canSpend(cost, wins)
    return cost > 0
        and cost <= wins
        and wins - cost >= Config.MinimumWins
end

--------------------------------------------------
-- AUTO UPGRADES
--------------------------------------------------

local UpgradeRules = {
    damage = {
        rank = 1,
        key = "UpgradeDamage"
    },

    clickPower = {
        rank = 1,
        key = "UpgradeClick"
    },

    wins = {
        rank = 1,
        key = "UpgradeWins"
    },

    attackSpeed = {
        rank = 2,
        key = "UpgradeAttackSpeed"
    },

    walkSpeed = {
        rank = 3,
        key = "UpgradeWalkSpeed"
    },

    luck = {
        rank = 4,
        key = "UpgradeLuck"
    },

    rollLuck = {
        rank = 5,
        key = "UpgradeTitleLuck"
    },

    petStorage = {
        rank = 6,
        key = "UpgradeStorage"
    }
}

local function buyUpgrades(token)
    for _ = 1, 8 do
        if not valid(token, "Upgrades") or rebirthBusy then
            return
        end

        local reply = invoke(
            "UpgradeFunction",
            "GetState"
        )

        if type(reply) ~= "table" then
            note("Upgrades", "Unable to read state")
            return
        end

        local state = reply.state or reply
        local wins = tonumber(state.wins) or 0

        State.Wins = wins

        if type(state.upgrades) ~= "table" then
            return
        end

        local best
        local cheapest

        for _, row in ipairs(state.upgrades) do
            local rule = UpgradeRules[row.id]
            local cost = tonumber(row.cost)

            if rule
                and Config[rule.key]
                and cost
                and cost > 0
                and not row.maxed
            then
                if not cheapest or cost < cheapest then
                    cheapest = cost
                end

                if canSpend(cost, wins) then
                    if not best
                        or rule.rank < best.rank
                        or (
                            rule.rank == best.rank
                            and cost < best.cost
                        )
                    then
                        best = {
                            id = row.id,
                            name = row.name or row.id,
                            cost = cost,
                            level = row.level,
                            rank = rule.rank
                        }
                    end
                end
            end
        end

        if not best then
            note(
                "Upgrades",
                "Waiting. Wins: "
                    .. tostring(wins)
                    .. " | Cheapest: "
                    .. tostring(cheapest or "None")
            )

            return
        end

        if not valid(token, "Upgrades") or rebirthBusy then
            return
        end

        local result = invoke(
            "UpgradeFunction",
            "Buy",
            best.id
        )

        task.wait(0.5)

        local after = invoke(
            "UpgradeFunction",
            "GetState"
        )

        local confirmed = false

        if type(after) == "table" then
            after = after.state or after

            for _, row in ipairs(after.upgrades or {}) do
                if row.id == best.id then
                    confirmed =
                        (tonumber(row.level) or 0)
                        > (tonumber(best.level) or 0)

                    break
                end
            end
        end

        if confirmed then
            note(
                "Upgrades",
                "Purchased " .. best.name
            )
        else
            note(
                "Upgrades",
                "Purchase not confirmed: "
                    .. encode(result)
            )

            return
        end

        task.wait(0.5)
    end
end

--------------------------------------------------
-- FAST AUTO REBIRTH
--------------------------------------------------

local nextRebirthAttempt = 0

local function rebirth(token)
    if rebirthBusy or os.clock() < nextRebirthAttempt then
        return
    end

    local state = refreshRebirth()

    if not state then
        nextRebirthAttempt = os.clock() + 1
        return
    end

    local before = tonumber(state.Rebirths) or 0

    if Config.RebirthLimit > 0
        and before >= Config.RebirthLimit
    then
        note("Rebirth", "Rebirth limit reached")
        return
    end

    if not state.CanRebirth then
        note(
            "Rebirth",
            "Waiting for level "
                .. tostring(state.NextRequirement)
        )

        return
    end

    if not valid(token, "Rebirth") then
        return
    end

    rebirthBusy = true

    local ok, err = pcall(function()
        local result = invoke(
            "RebirthFunction",
            "Rebirth"
        )

        local confirmed = false

        -- Check quickly, but allow extra time
        -- for the server to confirm completion.

        for _ = 1, 8 do
            task.wait(0.25)

            if not running then
                break
            end

            local after = refreshRebirth()

            if after
                and (tonumber(after.Rebirths) or 0) > before
            then
                confirmed = true

                note(
                    "Rebirth",
                    "Success! Rebirths: "
                        .. tostring(after.Rebirths)
                )

                break
            end
        end

        if not confirmed then
            note(
                "Rebirth",
                "Not confirmed: " .. encode(result)
            )

            nextRebirthAttempt = os.clock() + 2
        end
    end)

    rebirthBusy = false

    if not ok then
        note("Rebirth", tostring(err))
        nextRebirthAttempt = os.clock() + 2
    end
end

--------------------------------------------------
-- PETS
--------------------------------------------------

local function equipBest(token)
    if not valid(token, "Equip") then
        return
    end

    local result = invoke(
        "PetFunction",
        "EquipBest"
    )

    if type(result) == "table" and result.err then
        note("Pets", tostring(result.err))
    else
        note("Pets", "Equip Best requested")
    end
end

local function hatchEgg(token)
    local state = invoke(
        "PetFunction",
        "GetState"
    )

    if type(state) ~= "table"
        or type(state.eggs) ~= "table"
    then
        note("Hatch", "Unable to read eggs")
        return
    end

    local owned = #(state.owned or {})
    local capacity = tonumber(state.maxStorage) or 0

    if capacity > 0 and owned >= capacity then
        note("Hatch", "Pet storage full")
        return
    end

    local wins = getWins()
    local bestIndex
    local bestCost = 0
    local bestName

    for index, egg in ipairs(state.eggs) do
        local cost = tonumber(egg.cost)

        if not egg.robux
            and (egg.currency == nil or egg.currency == "wins")
            and cost
            and cost > bestCost
            and cost * Config.EggReserve <= wins
            and canSpend(cost, wins)
        then
            bestIndex = index
            bestCost = cost
            bestName = egg.name
        end
    end

    if not bestIndex then
        note(
            "Hatch",
            "Waiting for affordable egg. Wins: "
                .. tostring(wins)
        )

        return
    end

    if not valid(token, "Hatch") or rebirthBusy then
        return
    end

    local result = invoke(
        "PetFunction",
        "HatchEgg",
        bestIndex,
        1
    )

    if type(result) == "table" and result.success then
        note(
            "Hatch",
            "Hatched " .. tostring(bestName)
        )

        if valid(token, "Equip") then
            equipBest(token)
        end
    else
        note(
            "Hatch",
            "Hatch not confirmed: " .. encode(result)
        )
    end
end

local function mergePets(token)
    if not valid(token, "Merge") then
        return
    end

    if player:GetAttribute("MergeReady") then
        local result = invoke(
            "PetFunction",
            "ClaimMerge"
        )

        note(
            "Merge",
            "Claim response: " .. encode(result)
        )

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

    local equipped = {}

    for _, index in ipairs(state.equippedList or {}) do
        equipped[index] = true
    end

    local groups = {}

    for index, pet in ipairs(state.owned) do
        if not pet.locked and not equipped[index] then
            local key = tostring(pet.name)
                .. "|"
                .. tostring(pet.variant)

            groups[key] = groups[key] or {}

            table.insert(groups[key], index)
        end
    end

    for _, indices in pairs(groups) do
        if #indices >= 3
            and valid(token, "Merge")
        then
            local result = invoke(
                "PetFunction",
                "StartMerge",
                indices[1],
                indices[2],
                indices[3]
            )

            note(
                "Merge",
                "Server response: " .. encode(result)
            )

            return
        end
    end

    note("Merge", "No eligible duplicate pets")
end

--------------------------------------------------
-- FREE REWARDS
--------------------------------------------------

local function claimSpins(token)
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

    if spins <= 0 then
        note("Wheel", "Waiting for free spin")
        return
    end

    for _ = 1, spins do
        if not valid(token, "Spins") then
            return
        end

        local result = invoke(
            "SpinWheelFunction",
            "Spin"
        )

        if type(result) == "table" and result.ok then
            note(
                "Wheel",
                "Reward: " .. tostring(result.label)
            )
        else
            note(
                "Wheel",
                "Spin not confirmed: " .. encode(result)
            )

            return
        end

        task.wait(2)
    end
end

local function claimDaily(token)
    local state = invoke(
        "DailyRewardFunction",
        "GetState"
    )

    if type(state) ~= "table" then
        return
    end

    if not state.canClaim then
        note("Daily", "Waiting for daily reward")
        return
    end

    if not valid(token, "Daily") then
        return
    end

    local result = invoke(
        "DailyRewardFunction",
        "Claim"
    )

    if type(result) == "table" and result.success then
        note("Daily", "Reward claimed")
    else
        note(
            "Daily",
            "Claim not confirmed: " .. encode(result)
        )
    end
end

local function usePotions(token)
    local multipliers = {
        power = "PotionPowerMult",
        wins = "PotionWinsMult",
        luck = "PotionLuckMult"
    }

    for kind, multiplier in pairs(multipliers) do
        if not valid(token, "Potions") then
            return
        end

        local inventory = tonumber(
            player:GetAttribute("PotionInv_" .. kind)
        ) or 0

        local active = tonumber(
            value(multiplier, 1)
        ) or 1

        if inventory > 0 and active <= 1 then
            local result = invoke(
                "PotionFunction",
                "Use",
                kind
            )

            task.wait(0.5)

            note(
                "Potions",
                kind .. ": " .. encode(result)
            )
        end
    end
end

--------------------------------------------------
-- TELEPORT TEST POSITION
--------------------------------------------------

local originalPosition
local originalCharacter

local characterRemovingConnection = player.CharacterRemoving:Connect(function(character)
    if not running then return end
    cancelMovement()
    if originalCharacter == character then
        originalPosition = nil
        originalCharacter = nil
    end
end)

local function rememberPosition(character)
    if originalCharacter ~= character or not originalPosition then
        originalCharacter = character
        originalPosition = character:GetPivot()
    end
end

local function customTween()
    if not running then return end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then note("Teleport", "Character unavailable"); return end
    cancelMovement()
    rememberPosition(character)
    local token = movementGeneration
    movementBusy = true
    local target = Vector3.new(Config.TweenX, Config.TweenY, Config.TweenZ)
    local waypoint = Vector3.new(root.Position.X, target.Y, target.Z)
    local straight, sideways = Config.StraightDuration, Config.SidewaysDuration
    local function validMovement()
        return running and token == movementGeneration and player.Character == character and root.Parent == character
    end
    local function move(position, duration)
        if not validMovement() then return false end
        local tween = TweenService:Create(root, TweenInfo.new(duration, Enum.EasingStyle.Linear), {CFrame = CFrame.new(position)})
        activeTween = tween
        tween:Play()
        local result = tween.Completed:Wait()
        if activeTween == tween then activeTween = nil end
        tween:Destroy()
        return result == Enum.PlaybackState.Completed and validMovement()
    end
    task.spawn(function()
        local ok, err = pcall(function()
            note("Teleport", "Moving straight")
            if move(waypoint, straight) then
                note("Teleport", "Moving sideways")
                if move(target, sideways) then note("Teleport", "Tween completed") end
            end
        end)
        if token == movementGeneration then movementBusy = false end
        if not ok and token == movementGeneration then
            cancelMovement()
            note("Teleport", tostring(err))
        end
    end)
end

local WinPosition = CFrame.new(
    -57.0746955871582,
    17.45486831665039,
    2198.208251953125
)

local function teleportToWin()
    local character = player.Character

    if not character then
        note("Teleport", "Character unavailable")
        return
    end

    if not running then return end
    stopTweenLoop()
    rememberPosition(character)

    character:PivotTo(WinPosition)

    note("Teleport", "Moved to win test position")
end

local function returnToOriginal()
    local character = player.Character

    if not running then return end
    stopTweenLoop()
    if character and originalPosition and originalCharacter == character then
        character:PivotTo(originalPosition)
        originalPosition = nil
        originalCharacter = nil

        note("Teleport", "Returned to original position")
    end
end

--------------------------------------------------
-- RAYFIELD GEN2
--------------------------------------------------

local Rayfield = loadstring(
    game:HttpGet("https://sirius.menu/gen2")
)()

local window = Rayfield:CreateWindow({
    name = "NEXUS HUB",
    subtitle = "+1 Power Per Click | V9",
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

local boosts = window:CreateTab({name = "Boosts"})
local titles = window:CreateTab({name = "Titles"})

local teleport = window:CreateTab({
    name = "Teleport"
})

local worlds = window:CreateTab({
    name = "Worlds"
})

local settings = window:CreateTab({
    name = "Settings"
})

local function toggle(tab, name, key)
    controls[key] = tab:CreateToggle({
        name = name,
        currentValue = Config[key],

        callback = function(v)
            Config[key] = v == true
            if key == "AutoPop" then popGeneration += 1 end

            note(
                name,
                v and "Enabled" or "Disabled"
            )
        end
    })
end

local function slider(
    tab,
    name,
    key,
    minimum,
    maximum,
    step
)
    local ok, err = pcall(function()
        tab:CreateSlider({
            name = name,
            range = {minimum, maximum},
            increment = step,
            currentValue = Config[key],

            callback = function(v)
                Config[key] = tonumber(v)
                    or Config[key]
            end
        })
    end)

    if not ok then
        warn(
            "[NEXUS] Slider unavailable:",
            name,
            err
        )
    end
end

--------------------------------------------------
-- HOME
--------------------------------------------------

toggle(home, "Master Auto Train", "Master")

home:CreateButton({
    name = "Stop All Automation",

    callback = function()
        stopAll()

        for _, key in ipairs(automationKeys) do
            local control = controls[key]

            if control then
                pcall(function()
                    control:Set(false)
                end)
            end
        end

        note("System", "All automation stopped")
    end
})

home:CreateButton({
    name = "Print Player Statistics",

    callback = function()
        refresh()
        refreshRebirth()
        refreshWorld()
        getWins()

        print("========== NEXUS ==========")

        for key, data in pairs(State) do
            print(key, data)
        end

        print("===========================")
    end
})

--------------------------------------------------
-- TRAINING
--------------------------------------------------

toggle(training, "Auto Train", "Train")

slider(
    training,
    "Training Interval",
    "TrainInterval",
    0.1,
    2,
    0.1
)

--------------------------------------------------
-- CAVE
--------------------------------------------------

toggle(cave, "Auto Cave - All Supported Worlds", "Cave")

slider(
    cave,
    "Cave Hit Interval",
    "CaveInterval",
    0.1,
    2,
    0.05
)

cave:CreateButton({
    name = "Detect Current Cave",

    callback = function()
        refreshWorld()

        if not State.WorldReady then
            note("Cave", "Unable to detect world")
            return
        end

        print("[NEXUS] Current World:", State.World)

        print(
            "[NEXUS] Cave Remote:",
            CaveRemotes[State.World] or "Unsupported"
        )
    end
})

--------------------------------------------------
-- UPGRADES
--------------------------------------------------

toggle(upgrades, "Auto Upgrade", "Upgrades")
toggle(upgrades, "Fast Auto Rebirth", "Rebirth")

toggle(upgrades, "Upgrade Click Power", "UpgradeClick")
toggle(upgrades, "Upgrade Wins", "UpgradeWins")
toggle(upgrades, "Upgrade Damage", "UpgradeDamage")

toggle(
    upgrades,
    "Upgrade Attack Speed",
    "UpgradeAttackSpeed"
)

toggle(
    upgrades,
    "Upgrade Movement Speed",
    "UpgradeWalkSpeed"
)

toggle(upgrades, "Upgrade Egg Luck", "UpgradeLuck")

toggle(
    upgrades,
    "Upgrade Title Luck",
    "UpgradeTitleLuck"
)

toggle(
    upgrades,
    "Upgrade Pet Storage",
    "UpgradeStorage"
)

slider(
    upgrades,
    "Rebirth Limit (0 = Unlimited)",
    "RebirthLimit",
    0,
    2500,
    1
)

slider(
    upgrades,
    "Rebirth Check Interval",
    "RebirthInterval",
    0.15,
    3,
    0.05
)

--------------------------------------------------
-- PETS
--------------------------------------------------

toggle(pets, "Auto Hatch Best Egg", "Hatch")
toggle(pets, "Auto Equip Best", "Equip")
toggle(pets, "Auto Merge Pets", "Merge")

slider(
    pets,
    "Egg Reserve Multiplier",
    "EggReserve",
    1,
    10,
    1
)

--------------------------------------------------
-- REWARDS
--------------------------------------------------

toggle(rewards, "Auto Free Spins", "Spins")
toggle(rewards, "Auto Daily Reward", "Daily")
toggle(rewards, "Auto Use Potions", "Potions")

--------------------------------------------------
-- BOOSTS
--------------------------------------------------

toggle(boosts, "Auto Pop Free Bubbles", "AutoPop")
slider(boosts, "Pop Delay (seconds)", "PopDelay", 0.05, 1, 0.05)

boosts:CreateButton({
    name = "Print Boost Statistics",
    callback = function()
        print("[NEXUS] Bubbles popped:", State.BubblesPopped)
        print("[NEXUS] Last boost:", State.LastBoost, "x")
        print("[NEXUS] Remaining seconds:", math.max(0, State.BoostUntil - os.clock()))
    end
})

do
    local remote = RS:FindFirstChild("PopBoostEvt")
    local pending = {}
    if _G.NexusAutoPopConnection then
        pcall(function() _G.NexusAutoPopConnection:Disconnect() end)
        _G.NexusAutoPopConnection = nil
    end
    if remote and remote:IsA("RemoteEvent") then
        popConnection = remote.OnClientEvent:Connect(function(data)
            if not running or type(data) ~= "table" or data.kind ~= "free" or data.id == nil then return end
            local id = data.id
            if data.type == "show" and enabled("AutoPop") and not pending[id] then
                local token = popGeneration
                local entry = {sent = false}
                pending[id] = entry
                local life = tonumber(data.life) or 2.8
                local expires = os.clock() + life
                task.delay(math.max(life + 5, 5), function()
                    if pending[id] == entry then pending[id] = nil end
                end)
                task.delay(Config.PopDelay, function()
                    if not enabled("AutoPop") or token ~= popGeneration or os.clock() >= expires or pending[id] ~= entry then return end
                    entry.sent = true
                    local ok, err = pcall(function()
                        remote:FireServer({type = "claim", id = id})
                    end)
                    if not ok then
                        pending[id] = nil
                        note("AutoPop", tostring(err))
                    end
                end)
            elseif data.type == "popped" then
                local entry = pending[id]
                pending[id] = nil
                if entry and entry.sent then
                    State.BubblesPopped += 1
                    State.LastBoost = tonumber(data.mult) or 1
                    State.BoostUntil = os.clock() + math.max(0, tonumber(data.secs) or 0)
                    note("AutoPop", "Confirmed " .. tostring(State.LastBoost) .. "x | Total: " .. State.BubblesPopped)
                end
            end
        end)
    else
        warn("[NEXUS] PopBoostEvt unavailable")
    end
end

--------------------------------------------------
-- TITLES (manual roll)
--------------------------------------------------

do
    local busy = false
    titles:CreateButton({
        name = "Instant Roll",
        callback = function()
            if not running or busy then return end
            busy = true
            local ok, err = pcall(function()
                local remote = RS:FindFirstChild("TitleFunction")
                local module = RS:FindFirstChild("TitleConfig")
                local gui = player.PlayerGui:FindFirstChild("TitlesUI")
                local label = gui and gui:FindFirstChild("ResultName", true)
                if not remote or not module or not label then
                    note("Titles", "Title interface unavailable")
                    return
                end
                local config = require(module)
                local started = os.clock()
                local result = remote:InvokeServer("Roll", "base")
                if type(result) ~= "table" or not result.rolled then
                    note("Titles", "Roll failed or rejected")
                    return
                end
                local title = config.BY_ID[result.rolled]
                label.Text = title and (title.name or title.Name)
                    or ("Title #" .. tostring(result.rolled))
                note("Titles", "Rolled: " .. label.Text)
                print("[TITLE] New:", tostring(result.isNew))
                print("[TITLE] Total time:", math.round((os.clock() - started) * 1000), "ms")
            end)
            busy = false
            if not ok then note("Titles", tostring(err)) end
        end
    })
end

--------------------------------------------------
-- TELEPORT
--------------------------------------------------

local tweenInputs = {}

local function tweenInput(name, key, positive)
    local ok, err = pcall(function()
        tweenInputs[key] = teleport:CreateInput({
            name = name,
            currentValue = tostring(Config[key]),
            placeholderText = tostring(Config[key]),
            removeTextAfterFocusLost = false,
            callback = function(v)
                local n = tonumber(v)
                if not n or n ~= n or math.abs(n) == math.huge or (positive and n <= 0) then
                    note("Teleport", "Invalid " .. name .. "; previous value retained")
                    return
                end
                Config[key] = n
                note("Teleport", name .. " = " .. tostring(n))
            end
        })
    end)
    if not ok then warn("[NEXUS] Input unavailable:", name, err) end
end

teleport:CreateButton({
    name = "Use Current Position",
    callback = function()
        if not running then return end
        local character = player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if not root then
            note("Teleport", "Character unavailable")
            return
        end
        local position = root.Position
        local coordinates = {
            TweenX = position.X,
            TweenY = position.Y,
            TweenZ = position.Z
        }
        local updated = true
        for key, number in pairs(coordinates) do
            Config[key] = number
            local control = tweenInputs[key]
            local ok = pcall(function()
                assert(control, "Input unavailable")
                control:Set(string.format("%.17g", number))
            end)
            if not ok then updated = false end
        end
        print(string.format("[NEXUS] Current XYZ: %.17g, %.17g, %.17g", position.X, position.Y, position.Z))
        if updated then
            note("Teleport", "Current position captured")
        else
            note("Teleport", "Coordinates captured; input display update unavailable")
        end
    end
})

loopControl = teleport:CreateToggle({
    name = "Auto Tween Loop",
    currentValue = false,
    callback = function(v)
        if not v then
            tweenLoop = false
            loopGeneration += 1
            cancelMovement()
            return
        end
        if not running or tweenLoop then return end
        tweenLoop = true
        loopGeneration += 1
        local token = loopGeneration
        task.spawn(function()
            while running and tweenLoop and token == loopGeneration do
                if not movementBusy then customTween() end
                repeat task.wait(0.05) until not movementBusy or not running or token ~= loopGeneration
                local deadline = os.clock() + Config.TweenLoopDelay
                while running and tweenLoop and token == loopGeneration and os.clock() < deadline do task.wait(0.05) end
            end
        end)
    end
})

tweenInput("X Coordinate", "TweenX", false)
tweenInput("Y Coordinate", "TweenY", false)
tweenInput("Z Coordinate", "TweenZ", false)
tweenInput("Straight Duration (seconds)", "StraightDuration", true)
tweenInput("Sideways Duration (seconds)", "SidewaysDuration", true)
tweenInput("Loop Delay (seconds)", "TweenLoopDelay", true)

teleport:CreateButton({
    name = "Start Custom Tween",
    callback = function()
        stopTweenLoop()
        customTween()
    end
})

teleport:CreateButton({
    name = "Cancel Movement",
    callback = function()
        stopTweenLoop()
        note("Teleport", "Movement cancelled")
    end
})

teleport:CreateButton({
    name = "Teleport to Win Position",

    callback = function()
        teleportToWin()
    end
})

teleport:CreateButton({
    name = "Return to Original Position",

    callback = function()
        returnToOriginal()
    end
})

--------------------------------------------------
-- WORLDS
--------------------------------------------------

worlds:CreateButton({
    name = "Print World Requirements",

    callback = function()
        local state = refreshWorld()

        if not state then
            return
        end

        print("[NEXUS] Current World:", State.World)
        print("[NEXUS] Rebirths:", State.Rebirths)

        for world = 2, 15 do
            local key = world == 2
                and "req"
                or "req" .. world

            local requirement = tonumber(state[key])

            if requirement then
                print(
                    "[NEXUS] World",
                    world,
                    "Requires:",
                    requirement,
                    State.Rebirths >= requirement
                        and "Requirement met"
                        or "Locked"
                )
            end
        end
    end
})

--------------------------------------------------
-- SETTINGS
--------------------------------------------------

toggle(settings, "Debug Logging", "Debug")

-- Close only this session, including an already stopped duplicate.
settings:CreateButton({
    name = "Close This Instance",
    callback = function()
        running = false
        stopAll()

        if popConnection then
            popConnection:Disconnect()
            popConnection = nil
        end

        if characterRemovingConnection then
            characterRemovingConnection:Disconnect()
            characterRemovingConnection = nil
        end

        local ok, err = pcall(function()
            window:Destroy()
        end)

        if ok then
            print("[NEXUS] Instance closed")
        else
            warn("[NEXUS] Session stopped; window cleanup failed:", err)
        end
    end
})


slider(
    settings,
    "Spending Interval",
    "SpendInterval",
    2,
    60,
    1
)

slider(
    settings,
    "Minimum Wins To Keep",
    "MinimumWins",
    0,
    10000,
    50
)

settings:CreateButton({
    name = "Check Remote Connections",

    callback = function()
        local names = {
            "ClickTrainEvent",
            "UpgradeFunction",
            "RebirthFunction",
            "PetFunction",
            "SpinWheelFunction",
            "DailyRewardFunction",
            "PotionFunction",
            "WorldTeleportRemote",
            "PopBoostEvt"
        }

        for world = 1, 15 do
            table.insert(names, CaveRemotes[world])
        end

        for _, name in ipairs(names) do
            local remote = RS:FindFirstChild(name)

            if remote then
                print(
                    "[NEXUS] FOUND:",
                    name,
                    remote.ClassName
                )
            else
                warn("[NEXUS] MISSING:", name)
            end
        end
    end
})

--------------------------------------------------
-- TRAINING WORKER
--------------------------------------------------

task.spawn(function()
    while running do
        if not rebirthBusy
            and (
                enabled("Train")
                or enabled("Master")
            )
        then
            State.Activity = "Training"

            fire("ClickTrainEvent")
        end

        task.wait(
            math.max(0.1, Config.TrainInterval)
        )
    end
end)

--------------------------------------------------
-- AUTOMATIC WORLD CAVE WORKER
--------------------------------------------------

task.spawn(function()
    while running do
        if enabled("Cave") and not rebirthBusy then
            if State.WorldReady then
                local remoteName = CaveRemotes[State.World]

                if remoteName then
                    State.Activity = "Cave - World "
                        .. tostring(State.World)

                    note(
                        "Cave",
                        "Using " .. remoteName
                    )

                    fire(remoteName)
                else
                    note(
                        "Cave",
                        "Unsupported world: "
                            .. tostring(State.World)
                    )
                end
            else
                note("Cave", "Waiting for world detection")
            end
        end

        task.wait(
            math.max(0.1, Config.CaveInterval)
        )
    end
end)

--------------------------------------------------
-- FEATURE WORKERS
--------------------------------------------------

local function runFeature(key, action)
    if not enabled(key) then
        return
    end

    local token = generation

    local ok, err = pcall(function()
        action(token)
    end)

    if not ok then
        note(key, "Error: " .. tostring(err))
    end
end

--------------------------------------------------
-- FAST REBIRTH WORKER
--------------------------------------------------

task.spawn(function()
    while running do
        if enabled("Rebirth") then
            runFeature("Rebirth", rebirth)

            task.wait(
                math.max(0.15, Config.RebirthInterval)
            )
        else
            task.wait(0.25)
        end
    end
end)

--------------------------------------------------
-- SPENDING WORKER
--------------------------------------------------

task.spawn(function()
    while running do
        if not rebirthBusy then
            runFeature("Upgrades", buyUpgrades)
        end

        if not rebirthBusy then
            runFeature("Hatch", hatchEgg)
        end

        if not rebirthBusy then
            runFeature("Merge", mergePets)
            runFeature("Equip", equipBest)
        end

        task.wait(
            math.max(2, Config.SpendInterval)
        )
    end
end)

--------------------------------------------------
-- REWARDS WORKER
--------------------------------------------------

task.spawn(function()
    while running do
        runFeature("Spins", claimSpins)
        runFeature("Daily", claimDaily)
        runFeature("Potions", usePotions)

        task.wait(10)
    end
end)

--------------------------------------------------
-- PLAYER STATE REFRESH
--------------------------------------------------

task.spawn(function()
    while running do
        pcall(refresh)
        task.wait(1)
    end
end)

--------------------------------------------------
-- FAST WORLD DETECTION
--------------------------------------------------

task.spawn(function()
    while running do
        pcall(refreshWorld)

        task.wait(
            math.max(1, Config.WorldInterval)
        )
    end
end)

--------------------------------------------------
-- DEBUG INTERFACE
--------------------------------------------------

_G.NEXUS_POWERCLICK = {
    Config = Config,
    State = State,
    CaveRemotes = CaveRemotes,
    Stop = stopAll,
    Refresh = refresh,
    RefreshWorld = refreshWorld
}

print("================================")
print("[NEXUS] Power Per Click V9 loaded")
print("[NEXUS] Fast Rebirth: 150ms")
print("[NEXUS] World Detection: 1 second")
print("[NEXUS] Cave mapping: Worlds 1-15 (remote availability checked at runtime)")
print("[NEXUS] Automation disabled")
print("[NEXUS] Ready")
print("================================")
