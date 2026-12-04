if game.GameId ~= 10485201326 then
    return
end

local Rayfield = loadstring(game:HttpGet(
    "https://sirius.menu/gen2"
))()

local window = Rayfield:CreateWindow({
    name = "NEXUS HUB",
    subtitle = "+1 Power Per Click",
    sidebarLayout = true,
})

local home = window:CreateTab({
    name = "Home",
    icon = 93364949241311
})

print("[NEXUS] +1 Power Per Click loaded")
