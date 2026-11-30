-- systems/gameflow.lua — Flujo de partida: arranque de juego/salas, perfiles (sin globals)
local gameflow = {}
local constants = require("constants")
local world = require("core.world")
local persistence = require("systems.persistence")
local items = require("systems.items")
local shop = require("systems.shop")
local playerMod = require("systems.player")
local snakeMod = require("entities.snake")
local foodMod = require("entities.food")
local enemiesMod = require("entities.enemies")
local obstaclesMod = require("entities.obstacles")
local worldMod = require("world.world")
local uiMod = require("ui.ui")
local sound = require("audio.sound")
local shadersMod = require("render.shaders")
local achievements = require("systems.achievements")
local mutatorsMod = require("systems.roomMutators")
local mysteryMod = require("systems.mystery")

function gameflow.applyActiveProfile()
    local profile = persistence.getActiveProfile()
    local st = world.state
    shop.reset(false)
    if not profile then
        st.monedas = 0
        st.highScore = persistence.cargar() or 0
        st.highestStreak = 1.0
        return
    end
    st.monedas = profile.monedas or 0
    st.highScore = profile.highScore or 0
    st.modo = profile.modo or "estandar"
    st.skin = profile.skin or "classic"
    if profile.stats and profile.stats.highestStreak then
        st.highestStreak = profile.stats.highestStreak
    else
        st.highestStreak = 1.0
    end
    -- Apply persistent passive unlocks to shop inventory
    for id, unlocked in pairs(profile.unlocks or {}) do
        if unlocked and items.registry[id] then
            local def = items.registry[id]
            if def.itemType == "passive" then
                shop.inventory[id] = true
            end
        end
    end
end

function gameflow.calculateCurrentSpeed(base, fruits)
    return playerMod.calculateCurrentSpeed(base, fruits)
end

function gameflow.resetGame(keepShopInventory)
    local st = world.state
    st.player = snakeMod.reset()
    st.cronometro = 0
    st.baseSpeed = constants.VELOCIDAD_INICIAL
    st.velocidadActual = playerMod.calculateCurrentSpeed(st.baseSpeed, 0)
    st.puntuacion = 0
    st.frutasContador = 0
    if not keepShopInventory then
        st.monedas = 0
        st.survivalStreak = 1.0
    end
    st.survivalStreak = st.survivalStreak or 1.0
    st.highestStreak = st.highestStreak or 1.0
    st.deathModalOpen = false
    st.roomDamaged = false
    st.deathAnimTimer = 0
    st.lastObstacleScore = 0
    local okShrine, shrineMod = pcall(require, "systems.shrine")
    st.magnetRange = (okShrine and shrineMod.magnetBase()) or 0
    -- P05: cancelar handles pooled antes de limpiar (evitar onEnd tardío)
    if st.activeTimers then
        local timers = require("core.timers")
        for _, t in ipairs(st.activeTimers) do
            if t._handle then pcall(function() timers.cancel(t._handle) end) end
        end
    end
    st.activeTimers = {}
    st.scoreMultiplier = 1
    st.coinBonus = 0
    st.timeScale = 1
    st.activePS = {}
    st.transitionTarget = nil
    st.transitionPhase = nil
    st.transitionHoldTimer = 0
    obstaclesMod.init()
    enemiesMod.init()
    uiMod.resetPopups()
    -- cancelar tweens de shockwaves pendientes
    if st.shockwaves then
        local timers = require("core.timers")
        for _, sw in ipairs(st.shockwaves) do
            if sw._tween then pcall(function() timers.cancel(sw._tween) end) end
        end
    end
    st.shockwaves = {}
    st.comboFlashTimer = 0
    st.comboCount = 0
    st.comboDisplay = 0
    st.comboIntensity = 0
    st.lastEatTime = 0
    if keepShopInventory then
        for id, owned in pairs(shop.inventory) do
            if owned then
                if id == "speedReducer" then
                    st.baseSpeed = math.min(constants.MAX_BASE_SPEED, (st.baseSpeed or constants.VELOCIDAD_INICIAL) + constants.SPEED_REDUCER_AMOUNT)
                    st.velocidadActual = playerMod.calculateCurrentSpeed(st.baseSpeed, st.frutasContador or 0)
                elseif id == "extraCoin" then
                    st.coinBonus = 1
                end
            end
        end
    else
        shop.reset()
    end
    -- Tarot IX. Espejo Astral: el wrap gratis se recarga cada sala
    st.astralWrapUsed = false
    -- Arsenal 51-60: limpiar estado por sala (trampas, rayo, historial, bateria)
    st.placedTraps = {}
    st.orbitalBeam = nil
    st.historyBuffer = {}
    st.batteryUsed = false
    st.pendingDeathTimer = nil
    st._wasSlimeSlowed = false
    st.roomUsedBomb = false
    st.roomUsedShield = false
