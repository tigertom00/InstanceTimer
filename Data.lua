local _, ns = ...

-- A run is filed under a key: the instance's map ID as text, or a wing's own key
-- for the four instances whose wings are separate runs.
ns.NAMES = {
    ["389"] = "Ragefire Chasm", ["43"] = "Wailing Caverns", ["36"] = "The Deadmines",
    ["33"] = "Shadowfang Keep", ["48"] = "Blackfathom Deeps", ["34"] = "The Stockade",
    ["90"] = "Gnomeregan", ["47"] = "Razorfen Kraul", ["129"] = "Razorfen Downs",
    ["70"] = "Uldaman", ["209"] = "Zul'Farrak", ["349"] = "Maraudon", ["109"] = "Sunken Temple",
    ["230"] = "Blackrock Depths", ["289"] = "Scholomance",
    ["2994"] = "Alcaz Island Prison", ["2974"] = "Blackmaw Hold", ["2959"] = "City of Dalaran",
    ["2998"] = "Excavation Site", ["3065"] = "Hall of Thanes", ["3039"] = "Krol'dok Stronghold",
    ["2999"] = "Ruins of Lordaeron", ["2970"] = "The Drowned City", ["3001"] = "Shaper's Terrace",
    ["249"] = "Onyxia's Lair", ["409"] = "Molten Core", ["469"] = "Blackwing Lair",
    ["309"] = "Zul'Gurub", ["509"] = "Ruins of Ahn'Qiraj", ["531"] = "Temple of Ahn'Qiraj",
    ["533"] = "Naxxramas", ["3052"] = "The Barrow Deeps", ["2981"] = "Hyjal Summit",
    smgy = "Scarlet Monastery: Graveyard", smlib = "Scarlet Monastery: Library",
    smarm = "Scarlet Monastery: Armory", smcath = "Scarlet Monastery: Cathedral",
    stratlive = "Stratholme: Living", stratud = "Stratholme: Undead",
    lbrs = "Lower Blackrock Spire", ubrs = "Upper Blackrock Spire",
    dme = "Dire Maul: East", dmw = "Dire Maul: West", dmn = "Dire Maul: North",
}

ns.WINGS = {
    [189] = { "smgy", "smlib", "smarm", "smcath" },
    [329] = { "stratlive", "stratud" },
    [229] = { "lbrs", "ubrs" },
    [429] = { "dme", "dmw", "dmn" },
}

-- Wing key -> map ID
ns.WING_MAP = {}
for map, keys in pairs(ns.WINGS) do
    for _, key in ipairs(keys) do ns.WING_MAP[key] = map end
end

-- The wing a run counts as until a boss kill shows which one it is. Can be
-- changed in the menu; "auto" asks OneForAll.
ns.DEFAULT_WING = { [429] = "dmn" }

-- Encounter ID -> wing
ns.WING_OF = {}
local function Wing(key, ...)
    for i = 1, select("#", ...) do ns.WING_OF[(select(i, ...))] = key end
end
Wing("smgy", 444, 2779)
Wing("smlib", 446, 447)
Wing("smarm", 448)
Wing("smcath", 449, 450)
Wing("stratlive", 472, 473, 474, 475, 476, 477, 478, 2796, 2797, 2798, 2799)
Wing("stratud", 479, 480, 481, 482, 483, 484, 2795, 2800)
Wing("lbrs", 267, 268, 269, 270, 271, 272, 273, 274, 275)
Wing("ubrs", 3062, 3063, 3068, 3069, 3070)
Wing("dme", 343, 344, 345, 346, 2792)
Wing("dmw", 347, 348, 349, 350, 361, 2793, 2794)
Wing("dmn", 362, 363, 364, 365, 366, 367, 368)

