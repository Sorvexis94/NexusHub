local BASE_URL =
    "https://raw.githubusercontent.com/Sorvexis94/NexusHub/main/"

local Games = {
    [10098095975] = {
        Name = "+1 Strength Per Click",
        File = "Games/10098095975.lua"
    },

    [1408435780] = {
        Name = "Thick Legends",
        File = "Games/1408435780.lua"
    }
}

local CurrentGame = Games[game.GameId]

if not CurrentGame then
    warn("[NEXUS] Unsupported game:", game.GameId)
    return
end

print("[NEXUS] Detected:", CurrentGame.Name)

local success, err = pcall(function()
    local source = game:HttpGet(
        BASE_URL .. CurrentGame.File
    )

    assert(loadstring(source))()
end)

if not success then
    warn("[NEXUS] Loading failed:", err)
end
