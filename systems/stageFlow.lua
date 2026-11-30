-- Progresion de una etapa sin cambiar de arena durante sus encuentros.
local stageFlow = {}
local constants = require("constants")
local enemies = require("entities.enemies")
local obstacles = require("entities.obstacles")
local food = require("entities.food")
local helpers = require("entities.enemyHelpers")
local worldMod = require("world.world")
local ui = require("ui.ui")
local populate = require("world.populate")

local function findPosition(st, size)
    local body = st.player and st.player.body or {}
    local head = body[1]
    local w, h = st.anchoGrilla, st.altoGrilla
    for y = 1, h - size - 1 do
        for x = 1, w - size - 1 do
            local safe = not head or math.abs(x - head.x) + math.abs(y - head.y) >= 6
            if safe then
                for dy = 0, size - 1 do
                    for dx = 0, size - 1 do
                        if not helpers.validarPos(x + dx, y + dy, body, food.pos, obstacles, w, h, enemies.list) then
                            safe = false
                        end
                    end
                end
            end
            if safe then return x, y end
        end
    end
end

function stageFlow.start(st)
    if constants.STAGE_BOSSES_ENABLED == false then
        if st.modo == "boss_rush" then st.modo = "estandar" end
        st.stagePhase = "survival"
    elseif st.modo == "boss_rush" then
        st.stagePhase = worldMod.etapa <= 5 and "miniboss" or "boss"
    else
        st.stagePhase = "survival"
    end
    if st.stagePhase == "survival" then
        local waveConfig = constants.STAGE_WAVES[worldMod.etapa] or constants.STAGE_WAVES[5]
        local duration = constants.STAGE_BOSSES_ENABLED == false
            and constants.TIMED_LEVEL_DURATION[worldMod.etapa] or waveConfig.duration
        duration = duration or constants.TIMED_LEVEL_DURATION[#constants.TIMED_LEVEL_DURATION]
        if st.modo == "endless" and worldMod.etapa > 5
            or constants.STAGE_BOSSES_ENABLED ~= false then
            st.waveTotal = waveConfig.count
            st.waveMaxTimer = waveConfig.duration / waveConfig.count
        end
        if constants.STAGE_BOSSES_ENABLED == false then
            st.stageTimeLimit = duration
            st.stageTimeRemaining = duration
        else
            st.stageTimeLimit = st.waveTotal * st.waveMaxTimer
            st.stageTimeRemaining = st.waveTimer
        end
        st.waveCurrent = 1
        if constants.STAGE_BOSSES_ENABLED == false and (st.modo ~= "endless" or worldMod.etapa <= 5) then
            st.waveTotal = 1
            st.waveMaxTimer = duration
        end
        st.waveTimer = st.waveMaxTimer
    end
    st.stageEncounterSpawned = false
end

-- Salta una fase desde el depurador; devuelve false para la fase de jefe,
-- cuya salida debe usar la transicion normal de etapa.
function stageFlow.skipPhase(st)
    if constants.STAGE_BOSSES_ENABLED == false and st.stagePhase == "survival" then
        stageFlow.finishLevel(st)
        return true
    end
    if st.stagePhase == "survival" then
        st.waveCurrent = st.waveTotal
        st.waveTimer = 0
        if constants.STAGE_BOSSES_ENABLED == false and st.modo == "endless"
            and st.waveCurrent < st.waveTotal then
            st.waveCurrent = st.waveCurrent + 1
            st.waveTimer = st.waveMaxTimer
            populate.spawnWave(st.waveCurrent, worldMod.etapa, worldMod.getCurrentRoom(), st.player.body,
                st.anchoGrilla, st.altoGrilla, obstacles, enemies, worldMod.getModifier())
            ui.addPopup("OLEADA " .. st.waveCurrent .. "/" .. st.waveTotal, math.floor(st.anchoGrilla / 2), 2)
            return
        end
        return true
    elseif st.stagePhase == "miniboss" then
        if st.modo == "boss_rush" then
            require("entities.enemyMiniBoss").clear()
            st.stageEncounterSpawned = true
            return true
        end
        require("entities.enemyMiniBoss").clear()
        st.stagePhase = "boss"
        st.stageEncounterSpawned = false
        return true
    end
    return false
end

function stageFlow.update(st, dt)
    if not st.stagePhase or st.transitionTarget then return end
    if st.stagePhase == "survival" then
        st.stageTimeRemaining = math.max(0, (st.stageTimeRemaining or st.waveTimer) - dt)
        st.waveTimer = st.stageTimeRemaining
        if st.stageTimeRemaining > 0 then return end
        st.waveTimer = 0
        if constants.STAGE_BOSSES_ENABLED ~= false and st.waveCurrent < st.waveTotal then
            st.waveCurrent = st.waveCurrent + 1
            st.waveTimer = st.waveMaxTimer
            populate.spawnWave(st.waveCurrent, worldMod.etapa, worldMod.getCurrentRoom(), st.player.body,
                st.anchoGrilla, st.altoGrilla, obstacles, enemies, worldMod.getModifier())
            ui.addPopup("OLEADA " .. st.waveCurrent .. "/" .. st.waveTotal, math.floor(st.anchoGrilla / 2), 2)
        else
            if constants.STAGE_BOSSES_ENABLED == false then
                require("systems.roomEvents").reset(st)
                require("systems.mystery").finishStageEvent(worldMod)
                stageFlow.finishLevel(st)
            else
                st.stagePhase = "miniboss"
                st.stageEncounterSpawned = false
            end
        end
    elseif st.stagePhase == "miniboss" then
        if not st.stageEncounterSpawned then
            local x, y = findPosition(st, 2)
            if not x then return end
            local boss = enemies.spawnMiniBoss(worldMod.etapa, x, y)
            if boss then
                st.stageEncounterSpawned = true
                ui.addPopup("MINI-JEFE: " .. boss.name, x, y)
            end
        elseif not enemies.getMiniBoss() then
            if st.modo == "boss_rush" then
                st.stagePhase = "intermission"
                st.transitionTarget = "siguienteEtapa"
                st.transitionPhase = 1
                st.fadeDir = 1
                st.gameState = constants.GAME_STATE_TRANSITION
                return
            end
            st.stagePhase = "boss"
            st.stageEncounterSpawned = false
        end
    elseif st.stagePhase == "boss" and not st.stageEncounterSpawned then
        local x, y = findPosition(st, 1)
        if not x then return end
        local mod = worldMod.getStageMod()
        local hp = st.modo == "boss_rush" and (constants.BOSS_HEADBUTT_HP or 12)
            or math.floor((constants.BOSS_HEADBUTT_HP or 12) * (mod.hpMult or 1))
        local boss = enemies.spawnBoss(worldMod.etapa, st.anchoGrilla, st.altoGrilla, hp, 5 + worldMod.etapa * 2)
        if boss then
            boss.x, boss.y = x, y
            st.stageEncounterSpawned = true
            ui.addPopup("JEFE: CABECEALO CON COMBO x2+", x, y)
        end
    end
end

function stageFlow.finishLevel(st)
    st.stagePhase = "intermission"
    st.transitionTarget = worldMod.etapa >= 5 and "completado" or "siguienteEtapa"
    st.transitionPhase, st.fadeDir = 1, 1
    st.gameState = constants.GAME_STATE_TRANSITION
end

return stageFlow