-- Encounter IDs of the last bosses: killing one stops the clock
ns.FINAL = {}
for _, id in ipairs({
    2733,             -- Ragefire Chasm: Taragaman the Hungerer
    592,              -- Wailing Caverns: Mutanus the Devourer
    2747,             -- The Deadmines: Edwin VanCleef
    2755,             -- Shadowfang Keep: Archmage Arugal
    2767, 2891, 2910, -- Blackfathom Deeps: Aku'mai
    2760,             -- The Stockade: Bazil Thredd
    2772, 2940,       -- Gnomeregan: Mekgineer Thermaplugg
    2778,             -- Razorfen Kraul: Charlga Razorflank
    2785,             -- Razorfen Downs: Amnennar the Coldbringer
    2779, 447, 448, 450, -- Scarlet Monastery: Thalnos, Doan, Herod, Whitemane
    554,              -- Uldaman: Archaedas
    600,              -- Zul'Farrak: Chief Ukorz Sandscalp
    429,              -- Maraudon: Princess Theradras
    493, 2959, 3584,  -- Sunken Temple: Shade of Eranikus
    2790,             -- Blackrock Depths: Emperor Dagran Thaurissan
    275, 3069,        -- Blackrock Spire: Overlord Wyrmthalak, General Drakkisath
    346, 361, 368,    -- Dire Maul: Alzzin, Prince Tortheldrin, King Gordok
    478, 484,         -- Stratholme: Balnazzar, Baron Rivendare
    2801,             -- Scholomance: Darkmaster Gandling
    3496,             -- Hall of Thanes: Durgen Dirgehammer
    3482,             -- Excavation Site: Relic Guardian
    3303,             -- City of Dalaran: Shade of the Archmage
    3479,             -- The Drowned City: Min'loth the Serpent
    3334,             -- Blackmaw Hold: Varrox Bleakhoof
    1084, 672, 617,   -- Onyxia, Ragnaros, Nefarian
    793, 723, 717, 1114, -- Hakkar, Ossirian, C'Thun, Kel'Thuzad
}) do ns.FINAL[id] = true end

-- Best guesses for new dungeons whose boss order isn't certain. These stop the
-- clock too, but a later boss in the same run moves the finish to that kill.
ns.GUESS = {
    [3412] = true, -- Ruins of Lordaeron: Bjork
    [3451] = true, -- Krol'dok Stronghold: Overlord Mugg
    [3409] = true, -- Alcaz Island Prison: Blazeroar
    [3502] = true, -- Shaper's Terrace: Nanaya
}

-- OneForAll's run log: its dungeon key -> our key and the last boss by name
ns.ONEFORALL = {
    rfc = { "389", "Taragaman the Hungerer" }, wc = { "43", "Mutanus the Devourer" },
    deadmines = { "36", "Edwin VanCleef" }, sfk = { "33", "Archmage Arugal" },
    bfd = { "48", "Aku'mai" }, stockade = { "34", "Bazil Thredd" },
    gnomeregan = { "90", "Mekgineer Thermaplugg" }, rfk = { "47", "Charlga Razorflank" },
    rfd = { "129", "Amnennar the Coldbringer" }, uldaman = { "70", "Archaedas" },
    zf = { "209", "Chief Ukorz Sandscalp" }, maraudon = { "349", "Princess Theradras" },
    st = { "109", "Shade of Eranikus" }, brd = { "230", "Emperor Dagran Thaurissan" },
    scholo = { "289", "Darkmaster Gandling" }, smgy = { "smgy", "Bloodmage Thalnos" },
    smlib = { "smlib", "Arcanist Doan" }, smarm = { "smarm", "Herod" },
    smcath = { "smcath", "High Inquisitor Whitemane" },
    stratlive = { "stratlive", "Balnazzar" }, stratud = { "stratud", "Baron Rivendare" },
    lbrs = { "lbrs", "Overlord Wyrmthalak" }, ubrs = { "ubrs", "General Drakkisath" },
    dme = { "dme", "Alzzin the Wildshaper" }, dmw = { "dmw", "Prince Tortheldrin" },
    dmn = { "dmn", "King Gordok" }, alcaz = { "2994", "Blazeroar" },
    blackmaw = { "2974", "Varrox Bleakhoof" }, dalaran = { "2959", "Shade of the Archmage" },
    excavation = { "2998", "Relic Guardian" }, hall = { "3065", "Durgen Dirgehammer" },
    kroldok = { "3039", "Overlord Mugg" }, lordaeron = { "2999", "Bjork" },
    drowned = { "2970", "Min'loth the Serpent" }, shapers = { "3001", "Nanaya" },
    onyxia = { "249", "Onyxia" }, barrow = { "3052" }, hyjal = { "2981" },
}
