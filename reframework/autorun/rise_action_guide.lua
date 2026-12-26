-- Rise Action Guide v0.97: the moves that can follow the hunter's current move, with their buttons, everywhere
-- Settings (REFramework menu > Rise Action Guide); saved to reframework/data/rise_action_guide_config.json

local CFG_FILE = "rise_action_guide_config.json"
local LOG_FILE = "rise_action_guide_log.txt"
local CFG_VERSION = 3      -- raise to reset color and only_open in saved settings to the defaults

local cfg = {
    enabled = true,
    language = 1,          -- menu language, an index into LANGUAGES
    hide_target_icon = true,
    native = true,         -- game's own text objects (game font, button icons); off = REFramework text
    in_training = true,
    show_wire = true,      -- the game's own hint already lists the wirebug moves while LT is held
    only_open = false,     -- list a move only while its input window is open; Rise's windows are short
    font = 3.0,            -- % of the screen height
    margin_x = 1.0,        -- % of the screen width, from the right edge
    margin_y = 1.5,        -- % of the screen height, from the top
    line_gap = 6,          -- pixels
    color = 0xFFFFFFFF,    -- ABGR, white so the yellow Y button stands out
    cfg_version = CFG_VERSION,
    button_colors = true,
    backdrop = 0.5,        -- opacity, 0 = none
    list_fade = 0.10,      -- seconds
    list_hold = 0.12,      -- seconds a line stays after its move ends, against flicker (dual blades only)
    hi_color = 0xFF00FFFF, -- hi_ = label of the move just done
    hi_outline_color = 0xFF000000,
    hi_x = 33.0,           -- % of the screen width from the right edge to the label's right end (Wilds 32.8)
    hi_y = 9.5,            -- % of the screen height from the top (Wilds 9.5)
    hi_time = 3.0,         -- seconds
    hi_fade = 0.3,         -- seconds
    hi_scale = 1.25,       -- relative to the list text
    hi_bold = 2,           -- extra pixels of weight, 0 = normal
    hi_outline = 5,        -- pixels, 0 = none
    hi_anim = 0.16,        -- seconds
}

local function load_settings()
    local ok, saved = pcall(json.load_file, CFG_FILE)
    if not ok or type(saved) ~= "table" then return end
    local old_version = saved.cfg_version ~= CFG_VERSION
    for k, v in pairs(saved) do
        local known = cfg[k] ~= nil and type(v) == type(cfg[k]) and k ~= "cfg_version"
        local outdated_default = (k == "color" or k == "only_open") and old_version
        if known and not outdated_default then cfg[k] = v end
    end
end
load_settings()

local DATA = {}
local LOG_LIMIT = 1500
local log_lines = 0
local DEBUG = false      -- writes to the log file on every move change, keep off for play

local function log(s, always)
    if not (DEBUG or always) or log_lines >= LOG_LIMIT then return end
    log_lines = log_lines + 1
    local f = io.open(LOG_FILE, "a")
    if f then
        f:write(os.date("%H:%M:%S ") .. tostring(s) .. "\n")
        f:close()
    end
end

do
    local f = io.open(LOG_FILE, "w")
    if f then
        f:write("loaded " .. os.date("%Y-%m-%d %H:%M:%S") .. "\n")
        f:close()
    end
end

-- per weapon, a state's name id -> name id of the row that leads into it, where no row carries the state's own name
local TWINS = {}

-- loaded on first use: reading all 14 tables at once stalls a frame
local function data_for(weapon)
    if DATA[weapon] ~= nil then return DATA[weapon] end
    local ok, d = pcall(json.load_file, "rise_action_guide/" .. weapon .. ".json")
    if not (ok and d and d.nodes) then
        DATA[weapon] = false
        log("data " .. weapon .. ": not loaded", true)
        return false
    end
    if d.lists then      -- format written by rise_guide_pack.py
        for _, n in pairs(d.nodes) do
            n.rows = d.lists[n.l + 1] or {}
            n.tag = n.t
            n.link = n.k
        end
    end
    DATA[weapon] = d.nodes
    TWINS[weapon] = d.twins or {}
    return d.nodes
end

local TEXT, TEXT_RETRY, MISS = {}, {}, { at = nil }
local msg_get, combo_td
local TEXT_RETRY_SECONDS = 1
local PAD = {
    PAD_X = "Y", PAD_A = "B", PAD_B = "A", PAD_Y = "X",
    X = "Y", A = "B", B = "A", Y = "X", XA = "Y+B",
    ZL = "LT", ZR = "RT", LT = "LT", RT = "RT", R = "RB", L = "LB",
    ANALOG_LS = "L-stick", ANALOG_RS = "R-stick", PAD_Release = "(release)", BLTSLIDER = "(slider)",
}
local DIR = { U = " up", D = " down", L = " left", R = " right" }

local function button(k)      -- icon tags carry Switch names, the list shows Xbox labels
    -- the gunners' Silkbind button is RB, not RT
    if k == "Gunner_RT" then return "RB" end
    k = k:gsub("^Blader_", ""):gsub("^Gunner_", ""):gsub("^Bowgun_", ""):gsub("^Bow_", ""):gsub("_SP$", "")
    local hold = ""
    if k:find("_LONG$") then
        k = k:gsub("_LONG$", "")
        hold = " (hold)"
    end
    local base, d = k:match("^(ANALOG_[LR]S)_([UDLR])$")
    if base then return PAD[base] .. DIR[d] end
    return (PAD[k] or k) .. hold
end

local function plain(s)
    s = tostring(s or "")
    s = s:gsub("<%u+ ([%w_]+)>", button)
    return (s:gsub("<[^>]*>", ""))
end

-- name ids from SWITCH_NAME up are bowgun switch-skill ActionIds, named as in the switch skill menu
local SWITCH_NAME = 10000
local function switch_name(id)
    local msg = sdk.find_type_definition("via.gui.message")
    local list = sdk.get_managed_singleton("snow.data.SystemDataManager"):get_field("_SwitchActionSystem"):call("get_AllActionDataList")
    for i = 0, list:call("get_Count") - 1 do
        local action = list:call("get_Item", i)
        if action:call("get_ActionId") == id then
            local s = action:call("get_Name")
            local ref = s:match("^<REF ([%w_]+)>$")
            if ref then s = msg:get_method("get(System.Guid)"):call(nil, msg:get_method("getGuidByName(System.String)"):call(nil, ref)) end
            return s
        end
    end
    return ""
end

-- made per lookup: older REFramework builds free a kept AttackCombo under the script
local function text_once(cmd, name)
    combo_td = combo_td or sdk.find_type_definition("snow.gui.AttackCombo")
    local combo = combo_td:create_instance(false)
    pcall(function() combo:call(".ctor") end)
    msg_get = msg_get or sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
    local SET_COMBO = "setAttackCombo(snow.player.PlayerAttackNameIUDefine.Command, snow.player.PlayerAttackNameIUDefine.AttackNameID)"
    combo:call(SET_COMBO, cmd, name < SWITCH_NAME and name or -1)
    local cmd_text, name_text = "", ""
    if cmd >= 0 then cmd_text = msg_get:call(nil, combo:call("get_CommandMessageId")) end      -- -1 = no button text
    if name >= SWITCH_NAME then name_text = switch_name(name - SWITCH_NAME)
    elseif name >= 0 then name_text = msg_get:call(nil, combo:call("get_AttackMessageId")) end
    return cmd_text, name_text
end

local function text_failed(key, now)
    TEXT_RETRY[key] = now
    MISS.at = MISS.at or now
end

-- returns button text, move name and raw button text (with icon tags)
local function text(cmd, name)
    local key = cmd .. ":" .. name
    local t = TEXT[key]
    if t then return t[1], t[2], t[3] end
    local c, n = "", "move " .. name
    local now = os.clock()
    if TEXT_RETRY[key] and now - TEXT_RETRY[key] < TEXT_RETRY_SECONDS then
        MISS.at = MISS.at or now
        return c, n, c
    end
    local ok, cmd_text, name_text = pcall(text_once, cmd, name)
    if not ok then
        local first_error = cmd_text
        ok, cmd_text, name_text = pcall(text_once, cmd, name)
        local second = ok and "ok" or "failed again"
        log("text " .. key .. " failed (" .. tostring(first_error) .. "); second try: " .. second, true)
    end
    if not ok then
        text_failed(key, now)
        return c, n, c
    end
    local raw = ""
    if cmd_text and cmd_text ~= "" then
        c = plain(cmd_text)
        raw = tostring(cmd_text)
    end
    if name_text and name_text ~= "" then n = plain(name_text) end
    TEXT[key] = { c, n, raw }
    return c, n, raw
