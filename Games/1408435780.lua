if game.GameId ~= 1408435780 then
    return
end

local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/gen2"
))()

local window = Rayfield:CreateWindow({
    name = "NEXUS HUB",
    subtitle = "Thick Legends",
    sidebarLayout = true,
})

local home = window:CreateTab({
    name = "Home"
})

print("[NEXUS] Thick Legends loaded")