end

function gameflow.iniciarSala(keepInventory)
    local st = world.state
    if not st.anchoGrilla or st.anchoGrilla == 0 or not st.altoGrilla or st.altoGrilla == 0 then
        gameflow.recalcularGrilla()
    end
    local previousScore = keepInventory and st.puntuacion or 0
    gameflow.resetGame(keepInventory)
    worldMod.puntajeSala = 0
    st.puntuacion = previousScore
    if constants.STAGE_BOSSES_ENABLED == false and st.modo == "boss_rush" then st.modo = "estandar" end
    require("systems.stageFlow").start(st)
    if st.modo == "endless" and worldMod.etapa > 5 then
        local waveConfig = constants.STAGE_WAVES[5]
        st.waveTotal = waveConfig.count
        st.waveMaxTimer = waveConfig.duration / waveConfig.count
        st.waveCurrent = 1
        st.waveTimer = st.waveMaxTimer
    end
    mysteryMod.assignStage(worldMod)
    -- Room Mutators (GDD §19): roll antes de poblar (Dual duplica spawns)
    mutatorsMod.apply(worldMod.sala, worldMod.getCurrentRoom())
    -- Velo Silencioso: registra monedas al entrar para duplicar al superar
    mutatorsMod.silentMarkCoins(st.monedas or 0)
    worldMod.populateRoom(st.player.body, st.anchoGrilla, st.altoGrilla, obstaclesMod.pos, foodMod, enemiesMod, obstaclesMod)
    local okRev, roomEvents = pcall(require, "systems.roomEvents")
    if okRev and roomEvents and st.stagePhase ~= "survival" then roomEvents.roll(worldMod, st, enemiesMod) end
    if worldMod.sala == 1 then
        local bName = worldMod.getBiomeName()
        uiMod.addPopup("ETAPA " .. worldMod.etapa .. ": " .. string.upper(bName), math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 3)
    end
    if st.stagePhase == "survival" then
        st.stageTimeLimit = st.waveMaxTimer
        st.stageTimeRemaining = st.waveTimer
    end
    if constants.STAGE_BOSSES_ENABLED ~= false and enemiesMod.boss and enemiesMod.boss.alive then
        uiMod.addPopup("JEFE: CABECEALO CON COMBO x2+ PARA HERIRLO", math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 2)
    end
    local mb = constants.STAGE_BOSSES_ENABLED ~= false and enemiesMod.getMiniBoss and enemiesMod.getMiniBoss()
    if mb and mb.alive then
        uiMod.addPopup("MINI-JEFE: " .. (mb.name or "ELITE"), math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 2)
        uiMod.addPopup("CABECEALO CON COMBO x2+ PARA HERIRLO", math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 1)
    end
    -- Room Mutators (GDD §19): banner del mutador activo de la sala
    local mutDef = mutatorsMod.getDef()
    if mutDef then
        uiMod.addPopup("MUTADOR: " .. string.upper(mutDef.tag), math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 4)
        sound.play("buttonClick")
    end
    -- Mystery Rooms (GDD §15): banner + runtime fresco al entrar
    local mysDef = mysteryMod.currentDef(worldMod)
    if mysDef then
        mysteryMod.begin()
        uiMod.addPopup("EVENTO: " .. mysDef.name, math.floor(st.anchoGrilla / 2), math.floor(st.altoGrilla / 2) - 5)
        sound.play("highScore")
    end
    -- Tarot X. Bolsa de Midas: 3 monedas al iniciar cada sala (GDD §14)
    local hasTarot, tarotMod = pcall(require, "systems.tarot")
    if hasTarot and tarotMod.has("midas_pouch") then
        st.monedas = (st.monedas or 0) + 3
        local head = st.player.body and st.player.body[1]
        uiMod.addPopup("MIDAS +3$", head and head.x or 5, head and head.y or 5)
        sound.play("buttonClick")
    end
    -- Sombra Acechante (GDD §19.65): el espectro reaparece cada sala de la etapa
    if constants.STAGE_BOSSES_ENABLED ~= false and mutatorsMod.stageShadowActive() then
        local head = st.player.body and st.player.body[1]
        mutatorsMod.data().shadow = mutatorsMod.spawnShadowPos(head, st.anchoGrilla, st.altoGrilla, obstaclesMod.pos)
    end
    -- Fiebre del Oro (GDD §15.3): sala sin enemigos + 20 monedas 12s
    if mysteryMod.goldRushActive(worldMod) then
        if not st.stagePhase then enemiesMod.init() end
        mysteryMod.beginGoldRush(st.anchoGrilla, st.altoGrilla)
    end
    -- Espejo (GDD §15.2): espectro del mismo largo al lado opuesto
    if mysteryMod.current(worldMod) == "doppelganger" then
        mysteryMod.beginDoppel(st.player.body, st.anchoGrilla, st.altoGrilla)
    end
    -- Sellos (GDD §15.4): runas 1-2-3 + 2 patrulleros en cruz
    if mysteryMod.current(worldMod) == "trial_triads" then
        mysteryMod.beginTriads(st.anchoGrilla, st.altoGrilla)
        local helpersOk, helpers = pcall(require, "entities.enemyHelpers")
        for _, spot in ipairs({
            {x = math.floor(st.anchoGrilla / 2), y = 1},
            {x = 1, y = math.floor(st.altoGrilla / 2)},
        }) do
            local sx, sy = spot.x, spot.y
            if helpersOk then
                local fx, fy = helpers.sampleFreeTile(st.anchoGrilla, st.altoGrilla, st.player.body, obstaclesMod, enemiesMod.list, 2, 30)
                if fx then sx, sy = fx, fy end
            end
            if enemiesMod.spawnAt then enemiesMod.spawnAt("patroller", sx, sy, {}) end
        end
    end
