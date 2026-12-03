local Data = require("BattleMusicData")
local Music = {}

-- Data.tracks supplies stable ordering and titles. Only Data.combat has
-- region/state bindings for playlists that loop during gameplay.
local tracks = {}
for _, row in ipairs(Data.tracks) do
    local binding = Data.combat[row[1]]
    if binding then tracks[#tracks + 1] = {title = row[2], binding = binding} end
end

local function draw(playlist)
    local bag = playlist.bag
    if not bag or #bag == 0 then
        bag = {table.unpack(tracks)}
        for i = #bag, 2, -1 do
            local j = math.random(i)
            bag[i], bag[j] = bag[j], bag[i]
        end
        if #bag > 1 and bag[#bag] == playlist.lastDraw then
            local j = math.random(#bag - 1)
            bag[#bag], bag[j] = bag[j], bag[#bag]
        end
        playlist.bag = bag
    end
    local track = table.remove(bag)
    playlist.lastDraw = track
    return track
end

local function cue(binding, title, moYuan)
    local exitMs = binding[4] and math.floor(binding[4] * 1000 + .5)
    if binding[1] == moYuan.region and binding[2] == moYuan.state then exitMs = moYuan.introExitMs end
    return {title = title, region = binding[1], state = binding[2], loopState = binding[3], introExitMs = exitMs}
end

function Music.choose(stage, player, moYuan)
    -- The run owns the shuffle bag. Preload, engagement and subsequent calls for
    -- the same spawned stage all refer to the same selection.
    local owner = player or stage
    local playlist = owner.mingzhuPlaylist
    if not playlist then
        playlist = {}
        owner.mingzhuPlaylist = playlist
    end
    if playlist.stage == stage then return playlist.cue end
    local chosen
    for _, member in ipairs(stage.members) do
        local binding = not member.regularMob and Data.bosses[member.id]
        if binding then
            chosen = cue(binding, member.name or member.id, moYuan)
            break
        end
    end
    if not chosen then
        local track = draw(playlist)
        chosen = cue(track.binding, track.title, moYuan)
    end
    playlist.stage, playlist.cue = stage, chosen
    return chosen
end

return Music