end

local st = { weapon = nil, node = nil, rows = {}, hi = nil, hiAt = 0, err = nil }
local PTYPE = {
    GreatSword = "greatsword", LongSword = "longsword", ShortSword = "shortsword", DualBlades = "dualblades",
    Hammer = "hammer", Horn = "horn", Lance = "lance", GunLance = "gunlance", SlashAxe = "slashaxe",
    ChargeAxe = "chargeaxe", InsectGlaive = "insectglaive", Bow = "bow", HeavyBowgun = "heavybowgun",
    LightBowgun = "lightbowgun",
}
local NODE_METHODS = {
    "getCurrentNodeID(System.UInt32)", "getCurrentNodeId(System.UInt32)", "getCurrentNodeID", "getCurrentNodeId",
}
local LOOKUP_SECONDS = 1
local game = { motion_type = nil, fsm_type = nil, node_method = nil, find_player = nil }

local function find_node_method(fsm)
    local names = {}
    for _, m in ipairs(fsm:get_type_definition():get_methods()) do
        local nm = m:get_name()
        if nm:find("Node") then names[#names + 1] = nm .. "/" .. m:get_num_params() end
    end
    log("node methods: " .. table.concat(names, " "))
    for _, candidate in ipairs(NODE_METHODS) do
        if fsm:get_type_definition():get_method(candidate) then return candidate end
    end
    return false
end

local function player_components(pl, addr)
    local go = pl:call("get_GameObject")
    if not go then return nil end
    game.motion_type = game.motion_type or sdk.typeof("via.motion.Motion")
    game.fsm_type = game.fsm_type or sdk.typeof("via.motion.MotionFsm2")
    local c = {
        addr = addr,
        at = os.clock(),
        fsm = go:call("getComponent(System.Type)", game.fsm_type),
        ptype = pl:get_type_definition():get_name(),
    }
    pcall(function() c.layer = go:call("getComponent(System.Type)", game.motion_type):call("getLayer", 0) end)
    if c.layer then c.mframe = c.layer:get_type_definition():get_method("get_Frame") end
    return c
end

-- runs every frame: use cached method objects, never a lookup by name
local function current()
    local now = os.clock()
    if not st.pm or now - st.pmAt > LOOKUP_SECONDS then
        st.pm = sdk.get_managed_singleton("snow.player.PlayerManager")
        st.pmAt = now
    end
    if not st.pm then return end
    if not game.find_player then
        game.find_player = sdk.find_type_definition("snow.player.PlayerManager"):get_method("findMasterPlayer")
    end
    local pl = game.find_player:call(st.pm)
    if not pl then return end
    local addr = pl:get_address()
    local c = st.cache
    if not c or c.addr ~= addr or now - c.at > LOOKUP_SECONDS then
        c = player_components(pl, addr)
        st.cache = c
        if not c then return end
    end
    st.ptype = c.ptype
    st.pl = pl
    if not c.fsm then return end
    if game.node_method == nil then
        game.node_method = false      -- set first, so a search that throws is not repeated every frame
        game.node_method = find_node_method(c.fsm)
        log("node id method: " .. tostring(game.node_method))
    end
    if not game.node_method then return end
    c.mnode = c.mnode or c.fsm:get_type_definition():get_method(game.node_method)
    local id = c.mnode:call(c.fsm, 0)
    local frame = c.mframe and c.mframe:call(c.layer) or 0
    return id, frame
end

local LIVE_READ_SECONDS = 0.1      -- the game's command checks make a helper object per call

-- wirebug conditions on a row (game enum CommandConditionCommon): 2 and 4 need one ready wirebug, 3 needs two
local WIRE_COND_ONE, WIRE_COND_TWO, WIRE_COND_ONE_B = 2, 3, 4
local WIRE_SKILL_NONE = 73      -- game enum snow.player.WireSkill: the row names no wirebug skill
local WIRE = { at = -9 }

local function read_wire_costs()
    local arr = sdk.get_managed_singleton("snow.player.PlayerManager")
        :get_field("_PlayerUserDataWireSkillSubtractGage"):get_field("_SkillData")
    local costs, txt = {}, {}
    for i = 0, arr:call("get_Count") - 1 do
        costs[i] = arr:call("get_Item", i):get_field("_SubtractGauge")
        txt[#txt + 1] = i .. "=" .. tostring(costs[i])
    end
    log("wirebug cost table: " .. table.concat(txt, " "))
    return costs
end

local function wire_cost(skill)
    if WIRE.cost == nil then
        WIRE.cost = false
        local ok, costs = pcall(read_wire_costs)
        if ok then
            WIRE.cost = costs
        else
            log("wirebug cost table not read: " .. tostring(costs), true)
        end
    end
    local c = WIRE.cost and WIRE.cost[skill]
    if type(c) == "number" and c >= 1 and c <= 3 then return c end
end

local function find_wire_count_method()
    local t = st.pl:get_type_definition()
    local names, found = {}, false
    while t and t:get_full_name() ~= "System.Object" do
        for _, m in ipairs(t:get_methods()) do
            local n = m:get_name()
            if n:find("HunterWire") and m:get_num_params() == 0 and (n:find("Num") or n:find("Count")) then
                names[#names + 1] = n
                if n == "getUsableHunterWireNum" then
                    found = n
                    WIRE.m = n      -- kept even if the rest of the search fails
                end
            end
        end
        t = t:get_parent_type()
    end
    log("wirebug count methods: " .. table.concat(names, " ") .. " | using " .. tostring(found))
    return found
end

local function read_wire_count()
    local ok, v = pcall(function() return st.pl:call(WIRE.m) end)
    WIRE.n = (ok and type(v) == "number") and v or nil
end

local function wirebugs_needed(cond, skill)
    local need = 0
    if cond == WIRE_COND_TWO then
        need = 2
    elseif cond == WIRE_COND_ONE or cond == WIRE_COND_ONE_B then
        need = 1
    end
    if skill and skill ~= WIRE_SKILL_NONE then need = math.max(need, wire_cost(skill) or 0) end
    return need
end

local function wire_ok(cond, skill)
    local need = wirebugs_needed(cond, skill)
    if need == 0 then return true end
    if WIRE.m == nil then
        WIRE.m = false
        pcall(find_wire_count_method)
    end
    if not WIRE.m then return true end
    if os.clock() - WIRE.at > LIVE_READ_SECONDS then
        WIRE.at = os.clock()
        read_wire_count()
    end
    if not WIRE.n then return true end
    return WIRE.n >= need
end

-- row field wc: codes below 1000 are the weapon's condition enum (rise_wp_enums.txt)
local COND = {
    INPUT_RULE = 1000,          -- + weapon input rule (row field wk)
    GLAIVE_EXTRACT = 2000,      -- + 0 red, 1 white, 2 orange: that extract is held
    LS_GAUGE_AT_LEAST = 2020,   -- + spirit gauge level
    HAMMER_CHARGE_LEVEL = 2030, -- + level
    HAMMER_CHARGE_MODE = 2040,  -- + mode: 0 none, 1 Strength, 2 Courage
    HAMMER_COURAGE_SWINGS = 2050, -- + swing count
    HAMMER_END = 2060,
    BOW_COATING_SET = 2060,
    GL_FIRE_COOLED = 2061,
    GL_SHELLS_LEFT = 2062,
    BOW_CHARGE_LV2 = 2063,
    COMMON = 3000,              -- + the command's common condition (row field cc)
}
-- CommandConditionCommon 1 CmnStaminaEnoughEscape, 4 wirebug and stamina; the other values are wirebug counts
local STAMINA_CONDS = { [1] = true, [4] = true }
local STATE_SELECTOR = 100      -- switch-skill slots from here up select a glaive extract state
local GLAIVE_EXTRACT_FIELDS = { [0] = "_RedExtractiveTime", [1] = "_WhiteExtractiveTime", [2] = "_OrangeExtractiveTime" }
local LS_GAUGE_FIELD = "_LongSwordGaugeLv"      -- 3 at the red gauge
-- row field wk = _commandWpEnum; rules not listed are not checked
local WK = { Lance = { [5] = "isEnableChainDeathMatch" } }      -- Closed Jump: only with the Twin Vine rope
local WC = { vals = {}, at = 0 }

local function ls_gauge_at_least(level)
    if WC.gauge_readable == nil then
        local ok, v = pcall(st.pl.get_field, st.pl, LS_GAUGE_FIELD)
        WC.gauge_readable = ok and type(v) == "number"
        if not WC.gauge_readable then log("long sword gauge not readable: " .. tostring(v), true) end
    end
    if not WC.gauge_readable then return true end
    return st.pl:get_field(LS_GAUGE_FIELD) >= level
end

local function glaive_extract_held(which)
    local field = GLAIVE_EXTRACT_FIELDS[which]
    local v = st.pl:get_field(field)
    if type(v) ~= "number" then error("field " .. tostring(field) .. " not a number: " .. tostring(v)) end
    return v > 0
end

local function input_rule_ok(rule)
    local method = WK[st.ptype] and WK[st.ptype][rule]
    if not method then return true end
    return st.pl:call(method)
end

-- helper made per check and not kept, for the same reason as in text_once
local function game_condition_ok(wc)
    if WC.ptype ~= st.ptype then
        WC.ptype = st.ptype
        WC.cmdType = sdk.find_type_definition("snow.player.fsm.PlayerFsm2Command" .. st.ptype)
    end
    local cmd = WC.cmdType:create_instance(false)
    cmd:set_field("_ConditionWpEnum", wc)
    return cmd:call("checkCommandCondition", st.pl)
end

-- false with too little stamina for a dodge
local function common_condition_ok(cc)
    local cmd = sdk.find_type_definition("snow.player.fsm.PlayerFsm2Command"):create_instance(false)
    cmd:set_field("_ConditionCommonEnum", cc)
    return cmd:call("checkCommandCondition", st.pl)
end

local function wc_once(wc)
    local pl = st.pl
    if wc >= COND.COMMON then return common_condition_ok(wc - COND.COMMON) end
    if wc == COND.BOW_COATING_SET then return pl:call("isSetBottle") end
    if wc == COND.GL_FIRE_COOLED then return not pl:call("isOverHeat") end
    if wc == COND.GL_SHELLS_LEFT then return pl:call("get_BulletCount") > 0 end
    if wc == COND.BOW_CHARGE_LV2 then return pl:call("get_ChargeLv") >= 1 end      -- enum Lv1 = 0
    if wc >= COND.HAMMER_COURAGE_SWINGS and wc < COND.HAMMER_END then
        return pl:get_field("_BraveChargeCount") == wc - COND.HAMMER_COURAGE_SWINGS
    end
    if wc >= COND.HAMMER_CHARGE_MODE and wc < COND.HAMMER_END then
        return pl:call("get_NowChargeType") == wc - COND.HAMMER_CHARGE_MODE
    end
    if wc >= COND.HAMMER_CHARGE_LEVEL and wc < COND.HAMMER_END then
        return pl:call("get_NowChargeLevel") == wc - COND.HAMMER_CHARGE_LEVEL
    end
    if wc >= COND.LS_GAUGE_AT_LEAST then return ls_gauge_at_least(wc - COND.LS_GAUGE_AT_LEAST) end
    if wc >= COND.GLAIVE_EXTRACT then return glaive_extract_held(wc - COND.GLAIVE_EXTRACT) end
    if wc >= COND.INPUT_RULE then return input_rule_ok(wc - COND.INPUT_RULE) end
    return game_condition_ok(wc)
end

local WC_FAIL_LIMIT = 3

local function wc_eval(wc)
    if WC.broken then return true end
    local ok, v = pcall(wc_once, wc)
    if not ok then ok, v = pcall(wc_once, wc) end
    if ok then return v == true end
    WC.fails = (WC.fails or 0) + 1
    if WC.fails >= WC_FAIL_LIMIT then WC.broken = true end
    local off = WC.broken and " (switched off for this session)" or ""
    log("weapon condition " .. tostring(wc) .. " not checked: " .. tostring(v) .. off, true)
    return true
end

local function wp_ok(wc)
    if not wc or wc == 0 then return true end
    local v = WC.vals[wc]
    if v == nil then
        v = wc_eval(wc)
        WC.vals[wc] = v
    end
    return v
end

-- true when an answer changed; plain_reads_only skips the codes asked through a game check object
local function wc_refresh(plain_reads_only)
    local changed = false
    for wc, old in pairs(WC.vals) do
        if not plain_reads_only or (wc >= COND.INPUT_RULE and wc < COND.COMMON) then
            local v = wc_eval(wc)
            if v ~= old then
                WC.vals[wc] = v
                changed = true
            end
        end
    end
    return changed
end

local REPL = {}
local replace_m
local REPL_KEY_STRIDE = 8

-- REPL is cleared on each state change (enter_node)
local function replace_ok(slot, option)
    if slot == 0 then return true end
    if slot >= STATE_SELECTOR then return wp_ok(COND.GLAIVE_EXTRACT + slot - STATE_SELECTOR) == (option == 1) end
    local k = slot * REPL_KEY_STRIDE + option
    if REPL[k] == nil then
        local ok, v = pcall(function()
            replace_m = replace_m or sdk.find_type_definition("snow.player.fsm.FsmCommandBase"):get_method("checkReplace")
            return replace_m:call(nil, st.pl, slot, option)
        end)
        if not ok then
            log("checkReplace failed: " .. tostring(v), true)
            v = false
        end
        REPL[k] = (v == true)
    end
    return REPL[k]
end

local function switch_skills_ok(r)
    return replace_ok(r.at, r.rt) and replace_ok(r.at2 or 0, r.rt2 or 0) and replace_ok(r.at3 or 0, r.rt3 or 0)
end

local function is_wire_row(r)
    return r.ws or wirebugs_needed(r.cc or 0) > 0
end

local FAR = 1e9

-- frames for which the list stays valid (lo < frame <= hi): until a row's window closes or opens
local function stable_range(node, frame)
    local lo, hi = -FAR, FAR
    if node.link then return lo, hi end
    for _, r in ipairs(node.rows) do
        local e, o = r.e, r.s - r.p
        if e > 0 then
            if frame <= e then
                if e < hi then hi = e end
            elseif e > lo then
                lo = e
            end
        end
        if frame >= o then
            if o - 0.001 > lo then lo = o - 0.001 end
        elseif o - 0.001 < hi then
            hi = o - 0.001
        end
    end
    return lo, hi
end

local function row_available(r, frame)
    if r.tn < 0 then return false end
    if r.e ~= 0 and frame > r.e then return false end
    if not wp_ok(r.wc) then return false end
    if r.wk and not wp_ok(COND.INPUT_RULE + r.wk) then return false end
    if not cfg.show_wire and is_wire_row(r) then return false end
    if r.cc and STAMINA_CONDS[r.cc] and not wp_ok(COND.COMMON + r.cc) then return false end
    return wire_ok(r.cc or 0, r.ws) and switch_skills_ok(r)
end

-- the button is part of the key: one command can give moves on different buttons (lance Guard Dash on the dodge)
local function best_row_per_input(node, frame)
    local best, order = {}, {}
    for _, r in ipairs(node.rows) do
        if row_available(r, frame) then
            local ik = r.c + (r.wk or 0) * 1000 + (r.tc + 1) * 100000
            local b = best[ik]
            if not b then order[#order + 1] = ik end
            if not b or r.s < b.s then best[ik] = r end
        end
    end
    table.sort(order)
    return best, order
end

local function build_lines(best, order, frame)
    local out, seen = {}, {}
    for _, ik in ipairs(order) do
        local r = best[ik]
        local k = r.tc .. ":" .. r.tn
        if not seen[k] and (not cfg.only_open or frame >= r.s - r.p) then
            seen[k] = true
            local cs, n, raw = text(r.tc, r.tn)
            local e = { key = k, tn = r.tn, c = cs, n = n, raw = raw, s = r.s, open = frame >= r.s - r.p, wk = r.wk }
            -- different inputs can show the same button text
            local bk = cs ~= "" and ("b:" .. cs) or ("n:" .. n)
            local at = seen[bk]
            if not at then
                out[#out + 1] = e
                seen[bk] = #out
            elseif r.s < out[at].s then
                out[at] = e
            end
        end
    end
    return out
end

-- glaive Kinsect: Fire comes as RT+RB and again from rule 4 as RT+LT, which does nothing
local function drop_rule_duplicates(out)
    local common = {}
    for _, e in ipairs(out) do
        if not e.wk then common[e.tn] = true end
    end
    for i = #out, 1, -1 do
        if out[i].wk and common[out[i].tn] then table.remove(out, i) end
    end
end

-- a fixed order by button, so a move does not jump lines when the state changes
local function button_order(c)
    local k = 100
    if c:find("LT") or c:find("LB") then
        k = 300
    elseif c:find("RT") or c:find("RB") then
        k = 200
    end
    local shoulder = c:find("LB") or c:find("RB")
    if c:find("Y") and c:find("B", 1, true) and not shoulder then
        k = k + 30
    elseif c:find("Y") then
        k = k + 10
    elseif c:find("A") then
        k = k + 40
    elseif c:find("X") then
        k = k + 50
    elseif c:find("B", 1, true) then
        k = k + 20
    else
        k = k + 60
    end
    if c:find("stick") then k = k + 1 end
    return k
end

local function sort_by_button(out)
    for i, e in ipairs(out) do e.sk = string.format("%03d %s %03d", button_order(e.c), e.c, i) end
    table.sort(out, function(a, b) return a.sk < b.sk end)
end

-- also moves not listed (same button as a listed row, or a later window), for the press highlight
local function reachable_moves(node)
    local alt = {}
    for _, r in ipairs(node.rows) do
        if not alt[r.tn] and switch_skills_ok(r) then
            local cs, n = text(r.tc, r.tn)
            alt[r.tn] = { c = cs, n = n, tn = r.tn }
        end
    end
    return alt
end

local function node_of(id)
    local weapon = st.ptype and PTYPE[st.ptype]
    if weapon ~= st.weapon then      -- another weapon's list never marks a press
        st.weapon = weapon
        st.last = nil
        log("weapon table: " .. tostring(weapon) .. " (player type " .. tostring(st.ptype) .. ")")
    end
    local tbl = weapon and data_for(weapon)
    return tbl and tbl[string.format("%.0f", id)]
end

local function rows_for(id, frame)
    local node = node_of(id)
    st.total = node and #node.rows or -1
    st.nname = node and node.name or "?"
    if not node then
        st.rk_lo, st.rk_hi = -FAR, FAR
        return {}, nil
    end
    if node.link then frame = -1 end      -- lead-in state: the next move's prompts, none open yet
    st.rk_lo, st.rk_hi = stable_range(node, frame)
    local best, order = best_row_per_input(node, frame)
    local out = build_lines(best, order, frame)
    drop_rule_duplicates(out)
    sort_by_button(out)
    out.alt = reachable_moves(node)
    return out, node.tag
end

-- game-text renderer: a copy of the training HUD with all but two of its text objects hidden

local LAYOUT_W, LAYOUT_H = 1920, 1080
local REGION_W, REGION_H = 900, 600
local GUI_FILE = "gui/03_Lobby/Training_Area/Training_HUD.gui"
local PAGE_ALIGN_RIGHT_TOP = 2             -- via.gui page alignment
local ANCHOR_RIGHT_TOP = 6                 -- via.gui.ResolutionAdjustAnchor.RightTop
local SCALE_FIT_SMALL_AXIS = 2             -- via.gui.ResolutionAdjustScale.FitSmallRatioAxis, the game's own for this panel
local LAYOUT_WAIT_FRAMES = 1200
local NATIVE_FAIL_LIMIT = 3
local RECHECK_SECONDS = 0.5
local LEFT_READS = { 0.03, 0.08, 0.2 }      -- seconds after a change: the game lays a new text out some frames late
local HOLD_FOR = { DualBlades = true }      -- cfg.list_hold applies only to these

local NAT = { name = "rise_action_guide_ui", at = -9, stage = 0, fails = 0 }

local function nlog(s) log("native: " .. tostring(s), true) end

local function scene_now()
    local manager = sdk.get_native_singleton("via.SceneManager")
    return sdk.call_native_func(manager, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
end

local function nat_find(o, name, depth)
    depth = depth or 0
    while o do
        local ok, n = pcall(function() return o:call("get_Name") end)
        if ok and tostring(n) == name then return o end
        local okc, child = pcall(function() return o:call("get_Child") end)
        if okc and child and depth < 10 then
            local found = nat_find(child, name, depth + 1)
            if found then return found end
        end
        local okn, nx = pcall(function() return o:call("get_Next") end)
        o = okn and nx or nil
    end
end

local function nat_remove()
    pcall(function()
        local sc = scene_now()
        for _ = 1, 8 do
            local go = sc:call("findGameObject(System.String)", NAT.name)
            if not go then break end
            go:call("destroy", go)
        end
    end)
    NAT.go, NAT.gui, NAT.txt, NAT.info, NAT.label, NAT.combo = nil, nil, nil, nil, nil, nil
    NAT.ready, NAT.stage = false, 0
end
nat_remove()      -- objects left by an earlier load of this script

local function set_size(o, getter, setter, w, h)
    local v = o:call(getter)
    local ok = pcall(function()
        v.w = w
        v.h = h
    end)
    if not ok then
        pcall(function()
            v:set_field("w", w)
            v:set_field("h", h)
        end)
    end
    o:call(setter, v)
end

local function set_text_box(t, font_px, box_h)
    set_size(t, "get_FontSize", "set_FontSize", font_px, font_px)
    set_size(t, "get_RegionSize", "set_RegionSize", REGION_W, box_h)
end

-- ColorScale multiplies the panel and everything under it
local function set_alpha(panel, key, a)
    a = math.max(0, math.min(1, a))
    a = math.floor(a * 50 + 0.5) / 50
    if NAT[key] == a or NAT.noAlpha then return end
    NAT[key] = a
    local ok, err = pcall(function()
        local c = panel:call("get_ColorScale")
        c.w = a      -- w = opacity
        panel:call("set_ColorScale", c)
    end)
    if not ok then
        NAT.noAlpha = true
        nlog("fade not available: " .. tostring(err))
    end
end

local function set_pos(o, x, y)
    local p = o:call("get_Position")
    p.x = x
    p.y = y
    o:call("set_Position", p)
end

local function hide_siblings(first, keep)
    local o = first
    while o do
        local n = tostring(o:call("get_Name"))
        if not keep[n] then pcall(function() o:call("set_Visible", false) end) end
        o = o:call("get_Next")
    end
end

local function keep_list_text(info)
    local c = info:call("get_Child")
    local txt
    while c do
        if c:get_type_definition():get_full_name() == "via.gui.Text" then
            txt = c
        else
            pcall(function() c:call("set_Visible", false) end)
        end
        c = c:call("get_Next")
    end
    return txt
end

local function keep_label_text(combo)
    local dmg = nat_find(combo, "pnl_Combo_Damage")
    local label = dmg and nat_find(dmg, "txt_Combo_Damage_Title")
    hide_siblings(combo:call("get_Child"), { pnl_Combo_Damage = true })
    if dmg then hide_siblings(dmg:call("get_Child"), { txt_Combo_Damage_Title = true }) end
    return label
end

local function label_offset(label)
    local x, y = 0, 0
    local o = label:call("get_Parent")
    pcall(function()
        while o and tostring(o:call("get_Name")) ~= "pnl_Combo" do
            local p = o:call("get_Position")
            x, y = x + p.x, y + p.y
            o = o:call("get_Parent")
        end
    end)
    local own = label:call("get_Position")
    return { x = x + own.x, y = y + own.y }
end

local function reset_draw_state()
    NAT.msg, NAT.lmsg, NAT.fs, NAT.lfs, NAT.aList, NAT.aLabel = nil, nil, nil, nil, nil, nil
    NAT.rowsRef, NAT.px, NAT.py, NAT.lv, NAT.cv, NAT.qx, NAT.qy = nil, nil, nil, nil, nil, nil, nil
    NAT.idleUntil, NAT.dirty = 0, true
    NAT.want, NAT.wantLines, NAT.shown, NAT.holdAt = nil, {}, nil, nil
end

local function nat_setup()
    local view = NAT.gui:call("get_View")
    if not view then return false end
    local root = view:call("get_Child")
    if not root then return false end
    hide_siblings(root:call("get_Child"), { pnl_Weapon_Info = true, pnl_Combo = true })
    local info, combo = nat_find(root, "pnl_Weapon_Info"), nat_find(root, "pnl_Combo")
    if not info or not combo then
        nlog("panels not found")
        return false
    end
    local txt, label = keep_list_text(info), keep_label_text(combo)
    if not txt or not label then
        nlog("text objects not found: list " .. tostring(txt ~= nil) .. " label " .. tostring(label ~= nil))
        return false
    end
    NAT.info, NAT.txt, NAT.combo, NAT.label = info, txt, combo, label
    NAT.txtPos = txt:call("get_Position")
    NAT.labelOff = label_offset(label)
    pcall(function()
        txt:call("set_PageAlignment", PAGE_ALIGN_RIGHT_TOP)
        label:call("set_PageAlignment", PAGE_ALIGN_RIGHT_TOP)
    end)
    -- the game anchors this layout left: without this, wider than 16:9 screens keep the panels in the middle 16:9
    for _, p in ipairs({ info, combo }) do
        p:call("set_ResolutionAdjust", true)
        p:call("set_ResAdjustAnchor", ANCHOR_RIGHT_TOP)
        p:call("set_ResAdjustScale", SCALE_FIT_SMALL_AXIS)
    end
    reset_draw_state()
    return true
end

local function create_gui_object()
    local res = sdk.create_resource("via.gui.GUIResource", GUI_FILE)
    local holder = res:add_ref():create_holder("via.gui.GUIResourceHolder"):add_ref()
    local go = sdk.find_type_definition("via.GameObject"):get_method("create(System.String)"):call(nil, NAT.name):add_ref()
    local gui = go:call("createComponent(System.Type)", sdk.typeof("via.gui.GUI"))
    gui:call("set_Asset", holder)
    gui:call("set_Enabled", true)
    NAT.go, NAT.gui, NAT.holder, NAT.stage = go, gui, holder, 1
    nlog("object created")
end

local function native_failed(what, err)
    NAT.fails = NAT.fails + 1
    nlog(what .. tostring(err))
    if NAT.fails >= NATIVE_FAIL_LIMIT then
        nlog("switched off for this session")
        NAT.broken = true
        nat_remove()
    end
end

local function nat_ensure_step()
    local have = scene_now():call("findGameObject(System.String)", NAT.name) ~= nil
    if NAT.go and not have then
        nlog("object gone (area change), rebuilding")
        NAT.go, NAT.ready, NAT.stage = nil, false, 0
    end
    if not NAT.go then
        create_gui_object()
        if nat_setup() then NAT.ready = true end      -- hide the rest at once if the layout is already there
    elseif not NAT.ready then
        NAT.stage = NAT.stage + 1
        if nat_setup() then
            NAT.ready = true
            nlog("layout ready after " .. NAT.stage .. " frames")
        elseif NAT.stage > LAYOUT_WAIT_FRAMES then
            error("layout did not load")
        end
    end
end

local function nat_ensure()
    local now = os.clock()
    -- every frame while loading: the layout arrives showing the whole training HUD, which flashes otherwise
    local loading = NAT.go and not NAT.ready
    if not loading and now - NAT.at < RECHECK_SECONDS then return end
    NAT.at = now
    local ok, err = pcall(nat_ensure_step)
    if not ok then native_failed("error: ", err) end
end

local function update_sizes(fs)
    if NAT.fs ~= fs or NAT.gap ~= cfg.line_gap then
        NAT.fs, NAT.gap = fs, cfg.line_gap
        set_text_box(NAT.txt, fs, REGION_H)
        pcall(function() NAT.txt:call("set_LineSpace", cfg.line_gap + 0.0) end)
    end
    local lfs = math.floor(fs * cfg.hi_scale + 0.5)
    if NAT.lfs ~= lfs then
        NAT.lfs = lfs
        set_text_box(NAT.label, lfs, lfs * 2)
    end
end

local function take_new_rows()
    if NAT.rowsRef == st.rows then return end
    NAT.rowsRef = st.rows
    local lines = {}
    for i, r in ipairs(st.rows) do lines[i] = r.n .. "  " .. (r.raw or r.c) end
    NAT.want = table.concat(lines, "\n")
    NAT.wantLines = lines
end

-- a dual blades press passes through short states with fewer lines; without the hold the list flickers
local function only_removes_lines()
    local hold = HOLD_FOR[st.ptype or ""] and cfg.list_hold > 0
    if not (hold and NAT.msg ~= nil and NAT.msg ~= "" and NAT.shown ~= nil) then return false end
    for _, l in ipairs(NAT.wantLines) do
        if not NAT.shown[l] then return false end
    end
    return true
end

local function show_wanted_list(now)
    if NAT.want == NAT.msg then
        NAT.holdAt = nil
        return
    end
    if only_removes_lines() then
        NAT.holdAt = NAT.holdAt or now
    else
        NAT.holdAt = nil
    end
    if NAT.holdAt and now - NAT.holdAt < cfg.list_hold then return end
    local fresh = NAT.msg == nil or NAT.msg == ""      -- only a list that appears from nothing fades in
    NAT.msg = NAT.want
    NAT.shown = {}
    for _, l in ipairs(NAT.wantLines) do NAT.shown[l] = true end
    NAT.holdAt = nil
    if fresh then NAT.msgAt = now end
    NAT.txt:call("set_Message", NAT.msg)
end

local function place_list()
    local px = LAYOUT_W * (1 - cfg.margin_x / 100) - REGION_W - NAT.txtPos.x
    local py = LAYOUT_H * cfg.margin_y / 100 - NAT.txtPos.y
    if NAT.px ~= px or NAT.py ~= py then
        NAT.px, NAT.py = px, py
        set_pos(NAT.info, px, py)
    end
    return px
end

-- the label ends left of the list; reading the edge every frame costs time
local function read_list_left(now, px, list_shown, label_shown)
    if NAT.leftFor ~= NAT.msg or NAT.leftHi ~= st.hiAt then
        NAT.leftFor, NAT.leftHi, NAT.leftAt, NAT.leftN = NAT.msg, st.hiAt, now, 1
    end
    local due = NAT.leftN and NAT.leftAt + LEFT_READS[NAT.leftN] or nil      -- nil = no reads left
    if not list_shown then
        NAT.listLeft = nil
    elseif label_shown and due and now >= due then
        NAT.leftN = NAT.leftN < #LEFT_READS and NAT.leftN + 1 or nil
        due = NAT.leftN and NAT.leftAt + LEFT_READS[NAT.leftN] or nil
        local r = NAT.txt:call("getCharRect", 1)
        if r.r > r.l then
            local left = px + r.l      -- getCharRect is in panel coordinates, text offset included
            if DEBUG and left ~= NAT.listLeft then log(string.format("list left %.0f", left)) end
            NAT.listLeft = left
        end
    end
    return due
end

local function press_progress(hiT)
    local k = cfg.hi_anim > 0 and math.min(1, hiT / cfg.hi_anim) or 1
    return 1 - (1 - k) * (1 - k)
end

local function label_alpha(hiT)
    local fade_in = cfg.hi_anim > 0 and hiT / cfg.hi_anim or 1
    local fade_out = cfg.hi_fade > 0 and (cfg.hi_time - hiT) / cfg.hi_fade or 1
    return math.min(fade_in, fade_out)
end

-- as in the Wilds guide: the label starts on the line used and moves to its fixed point
local function place_label(hiT, fs)
    if NAT.lmsg ~= st.hi.n then
        NAT.lmsg = st.hi.n
        NAT.label:call("set_Message", st.hi.n)
    end
    set_alpha(NAT.combo, "aLabel", label_alpha(hiT))
    local k = press_progress(hiT)
    local tx, ty = LAYOUT_W * (1 - cfg.hi_x / 100), LAYOUT_H * cfg.hi_y / 100
    if NAT.listLeft then tx = math.min(tx, NAT.listLeft - fs * 0.5) end
    local sx, sy = tx + fs * 1.3, ty - fs * 0.75
    if st.hiIdx then
        sx = LAYOUT_W * (1 - cfg.margin_x / 100) - fs * 2
        sy = LAYOUT_H * cfg.margin_y / 100 + (st.hiIdx - 1) * (fs + cfg.line_gap)
    end
    local qx = sx + (tx - sx) * k - REGION_W - NAT.labelOff.x
    local qy = sy + (ty - sy) * k - NAT.labelOff.y
    if NAT.qx ~= qx or NAT.qy ~= qy then
        NAT.qx, NAT.qy = qx, qy
        set_pos(NAT.combo, qx, qy)
    end
end

-- time until which nat_tick can skip frames
local function idle_until(label_shown, hiT, due)
    local list_done = (NAT.aList == 1 or NAT.msg == "" or NAT.noAlpha) and NAT.want == NAT.msg
    local t
    if not list_done then
        t = 0
    elseif not label_shown then
        t = math.huge
    elseif hiT > cfg.hi_anim + 0.05 and (NAT.aLabel == 1 or NAT.noAlpha) then
        t = st.hiAt + cfg.hi_time - cfg.hi_fade
    else
        t = 0
    end
    if label_shown and due and due < t then t = due end      -- wake up for the next edge read
    return t
end

local function nat_tick()
    local now = os.clock()
    local unchanged = NAT.rowsRef == st.rows and NAT.hiRef == st.hi and NAT.hiAtRef == st.hiAt and not NAT.dirty
    if unchanged and now < (NAT.idleUntil or 0) then return end
    NAT.hiRef, NAT.hiAtRef, NAT.dirty = st.hi, st.hiAt, false
    local fs = math.floor(cfg.font * LAYOUT_H / 100 + 0.5)
    update_sizes(fs)
    take_new_rows()
    show_wanted_list(now)
    set_alpha(NAT.info, "aList", cfg.list_fade > 0 and (now - (NAT.msgAt or 0)) / cfg.list_fade or 1)
    local px = place_list()
    local list_shown = NAT.msg ~= nil and NAT.msg ~= ""
    if NAT.lv ~= list_shown then
        NAT.lv = list_shown
        NAT.info:call("set_Visible", list_shown)
    end
    local hiT = st.hi and (now - st.hiAt) or 99
    local label_shown = st.hi ~= nil and hiT < cfg.hi_time
    local due = read_list_left(now, px, list_shown, label_shown)
    if NAT.cv ~= label_shown then
        NAT.cv = label_shown
        NAT.combo:call("set_Visible", label_shown)
    end
    if label_shown then place_label(hiT, fs) end
    NAT.idleUntil = idle_until(label_shown, hiT, due)
end

-- true = drawn, the caller then skips the REFramework drawing
local function native_draw()
    if not cfg.native or NAT.broken then
        if NAT.go then nat_remove() end
        return false
    end
    nat_ensure()
    if not NAT.ready then return false end
    local ok, err = pcall(nat_tick)
    if not ok then
        native_failed("draw error: ", err)
        return false
    end
    return true
end

local function native_hide()
    if not NAT.ready or (NAT.lv == false and NAT.cv == false) then return end
    NAT.lv, NAT.cv, NAT.dirty = false, false, true
    pcall(function()
        NAT.info:call("set_Visible", false)
        NAT.combo:call("set_Visible", false)
    end)
end

-- refGuiHud_TrainingInfo is nil outside the training area
local tr = { at = -9, on = false }
local function in_training()
    if os.clock() - tr.at > LOOKUP_SECONDS then
        tr.at = os.clock()
        local ok, v = pcall(function()
            local gm = sdk.get_managed_singleton("snow.gui.GuiManager")
            return gm ~= nil and gm:call("get_refGuiHud_TrainingInfo") ~= nil
        end)
        tr.on = ok and v or false
    end
    return tr.on
end

-- without it the list draws over monster intros, where the hunter already stands in the quest area
local cut = { at = -9, on = false }
local function cutscene()
    if os.clock() - cut.at > LIVE_READ_SECONDS then
        cut.at = os.clock()
        local ev = sdk.get_managed_singleton("snow.eventcut.EventManager")
        cut.m = cut.m or sdk.find_type_definition("snow.eventcut.EventManager"):get_method("get_Playing")
        cut.on = ev ~= nil and cut.m:call(ev) == true
    end
    return cut.on
end

-- registered only once the guide is on, so a guide that starts off costs nothing per frame
local FRAMES, registered = {}, false
local function FRAME(fn) FRAMES[#FRAMES + 1] = fn end
local function register()
    if registered then return end
    registered = true
    for _, fn in ipairs(FRAMES) do re.on_frame(fn) end
end

local function hands_over(node, from)
    for _, i in ipairs(node.h or {}) do
        if i == from then return true end
    end
    return false
end

-- st.last is the last non-empty list: the game often passes through a link state first
local function mark_pressed(tag, continued)
    local hit, line
    for i, r in ipairs(st.last) do
        if r.tn == tag[2] then hit, line = r, i end
    end
    local twin = st.ptype and TWINS[PTYPE[st.ptype]] and TWINS[PTYPE[st.ptype]][tostring(tag[2])]
    if not hit and twin then
        for i, r in ipairs(st.last) do
            if r.tn == twin then hit, line = r, i end
        end
    end
    if not hit and st.last.alt and st.last.alt[tag[2]] then
        hit = st.last.alt[tag[2]]
        line = 1
        for i, r in ipairs(st.last) do
            if r.c == hit.c then line = i end
        end
    end
    if hit and continued and st.hi and st.hi.tn == hit.tn and os.clock() - st.hiAt < cfg.hi_time then
        if DEBUG then log("continues: " .. hit.n) end
    elseif hit then
        st.hi, st.hiAt, st.hiIdx, st.hiList = hit, os.clock(), line, st.last
        if DEBUG then log("pressed: " .. hit.c .. " " .. hit.n) end
    elseif DEBUG then
        local _, n = text(tag[1], tag[2])
        log("not marked: " .. n)
    end
    st.last = nil
end

local function enter_node(id)
    local node = node_of(id)
    local tag = node and node.tag
    if tag and st.last then mark_pressed(tag, hands_over(node, st.node)) end
    st.node = id
    st.logged = false
    REPL = {}
    WC.vals = {}
end

-- plain reads every frame, or a line changes frames after the game; weapon command checks ten times a second
local function refresh_live_values()
    if WIRE.m and os.clock() - WIRE.at > LIVE_READ_SECONDS then
        WIRE.at = os.clock()
        read_wire_count()
    end
    if next(WC.vals) then
        local all = os.clock() - WC.at > LIVE_READ_SECONDS
        if all then WC.at = os.clock() end
        if wc_refresh(not all) then st.rk_id = nil end
    end
    if MISS.at and os.clock() - MISS.at > TEXT_RETRY_SECONDS then      -- a move text was missing: rebuild the list
        MISS.at = nil
        st.rk_id = nil
    end
end

local function list_is_stale(id, frame)
    return st.rk_id ~= id or st.rk_w ~= WIRE.n or st.rk_o ~= cfg.only_open or st.rk_t ~= st.ptype
        or not (frame > st.rk_lo and frame <= st.rk_hi)
end

local function log_node(id, frame)
    st.logged = true
    local t = {}
    for _, r in ipairs(st.rows) do t[#t + 1] = r.c .. "=" .. r.n end
    local rows = table.concat(t, " | ")
    log(string.format("node %.0f %s f%.0f: %d of %d rows: %s", id, tostring(st.nname), frame, #st.rows, st.total or -1, rows))
end

-- a named function, so pcall gets no new closure every frame
local function tick()
    local id, frame = current()
    if not id then
        if #st.rows > 0 then st.rows = {} end
        st.rk_id = nil
        return
    end
    if id ~= st.node then enter_node(id) end
    refresh_live_values()
    if list_is_stale(id, frame) then
        st.rk_lo, st.rk_hi = -FAR, -FAR
        st.rows = rows_for(id, frame)
        st.rk_id, st.rk_o, st.rk_t, st.rk_w = id, cfg.only_open, st.ptype, WIRE.n
    end
    if #st.rows > 0 then st.last = st.rows end
    if DEBUG and not st.logged then log_node(id, frame) end
end

local imgui_font = { list = nil, label = nil, list_px = nil, label_px = nil }
local BTN_COLORS = { Y = 0xFF00D7FF, B = 0xFF4040F0, X = 0xFFF09040, A = 0xFF40D040 }
local SHADOW = 0xFF000000
local WINDOW_PADDING = 2      -- ImGuiStyleVar_WindowPadding
-- ImGuiWindowFlags NoTitleBar, NoResize, NoMove, NoScrollbar, NoCollapse, NoBackground, NoMouseInputs
local WINDOW_FLAGS = 1 + 2 + 4 + 8 + 32 + 128 + 512

local function fade(col, a)
    a = math.max(0, math.min(1, a))
    return (col & 0x00FFFFFF) | (math.floor(((col >> 24) & 0xFF) * a) << 24)
end

local function text_at(t, x, y, c)
    imgui.set_cursor_pos(Vector2f.new(x, y))
    imgui.text_colored(t, c)
end

local function put_label(t, col, shadow, x, y)
    local b, o = math.floor(cfg.hi_bold), math.floor(cfg.hi_outline)
    for d = o, 1, -2 do
        for dx = -d, b + d, 2 do
            text_at(t, x + dx, y - d, shadow)
            text_at(t, x + dx, y + d + 1, shadow)
        end
        text_at(t, x + b + d, y - d, shadow)
        text_at(t, x + b + d, y + d + 1, shadow)
        for dy = -d, d + 1, 2 do
            text_at(t, x - d, y + dy, shadow)
            text_at(t, x + b + d, y + dy, shadow)
        end
    end
    for dx = 0, b do
        text_at(t, x + dx, y, col)
        if b > 0 then text_at(t, x + dx, y + 1, col) end
    end
end

local function put(t, col, a, x, y, label)
    local shadow = fade(label and cfg.hi_outline_color or SHADOW, a * 0.9)
    col = fade(col, a)
    if label then
        put_label(t, col, shadow, x, y)
        return
    end
    text_at(t, x + 2, y + 2, shadow)
    text_at(t, x - 1, y, shadow)
    text_at(t, x + 1, y, shadow)
    text_at(t, x, y - 1, shadow)
    text_at(t, x, y + 1, shadow)
    text_at(t, x, y, col)
end

-- six stacked rects feather the edges and add up to cfg.backdrop in the middle
local function backdrop(x, y, tw, th, a, fpx)
    if cfg.backdrop <= 0 or a <= 0 then return end
    local each = 1 - (1 - cfg.backdrop * math.min(1, a)) ^ (1 / 6)
    local col = math.floor(255 * each) << 24
    for k = 0, 5 do
        local px, py = fpx * 0.04 * k, fpx * 0.012 * k
        draw.filled_rect(x - fpx * 0.08 - px, y + th * 0.08 - py, tw + fpx * 0.16 + px * 2, th * 0.84 + py * 2, col)
    end
end

local function load_fonts(fpx, bpx)
    if imgui_font.list_px ~= fpx then
        imgui_font.list = imgui.load_font(nil, fpx)
        imgui_font.list_px = fpx
    end
    if imgui_font.label_px ~= bpx then
        imgui_font.label = imgui.load_font(nil, bpx)
        imgui_font.label_px = bpx
    end
end

-- L.listLeft collects the left edge of the lines drawn in place; the label ends left of it
local function draw_row(L, r, i, a, col, dx, dy, no_backdrop)
    local nw = imgui.calc_text_size(r.n).x
    local bw = imgui.calc_text_size(r.c).x
    local sp = L.fpx * 0.45
    local x = L.right - nw - sp - bw + dx
    local y = L.top + (i - 1) * L.lh + dy
    if dx == 0 and x < L.listLeft then L.listLeft = x end
    if not no_backdrop then backdrop(x, y, nw + sp + bw, L.fpx * 1.12, a, L.fpx) end
    put(r.n, col, a, x, y, false)
    put(r.c, (cfg.button_colors and BTN_COLORS[r.c]) or col, a, x + nw + sp, y, false)
end

-- as in the Wilds guide: the used line lights up and slides off while the label appears
local function draw_press_animation(L, k, screen_w)
    for i, r in ipairs(st.hiList) do
        if i ~= st.hiIdx then
            draw_row(L, r, i, 1 - k / 0.5, cfg.color, 0, 0, true)
        else
            local m = math.max(0, (k - 0.3) / 0.7)
            local a = 1 - math.max(0, (k - 0.65) / 0.35)
            draw_row(L, r, i, a, cfg.hi_color, -screen_w * 0.10 * m, L.lh * 1.2 * m, true)
        end
    end
end

local function draw_list(L, a)
    for i, r in ipairs(st.rows) do draw_row(L, r, i, a, cfg.color, 0, 0, false) end
end

local function draw_label(L, hiT, sz)
    local T = cfg.hi_anim
    local fade_in = T > 0 and (hiT - T * 0.6) / (T * 0.4) or 1
    local fade_out = cfg.hi_fade > 0 and (cfg.hi_time - hiT) / cfg.hi_fade or 1
    local a = math.min(fade_in, fade_out)
    if a <= 0 then return end
    imgui.push_font(imgui_font.label)
    local right_end = math.min(sz.x * (1 - cfg.hi_x / 100), L.listLeft - L.fpx * 0.5)
    put(st.hi.n, cfg.hi_color, a, right_end - imgui.calc_text_size(st.hi.n).x, sz.y * cfg.hi_y / 100, true)
    imgui.pop_font()
end

local function imgui_draw()
    if #st.rows == 0 and not (st.hi and os.clock() - st.hiAt < cfg.hi_time) then return end
    local sz = imgui.get_display_size()
    local now = os.clock()
    local fpx = math.max(10, math.floor(sz.y * cfg.font / 100))
    load_fonts(fpx, math.floor(fpx * cfg.hi_scale))
    local sig = {}
    for _, r in ipairs(st.rows) do sig[#sig + 1] = r.key end
    sig = table.concat(sig, ",")
    if sig ~= st.sig then st.sig, st.sigAt = sig, now end
    local hiT = st.hi and (now - st.hiAt) or 99
    local list_alpha = cfg.list_fade > 0 and (now - (st.sigAt or 0)) / cfg.list_fade or 1
    -- the window starts at 0,0, so positions inside are screen pixels
    imgui.set_next_window_pos(Vector2f.new(0, 0), 1)
    imgui.set_next_window_size(Vector2f.new(sz.x, sz.y * 0.6), 1)
    local padded = pcall(imgui.push_style_var, WINDOW_PADDING, Vector2f.new(0, 0))
    if imgui.begin_window("rise action guide", true, WINDOW_FLAGS) then
        local right = sz.x * (1 - cfg.margin_x / 100)
        local L = { fpx = fpx, right = right, top = sz.y * cfg.margin_y / 100, lh = fpx + cfg.line_gap, listLeft = right }
        imgui.push_font(imgui_font.list)
        if hiT < cfg.hi_anim then
            draw_press_animation(L, hiT / cfg.hi_anim, sz.x)
        else
            draw_list(L, list_alpha)
        end
        imgui.pop_font()
        if st.hi and hiT < cfg.hi_time then draw_label(L, hiT, sz) end
    end
    imgui.end_window()
    if padded then imgui.pop_style_var(1) end
end

local target_restore
local function guide_off()
    if st.off then return end
    st.off = true
    st.rows = {}
    st.hi = nil
    st.rk_id = nil
    if NAT.go then nat_remove() end
    target_restore()
end

FRAME(function()
    if not cfg.enabled then
        guide_off()
        return
    end
    st.off = false
    if (not cfg.in_training and in_training()) or cutscene() then
        native_hide()
        return
    end
    local ok, err = pcall(tick)
    if not ok and st.err ~= err then
        st.err = err
        log("frame error: " .. tostring(err), true)
    end
    if native_draw() then return end
    imgui_draw()
end)

-- the target-camera icons (snow.gui.GuiHud_TgCamera, top right in quests) sit where the guide goes

local tg = { at = 0, off = false }

local function find_target_gui(hud)
    local addr = hud:get_address()
    if tg.addr == addr and tg.view then return end
    tg.addr = addr
    local go = hud:call("get_GameObject")
    local gui = go and go:call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
    tg.view = gui and gui:call("get_View")
    tg.gui = gui
end

local function set_target_icons_hidden(hidden)
    local gm = sdk.get_managed_singleton("snow.gui.GuiManager")
    if not gm then return end
    local hud = gm:call("get_refGuiHud_TgCamera")
    if not hud then
        tg.view = nil
        return
    end
    find_target_gui(hud)
    if not tg.gui then return end
    -- hiding the view alone does not remove the icons, so the whole GUI component is switched off as well
    local enabled = tg.gui:call("get_Enabled")
    local visible = tg.view and tg.view:call("get_Visible")
    if enabled == hidden then tg.gui:call("set_Enabled", not hidden) end
    if tg.view and visible == hidden then tg.view:call("set_Visible", not hidden) end
    tg.off = hidden
end

local function target_icon()
    if not cfg.enabled and not tg.off then return end
    if os.clock() - tg.at < LOOKUP_SECONDS then return end
    tg.at = os.clock()
    local hide = cfg.enabled and cfg.hide_target_icon
    if not hide and not tg.off then return end
    local ok, err = pcall(set_target_icons_hidden, hide)
    if not ok and tg.err ~= err then
        tg.err = err
        log("target icons: " .. tostring(err), true)
    end
end

target_restore = function()      -- at once, not after the once-a-second check
    tg.at = 0
    target_icon()
end
FRAME(target_icon)

local function byte_of(x) return math.floor(math.max(0, math.min(1, x)) * 255 + 0.5) end

local function color_edit(label, col)      -- cfg colours are ABGR
    local function channel(shift) return ((col >> shift) & 0xFF) / 255 end
    local v = Vector4f.new(channel(0), channel(8), channel(16), channel(24))
    local changed, nv = imgui.color_edit4(label, v)
    if changed and nv then
        return true, byte_of(nv.x) | (byte_of(nv.y) << 8) | (byte_of(nv.z) << 16) | (byte_of(nv.w) << 24)
    end
    return false, col
end

local menu = { changed = false }

-- Menu language. Auto follows the game's text language.
local LANGUAGES = { "Auto (game language) / 自動（ゲームの言語）", "English", "日本語" }
local LANGUAGE_AUTO, LANGUAGE_JAPANESE = 1, 3
-- via.Language
local GAME_LANGUAGE_JAPANESE = 0
-- REFramework's default font, loaded with every character up to U+FFFF so Japanese shows.
local MENU_FONT = imgui.load_font(nil, imgui.get_default_font_size(), { 0x1, 0xFFFF, 0 })

local JA = {
    ["Show the action guide"] = "アクションガイドを表示",
    ["Off: the guide does no work during play."] = "オフ：プレイ中、ガイドは一切動作しません。",
    ["Hide the target-camera icon (top right)"] = "ターゲットカメラのアイコン（右上）を隠す",
    ["Draw with the game's own text (game font, real button icons)"] = "ゲーム本来のテキストで描画（ゲームのフォント、本物のボタンアイコン）",
    ["game-text drawing failed and is off for this session (see "] = "ゲームテキストでの描画に失敗したため、今回の起動中はオフです（参照：",
    ["Show in the training area too"] = "修練場でも表示",
    ["List the wirebug moves too (the game's own hint shows them while LT is held)"] = "翔蟲アクションも一覧に表示（LT を押している間はゲーム側のガイドにも表示されます）",
    ["List a move only once the game accepts its input (as in Wilds)"] = "入力が受け付けられるようになってから技を表示（ワイルズと同じ）",
    ["List"] = "一覧",
    ["Text size (% of screen height)"] = "文字サイズ（画面の高さに対する%）",
    ["Distance from right edge (%)"] = "右端からの距離（%）",
    ["Distance from top (%)"] = "上端からの距離（%）",
    ["Line spacing (px)"] = "行間（px）",
    ["Text colour"] = "文字色",
    ["Buttons in pad colours"] = "ボタンをコントローラーの色で表示",
    ["Backdrop opacity"] = "背景の不透明度",
    ["Fade-in (s)"] = "フェードイン（秒）",
    ["Dual blades: keep a line this long after it ends (s)"] = "双剣：技の終了後も行を残す時間（秒）",
    ["Move just done"] = "直前に出した技",
    ["Colour"] = "色",
    ["Outline colour"] = "縁取りの色",
    ["Position: from right edge (%)"] = "位置：右端から（%）",
    ["Position: from top (%)"] = "位置：上端から（%）",
    ["Time on screen (s)"] = "表示時間（秒）",
    ["Fade-out (s)"] = "フェードアウト（秒）",
    ["Size (x list text)"] = "サイズ（一覧の文字に対する倍率）",
    ["Bold (px)"] = "太さ（px）",
    ["Outline (px)"] = "縁取り（px）",
    ["Press animation (s)"] = "ボタンを押したときのアニメーション（秒）",
}

local function menu_japanese()
    if cfg.language ~= LANGUAGE_AUTO then return cfg.language == LANGUAGE_JAPANESE end
    local gui = sdk.get_native_singleton("via.gui.GUISystem")
    return sdk.call_native_func(gui, sdk.find_type_definition("via.gui.GUISystem"), "get_MessageLanguage") == GAME_LANGUAGE_JAPANESE
end

local function tr(label)
    return menu.japanese and JA[label] or label
end

local function checkbox(label, key)
    local ch
    ch, cfg[key] = imgui.checkbox(tr(label), cfg[key])
    menu.changed = menu.changed or ch
    return ch
end

local function slider(label, key, lo, hi, fmt)
    local ch
    ch, cfg[key] = imgui.slider_float(tr(label), cfg[key], lo, hi, fmt or "%.2f")
    menu.changed = menu.changed or ch
end

local function int_slider(label, key, lo, hi)
    local ch
    ch, cfg[key] = imgui.slider_int(tr(label), math.floor(cfg[key]), lo, hi)
    menu.changed = menu.changed or ch
end

local function color_setting(label, key)
    local ok, changed, col = pcall(color_edit, tr(label), cfg[key])
    if ok and changed then
        cfg[key] = col
        menu.changed = true
    end
end

local function list_menu()
    if not imgui.tree_node(tr("List")) then return end
    slider("Text size (% of screen height)", "font", 1.0, 6.0, "%.1f")
    slider("Distance from right edge (%)", "margin_x", 0, 50, "%.1f")
    slider("Distance from top (%)", "margin_y", 0, 50, "%.1f")
    int_slider("Line spacing (px)", "line_gap", 0, 30)
    color_setting("Text colour", "color")
    checkbox("Buttons in pad colours", "button_colors")
    slider("Backdrop opacity", "backdrop", 0, 1)
    slider("Fade-in (s)", "list_fade", 0, 0.5)
    slider("Dual blades: keep a line this long after it ends (s)", "list_hold", 0, 0.5)
    imgui.tree_pop()
end

local function label_menu()
    if not imgui.tree_node(tr("Move just done")) then return end
    color_setting("Colour", "hi_color")
    color_setting("Outline colour", "hi_outline_color")
    slider("Position: from right edge (%)", "hi_x", 0, 100, "%.1f")
    slider("Position: from top (%)", "hi_y", 0, 50, "%.1f")
    slider("Time on screen (s)", "hi_time", 0.3, 10)
    slider("Fade-out (s)", "hi_fade", 0, 1)
    slider("Size (x list text)", "hi_scale", 0.8, 2)
    int_slider("Bold (px)", "hi_bold", 0, 4)
    int_slider("Outline (px)", "hi_outline", 0, 9)
    slider("Press animation (s)", "hi_anim", 0, 0.6)
    imgui.tree_pop()
end

re.on_draw_ui(function()
    if not imgui.tree_node("Rise Action Guide") then return end
    menu.changed = false
    imgui.push_font(MENU_FONT)
    local language_changed
    language_changed, cfg.language = imgui.combo("Language / 言語", cfg.language, LANGUAGES)
    menu.changed = language_changed
    menu.japanese = menu_japanese()
    checkbox("Show the action guide", "enabled")
    if cfg.enabled then
        register()
    else
        imgui.text(tr("Off: the guide does no work during play."))
    end
    checkbox("Hide the target-camera icon (top right)", "hide_target_icon")
    checkbox("Draw with the game's own text (game font, real button icons)", "native")
    if NAT.broken then imgui.text(tr("game-text drawing failed and is off for this session (see ") .. LOG_FILE .. ")") end
    checkbox("Show in the training area too", "in_training")
    if checkbox("List the wirebug moves too (the game's own hint shows them while LT is held)", "show_wire") then
        st.rk_id = nil
    end
    checkbox("List a move only once the game accepts its input (as in Wilds)", "only_open")
    list_menu()
    label_menu()
    if menu.changed then
        NAT.dirty = true
        pcall(json.dump_file, CFG_FILE, cfg)
    end
    imgui.text("weapon table: " .. tostring(st.weapon) .. "   state: " .. tostring(st.node) .. "   rows: " .. #st.rows)
    if st.err then imgui.text("last error: " .. tostring(st.err)) end
    imgui.pop_font()
    imgui.tree_pop()
end)

if cfg.enabled then register() end
