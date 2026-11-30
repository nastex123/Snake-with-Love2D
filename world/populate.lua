local constants = require("constants")
local populate = {}
local mutatorsMod = require("systems.roomMutators")

local function tileFree(avoidList, gx, gy, ancho, alto)
    if not gx or not gy or gx < 0 or gy < 0 or gx >= ancho or gy >= alto then return false end
    for _, a in ipairs(avoidList or {}) do
        local req = math.max(a.radius or 0, 2)
        if math.abs(gx - a.x) + math.abs(gy - a.y) < req then return false end
    end
    return true
end

local function buildAvoidList(snakeBody, obstaclesPos, enemiesList, foodPos, twinPos)
    local list = {}
    if snakeBody then
        for _, s in ipairs(snakeBody) do
            list[#list + 1] = {x = s.x, y = s.y, radius = 0}
        end
    end
    if obstaclesPos then
        for _, o in ipairs(obstaclesPos) do
            list[#list + 1] = {x = o.x, y = o.y, radius = 0}
        end
    end
    if enemiesList then
        for _, e in ipairs(enemiesList) do
            if e.alive then
                list[#list + 1] = {x = e.x, y = e.y, radius = 1}
            end
        end
    end
    if foodPos and foodPos.x and foodPos.y then
        list[#list + 1] = {x = foodPos.x, y = foodPos.y, radius = 0}
    end
    if twinPos and twinPos.x and twinPos.y then
        list[#list + 1] = {x = twinPos.x, y = twinPos.y, radius = 0}
    end
    return list
end

local function samplePosition(ancho, alto, avoidList, attempts, minDist)
    minDist = minDist or 1
    attempts = attempts or 60
    for _ = 1, attempts do
        local gx = love.math.random(0, ancho - 1)
        local gy = love.math.random(0, alto - 1)
        local valid = true
        for _, a in ipairs(avoidList) do
            local dist = math.abs(gx - a.x) + math.abs(gy - a.y)
            local reqDist = math.max(a.radius or 0, minDist)
            if dist < reqDist then
                valid = false
                break
            end
        end
        if valid then return gx, gy end
    end
    return nil, nil
end

local function reservePosition(avoidList, gx, gy, radius)
    table.insert(avoidList, {x = gx, y = gy, radius = radius or 2})
end

local function placeNEntities(spawnFn, count, ancho, alto, avoidList, params)
    params = params or {}
    local placed = 0
    local initialMinDist = params.minDist or 1
    local minFallback = 1
    for _ = 1, count do
        local gx, gy
        local curMinDist = initialMinDist
        while curMinDist >= minFallback do
            gx, gy = samplePosition(ancho, alto, avoidList, params.attempts or 60, curMinDist)
            if gx then break end
            curMinDist = math.floor(curMinDist / 2)
        end
        if gx then
            spawnFn(gx, gy)
            reservePosition(avoidList, gx, gy, params.avoidRadius or 2)
            placed = placed + 1
        else
            break
        end
    end
    return placed
end

function populate.populateRoom(worldOrSnake, snakeOrW, wOrH, hOrObs, obsOrFood, foodOrEnemies, enemiesOrObsMod, optObsMod)
    local world, snakeBody, anchoGrilla, altoGrilla, obstaclesList, foodMod, enemiesMod, obstaclesMod
    if type(snakeOrW) == "number" and type(wOrH) == "number" then
        world = require("world.world")
        snakeBody = worldOrSnake
        anchoGrilla = snakeOrW
        altoGrilla = wOrH
        obstaclesList = hOrObs
        foodMod = obsOrFood
        enemiesMod = foodOrEnemies
        obstaclesMod = enemiesOrObsMod
    else
        world = worldOrSnake or require("world.world")
        snakeBody = snakeOrW
        anchoGrilla = wOrH
        altoGrilla = hOrObs
        obstaclesList = obsOrFood
        foodMod = foodOrEnemies
        enemiesMod = enemiesOrObsMod
        obstaclesMod = optObsMod
    end

    local room = world.getCurrentRoom and world.getCurrentRoom()
    if not room then
        if foodMod and foodMod.generar then
            foodMod.generar(snakeBody, anchoGrilla, altoGrilla, obstaclesList)
        end
        if enemiesMod and enemiesMod.generar then
            enemiesMod.generar(snakeBody, foodMod and foodMod.pos, obstaclesList, anchoGrilla, altoGrilla, world.getModifier and world.getModifier() or {})
        end
        return
    end

    local template = world.roomTemplates and world.roomTemplates[room.template]
    if not template then
        if foodMod and foodMod.generar then
            foodMod.generar(snakeBody, anchoGrilla, altoGrilla, obstaclesList)
        end
        if enemiesMod and enemiesMod.generar then
            enemiesMod.generar(snakeBody, foodMod and foodMod.pos, obstaclesList, anchoGrilla, altoGrilla, world.getModifier and world.getModifier() or {})
        end
        return
    end

    local rules = template.spawnRules or {}
    local stageMod = (world.getStageMod and world.getStageMod()) or { countMult = 1.0, hpMult = 1.0 }
    local enemiesRules = rules.enemies or {}
    local foodRule = rules.food or {baseCount = 1}
    local obstaclesRule = rules.obstacles or {baseCount = 0}
    local bossRule = rules.boss
    local isBossRoom = (bossRule ~= nil) or (world.esJefe and world.esJefe())

    -- Build avoid list from snake body + existing obstacles + existing enemies + food
    local avoidList = buildAvoidList(
        snakeBody,
        (obstaclesMod and obstaclesMod.pos) or obstaclesList,
        enemiesMod and enemiesMod.list,
        foodMod and foodMod.pos,
        foodMod and foodMod.twinPos
    )

    -- 1. Si es sala de jefe, reservar PRIMERO el centro + 8 celdas adyacentes (área 3x3)
    -- para evitar que obstáculos, comida o adds aparezcan sobre el boss
    if isBossRoom then
        local cx = math.floor(anchoGrilla / 2)
        local cy = math.floor(altoGrilla / 2)
        for dx = -1, 1 do
            for dy = -1, 1 do
                local rx, ry = cx + dx, cy + dy
                if rx >= 0 and rx < anchoGrilla and ry >= 0 and ry < altoGrilla then
                    reservePosition(avoidList, rx, ry, 1)
                end
            end
        end
    end

    -- 2. Place obstacles y peligros ambientales de bioma
    local obsBase = obstaclesRule.baseCount or 0
    local obsCount = (obsBase > 0) and math.max(1, math.floor(obsBase * stageMod.countMult)) or 0
    if obsCount > 0 and obstaclesMod and obstaclesMod.spawnAt then
        local biomeIndex = world.etapa or 1
        placeNEntities(function(gx, gy)
            local rnd = love.math.random()
            local obsType = "wall"
            if biomeIndex == 2 then -- Cripta Helada
                obsType = (rnd < 0.70) and "ice" or "wall"
            elseif biomeIndex == 3 then -- Caverna Volcánica
                obsType = (rnd < 0.65) and "lava" or "wall"
            elseif biomeIndex == 4 then -- Colmena Tóxica
                obsType = (rnd < 0.65) and "slime" or "wall"
            elseif biomeIndex == 5 then -- Santuario del Vacío
                obsType = (rnd < 0.50) and "pressure_spike" or ((rnd < 0.75) and "trap" or "wall")
            else -- Catacumbas de Piedra
                obsType = (rnd < 0.25) and "trap" or "wall"
            end
            obstaclesMod.spawnAt(gx, gy, obsType)
        end, obsCount, anchoGrilla, altoGrilla, avoidList, {avoidRadius = 1, minDist = 1})
    end

    -- 2b. Stamp wall pattern for Cruz/Espiral/Laberinto templates
    local wallPattern = template.wallPattern
    if wallPattern and obstaclesMod and obstaclesMod.spawnAt then
        local okPat, Patterns = pcall(require, "world.wallPatterns")
        if okPat and Patterns then
            local pcx = math.floor(anchoGrilla / 2)
            local pcy = math.floor(altoGrilla / 2)
            for _, cell in ipairs(Patterns.cellsFor(wallPattern, pcx, pcy, anchoGrilla, altoGrilla)) do
                if tileFree(avoidList, cell.x, cell.y, anchoGrilla, altoGrilla) then
                    obstaclesMod.spawnAt(cell.x, cell.y, "wall")
                    reservePosition(avoidList, cell.x, cell.y, 1)
                end
            end
        end
    end

    -- 3. Place food (one item; type based on room template odds)
    local foodType
    local r = love.math.random()
    if r < (foodRule.coinChance or 0.15) then
        foodType = constants.FOOD_COIN
    elseif r < ((foodRule.coinChance or 0.15) + (foodRule.goldChance or 0.15)) then
        foodType = constants.FOOD_GOLD
    else
        foodType = constants.FOOD_NORMAL
    end
    do
        local gx, gy = samplePosition(anchoGrilla, altoGrilla, avoidList, 60, 2)
        if gx then
            foodMod.generar(snakeBody, anchoGrilla, altoGrilla, (obstaclesMod and obstaclesMod.pos) or obstaclesList, foodType, gx, gy)
            reservePosition(avoidList, gx, gy, 1)
            -- Dualidad (GDD §19.69): fruta espejo simetrica en slot twin (solo comida simple)
            if mutatorsMod.dualActive() and foodMod.twinPos == nil
                and (foodMod.tipo == constants.FOOD_NORMAL or foodMod.tipo == constants.FOOD_GOLD
                    or foodMod.tipo == constants.FOOD_COIN) then
                local mx, my = anchoGrilla - 1 - gx, altoGrilla - 1 - gy
                if tileFree(avoidList, mx, my, anchoGrilla, altoGrilla) then
                    foodMod.twinPos = {x = mx, y = my}
                    foodMod.dualTwin = true
                    reservePosition(avoidList, mx, my, 1)
                end
            end
        else
            foodMod.generar(snakeBody, anchoGrilla, altoGrilla, (obstaclesMod and obstaclesMod.pos) or obstaclesList, foodType)
        end
    end

    -- 4. Place enemies using spawnAt and placement helpers
    local stageModifier = (world.getModifier and world.getModifier()) or {}
    local speedMult = stageModifier.enemySpeed or 1.0
    for _, erule in ipairs(enemiesRules) do
        local base = erule.baseCount or 1
        local count = math.max(0, math.floor(base * stageMod.countMult))
        for _ = 1, count do
            if love.math.random() <= (erule.weight or 1.0) then
                local spawnFn = function(gx, gy)
                    local pDirX, pDirY = nil, nil
                    if erule.type == "patroller" then
                        local function countClear(dx, dy)
                            local clear = 0
                            for dist = 1, 5 do
                                local cx, cy = gx + dx * dist, gy + dy * dist
                                if cx < 0 or cx >= anchoGrilla or cy < 0 or cy >= altoGrilla then break end
                                local blocked = false
                                for _, o in ipairs((obstaclesMod and obstaclesMod.pos) or obstaclesList or {}) do
                                    if o.x == cx and o.y == cy then blocked = true; break end
                                end
                                if blocked then break end
                                clear = clear + 1
                            end
                            return clear
                        end
                        local freeH = countClear(1, 0) + countClear(-1, 0)
                        local freeV = countClear(0, 1) + countClear(0, -1)
                        if freeH > freeV then
                            pDirX = (countClear(1, 0) >= countClear(-1, 0)) and 1 or -1
                            pDirY = 0
                        elseif freeV > freeH then
                            pDirX = 0
                            pDirY = (countClear(0, 1) >= countClear(0, -1)) and 1 or -1
                        end
                    end
                    local etapa = world.etapa or 1
                    local chaserInterval = math.max(0.15, (constants.ENEMY_CHASER_SPEED / speedMult) * (0.90 ^ (math.max(1, etapa) - 1)))
                    local params = {
                        moveInterval = (erule.type == "chaser" and chaserInterval)
                            or (erule.type == "patroller" and constants.ENEMY_PATROLLER_SPEED / speedMult)
                            or nil,
                        dirX = pDirX,
                        dirY = pDirY,
                    }
                    if enemiesMod and enemiesMod.spawnAt then
                        enemiesMod.spawnAt(erule.type, gx, gy, params)
                        -- Dualidad (GDD §19.69): par simetrico espejado (direccion invertida)
                        if mutatorsMod.dualActive() then
                            local mx, my = anchoGrilla - 1 - gx, altoGrilla - 1 - gy
                            if tileFree(avoidList, mx, my, anchoGrilla, altoGrilla) then
                                enemiesMod.spawnAt(erule.type, mx, my, {
                                    moveInterval = params.moveInterval,
                                    dirX = pDirX and -pDirX or nil,
                                    dirY = pDirY and -pDirY or nil,
                                })
                                reservePosition(avoidList, mx, my, 3)
                            end
                        end
                    end
                end
                placeNEntities(spawnFn, 1, anchoGrilla, altoGrilla, avoidList, {
                    avoidRadius = 3,
                    minDist = 8,
                    attempts = 40,
                })
            end
        end
    end

    -- 5. Boss room spawn (GDD §5 rework: HP de cabezazos, no comidas)
    if constants.STAGE_BOSSES_ENABLED == false then return end
    local okCore, coreWorld = pcall(require, "core.world")
    if constants.STAGE_BOSSES_ENABLED == false then return end
    local isBossRush = okCore and coreWorld and coreWorld.state and coreWorld.state.modo == "boss_rush"
    if okCore and coreWorld.state and coreWorld.state.stagePhase then
        -- El controlador de etapas crea los encuentros cuando corresponde.
    elseif isBossRush then
        if (world.sala or 1) >= 6 and enemiesMod and enemiesMod.spawnBoss then
            enemiesMod.spawnBoss(5, anchoGrilla, altoGrilla, 12, 15)
        elseif (world.sala or 1) <= 5 and enemiesMod and enemiesMod.spawnMiniBoss then
            local gx, gy = samplePosition(anchoGrilla, altoGrilla, avoidList, 60, 4)
            if gx then
                gx = math.max(0, math.min(anchoGrilla - 2, gx))
                gy = math.max(0, math.min(altoGrilla - 2, gy))
                enemiesMod.spawnMiniBoss(world.sala or 1, gx, gy)
                reservePosition(avoidList, gx, gy, 2)
            end
        end
    else
        if isBossRoom and enemiesMod and enemiesMod.spawnBoss then
            local hp = math.floor((constants.BOSS_HEADBUTT_HP or 12) * (stageMod.hpMult or 1))
            local coins = ((bossRule and bossRule.dropCoins) or 5) + (world.etapa or 1) * 2
            enemiesMod.spawnBoss(world.etapa or 1, anchoGrilla, altoGrilla, hp, coins)
        end

        -- 6. Sala 3 élite: mini-jefe temático de la etapa (GDD §5)
        if not isBossRoom and (world.sala or 0) == 3 and enemiesMod and enemiesMod.spawnMiniBoss then
            local gx, gy = samplePosition(anchoGrilla, altoGrilla, avoidList, 60, 4)
            if gx then
                gx = math.max(0, math.min(anchoGrilla - 2, gx))
                gy = math.max(0, math.min(altoGrilla - 2, gy))
                enemiesMod.spawnMiniBoss(world.etapa or 1, gx, gy)
                reservePosition(avoidList, gx, gy, 2)
            end
        end
    end
end

function populate.spawnWave(waveIndex, etapa, room, snakeBody, anchoGrilla, altoGrilla, obstaclesMod, enemiesMod, modifier)
    if not enemiesMod or not enemiesMod.spawnAt then return 0 end
    anchoGrilla = anchoGrilla or 20
    altoGrilla = altoGrilla or 14
    local constants = require("constants")
    local head = snakeBody and snakeBody[1]
    local avoids = {}
    if snakeBody then
        for _, s in ipairs(snakeBody) do
            avoids[#avoids + 1] = {x = s.x, y = s.y, radius = 0}
        end
    end
    if obstaclesMod and obstaclesMod.pos then
        for _, o in ipairs(obstaclesMod.pos) do
            avoids[#avoids + 1] = {x = o.x, y = o.y, radius = 0}
        end
    end
    if enemiesMod and enemiesMod.list then
        for _, e in ipairs(enemiesMod.list) do
            if e.alive then
                avoids[#avoids + 1] = {x = e.x, y = e.y, radius = 1}
            end
        end
    end

    local spawnsCount = 1
    if etapa and etapa >= 3 and waveIndex and waveIndex >= 2 then
        spawnsCount = 2
    end
    local placed = 0
    for _ = 1, spawnsCount do
        local gx, gy
        for attempt = 1, 40 do
            local tx = love.math.random(1, anchoGrilla - 2)
            local ty = love.math.random(1, altoGrilla - 2)
            local ok = true
            if head then
                local manhattan = math.abs(tx - head.x) + math.abs(ty - head.y)
                if manhattan < 4 then ok = false end
            end
            if ok then
                for _, a in ipairs(avoids) do
                    if math.abs(tx - a.x) + math.abs(ty - a.y) < math.max(a.radius or 0, 1) then
                        ok = false
                        break
                    end
                end
            end
            if ok then
                gx, gy = tx, ty
                break
            end
        end
        if gx and gy then
            avoids[#avoids + 1] = {x = gx, y = gy, radius = 2}
            local enemyType = (love.math.random() < 0.6) and "chaser" or "patroller"
            local params
            if modifier then
                local speed = modifier.enemySpeed or 1
                local interval = enemyType == "chaser"
                    and math.max(0.15, constants.ENEMY_CHASER_SPEED / speed * (0.90 ^ (math.max(1, etapa or 1) - 1)))
                    or constants.ENEMY_PATROLLER_SPEED / speed
                params = {moveInterval = interval}
            end
            if enemiesMod.addTelegraph then
                enemiesMod.addTelegraph(gx, gy, 0.8, "spawn", function(t)
                    if enemiesMod and enemiesMod.spawnAt then
                        enemiesMod.spawnAt(enemyType, t.gx, t.gy, params)
                    end
                end)
            else
                enemiesMod.spawnAt(enemyType, gx, gy, params)
            end
            placed = placed + 1
        end
    end
    return placed
end

-- Export helpers for testing
populate.buildAvoidList = buildAvoidList
populate.samplePosition = samplePosition
populate.reservePosition = reservePosition
populate.placeNEntities = placeNEntities

return populate
