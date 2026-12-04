if game.GameId ~= 10098095975 then
    warn("NEXUS: Unsupported experience")
    return
end

local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/gen2"
))()

local RS = game:GetService("ReplicatedStorage")
local player = game:GetService("Players").LocalPlayer

local Remotes = RS:WaitForChild("Remotes")
local Events = Remotes:WaitForChild("Events")

local window = Rayfield:CreateWindow({
    name = "NEXUS",
    subtitle = "+1 Strength Per Click",
    sidebarLayout = true,
})

local home = window:CreateTab({
    name = "Home",
    icon = 93364949241311
})

local function createAutomation(name, interval, action)
    local enabled = false
    local generation = 0

    home:CreateToggle({
        name = name,
        callback = function(value)
            enabled = value
            generation += 1

            local current = generation

            if value then
                task.spawn(function()
                    while enabled and generation == current do
                        local success, err = pcall(action)

                        if not success then
                            warn("[NEXUS]", name, err)
                            enabled = false
                            break
                        end

                        task.wait(interval)
                    end
                end)
            end
        end,
    })
end

-- AUTO CLICK
createAutomation("Auto Click", 0.1, function()
    Events.ClickRemote:FireServer()
end)

-- AUTO DAMAGE WALL
createAutomation("Auto Damage Wall", 1, function()
    Events.DamageWall:FireServer()
end)

-- AUTO HATCH PETS
createAutomation("Auto Hatch Pets", 3, function()
    Remotes.HatchPet:FireServer("Winter", 3, {})
end)

-- TELEPORT TAB
local teleport = window:CreateTab({
    name = "Teleport"
})

local destination = CFrame.new(
    1766.57470703125,
    39.5926628112793,
    -829.4327392578125
)

local teleportEnabled = false
local teleportGeneration = 0
local originalPosition = nil
local originalCharacter = nil

teleport:CreateToggle({
    name = "World 5 Win",
    callback = function(value)
        if teleportEnabled == value then
            return
        end

        teleportEnabled = value
        teleportGeneration += 1

        local current = teleportGeneration

        if value then
            originalCharacter = player.Character

            if originalCharacter then
                originalPosition = originalCharacter:GetPivot()
            end

            task.spawn(function()
                while teleportEnabled
                    and teleportGeneration == current do

                    local character = player.Character

                    if character then
                        character:PivotTo(destination)
                    end

                    task.wait(1)
                end
            end)
        else
            local character = player.Character

            if character
                and character == originalCharacter
                and originalPosition then

                character:PivotTo(originalPosition)
            end

            originalPosition = nil
            originalCharacter = nil
        end
    end,
})

print("[NEXUS] Loaded successfully")
