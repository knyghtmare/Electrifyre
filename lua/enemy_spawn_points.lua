--[[
================================================================================
 enemy_spawn_points.lua
 Custom WML tag: [setup_enemy_random_spawn_points]
 Target: Battle for Wesnoth 1.20
================================================================================

 WHAT IT DOES
   Scatters enemy units over random hexes of your choice, and can top those
   hexes back up every few turns when the units on them have been killed or
   have moved away.

   When the tag runs, it:
     1. Finds the empty hexes that match x=, y= and terrain=, and picks
        number= of them at random (30 if you don't say).
     2. Puts one unit on each picked hex, with the type chosen at random from
        enemy_types.
     3. If allow_respawn=yes, remembers those hexes. Every
        respawn_interval_turns turns it puts a new unit on any of them that
        are empty, and leaves the occupied ones alone.

--------------------------------------------------------------------------------
 LOADING
--------------------------------------------------------------------------------
   Load the file from a preload event. Preload also runs when a save is
   loaded, so the tag keeps working after loading:

     [event]
         name=preload
         [lua]
             code = << wesnoth.dofile("~add-ons/Electrifyre/lua/enemy_spawn_points.lua") >>
         [/lua]
     [/event]

--------------------------------------------------------------------------------
 SYNTAX
--------------------------------------------------------------------------------
   Can be placed inside any [event] (prestart, start, turn N, etc.).

     [setup_enemy_random_spawn_points]
         x=
         y=
         terrain=
         allow_respawn=yes
         enemy_types=
         number=30
         respawn_interval_turns=3
         [enemy_metadata]
             side=
             [modifications]
                 {TRAIT_STRONG}
             [/modifications]
             [status]
                 guardian=yes
             [/status]
         [/enemy_metadata]
     [/setup_enemy_random_spawn_points]

--------------------------------------------------------------------------------
 KEYS
--------------------------------------------------------------------------------
   enemy_types              The only key you must set. A comma-separated list
                            of unit types, e.g. "Orcish Grunt,Wolf Rider,Troll
                            Whelp". Each unit gets a random type from the list.
                            Leaving it out (or empty) stops with a WML error.

   x, y                     Where to look, as normal Wesnoth location lists,
                            e.g. "10-20" or "3,5,8-12".
                            Default: 1-99 for both, which covers the whole map.

   terrain                  Which terrains to use, e.g. "Hh, Mm".
                            Default: any terrain.

   number                   How many hexes to pick. Default: 30.
                            Hexes that already hold a unit when the tag runs
                            are skipped. If fewer empty hexes match than you
                            asked for, all of them are used. 0 spawns nothing.

   allow_respawn            yes or no. Default: yes.
                            With no, the hexes are filled once and never
                            checked again.

   respawn_interval_turns   How many turns between respawn checks. Default: 3.
                            Anything below 1 is treated as 1.
                            Turns are counted from when the tag ran. If it ran
                            on turn 2 with an interval of 3, checks happen on
                            turns 5, 8, 11 and so on.

--------------------------------------------------------------------------------
 [enemy_metadata] (optional)
--------------------------------------------------------------------------------
   side                     The side that owns the spawned units. Default: 2.

   [modifications]          Copied onto every spawned unit as written, e.g.
                            {TRAIT_STRONG}, objects or advancements.

   [status]                 Copied onto every spawned unit as written, e.g.
                            guardian=yes or hidden=yes.

--------------------------------------------------------------------------------
 EXAMPLE
--------------------------------------------------------------------------------
     [event]
         name=prestart
         [setup_enemy_random_spawn_points]
             x=10-20
             y=5-15
             terrain=Hh, Mm
             enemy_types=Orcish Grunt,Wolf Rider,Troll Whelp
             number=15
             respawn_interval_turns=3
             [enemy_metadata]
                 side=2
                 [modifications]
                     {TRAIT_STRONG}
                 [/modifications]
                 [status]
                     guardian=yes
                 [/status]
             [/enemy_metadata]
         [/setup_enemy_random_spawn_points]
     [/event]

--------------------------------------------------------------------------------
 THINGS TO WATCH OUT FOR
--------------------------------------------------------------------------------
   * Clear "esp_groups" between scenarios. The spawn groups are kept in that
     WML variable, and it carries over into the next scenario of a campaign,
     so old groups would keep respawning there. Clear it yourself:

       - At the start of every scenario that uses the tag, BEFORE the setup
         call (safe on retry and on loading a save, since prestart does not
         run when a save is loaded):

           [event]
               name=prestart
               [clear_variable]
                   name=esp_groups
               [/clear_variable]
               [setup_enemy_random_spawn_points]
                   ...
               [/setup_enemy_random_spawn_points]
           [/event]

       - Optionally at scenario end as well, so the save carried into the
         next scenario is clean. scenario_end runs right after victory or
         defeat, but not if the player quits to the menu:

           [event]
               name=scenario_end
               [clear_variable]
                   name=esp_groups
               [/clear_variable]
           [/event]

   * The hexes are picked once. Later terrain changes don't add or remove
     hexes, and the picks never change.

   * Traits: units get random traits as usual, so {TRAIT_STRONG} is added on
     top of them. For exact traits, add random_traits=no to the cfg in
     try_spawn().

--------------------------------------------------------------------------------
 GOOD TO KNOW
--------------------------------------------------------------------------------
   * You can use the tag several times. Each call is its own group with its
     own side, types, interval and hexes.

   * The respawn handler is a dynamic event (id=esp_respawn_handler) and the
     groups live in "esp_groups", so both survive save and load. Don't use
     that variable name for anything else.

   * [esp_process_respawns] is internal, called by the handler. Don't call it
     yourself.

   * Random choices use mathx, so they are safe in multiplayer and replays.
================================================================================
--]]

local wml_actions = wesnoth.wml_actions
local ARRAY = "esp_groups"   -- persisted in save files via WML variables

local function split(s)
    local t = {}
    for v in tostring(s or ""):gmatch("[^,]+") do
        v = v:match("^%s*(.-)%s*$")   -- trim, but keep inner spaces
        if v ~= "" then t[#t + 1] = v end
    end
    return t
end

local function pick_type(types)
    return mathx.random_choice(table.concat(types, ","))  -- MP/replay safe
end

local function try_spawn(g, x, y, types)
    if wesnoth.units.get(x, y) then return false end

    local cfg = { type = pick_type(types), side = g.side, x = x, y = y }

    local mods = wml.get_child(g, "modifications")
    if mods then cfg[#cfg + 1] = { "modifications", mods } end
    local status = wml.get_child(g, "status")
    if status then cfg[#cfg + 1] = { "status", status } end

    wml_actions.unit(cfg)
    return true
end

local function split_coords(s)
    local t = {}
    for v in tostring(s):gmatch("%d+") do t[#t + 1] = tonumber(v) end
    return t
end

function wml_actions.setup_enemy_random_spawn_points(cfg)
    local types = split(cfg.enemy_types)
    if #types == 0 then
        wml.error("[setup_enemy_random_spawn_points]: enemy_types= is required")
    end

    local meta = wml.get_child(cfg, "enemy_metadata") or {}

    -- Candidate hexes: terrain is optional, x/y default to the whole map
    local locs = wesnoth.map.find {
        x = cfg.x or "1-99",
        y = cfg.y or "1-99",
        terrain = cfg.terrain,
    }

    -- Only empty hexes can be picked
    local candidates = {}
    for _, loc in ipairs(locs) do
        local x, y = loc[1] or loc.x, loc[2] or loc.y
        if not wesnoth.units.get(x, y) then candidates[#candidates + 1] = { x, y } end
    end

    -- Pick number= hexes (partial Fisher-Yates; mathx keeps it MP/replay safe)
    local n = math.min(math.max(0, math.floor(tonumber(cfg.number) or 30)), #candidates)
    for i = 1, n do
        local j = mathx.random(i, #candidates)
        candidates[i], candidates[j] = candidates[j], candidates[i]
    end

    local xs, ys = {}, {}
    for i = 1, n do xs[i] = candidates[i][1]; ys[i] = candidates[i][2] end

    local g = {
        side                  = meta.side or 2,
        enemy_types           = table.concat(types, ","),
        allow_respawn         = (cfg.allow_respawn == nil) and true or (cfg.allow_respawn ~= false),
        respawn_interval_turns = tonumber(cfg.respawn_interval_turns) or 3,
        setup_turn            = wesnoth.current.turn,
        xs                    = table.concat(xs, ","),
        ys                    = table.concat(ys, ","),
    }
    local mods = wml.get_child(meta, "modifications")
    if mods then g[#g + 1] = { "modifications", mods } end
    local status = wml.get_child(meta, "status")
    if status then g[#g + 1] = { "status", status } end

    -- Occupied hexes were already excluded, so every picked hex gets a unit
    for i = 1, #xs do try_spawn(g, xs[i], ys[i], types) end

    if g.allow_respawn then
        local groups = wml.array_access.get(ARRAY)
        groups[#groups + 1] = g
        wml.array_access.set(ARRAY, groups)

        -- Same id is never registered twice; saved with the game
        wml_actions.event {
            name = "new turn",
            id   = "esp_respawn_handler",
            { "esp_process_respawns", {} },
        }
    end
end

function wml_actions.esp_process_respawns()
    local groups = wml.array_access.get(ARRAY)
    local turn = wesnoth.current.turn

    for _, g in ipairs(groups) do
        local elapsed = turn - g.setup_turn
        local interval = math.max(1, g.respawn_interval_turns)
        if elapsed > 0 and elapsed % interval == 0 then
            local types = split(g.enemy_types)
            local xs, ys = split_coords(g.xs), split_coords(g.ys)
            for i = 1, #xs do try_spawn(g, xs[i], ys[i], types) end
        end
    end
end
