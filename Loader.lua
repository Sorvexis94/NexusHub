local BASE_URL =
    "https://github.com/Sorvexis94/NexusHub/raw/refs/heads/main/"

local Games = {
    [10098095975] = {
        Name = "+1 Strength Per Click",
        File = "Games/10098095975.lua"
    },

    [10485201326] = {
        Name = "+1 Power Per Click",
        File = "Games/10485201326.lua"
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

    assert(#source > 0, "Downloaded script is empty")
    assert(loadstring(source))()
end)

if not success then
    warn("[NEXUS] Loading failed:", err)
end

--------------------------------------------------
-- TELEPORT RELOAD
--------------------------------------------------

if queue_on_teleport then
    queue_on_teleport([[
        loadstring(game:HttpGet("https://github.com/Sorvexis94/NexusHub/raw/refs/heads/main/Loader.lua"))()
    ]])

    print("[NEXUS] Teleport reload queued")
else
    warn("[NEXUS] Teleport reload unavailable")
end
