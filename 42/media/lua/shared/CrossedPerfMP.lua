-- Runs Project Crossed's per-zombie checks with less repeated work. Client only.
if isServer() then return end
require 'Crossed_Core'
require 'CrossedMP_Bridge'

local Core, M = CrossedCore, CrossedMP
if not Core or not M or CrossedPerf then return end
-- After a Crossed update that renames any of these, leave Crossed exactly as it is
if not (Core.onZombieUpdate and Core.perZombie and Core.isNPCBody and Core.error and M.isMP
    and M.isLocalZombie and M.isGrappleCorpse) then
    print('[CrossedPerf] this version of Crossed is not supported, patch is off')
    return
end
CrossedPerf = {}

-- These checks already limit themselves to 100-3000 ms, calling them every frame is wasted
local SLOW = {
    BEHAVIOUR = true, HEARING = true, BLOODTRAIL = true, MP_PURSUIT = true,
    GANG = true, LADDER = true, LIVESTOCK = true, MP_WALL = true,
}
local SLOW_MS = 100
-- Zombies further than 15 tiles from every player are checked every ~80 ms, further than 30 every ~350 ms.
-- Zombies simulated by another client only play animations here, for them only local players count.
local NEAR_SQ, MID_SQ = 15 * 15, 30 * 30
local MID_MS, FAR_MS = 80, 350
-- Limb hits are reported by the hit animation, up to 2.5 s after the hit itself
local HIT_MS = 2500

local on = true
local now = 0
local players, everyone, px, py = 0, 0, {}, {} -- local players first, then the remote ones
local slowAt, nextAt, awake = Core.perZombie(), Core.perZombie(), Core.perZombie()
local entries = {}

-- The same questions are asked by almost every check, answer them once per zombie
local curZ, curLocal, curCorpse, curNPC
local isLocalZombie, isGrappleCorpse = M.isLocalZombie, M.isGrappleCorpse
function M.isLocalZombie(z)
    if z == nil or z ~= curZ then return isLocalZombie(z) end
    if curLocal == nil then curLocal = isLocalZombie(z) end
    return curLocal
end
function M.isGrappleCorpse(z)
    if z == nil or z ~= curZ then return isGrappleCorpse(z) end
    return curCorpse
end

local isNPCBody = Core.isNPCBody
function Core.isNPCBody(z)
    if z == nil or z ~= curZ then return isNPCBody(z) end
    if curNPC == nil then curNPC = isNPCBody(z) end
    return curNPC
end

local function isClimbing(z)
    return CrossedLadders ~= nil and CrossedLadders.isClimbing(z)
end

local function run(e, z)
    local ok, err = pcall(e.fn, z)
    if not ok then Core.error(e.name, 'zombie update: ' .. tostring(err)) end
end

local function runAll(z)
    if not on then
        for i = 1, #entries do
            local e = entries[i]
            if e.corpse or not (M.isMP() and isGrappleCorpse(z)) then run(e, z) end
        end
        return
    end
    local corpse = M.isMP() and isGrappleCorpse(z)
    local slow = now >= (slowAt[z] or 0)
    if slow then slowAt[z] = now + SLOW_MS - 10 + ZombRand(20) end
    local climbing = isClimbing(z)
    curZ, curLocal, curCorpse, curNPC = z, nil, corpse, nil
    for i = 1, #entries do
        local e = entries[i]
        if (e.corpse or not corpse) and (slow or not e.slow
            or (climbing and e.name == 'LADDER')
            -- bumping into a wall or fence starts the climb, that must not wait
            or (e.name == 'MP_WALL' and (z:isCollidedThisFrame() or z:getThumpTarget() ~= nil))) then
            run(e, z)
        end
    end
    curZ = nil
end

local dispatch
local function nearest(z, from, to, best)
    local x, y = z:getX(), z:getY()
    for i = from, to do
        local dx, dy = x - px[i], y - py[i]
        local d = dx * dx + dy * dy
        if best == nil or d < best then best = d end
    end
    return best