end

function gameflow.flushPendingAchievements()
    local st = world.state
    if not st.pendingAchievements or #st.pendingAchievements == 0 then return end
    for _, aid in ipairs(st.pendingAchievements) do
        local reg = achievements and achievements.registry and achievements.registry[aid]
        if reg then
            uiMod.showToast({id=aid, title=reg.title, subtitle=reg.desc, reward=reg.reward})
        end
    end
    st.pendingAchievements = {}
end

function gameflow.triggerDeathAnimation()
    local st = world.state
    st.deathModalOpen = false
    st.roomDamaged = true
    st.shakeTimer = constants.SHAKE_DURATION or 0.3
    st.hitPause = 0.08
    shadersMod.triggerDamage(1.0, 0.9)
    st.fadeDir = 1
    st.deathAnimTimer = 0
    local head = st.player and st.player.body and st.player.body[1]
    if head then
        st.lastDeathHead = {x = head.x, y = head.y}
    end
    st.gameState = constants.GAME_STATE_DEATH_ANIMATION
end

function gameflow.acceptDeath()
    local st = world.state
    st.deathModalOpen = false
    st.survivalStreak = 1.0
    st.fadeDir = -1
    local oldHighScore = st.highScore or 0
    st.highScore = persistence.guardar(st.puntuacion, st.highScore)
    if persistence.closeRunToShrine then persistence.closeRunToShrine() end
    local okBoA, bountyArc = pcall(require, "systems.bounty")
    if okBoA and bountyArc then pcall(function() bountyArc.archive() end) end
    if st.modo == "daily" or st.modo == "diario" or st.dailySeed ~= nil then
        local okDaily, dailyMod = pcall(require, "systems.daily")
        local activeProf = persistence.getActiveProfile and persistence.getActiveProfile()
        if okDaily and dailyMod and activeProf then
            local stagesCleared = st.stagePhase and math.max(0, (worldMod.etapa or 1) - 1) or nil
            local entry = dailyMod.recordRun(activeProf, st.puntuacion or 0, worldMod.etapa or 1,
                st.stagePhase and 0 or (worldMod.sala or 1) - 1, nil, stagesCleared)
            persistence.syncDailyHistory(entry)
            st.lastDailyResult = entry
            st.dailyModalOpen = true
        end
        if gameflow.recordDailyAttempt then
            gameflow.recordDailyAttempt(st.puntuacion or 0)
        end
    end
    persistence.syncActiveProfile()
    achievements.check("scoreReached", {score = st.highScore})
    st.nuevoHighScore = st.highScore > oldHighScore
    st.dailySeed = nil
    worldMod.init()

    if st.nuevoHighScore then
        st.celebrationTimer = constants.HIGH_SCORE_CELEBRATION_DURATION
        st.gameState = constants.GAME_STATE_HIGH_SCORE
    else
        gameflow.flushPendingAchievements()
        gameflow.applyActiveProfile()
        st.gameState = constants.GAME_STATE_SHOP
        sound:playSegment("intro")
        shop.abrir(st.monedas, true)
    end
