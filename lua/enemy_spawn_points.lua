--[[
================================================================================
 enemy_spawn_points.lua
 Custom WML tag: [setup_enemy_random_spawn_points]
 Target: Battle for Wesnoth 1.20
================================================================================

 DESCRIPTION
   Spawns enemy units on a random selection of matching hexes, and
   (optionally) refills those hexes when they become empty, at a fixed turn
   interval.

   When the tag fires it:
     1. Collects all EMPTY hexes matching x=, y= and terrain=, then picks
        number= of them at random (default 30).
     2. Spawns one unit on each chosen hex, choosing the type from enemy_types
        at random.
     3. If allow_respawn=yes, registers the chosen hexes and checks them every
        respawn_interval_turns turns, spawning a fresh unit on each hex that
        is empty (occupied hexes are left alone).

--------------------------------------------------------------------------------
 LOADING
--------------------------------------------------------------------------------
   Load this file from a preload event (it also fires when a save is loaded):

     [event]
         name=preload
         [lua]
             code = << wesnoth.dofile("~add-ons/YOUR_ADDON/lua/enemy_spawn_points.lua") >>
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
   enemy_types              REQUIRED. Comma-separated list of unit type ids,
                            e.g. "Orcish Grunt,Wolf Rider,Troll Whelp".
                            Each spawned unit's type is picked at random from
                            this list. Raises a WML error if missing or empty.

   x, y                     Optional. Standard Wesnoth location ranges, e.g.
                            "10-20" or "3,5,8-12".
                            Default: 1-99 for both (i.e. the whole map).

   terrain                  Optional. Terrain code list, e.g. "Hh, Mm".
                            Default: any terrain.

   number                   Optional. How many hexes to pick at random from the
                            matching hexes. Default: 30.
                            If fewer matching empty hexes exist than number,
                            all of them are used. number=0 spawns nothing.
                            The chosen hexes are fixed at setup and are the
                            ones refilled on respawn checks.

   allow_respawn            Optional. yes/no. Default: yes.
                            If no, the hexes are filled once and never checked
                            again, and respawn_interval_turns does nothing.

   respawn_interval_turns   Optional. Default: 3. Minimum effective value: 1.
                            Counted from the turn the tag fired. If the tag
                            fired on turn T, respawn checks run on turns
                            T+N, T+2N, T+3N, ...
                            On each check, every registered hex that is empty
                            gets a fresh unit; occupied hexes do nothing.

--------------------------------------------------------------------------------
 [enemy_metadata] (optional sub-tag)
--------------------------------------------------------------------------------
   side                     Side that owns the spawned units. Default: 2.

   [modifications]          Copied onto every spawned unit exactly as given,
                            e.g. {TRAIT_STRONG}, objects, advancements.

   [status]                 Copied onto every spawned unit exactly as given,
                            e.g. guardian=yes, hidden=yes.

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
 NOTES
--------------------------------------------------------------------------------
   * Fixed hex list: the number= hexes are picked ONCE when the tag fires. Later
     terrain changes do not add or remove hexes, and the picks never change.

   * Occupied at setup: hexes already occupied when the tag fires are not
     eligible, so you get number= spawns (or every empty matching hex, if
     there are fewer).

   * Multiple tags: each call registers an independent group with its own
     side, types, interval and hex list.

   * Saves: all state lives in the WML variable array "esp_groups" and the
     respawn handler is a dynamic event (id=esp_respawn_handler), so it
     survives save/load. Do not use the variable name "esp_groups" elsewhere.

   * Cleanup between scenarios: "esp_groups" is a WML variable, so it carries
     over into the next scenario of a campaign. Clear it manually:

       - At the start of every scenario that uses the tag, BEFORE the setup
         call (safe on retry and on save load, since prestart does not fire
         when loading a save):

           [event]
               name=prestart
               [clear_variable]
                   name=esp_groups
               [/clear_variable]
               [setup_enemy_random_spawn_points]
                   ...
               [/setup_enemy_random_spawn_points]
           [/event]

       - Optionally also at scenario end, so the carryover save is clean
         (scenario_end is an undocumented event that fires right after
         victory/defeat; it does not fire if the player quits to the menu):

           [event]
               name=scenario_end
               [clear_variable]
                   name=esp_groups
               [/clear_variable]
           [/event]

   * Internal tag: [esp_process_respawns] is called by the handler event.
     Do not call it yourself.

   * Traits: [unit] rolls random traits by default, so {TRAIT_STRONG} stacks
     with them. For exact traits, add random_traits=no to the cfg in
     try_spawn().

   * Large areas: with the default x/y of 1-99 and no terrain filter, the whole
     map is eligible, but only number= hexes (default 30) get a unit.

   * Random choice uses mathx.random_choice, so it is multiplayer and
     replay safe.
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

    -- Collect candidate hexes (terrain optional, x/y default to whole map)
    local locs = wesnoth.map.find {
        x = cfg.x or "1-99",
        y = cfg.y or "1-99",
        terrain = cfg.terrain,
    }

    -- Only empty hexes are eligible
    local candidates = {}
    for _, loc in ipairs(locs) do
        local x, y = loc[1] or loc.x, loc[2] or loc.y
        if not wesnoth.units.get(x, y) then candidates[#candidates + 1] = { x, y } end
    end

    -- Pick number= hexes at random (partial Fisher-Yates; MP/replay safe)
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

    -- Initial spawn: every empty matching hex gets a unit
    for i = 1, #xs do try_spawn(g, xs[i], ys[i], types) end

    if g.allow_respawn then
        local groups = wml.array_access.get(ARRAY)
        groups[#groups + 1] = g
        wml.array_access.set(ARRAY, groups)

        -- Registered once (same id is never duplicated); saved with the game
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