end

local function pause(z)
    if players == 0 then return 0 end
    local best = nearest(z, 1, players)
    if best > NEAR_SQ and everyone > players and isLocalZombie(z) then
        best = nearest(z, players + 1, everyone, best)
    end
    if best <= NEAR_SQ then
        return 0
    elseif best <= MID_SQ then
        return MID_MS
    end
    return FAR_MS
end

-- These rely on one-frame animation signals or move the zombie themselves
local function isBusy(z)
    return now < (awake[z] or 0) or isClimbing(z) or z:getVariableBoolean('CrossedVehicleLatch')
        or z:getThumpTarget() ~= nil or z:isAttacking() or z:isFalling() or z:isClimbing()
end

local function gate(z)
    if on and now < (nextAt[z] or 0) then return end
    local ms = pause(z)
    if on and ms > 0 and not isBusy(z) then
        nextAt[z] = now + ms * 0.8 + ZombRand(ms * 0.4)
    end
    dispatch(z)
end

-- A hit is handled on the zombie's next check, do not make it wait
Events.OnWeaponHitCharacter.Add(function(_, target)
    if target ~= nil then nextAt[target], awake[target] = nil, now + HIT_MS end
end)

local event = Events.OnZombieUpdate
local add, remove = event.Add, event.Remove
local wrapped = {}

local function fileOf(f)
    local ok, file = pcall(getFilenameOfClosure, f)
    return (tostring(ok and file or '?'):gsub('^.*[/\\]', ''))
end

-- Voices are heard within 20 tiles only, no need to try every frame for zombies the gate is resting
event.Add = function(f)
    if fileOf(f) ~= 'CrossedMaleVoices.lua' then return add(f) end
    wrapped[f] = function(z)
        if on and now < (nextAt[z] or 0) then return end
        f(z)
    end
    add(wrapped[f])
end
event.Remove = function(f) remove(wrapped[f] or f) end
local register = Core.onZombieUpdate

function Core.onZombieUpdate(name, fn)
    for i = 1, #entries do
        if entries[i].name == name then
            entries[i].fn = fn
            return
        end
    end
    entries[#entries + 1] = { name = name, fn = fn, slow = SLOW[name], corpse = name == 'CORPSEPOSE' }
    if dispatch then return end
    -- Crossed adds its own dispatcher on the first registration: take it and put the gate in its place.
    -- CORPSEPOSE is the only name CrossedMP does not wrap, runAll does that check itself.
    local outer = event.Add
    event.Add = function(f) dispatch = f end
    register('CORPSEPOSE', runAll)
    event.Add = outer
    if dispatch then
        add(gate)
        return
    end
    -- Crossed no longer registers the way we expect: hand its checks back
    print('[CrossedPerf] Crossed has changed, patch is off')
    Core.onZombieUpdate = register
    register('CORPSEPOSE', function() end)
    for i = 1, #entries do register(entries[i].name, entries[i].fn) end
end

Events.OnGameStart.Add(function()
    if not dispatch then return end
    event.Remove(dispatch) -- Crossed puts it back at game start
    remove(gate)
    add(gate)
end)

-- Sandbox option, an admin can switch the patch off without a restart
local function enabled()
    local options = SandboxVars and SandboxVars.CrossedPerfMP
    return not options or options.Enabled ~= false
end

Events.OnTick.Add(function()
    now = getTimestampMs()
    on = enabled()
    players = 0
    for i = 0, getNumActivePlayers() - 1 do
        local p = getSpecificPlayer(i)
        if p then
            players = players + 1
            px[players], py[players] = p:getX(), p:getY()
        end
    end
    everyone = players
    local online = getOnlinePlayers()
    for i = 0, (online and online:size() or 0) - 1 do
        local p = online:get(i)
        if p and not p:isLocalPlayer() then
            everyone = everyone + 1
            px[everyone], py[everyone] = p:getX(), p:getY()
        end
    end
end)

print('[CrossedPerf] loaded')
