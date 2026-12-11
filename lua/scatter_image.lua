--[[
    [scatter_image]  --  scatter scenery images over the map.

    Replaces the {SCATTER_IMAGE FILTER NUMBER IMAGE} macro.

    ALL of the following keys are REQUIRED. A missing or empty key raises a
    WML error.

    WHERE (location filter; keys are combined with AND)
        terrain=          Comma-separated terrain list, e.g. Gg,Gs,Hh^*
        x=, y=            Hexes / ranges / lists, standard location filter
                          syntax (x,y=12,7 or x=1-5 y=3,4,5 ...).
                          To cover the whole map use full ranges, e.g.
                          x=1-40 y=1-30. A hex must match terrain AND x,y.

    HOW MANY
        number=           Number of distinct hexes to place images on. If
                          fewer hexes match than requested, all of them are
                          used (no error).

    WHAT
        image_directory=  Directory prepended to every entry of image_file_names_list.
        image_file_names_list=       Comma-separated file names. For each chosen hex ONE
                          of these is picked at random. Repeat a name to
                          weight it.

    OPTIONAL
        [filter_location] ... [/filter_location]
                          Extra StandardLocationFilter, ANDed with the above.
        team_name=, visible_in_fog=    Passed through to [item].
]]

local function split_list(str)
    local out = {}
    for entry in tostring(str):gmatch("[^,]+") do
        entry = entry:match("^%s*(.-)%s*$")
        if entry ~= "" then
            table.insert(out, entry)
        end
    end
    return out
end

function wesnoth.wml_actions.scatter_image(cfg)
    -- validate mandatory keys
    for _, key in ipairs { "terrain", "x", "y", "number", "image_directory", "image_file_names_list" } do
        if cfg[key] == nil or tostring(cfg[key]):match("^%s*$") then
            wml.error("[scatter_image] missing required key: " .. key .. "=")
        end
    end

    local count = tonumber(cfg.number)
    if not count or count < 0 then
        wml.error("[scatter_image] number= must be a non-negative number, got: " .. tostring(cfg.number))
    end
    count = math.floor(count)

    -- build the pool of candidate images
    local dir = tostring(cfg.image_directory):gsub("/+$", "")  -- tolerate trailing slash
    local pool = {}
    for _, name in ipairs(split_list(cfg.image_file_names_list)) do
        table.insert(pool, dir .. "/" .. name)
    end

    if #pool == 0 then
        wml.error("[scatter_image] image_file_names_list= contains no file names")
    end

    -- find matching hexes
    local filter = {
        terrain = cfg.terrain,
        x = cfg.x,
        y = cfg.y,
    }

    local extra = wml.get_child(cfg, "filter_location")
    if extra then
        table.insert(filter, { "and", extra })
    end

    local locs = wesnoth.map.find(filter)
    local available = #locs
    count = math.min(count, available)
    if count == 0 then
        return
    end

    -- pick `count` distinct hexes (partial Fisher-Yates shuffle)
    for i = 1, count do
        local j = mathx.random(i, available)
        locs[i], locs[j] = locs[j], locs[i]
    end

    -- place one randomly chosen image on each hex
    for i = 1, count do
        local loc = locs[i]
        wesnoth.wml_actions.item {
            x = loc.x,
            y = loc.y,
            image = pool[mathx.random(1, #pool)],
            team_name = cfg.team_name,
            visible_in_fog = cfg.visible_in_fog,
            redraw = "no",
        }
    end

    wesnoth.wml_actions.redraw {}
end