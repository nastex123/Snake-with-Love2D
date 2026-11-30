# Snake Dungeon Crawler

```mermaid
flowchart TB
    start["love . · conf.lua · LÖVE 11.5"] --> main["main.lua · ciclo fijo 60 Hz"]
    main --> keys["main_keypressed.lua · entrada"]
    main --> dispatch["systems/gamestates.lua"]
    main --> view["render/renderMain.lua"]
    main --> sound["audio/sound.lua"]
    dispatch --> play["systems/gamestates/playing.lua"]
    dispatch --> transitions["systems/gamestates/transition.lua"]
    dispatch --> death["systems/gamestates/death.lua"]
    keys --> input["core/input.lua · teclado, mandos y táctil"]
    input --> movement["entities/snake/movement.lua"]
    movement --> snake["entities/snake.lua · fachada"]
    snake --> collision["snake/collisions.lua"]
    snake --> abilities["snake/abilities.lua"]
    snake --> coreSnake["snake/core.lua"]
    movement --> combat["systems/gamestates/playingCombat.lua"]

    subgraph progression["Partida cronometrada"]
        level1["Nivel 1 · 20 s"]
        level2["Nivel 2 · 25 s"]
        level3["Nivel 3 · 30 s"]
        level4["Nivel 4 · 35 s"]
        level5["Nivel 5 · 40 s"]
        shop1["Tienda"]
        shop2["Tienda"]
        shop3["Tienda"]
        shop4["Tienda"]
        summary["Resumen · menú"]
        level1 --> shop1 --> level2 --> shop2 --> level3 --> shop3 --> level4 --> shop4 --> level5 --> summary
    end

    subgraph level["Ciclo de nivel activo"]
        stageFlow["systems/stageFlow.lua · reloj, oleadas y fin del nivel"]
        waves["Oleadas · enemigos y refuerzos"]
        scaling["Dificultad · etapa × oleada"]
        finish["Fin del temporizador"]
        fade["Fundido y transición existente"]
        stageFlow --> waves --> scaling
        stageFlow --> finish --> fade
    end
    level1 --> stageFlow
    level2 --> stageFlow
    level3 --> stageFlow
    level4 --> stageFlow
    level5 --> stageFlow

    subgraph world["world/ · mundo y amenazas"]
        worldFacade["world/world.lua · nivel, modo y bioma"]
        arena["stageArena.lua · arena única"]
        populate["populate.lua · mapa, comida y oleadas"]
        templates["dungeonTemplates.lua · BSP · wallPatterns.lua"]
        hazards["biomeHazards.lua · peligros"]
        worldFacade --> arena --> templates
        worldFacade --> populate --> hazards
        scaling --> worldFacade
    end
    stageFlow --> populate
    populate --> enemies["entities/enemies.lua · enemigos normales"]
    enemies --> ai["chaserAI · patrollerAI · enemyHelpers"]
    enemies --> spawns["enemySpawnLogic · ataques normales"]
    bossFlag["core/config.lua · jefes y minijefes desactivados"] -.-> worldFacade
    bossFlag -.-> populate
    bossFlag -.-> mode["systems/modes.lua · Boss Rush oculto"]
    bossFlag -.-> stageFlow

    subgraph systems["systems/ · economía y continuidad"]
        gameflow["gameflow.lua · preparación de nivel"]
        shopSystem["shop.lua · shopDraw.lua · shopBioScanner.lua"]
        items["items.lua · equipo"]
        player["player.lua · playerSpeed.lua · playerTimers.lua"]
        persistence["persistence.lua · codec · perfiles · ajustes"]
        achievements["achievements.lua · bounty.lua · perfiles"]
        settings["settings.lua · settingsInput · settingsDraw · widgets"]
        modes["modes.lua · diario · carrera · infinito · pacifista"]
        modifiers["tarot.lua · roomMutators.lua · mystery.lua · roomEvents.lua"]
        gameflow --> modes
        shopSystem --> items --> player
        gameflow --> persistence
        settings --> persistence
        achievements --> persistence
        stageFlow --> modifiers
    end
    main --> gameflow
    finish --> transitions
    transitions --> shopSystem
    shop1 --> shopSystem
    shop2 --> shopSystem
    shop3 --> shopSystem
    shop4 --> shopSystem
    player --> movement
    transitions --> persistence
    transitions --> achievements

    subgraph core["core/ · servicios"]
        config["config.lua · constantes y escalado"]
        state["world.lua · World.state y esquema"]
        timers["timers.lua · temporizadores agrupados"]
        events["events.lua · eventos"]
        logger["logger.lua · log"]
        assets["assets.lua · recursos"]
        rng["rng.lua · generación aleatoria"]
        helpers["helpers.lua · geometría"]
        easings["easings.lua · interpolación"]
        livecoding["livecoding.lua · recarga"]
    end
    config --> state
    main --> state
    dispatch --> timers
    dispatch --> events
    view --> logger
    gameflow --> config

    subgraph ui["ui/ · interfaz"]
        uiFacade["ui.lua · fachada"]
        hud["hudUI.lua · temporizador del nivel"]
        souls["hudSouls.lua · gearWaveHud.lua"]
        overlays["overlays.lua · modales de muerte y pausa"]
        menu["menuUI · introUI · menuCard · menuLogo"]
        feedback["toastsUI.lua · popupsUI.lua"]
        daily["dailyResultUI.lua"]
        uiFacade --> hud --> souls
        uiFacade --> overlays
        uiFacade --> menu
        uiFacade --> feedback
        uiFacade --> daily
    end
    view --> uiFacade
    stageFlow --> hud
    death --> overlays
    render["render/shaders · shaderFx · shaderSources · particles · enemiesDraw"]
    view --> render
    sound --> assets

    subgraph other["Archivos, recursos y verificación"]
        data["Directorio local de guardado · perfiles · ajustes"]
        art["assets · fuente · imagen y sonido"]
        tests["tests/main.lua · harness · suites unitarias y de integración"]
        smoke["love . --screenshot-suite"]
        launchers["run-game.ps1 · run-game.bat · error.log"]
        tools["scripts · tools · prototypes"]
        docs["AGENTS.md · README · GDD · TDD · Roadmap · Changelog · TODO"]
        tests --> smoke
    end
    persistence --> data
    assets --> art
    start --> launchers
    tests -.-> progression
    tools -.-> ui
    docs -.-> main
```