end

function gameflow.revivePlayer()
    local st = world.state
    local okShrine, shrineMod = pcall(require, "systems.shrine")
    local cost = (okShrine and shrineMod.reviveCost()) or constants.REVIVE_COIN_COST or constants.REVIVE_COST or 30
    if (st.monedas or 0) < cost then return false end

    st.monedas = st.monedas - cost
    persistence.syncActiveProfile()

    st.deathModalOpen = false
    if not st.player or not st.player.body or #st.player.body == 0 then
        st.player = snakeMod.reset()
    end

    if st.lastDeathHead then
        local w = st.anchoGrilla or 40
        local h = st.altoGrilla or 28
        local dx = math.max(3, math.min(w - 4, st.lastDeathHead.x))
        local dy = math.max(3, math.min(h - 4, st.lastDeathHead.y))
        st.player.body = {
            {x = dx, y = dy},
            {x = dx - 1, y = dy},
            {x = dx - 2, y = dy}
        }
        st.player.prevBody = {
            {x = dx, y = dy},
            {x = dx - 1, y = dy},
            {x = dx - 2, y = dy}
        }
        st.player.dirX = 1
        st.player.dirY = 0
    end

    st.player.ghost = true
    st.player.ghostTimer = constants.REVIVE_GHOST_DURATION or 3.0
    st.player.flashTimer = constants.REVIVE_GHOST_DURATION or 3.0

    -- Limpiar enemigos en un radio de 3 casillas de la cabeza de la serpiente
    local head = st.player.body and st.player.body[1]
    if head then
        for i = #enemiesMod.list, 1, -1 do
            local e = enemiesMod.list[i]
            if e.alive and math.abs(e.x - head.x) <= 3 and math.abs(e.y - head.y) <= 3 then
                enemiesMod.killEnemy(i)
            end
        end
    end

    st.gameState = constants.GAME_STATE_PLAYING
    sound.play("highScore")
    return true
end

function gameflow.recalcularGrilla()
    local st = world.state
    local w, h = 640, 360
    if love.graphics and love.graphics.getWidth and love.graphics.getHeight then
        w = love.graphics.getWidth() or 640
        h = love.graphics.getHeight() or 360
        -- Fallback to getDimensions for high-DPI correctness
        if love.graphics.getDimensions then
            local gw, gh = love.graphics.getDimensions()
            if gw and gh and gw > 0 and gh > 0 then w, h = gw, gh end
        end
    elseif love.window and love.window.getMode then
        local ww, wh = love.window.getMode()
        if ww and wh then w, h = ww, wh end
    end
    local blockSize = (constants and constants.TAMANIO_BLOQUE) or 20
    local gridOffsetY = (constants and constants.GRID_OFFSET_Y) or 30
    local maxCols = (constants and constants.MAX_GRID_COLS) or 40
    local maxRows = (constants and constants.MAX_GRID_ROWS) or 28
    local rawCols = math.floor(w / blockSize)
    local rawRows = math.floor((h - gridOffsetY) / blockSize)
    st.anchoGrilla = math.max(10, math.min(rawCols, maxCols))
    st.altoGrilla  = math.max(10, math.min(rawRows, maxRows))
    local gridW = st.anchoGrilla * blockSize
    local gridH = st.altoGrilla * blockSize
    local gameH = gridOffsetY + gridH
    -- Centrado horizontal perfecto (floor para pixel-perfect)
    st.gridOffsetX = math.floor((w - gridW) / 2)
    st.gridOffsetY = gridOffsetY
    -- Centrado vertical del bloque completo (HUD+grid) en ventana
    st.gameOffsetY = math.floor(math.max(0, h - gameH) / 2)
    -- Clamp para evitar offsets negativos si ventana muy pequeña
    if st.gridOffsetX < 0 then st.gridOffsetX = 0 end
    if st.gameOffsetY < 0 then st.gameOffsetY = 0 end
end

function gameflow.recordDailyAttempt(score)
    local okP, persistence = pcall(require, "systems.persistence")
    if not okP or not persistence then return end
    local prof = persistence.getActiveProfile()
    if not prof then return end
    prof.dailyHistory = prof.dailyHistory or {}
    local key = tostring(os.date("%Y%m%d"))
    local entry = prof.dailyHistory[key] or {date = key, score = 0, timestamp = os.time()}
    if score and type(score) == "number" then
        entry.score = math.max(entry.score or 0, score)
    end
    prof.dailyHistory[key] = entry
    persistence.saveProfiles()
end

function gameflow.startRun()
    local st = world.state
    st.stageVictorySummary = nil
    if st.modo == "diario" or st.modo == "daily" then
        st.dailySeed = gameflow.getDailySeed()
    end
    worldMod.init()
    st.mundoCompletado = false
    st.ironBodyUsed = false
    gameflow.iniciarSala(false)
    local okShrine, shrineMod = pcall(require, "systems.shrine")
    if okShrine and shrineMod then st.monedas = (st.monedas or 0) + shrineMod.heritageCoins() end
    local okBo0, bountyRoll = pcall(require, "systems.bounty")
    if okBo0 and bountyRoll then pcall(function() bountyRoll.roll() end) end
    local okModes, modesMod = pcall(require, "systems.modes")
    if okModes and modesMod then pcall(function() modesMod.applyOnStart(st) end) end
    if st.modo == "diario" then
        gameflow.recordDailyAttempt(0)
    end
    st.fadeAlpha = 0
    st.fadeDir = 0
    st.gameState = constants.GAME_STATE_PLAYING
end
function gameflow.getDailySeed(dateTbl, salt)
    local okRng, RNG = pcall(require, "core.rng")
    local okCfg, cfg = pcall(require, "core.config")
    local s = salt or (okCfg and cfg.DAILY_SEED_SALT) or 7919
    local d = dateTbl or (os and os.date and os.date("*t")) or {year = 2026, month = 9, day = 20}
    if okRng and RNG and RNG.dailySeed then
        return RNG.dailySeed(d.year, d.month, d.day, s)
    end
    return (d.year * 10000 + d.month * 100 + d.day) * 31 + (s % 100000)
end
function gameflow.startDailyRun(dateTbl)
    local st = world.state
    st.stageVictorySummary = nil
    st.modo = "diario"
    local seed = gameflow.getDailySeed(dateTbl)
    st.dailySeed = seed
    worldMod.init()
    st.mundoCompletado = false
    st.ironBodyUsed = false
    gameflow.iniciarSala(false)
    local okShrine, shrineMod = pcall(require, "systems.shrine")
    if okShrine and shrineMod then st.monedas = (st.monedas or 0) + shrineMod.heritageCoins() end
    local okBo0d, bountyRollD = pcall(require, "systems.bounty")
    if okBo0d and bountyRollD then pcall(function() bountyRollD.roll() end) end
    local okModesD, modesModD = pcall(require, "systems.modes")
    if okModesD and modesModD then pcall(function() modesModD.applyOnStart(st) end) end
    gameflow.recordDailyAttempt(0)
    st.fadeAlpha = 0
    st.fadeDir = 0
    st.gameState = constants.GAME_STATE_PLAYING
    return seed
end

function gameflow.transitionToShop()
    local st = world.state
    persistence.syncActiveProfile()
    st.gameState = constants.GAME_STATE_SHOP
    sound.playSegment("intro")
    shop.abrir(st.monedas, true)
end

function gameflow.returnToMenu()
    local st = world.state
    if persistence.closeRunToShrine then persistence.closeRunToShrine() end
    local okBoR, bountyArcR = pcall(require, "systems.bounty")
    if okBoR and bountyArcR then pcall(function() bountyArcR.archive() end) end
    if persistence.syncModeSkin then pcall(function() persistence.syncModeSkin(st.modo, st.skin) end) end
    persistence.syncActiveProfile()
    shop.reset()
    st.dailySeed = nil
    st.fadeDir = -1
    st.gameState = constants.GAME_STATE_MENU
    st.introTimer = st.introPlayed and (constants.INTRO_READY or 4.5) or 0
    st.pendingAchievements = {}
end

function gameflow.continueFromShop()
    local st = world.state
    persistence.syncActiveProfile()
    st.fadeAlpha = 1
    st.fadeDir = -1
    local monedasGuardadas = st.monedas
    gameflow.iniciarSala(true)
    st.monedas = monedasGuardadas
    persistence.syncActiveProfile()
    st.bossHealthDisplay = nil
    st.gameState = constants.GAME_STATE_PLAYING
    st.pendingAchievements = {}
end

return gameflow
