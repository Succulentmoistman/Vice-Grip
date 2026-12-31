-- ViceGrip.luau, version 39 : the ARM tows the body, not the hand.
-- Until v25 the hand had to drag the whole body by itself, and was torn off. Now the pull of the arm
-- acts on the chest, from the shoulder toward the grip, and the hand only has to keep itself in place.
-- On a vehicle the arm stays bent while you are strong and stretches as stamina drops. Hips and legs
-- are never touched: they drag. The hand is given up only when you let go, strength runs out, or a
-- violent jolt rips it off.
-- Each hand grabs, holds and lets go by itself. Where a hand touches, it is fixed with one of the
-- game's own physics joints. If that is not possible, a force on that hand holds it there.
-- The body stays a loose ragdoll. Offline story mode only.
--
--   Hold SQUARE + L2        left hand grabs         (keyboard: hold E)
--   Hold SQUARE + R2        right hand grabs        (keyboard: hold R)
--   While at least one hand holds, each stick is one arm (keyboard: W A S D left, arrow keys right):
--     that hand holds:   up pulls you up, down lets you down, left and right swing you
--     that hand is free: it reaches where you point, press its trigger to grab there
--   At a ledge with room on top: keep pulling up to climb over it. Let go of the stick to stop.
--   Click R3                  right stick: right arm or camera
--   Let go of L2 or R2      that hand lets go
--   SQUARE is only needed for the first grab. After that the triggers alone hold on
--   HOME                    find your hands again, only needed once per character
--   F1                      open or close the VICE GRIP menu (controller: hold SQUARE, D-pad up)
--   The buttons above are the defaults. Change them in the menu.
--
-- Messages are written to vise.log.

local KEY_FIND, KEY_MENU = "HOME", "F1"

local TAP_SECONDS = 0.18     -- a shorter press of a grab key is left to the game (interact, reload)
local MAX_GRAB_GAP = 0.65    -- metres from hand to surface that can still be grabbed
local REACH = 0.95           -- metres searched from the shoulder
local SEARCH_EVERY = 0.10    -- seconds between searches while the button is held

-- SETTINGS YOU MIGHT WANT TO CHANGE
local INVINCIBLE = false         -- true: cannot be hurt at all while grabbing, for testing
local DRAG_PROOF = true          -- bumps and road scrapes do not hurt while you hold a car, plane or other object
local SHOW_DETAILS = false       -- true: show the numbers used for testing in the top-left corner
local ONE_HAND_SECONDS = 16.0    -- hanging still by one hand, from full to empty
local TWO_HAND_SECONDS = 42.0    -- hanging still by both hands
local RECOVER_SECONDS = 9.0      -- standing on the ground, from empty to full
local BODY_WEIGHT = 1000.0       -- newtons; about what your clips show a hanging arm carrying

-- Newtons for one hand. An 80 kg body weighs about 785, and stopping its fall takes more.
local REACH_FORCE = 330.0    -- until the hand touches: an arm's strength. His own body is pushed back just as much
local TOW_FORCE = 90.0       -- reaching with a straight arm
local BENT_FORCE = 420.0     -- a bent arm can move the hand, but not lift the body
local BODY_PART = 0          -- the root of the ragdoll, where the push back goes
local GRIP_FORCE = 2600.0    -- once it has locked on
local MOVING_EXTRA = 900.0   -- added when the object itself is moving, to drag you up to speed
local TWO_HAND_SHARE = 0.7   -- each hand's share when both really hold
local MOST_FORCE = 4800.0    -- never more than this on one hand
local CATCH_EXTRA = 2400.0   -- added while the body is still moving away, to stop it
local SHARED = 1.0
local BODY_GAIN = 20.0       -- kilograms the hand resists with once the arm is straight
local TOUCH = 0.16           -- wrist to surface when the fingers touch: the hand sticks right there, at once
local NAILS = true           -- use the game's physics joints

local HAND_THICKNESS = 0.05  -- the hand is solid, so aim just off the surface
local CONTACT_GAP = 0.13
local CLOSE_ENOUGH = 0.06
local TEAR_GAP = 0.45        -- farther than this and the hand has slipped off
local TEAR_SECONDS = 1.2     -- time it gets to catch again before the grip fails
local OBJECT_TEAR_SECONDS = 4.0   -- on a vehicle the hand keeps trying to catch the same spot this long
local GAIN_PER_BOOST = 1.2

-- THE ARM (new in v26)
local ARM = {
    on = true,        -- false: exactly the old behaviour
    bent = 0.68,        -- length of the arm at full strength, 1 = straight. Lower clings closer
    hang = 0.96,        -- the same for walls, ledges and hanging in the air
    spring = 3500.0,    -- newtons per metre
    stop = 9000.0,      -- extra newtons per metre once the arm is straight
    damp = 800.0,       -- newtons per metre per second
    most = 3600.0,      -- the strongest one arm can pull
    pullup = 0.35,      -- pulling up: how short the arm gets, 1 = straight. Lower pulls higher
    pull_seconds = 0.9,     -- from hanging to fully pulled up
    lower_seconds = 0.7,    -- and back down
    pull_force = 800.0,     -- newtons added while pulling: about his weight
    swing = 220.0,          -- newtons an arm can push you sideways with
    steady = 300.0,         -- how much a hanging body is kept from swinging, newtons per metre per second
    pull_cost = 0.15,       -- extra stamina while pulling, 1 = as much again as hanging still
    jolt = 15000.0,   -- an arm that would need more than this for a moment is ripped off
}
local LOST_GAP = 0.95
local MAX_HAND_SPEED = 25.0
local LIMP_MS = 1500         -- a short ragdoll; getting up is blocked for as long as you hold on
local LONG_LIMP_MS = 60000   -- only used if blocking turns out not to keep you limp
local REACH_SECONDS = 0.35   -- time for one spot before looking for a better one
local PREFER_HIGH = 0.3      -- how much a higher grip is preferred over the nearest one

-- GTA VI bones are looked up by name. Only if that fails are they located by where
-- they sit on a standing body (metres: right, forward, up from the body centre).
local BONES = {
    pelvis     = { name = "SKEL_Pelvis",     x =  0.00, y = 0.00, z = -0.02 },
    l_hand     = { name = "SKEL_L_Hand",     x = -0.40, y = 0.05, z =  0.00 },
    r_hand     = { name = "SKEL_R_Hand",     x =  0.40, y = 0.05, z =  0.00 },
    l_shoulder = { name = "SKEL_L_UpperArm", x = -0.20, y = 0.00, z =  0.50 },
    r_shoulder = { name = "SKEL_R_UpperArm", x =  0.20, y = 0.00, z =  0.50 },
    l_forearm  = { name = "SKEL_L_Forearm",  x = -0.30, y = 0.02, z =  0.24, optional = true },
    r_forearm  = { name = "SKEL_R_Forearm",  x =  0.30, y = 0.02, z =  0.24, optional = true },
    chest      = { name = "SKEL_Spine3",     x =  0.00, y = 0.00, z =  0.24, optional = true },
    head       = { name = "SKEL_Head",       x =  0.00, y = 0.00, z =  0.56, optional = true },
    -- Only to make sure a leg is never taken for the chest. By name or not at all.
    l_knee     = { name = "SKEL_L_Calf",     optional = true, named = true },
    r_knee     = { name = "SKEL_R_Calf",     optional = true, named = true },
    l_foot     = { name = "SKEL_L_Foot",     optional = true, named = true },
    r_foot     = { name = "SKEL_R_Foot",     optional = true, named = true },
}
local setup = { legs = { "l_knee", "r_knee", "l_foot", "r_foot" } }     -- finding hands and chest, and what to tell the player
local SIDES = {
    { label = "LEFT",  hand = "l_hand", shoulder = "l_shoulder", sign = -1 },
    { label = "RIGHT", hand = "r_hand", shoulder = "r_shoulder", sign = 1 },
}
-- Ragdoll kinds the game's own scripts use, tried in this order until one works.
local RAGDOLLS = {
    { name = "relax", kind = 0x4349E22B, preset = 0 },            -- limp, preferred
    { name = "knockdown", kind = 0x1D381118, preset = 0 },
    { name = "script", kind = 0xE7A8CDF1, preset = 0xAEF795DB },
}


local run = nil            -- the hand finder, while it is running
local grips = {}           -- grips.LEFT and grips.RIGHT, only while that hand is grabbing
local held = { LEFT = false, RIGHT = false }
local next_search = { LEFT = 0.0, RIGHT = 0.0 }
local why_not = { LEFT = "", RIGHT = "" }
local known = nil          -- { ped, bones } for the current character
local rag_try = 0.0
local limp = nil           -- { ped, since, calm } while this script is keeping you down
local block_works = true   -- does blocking the get-up keep the body limp? checked while you hang
local clock = 0.0
local protected = nil
local protect_until = 0.0
local parts = {
    l_hand = vise.storage.get("proven_l_hand"),
    r_hand = vise.storage.get("proven_r_hand"),
    chest = vise.storage.get("chest_part39"),
    l_forearm = vise.storage.get("elbow30_l"),       -- optional: found with HOME, helps to move a free arm
    r_forearm = vise.storage.get("elbow30_r"),
}


local function note(text)   -- log file only, keeps the screen readable
    vise.log("ViceGrip: " .. text)
end

-- What the menu switches. Remembered between sessions.
local function saved(name, default)
    local v = vise.storage.get(name)
    if type(v) == "boolean" then
        return v
    end
    return default
end
local options = {
    { name = "mod_on", label = "Grabbing", about = "Turns the whole mod on or off", on = saved("mod_on", true) },
    { name = "climbing", label = "Climbing", about = "Move each arm, pull up and climb over ledges", on = saved("climbing", true) },
    { name = "endless", label = "Unlimited stamina", about = "Hold on for as long as you like", on = saved("endless", false) },
    { name = "no_weapon", label = "Keep weapon away", about = "Grabbing never draws or fires a weapon", on = saved("no_weapon", true) },
    { name = "mute_pain", label = "Mute pain sounds", about = "No groaning while a hand holds on", on = saved("mute_pain", true) },
    { name = "menu_sounds", label = "Menu sounds", about = "Soft sounds when you use this menu", on = saved("menu_sounds", true) },
}
local MOD, CLIMB, ENDLESS, NO_WEAPON, MUTE = options[1], options[2], options[3], options[4], options[5]

-- The buttons that can be chosen, with the names shown in the menu.
local KEYS, KEY_NAMES = {}, {}
local function allow(name, shown)
    table.insert(KEYS, name)
    KEY_NAMES[name] = shown or name
end
for c in string.gmatch("BCEFGHIJKLMNOPQRTUVXYZ0123456789", ".") do
    allow(c)
end
for n = 2, 12 do
    allow("F" .. n)
end
for n = 0, 9 do
    allow("NUMPAD" .. n, "Numpad " .. n)
end
for _, k in ipairs({ { "SPACE", "Space" }, { "TAB", "Tab" }, { "CAPSLOCK", "Caps Lock" }, { "LSHIFT", "Left Shift" },
    { "RSHIFT", "Right Shift" }, { "LCTRL", "Left Ctrl" }, { "RCTRL", "Right Ctrl" }, { "LALT", "Left Alt" },
    { "RALT", "Right Alt" }, { "LEFT", "Left arrow" }, { "RIGHT", "Right arrow" }, { "END", "End" },
    { "PAGEUP", "Page Up" }, { "PAGEDOWN", "Page Down" }, { "INSERT", "Insert" }, { "DELETE", "Delete" },
    { "MMB", "Middle mouse" }, { "MOUSE4", "Mouse 4" }, { "MOUSE5", "Mouse 5" }, { "COMMA", "," }, { "PERIOD", "." },
    { "SLASH", "/" }, { "SEMICOLON", ";" }, { "APOSTROPHE", "'" }, { "LBRACKET", "[" }, { "RBRACKET", "]" },
    { "MINUS", "-" }, { "EQUALS", "=" } }) do
    allow(k[1], k[2])
end
-- Not offered, with the reason shown when somebody tries.
local REFUSED = {
    { "W", "W is for walking" }, { "A", "A is for walking" }, { "S", "S is for walking" }, { "D", "D is for walking" },
    { "LMB", "Left click is fire" }, { "RMB", "Right click is aim" }, { "HOME", "Home finds your hands" },
}
local PADS = { "SQUARE", "TRIANGLE", "CIRCLE", "CROSS", "L1", "R1", "L2", "R2", "L3", "R3" }
local PAD_NAMES = { SQUARE = "Square", TRIANGLE = "Triangle", CIRCLE = "Circle", CROSS = "Cross",
    L1 = "L1", R1 = "R1", L2 = "L2", R2 = "R2", L3 = "L3", R3 = "R3" }
local XBOX_NAMES = { SQUARE = "X", TRIANGLE = "Y", CIRCLE = "B", CROSS = "A",
    L1 = "LB", R1 = "RB", L2 = "LT", R2 = "RT", L3 = "LS", R3 = "RS" }

local function saved_button(name, default, list)
    local v = vise.storage.get(name)
    return table.find(list, v) and v or default
end
-- One table each, so the two hands can never share a button: choosing a used one swaps them.
local binds = {
    { name = "key_left", label = "Left hand", pad = false, default = "E" },
    { name = "key_right", label = "Right hand", pad = false, default = "R" },
    { name = "pad_hold", label = "Hold button", pad = true, default = "SQUARE" },
    { name = "pad_left", label = "Left hand", pad = true, default = "L2" },
    { name = "pad_right", label = "Right hand", pad = true, default = "R2" },
}
for _, b in ipairs(binds) do
    b.value = saved_button(b.name, b.default, b.pad and PADS or KEYS)
end
local LEFT_KEY, RIGHT_KEY, HOLD_PAD, LEFT_PAD, RIGHT_PAD = binds[1], binds[2], binds[3], binds[4], binds[5]
if LEFT_KEY.value == RIGHT_KEY.value or HOLD_PAD.value == LEFT_PAD.value or HOLD_PAD.value == RIGHT_PAD.value
    or LEFT_PAD.value == RIGHT_PAD.value then
    for _, b in ipairs(binds) do
        b.value = b.default
    end
end

-- pick: the button being chosen. wait: grabbing pauses until every button is let go.
local menu = { open = false, tab = 1, row = 1, keys = false, release = false, pick = nil, wait = false, hint = "", xbox = false }

local function pad_name(name)
    return (menu.xbox and XBOX_NAMES or PAD_NAMES)[name] or name
end

local function shown_name(b)
    return b.pad and pad_name(b.value) or KEY_NAMES[b.value] or b.value
end

local last_message = "loaded"
local details = {}           -- extra lines under the status, so a screenshot is enough

local function log(text)
    note(text)
    last_message = text
end

local function call(name, sig, ...)
    return pcall(vise.native.call, name, sig, ...)
end

local function dist(ax, ay, az, bx, by, bz)
    local x, y, z = ax - bx, ay - by, az - bz
    return math.sqrt(x * x + y * y + z * z)
end

local function player()
    local ok, ped = call("PLAYER::GET_PLAYER_PED", "i32->h", 0)
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

-- World position of a bone, by index.
local function bone(ped, index)
    local ok, x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, index)
    if ok and type(x) == "number" and (x ~= 0 or y ~= 0 or z ~= 0) then
        return x, y, z
    end
    return nil
end

local function to_world(entity, x, y, z)
    local ok, wx, wy, wz = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", entity, x, y, z)
    if ok then
        return wx, wy, wz
    end
    return nil
end

local function to_body(ped, x, y, z)
    local ok, lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", ped, x, y, z)
    if ok then
        return lx, ly, lz
    end
    return nil
end

-- Returns { pelvis = index, l_hand = index, ... } or nil and the reason.
local function find_bones(ped)
    local found, how = {}, {}
    for key, b in pairs(BONES) do
        local ok, index = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped, vise.joaat(b.name))
        if ok and type(index) == "number" and index >= 0 and bone(ped, index) then
            found[key], how[key] = index, "name"
        end
    end
    local missing = false
    for key, b in pairs(BONES) do
        missing = missing or found[key] == nil and not b.named
    end
    if missing then
        local best = {}
        for index = 0, 399 do
            local x, y, z = bone(ped, index)
            local lx, ly, lz
            if x then
                lx, ly, lz = to_body(ped, x, y, z)
            end
            if lx then
                for key, b in pairs(BONES) do
                    local d = b.named and 9.0 or dist(lx, ly, lz, b.x, b.y, b.z)
                    if found[key] == nil and d < 0.30 and (best[key] == nil or d < best[key].d)
                        and (b.x == 0 or lx * b.x > 0) then
                        best[key] = { d = d, index = index }
                    end
                end
            end
        end
        for key, b in pairs(best) do
            found[key], how[key] = b.index, "position"
        end
    end
    for key, b in pairs(BONES) do
        if found[key] == nil and not b.optional then
            return nil, "cannot find bone " .. b.name
        end
        local x, y, z, lx, ly, lz
        if found[key] then
            x, y, z = bone(ped, found[key])
            lx, ly, lz = to_body(ped, x, y, z)
        end
        if found[key] and not lx then
            return nil, "cannot place bone " .. b.name
        end
        if found[key] then note(string.format("bone %s index=%d by %s, right=%.2f forward=%.2f up=%.2f",
            b.name, found[key], how[key], lx, ly, lz)) end
    end
    -- Prove the hands are hands: arm's length from the shoulder, and apart from each other.
    for _, side in ipairs(SIDES) do
        local hx, hy, hz = bone(ped, found[side.hand])
        local sx, sy, sz = bone(ped, found[side.shoulder])
        local arm = dist(hx, hy, hz, sx, sy, sz)
        if arm < 0.15 or arm > 0.90 then
            return nil, string.format("%s hand looks wrong, %.2f m from shoulder", side.label, arm)
        end
    end
    if found.l_hand == found.r_hand then
        return nil, "both hands gave the same bone"
    end
    return found
end

local function read_vec(b)
    return buffer.readf32(b, 0), buffer.readf32(b, 4), buffer.readf32(b, 8)
end

-- One synchronous line probe. Returns a hit table or nil.
local function probe(ped, ax, ay, az, bx, by, bz)
    local ok, id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, -1, ped, 4)
    if not ok or id == 0 then
        return nil
    end
    local did, pos, normal, ent = buffer.create(4), buffer.create(16), buffer.create(16), buffer.create(16)
    local ok2, status = call("SHAPETEST::GET_SHAPE_TEST_RESULT",
        "i32,buf,buf,buf,buf,b->u32", id, did, pos, normal, ent, false)
    if not ok2 or status ~= 2 or buffer.readi32(did, 0) == 0 then
        return nil
    end
    local x, y, z = read_vec(pos)
    local nx, ny, nz = read_vec(normal)
    if x ~= x or y ~= y or z ~= z or nx ~= nx or ny ~= ny or nz ~= nz then
        return nil                          -- not a usable hit
    end
    return { x = x, y = y, z = z, nx = nx, ny = ny, nz = nz, entity = buffer.readstring(ent, 0, 16) }
end

-- Tests must not kill you. This is a testing aid only, and always switched back off.
local function protect(ped)
    protected = ped
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
end

local function unprotect()
    if protected then
        call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", protected, false)
        protected = nil
    end
end

-- Pushes one ragdoll body part (NOT a skeleton bone index), in world directions.
local function push(ped, part, fx, fy, fz)
    return call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->",
        ped, 1, fx, fy, fz, 0.0, 0.0, 0.0, part, false, true, false, false, true)
end

local function ask_ragdoll(ped, kind, ms)
    local r = RAGDOLLS[kind]
    local request = buffer.create(128)
    buffer.writeu32(request, 0, r.kind)
    buffer.writei32(request, 4, ms)
    buffer.writei32(request, 8, ms)
    buffer.writeu32(request, 12, r.preset)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
    call("PED::CLEAR_RAGDOLL_BLOCKING_FLAGS", "h,i32->", ped, 0x7FFFF)
    local ok, queued = call("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", ped, request)
    return ok and queued
end

local function request_ragdoll()          -- used by the hand finder
    run.attempt = run.attempt + 1
    run.started = clock
    ask_ragdoll(run.ped, run.attempt, 32000)
end

local function is_down(ped)
    local ok, down = call("PED::IS_PED_RAGDOLL", "h->b", ped)
    return ok and down == true
end

local LAST_PART = 45           -- highest body-part number to try
local NUDGE = 4.0              -- a brief push: moves a hand clearly, barely moves a whole body
local LIFT_SECONDS = 1.4
local LIFT_RISE = 0.18         -- metres the hand must rise by itself to be proven
local WATCH = { "l_hand", "l_forearm", "l_shoulder", "r_hand", "r_forearm", "r_shoulder", "chest", "head", "pelvis",
    "l_knee", "r_knee", "l_foot", "r_foot" }

-- Lies you down, nudges every body part, then proves each hand by lifting it alone.
local function begin_finder(ped, bones)
    run = {
        finder = true, index = 1, ped = ped, bones = bones, phase = "ragdoll", started = clock, attempt = 0,
        stage = "nudge", part = 0, tick = 0, scores = {}, hands = { "l_hand", "r_hand" }, proven = {},
    }
    limp = { ped = ped, since = clock, calm = 0.0, long = true }
    details = {}
    log("FINDING YOUR HANDS, takes up to a minute, do not press anything")
    protect(ped)
    request_ragdoll()
end

local function end_finder(message, good)
    protect_until, run = clock + 4.0, nil
    log(message)
    setup.say(good and "All set. Grab something!" or "That did not work. Stand on flat, open ground and try again", good and 4.0 or 8.0)
end

function setup.say(words, seconds)
    setup.words, setup.until_time = words, clock + seconds
end

-- The measuring only works with room to lie down: no wall close by, no slope.
function setup.blocked(ped)
    local ok, x, y, z = pcall(bone, ped, setup.pelvis or 0)
    if not ok or not x then
        return nil
    end
    for i = 0, 7 do
        local a = i * math.pi / 4
        for _, up in ipairs({ -0.3, 0.3 }) do
            if probe(ped, x, y, z + up, x + math.cos(a) * 1.6, y + math.sin(a) * 1.6, z + up) then
                return "Too close to something. Move to open ground first"
            end
        end
    end
    local ground = probe(ped, x, y, z, x, y, z - 2.0)
    if ground and ground.nz < 0.93 then
        return "The ground is too steep here. Move to flat ground first"
    end
end

-- Best candidates for one hand: the hand itself must move more than everything else.
local function candidates(key)
    local list = {}
    for part, m in pairs(run.scores) do
        local rival, rival_name = 0.0, "nothing"
        for _, other in ipairs(WATCH) do
            if other ~= key and m[other] and m[other] > rival then
                rival, rival_name = m[other], other
            end
        end
        if m[key] > 0.15 then
            list[#list + 1] = { part = part, moved = m[key], ratio = m[key] / math.max(rival, 0.02), rival = rival_name }
        end
    end
    table.sort(list, function(a, b) return a.ratio > b.ratio end)
    return list
end

-- The chest is where an arm pulls. A nudge is too weak to tell at 25 frames per second, so every
-- part that is not clearly an arm, a leg or the head is lifted for a moment, and the body watched.
function setup.next_chest()
    while true do
        run.chest_part = (run.chest_part or -1) + 1
        local part = run.chest_part
        if part > LAST_PART then
            return false
        end
        local m, limb = run.scores[part] or {}, 0.0
        for _, k in ipairs({ "l_hand", "r_hand", "l_forearm", "r_forearm", "l_foot", "r_foot", "l_knee", "r_knee", "head" }) do
            limb = math.max(limb, m[k] or 0.0)
        end
        if limb < 0.6 and part ~= run.proven.l_hand and part ~= run.proven.r_hand then
            break
        end
    end
    run.stage, run.lift_started, run.cut, run.z0, run.rose = "chest", clock, nil, {}, {}
    run.rest = 0.0
    for _, key in ipairs(WATCH) do
        if run.bones[key] then
            local _, _, z = bone(run.ped, run.bones[key])
            run.z0[key] = z
        end
    end
    return true
end

local function find_chest(best)
    -- The part that moves the elbow most, apart from the hand itself.
    for _, e in ipairs({ { "l_forearm", "l_hand", "r_forearm", "elbow30_l" }, { "r_forearm", "r_hand", "l_forearm", "elbow30_r" } }) do
        local found, top = nil, 0.06
        for part, m in pairs(run.scores) do
            local v = m[e[1]] or 0.0
            if v > top and part ~= best and part ~= run.proven[e[2]] and v > (m[e[3]] or 0.0) * 2.0
                and v > (m.chest or 0.0) * 1.5 then
                found, top = part, v
            end
        end
        parts[e[1]] = found
        if found then
            vise.storage.set(e[4], found)
        end
        note(e[1] .. (found and " is part " .. found or " not found"))
    end
    parts.chest = best
    vise.storage.set("chest_part39", best)
    note(best > 0 and string.format("chest is part %d", best) or "chest not found, the arm pulls on the hips instead")
end

-- Everything is measured: keep it, or say that it has to be done again.
function setup.finish(chest)
    local l, rr = run.proven.l_hand, run.proven.r_hand
    if not (l and rr) then
        end_finder(string.format("NOT PROVEN left=%s right=%s", tostring(l), tostring(rr)))
        return
    end
    setup.failed = (setup.failed or 0) + (chest and 0 or 1)
    if not chest and setup.failed < 2 then
        end_finder("NOT PROVEN chest")
        return
    end
    find_chest(chest or 0)
    parts.l_hand, parts.r_hand = l, rr
    vise.storage.set("proven_l_hand", l)
    vise.storage.set("proven_r_hand", rr)
    end_finder(string.format("HANDS PROVEN left=%d right=%d chest=%d", l, rr, chest or 0), true)
end

function setup.chest_step(dt)
    local age = clock - run.lift_started
    local moving, top = 0.0, 0.0
    run.was = run.was or {}
    for key, z0 in pairs(run.z0) do
        local _, _, z = bone(run.ped, run.bones[key])
        if not z then
            end_finder("FINDER FAIL lost track of your body")
            return
        end
        if not run.cut then
            run.rose[key] = math.max(run.rose[key] or 0.0, z - z0)
        end
        top = math.max(top, run.rose[key] or 0.0)
        moving = math.max(moving, math.abs(z - (run.was[key] or z)) / dt)
        run.was[key] = z
    end
    if not run.cut then
        if age < 0.55 and top < 0.22 then
            push(run.ped, run.chest_part, 0.0, 0.0, (200.0 + 900.0 * age) * dt)   -- slowly stronger, so light parts show first
            return
        end
        run.cut = clock
    end
    run.rest = moving < 0.25 and run.rest + dt or 0.0
    if top > 0.02 and run.rest < 0.25 and clock - run.cut < 2.5 then
        return                                       -- lying still again first
    end
    if top > 0.02 then
        local rose = run.rose
        local chest, lower = rose.chest or 0.0, rose.pelvis or 0.0
        for _, k in ipairs(setup.legs) do
            lower = math.max(lower, rose[k] or 0.0)
        end
        local limbs = math.max(rose.l_hand or 0.0, rose.r_hand or 0.0, rose.head or 0.0, rose.l_forearm or 0.0, rose.r_forearm or 0.0)
        local lead = chest - lower - math.max(0.0, limbs - chest * 1.3) * 0.7
        note(string.format("chest test, part %d: chest rose %.2f m, hips or legs %.2f, arms or head %.2f", run.chest_part, chest, lower, limbs))
        if chest > 0.06 and lower < chest * 0.6 and lead > (run.found and run.found.lead or 0.04) then
            run.found = { part = run.chest_part, lead = lead }
        end
    end
    if not setup.next_chest() then
        setup.finish(run.found and run.found.part)
    end
end

-- How far the setup is, from 0 to 100, for the screen.
function setup.progress()
    if not run or not run.finder then
        return 0
    elseif run.stage == "chest" then
        return 55 + math.floor(44 * run.chest_part / (LAST_PART + 1))
    elseif run.stage == "lift" then
        return #run.hands == 2 and 45 or 50
    end
    return math.floor(45 * run.part / (LAST_PART + 1))
end

local function start_lift()
    local key = run.hands[1]
    if not key then
        if not (run.proven.l_hand and run.proven.r_hand) or not run.bones.chest or not setup.next_chest() then
            setup.finish(nil)
        end
        return
    end
    if not run.list then
        run.list, run.try = candidates(key), 0
        local text = key .. ":"
        for i = 1, math.min(3, #run.list) do
            local c = run.list[i]
            text = text .. string.format("  part %d x%.1f (next %s)", c.part, c.ratio, c.rival)
        end
        details[#details + 1] = #run.list > 0 and text or key .. ": no part moves it"
        note(details[#details])
    end
    run.try = run.try + 1
    local c = run.list[run.try]
    if not c or run.try > 4 or c.ratio < 1.05 then
        table.remove(run.hands, 1)
        run.list = nil
        start_lift()
        return
    end
    local _, _, hz = bone(run.ped, run.bones[key])
    local _, _, pz = bone(run.ped, run.bones.pelvis)
    run.stage, run.lift_started, run.hz, run.pz, run.rise, run.body_rise = "lift", clock, hz or 0.0, pz or 0.0, 0.0, 0.0
    run.cut, run.rest, run.last_pz = false, 0.0, nil
    last_message = (key == "l_hand" and "WATCH YOUR LEFT HAND" or "WATCH YOUR RIGHT HAND") .. ", trying part " .. c.part
end

local function finder_step(dt)
    if clock - run.started < 1.5 or dt < 0.002 or dt > 0.1 then
        return                       -- let the body settle first
    end
    if run.stage == "chest" then
        setup.chest_step(dt)
        return
    end
    if run.stage == "lift" then
        local key, c = run.hands[1], run.list[run.try]
        local age = clock - run.lift_started
        local _, _, hz = bone(run.ped, run.bones[key])
        local _, _, pz = bone(run.ped, run.bones.pelvis)
        if not hz or not pz then
            end_finder("FINDER FAIL lost track of your body")
            return
        end
        run.rise = math.max(run.rise, hz - run.hz)
        run.body_rise = math.max(run.body_rise, pz - run.pz)
        if run.body_rise > 0.12 then
            run.cut = true                                     -- wrong part: never lift the body
        end
        if run.last_pz and math.abs(pz - run.last_pz) / dt < 0.3 then
            run.rest = run.rest + dt
        else
            run.rest = 0.0
        end
        run.last_pz = pz
        if age < LIFT_SECONDS and not run.cut then
            push(run.ped, c.part, 0.0, 0.0, 110.0 * dt)        -- about the weight of 11 kg
        elseif age > LIFT_SECONDS + 0.8 and (run.rest > 0.4 or age > 5.0) then   -- settled again
            local good = run.rise > LIFT_RISE and run.body_rise < run.rise * 0.5
            local text = string.format("%s part %d: hand rose %.2f m, hips %.2f m, %s",
                key, c.part, run.rise, run.body_rise, good and "PROVEN" or "no")
            details[#details + 1] = text
            note(text)
            if good then
                run.proven[key] = c.part
                table.remove(run.hands, 1)
                run.list = nil
            end
            start_lift()
        end
        return
    end

    -- One cycle per part: 1 = remember speeds, 2 = push, 3 to 5 = measure, then rest until 12.
    run.tick = run.tick + 1
    local now = {}
    for _, key in ipairs(WATCH) do
        if run.bones[key] then
            local x, y, z = bone(run.ped, run.bones[key])
            if not x then
                end_finder("FINDER FAIL lost track of your body")
                return
            end
            local last = run.last and run.last[key]
            now[key] = { z = z, v = last and (z - last.z) / dt or 0.0 }
        end
    end
    run.last = now
    if run.tick == 2 then
        run.before, run.moved = {}, {}
        for key, n in pairs(now) do
            run.before[key], run.moved[key] = n.v, 0.0
        end
        push(run.ped, run.part, 0.0, 0.0, NUDGE)
    elseif run.tick >= 3 and run.tick <= 5 then
        for key, n in pairs(now) do
            run.moved[key] = math.max(run.moved[key], n.v - run.before[key])
        end
    elseif run.tick >= 12 then
        local moving = 0.0                           -- everything has to lie still before the next push
        for _, n in pairs(now) do
            moving = math.max(moving, math.abs(n.v))
        end
        if moving > 0.25 and run.tick < 40 then
            return
        end
        local text = "part " .. run.part .. " moved"
        for _, key in ipairs(WATCH) do
            if run.moved[key] then
                text = text .. string.format(" %s=%.2f", key, run.moved[key])
            end
        end
        note(text)
        run.scores[run.part] = run.moved
        run.part, run.tick = run.part + 1, 0
        if run.part > LAST_PART then
            start_lift()
        end
    end
end

-- Full arm length: shoulder to elbow plus elbow to hand, measured while standing.
local function arm_length(ped, bones, side)
    local elbow = bones[side.label == "LEFT" and "l_forearm" or "r_forearm"]
    local sx, sy, sz = bone(ped, bones[side.shoulder])
    local hx, hy, hz = bone(ped, bones[side.hand])
    if elbow and sx and hx then
        local ex, ey, ez = bone(ped, elbow)
        if ex then
            local n = dist(sx, sy, sz, ex, ey, ez) + dist(ex, ey, ez, hx, hy, hz)
            if n > 0.35 and n < 0.85 then
                return n
            end
        end
    end
    return 0.55
end

local function clamp_length(x, y, z, limit)
    local n = math.sqrt(x * x + y * y + z * z)
    if n > limit then
        local k = limit / n
        return x * k, y * k, z * k, limit
    end
    return x, y, z, n
end

-- STAMINA: one pool for the body, drained by what each hand is really carrying.
local stamina = 100.0
local exhausted = false        -- after a total failure, wait until some strength is back
local rest_for = 0.0
local drain_now = 0.0
-- What each stick asks of its arm: x right, y up, from -1 to 1. now: how far that arm is pulled up.
local arms = {
    LEFT = { x = 0.0, y = 0.0, now = 0.0, best = 0.0, boost = 1.0 }, RIGHT = { x = 0.0, y = 0.0, now = 0.0, best = 0.0, boost = 1.0 },
    camera = false, rx = 1.0, ry = 0.0,       -- rx, ry: which way is right on the screen
}

local function tired_strength()
    if stamina > 25.0 then
        return 1.0
    end
    return 0.55 + 0.45 * math.max(0.0, stamina) / 25.0
end

local function use_stamina(dt)
    if ENDLESS.on then
        stamina, exhausted, drain_now, rest_for = 100.0, false, 0.0, 0.0
        return
    end
    local holding, rate = 0, 0.0
    for _, g in pairs(grips) do
        if g.state ~= "REACHING" then
            holding = holding + 1
        end
    end
    for _, g in pairs(grips) do
        if g.state ~= "REACHING" then
            local seconds = holding == 2 and TWO_HAND_SECONDS or ONE_HAND_SECONDS
            local share = BODY_WEIGHT / holding
            -- Carrying: 1 is hanging still. Lying on the ground with a hand up costs far less.
            local cost = math.max(0.15, math.min(1.6, ((g.load or 0.0) + (g.arm_load or 0.0)) / share))
            if arms[g.label].y > 0.0 then            -- climbing: the lift itself is paid for by pull_cost
                cost = math.min(cost, 1.0)
            end
            -- Jerks: the pull suddenly rising well above what it was carrying.
            cost = cost + math.max(0.0, math.min(0.7, (g.pull - (g.load or 0.0)) / BODY_WEIGHT))
            cost = cost + math.min(0.5, (g.object_speed or 0.0) * 0.02)       -- being dragged
            if g.stretched then
                cost = cost * 1.1
            end
            cost = cost + ARM.pull_cost * math.max(0.0, arms[g.label].y)
            rate = rate + 100.0 / seconds * cost / holding
        else
            rate = rate + 1.0                                                  -- reaching is cheap
        end
    end
    drain_now = rate
    stamina = math.max(0.0, stamina - rate * dt)
    rest_for = 0.0
end

local function recover_stamina(dt, down)
    if ENDLESS.on then
        stamina, exhausted = 100.0, false
    end
    drain_now = 0.0
    rest_for = rest_for + dt
    if rest_for > 0.8 then
        stamina = math.min(100.0, stamina + 100.0 / RECOVER_SECONDS * dt * (down and 0.4 or 1.0))
    end
    if exhausted and stamina > 25.0 and not held.LEFT and not held.RIGHT then
        exhausted = false
    end
end

local function block_getup(ped)
    call("PED::_BLOCK_PED_GETUP_FOR_TIME", "h,i32->", ped, 1200)
end

-- Last resort: cancels a ragdoll at once. It looks like a snap, so it is only a safety net.
local function force_up()
    if limp then
        call("PED::_UNBLOCK_PED_GETUP", "h->", limp.ped)
        call("PED::SET_PED_CAN_RAGDOLL", "h,b->", limp.ped, false)
        call("PED::SET_PED_CAN_RAGDOLL", "h,b->", limp.ped, true)
        limp = nil
    end
end

local function get_bones(ped)
    if known and known.ped == ped then
        return known.bones
    end
    if is_down(ped) then
        return nil, "stand up once first"
    end
    local bones, why = find_bones(ped)
    if bones then
        known = { ped = ped, bones = bones, arm = {} }
        for _, side in ipairs(SIDES) do
            known.arm[side.label] = arm_length(ped, bones, side)
        end
    end
    return bones, why
end

-- Blocks only collision and fall damage (bit 0x08), and puts back whatever was set before.
local shield = nil

local function shield_on(ped)
    if not DRAG_PROOF or shield then
        return
    end
    local ok, before = call("ENTITY::GET_ENTITY_PROOFS", "h->u32", ped)
    if ok and type(before) == "number" then
        before = before % 256
        local has = math.floor(before / 8) % 2 == 1
        if call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", ped, has and before or before + 8, false) then
            shield = { ped = ped, before = before }
        end
    end
end

local function shield_off()
    if shield then
        call("ENTITY::SET_ENTITY_PROOFS", "h,u32,b->", shield.ped, shield.before, false)
        shield = nil
    end
end

-- Stays on while a hand holds an object. After letting go it lasts while you tumble along the
-- road, but ends at once when you are really falling, so long drops still kill.
local function update_shield(ped, dt)
    local object = false
    for _, g in pairs(grips) do
        object = object or (not g.is_world and (g.fell or g.state ~= "REACHING"))
    end
    if object then
        shield_on(ped)
        if shield then
            shield.free, shield.z = nil, nil
        end
    elseif shield then
        local z = nil
        if known then
            local _, _, bz = bone(ped, known.bones.pelvis)
            z = bz
        end
        shield.free = shield.free or clock
        local fall = z and shield.z and dt > 0.002 and (shield.z - z) / dt or 0.0
        shield.z = z
        if fall > 6.0 or clock - shield.free > 3.0 or not is_down(ped) then
            shield_off()
        end
    end
end

-- MUTE. While a hand holds on he does not groan or scream. His voice is back the moment he lets go.
-- Mission dialogue that is already playing is left alone.
local muted = nil

local function unmute()
    if muted then
        local m = muted
        muted = nil
        call("AUDIO::STOP_PED_SPEAKING", "h,b->", m.ped, false)
        call("AUDIO::DISABLE_PED_PAIN_AUDIO", "h,b->", m.ped, false)
    end
end

local function update_mute(ped)
    if not (MOD.on and MUTE.on and (grips.LEFT or grips.RIGHT)) or muted and muted.ped ~= ped then
        unmute()
        return
    end
    if not muted then
        muted = { ped = ped, next = 0.0 }
    end
    if clock >= muted.next then
        muted.next = clock + 0.2
        call("AUDIO::DISABLE_PED_PAIN_AUDIO", "h,b->", ped, true)
        call("AUDIO::STOP_PED_SPEAKING", "h,b->", ped, true)
        local ok, talking = call("AUDIO::IS_ANY_SPEECH_PLAYING", "h->b", ped)
        local ok2, scripted = call("AUDIO::IS_SCRIPTED_SPEECH_PLAYING", "h->b", ped)
        if ok and talking and ok2 and not scripted then      -- cut a groan that slipped through
            call("AUDIO::STOP_CURRENT_PLAYING_SPEECH", "h,i32->", ped, 0)
        end
    end
end

-- Nearest surface for ONE hand. Standing: in front of you and to that side. Falling or
-- hanging: any direction, because the body may be facing anywhere.
local body_z, body_fall = nil, 0.0
local function find_surface(ped, bones, side, down)
    local hx, hy, hz = bone(ped, bones[side.hand])
    local sx, sy, sz = bone(ped, bones[side.shoulder])
    local ox, oy, oz = to_world(ped, 0.0, 0.0, 0.0)
    if not hx or not sx or not ox then
        return nil, "lost your hand"
    end
    local best, nearest = nil, nil
    local other = grips[side.label == "LEFT" and "RIGHT" or "LEFT"]
    local longest = (known and known.arm[side.label] or 0.55) + ((down or other and other.state == "GRIPPING") and 0.12 or 0.35)
    local high = down and 0.1 or PREFER_HIGH
    local aim_x, aim_y, aim_z = nil, nil, nil
    if down and other and other.state == "GRIPPING" then
        aim_x, aim_y, aim_z = arms.aim(side.label)
    end
    local farthest = aim_x and 0.32 or MAX_GRAB_GAP    -- pointing: the stick moves the hand there first, then it grabs
    local function try(dx, dy, dz, only_object)
        local h = probe(ped, sx, sy, sz, sx + dx, sy + dy, sz + dz)
        if h and only_object and not vise.native.handle_valid(h.entity) then
            return
        end
        if h and dist(h.x, h.y, h.z, sx, sy, sz) > longest then
            -- Farther than this arm can stretch. Seen in the clips: the free hand kept
            -- choosing spots it could never touch while the other hand was hanging.
            local gap = dist(h.x, h.y, h.z, hx, hy, hz)
            nearest = math.min(nearest or gap, gap)
        elseif h then
            h.gap = dist(h.x, h.y, h.z, hx, hy, hz)
            h.score = h.gap - high * math.max(-0.3, math.min(0.45, h.z - hz))
            if aim_x then                            -- the stick decides: only that way, the farther the better
                local n = math.max(0.05, dist(h.x, h.y, h.z, sx, sy, sz))
                local far = (h.x - sx) * aim_x + (h.y - sy) * aim_y + (h.z - sz) * aim_z
                local beside = h.gap < 0.30              -- right next to the hand always counts
                if far / n < 0.5 and not beside then
                    return
                end
                h.score = h.gap - far * 0.3
            end
            if h.gap <= farthest and (not best or h.score < best.score) then
                best = h
            elseif not nearest or h.gap < nearest then
                nearest = h.gap
            end
        end
    end
    if down and other and other.state == "GRIPPING" and other.nx then   -- the surface the hand itself is next to
        local n = math.max(0.05, math.sqrt(other.nx * other.nx + other.ny * other.ny + other.nz * other.nz))
        local nx, ny, nz = other.nx / n, other.ny / n, other.nz / n
        local h = probe(ped, hx + nx * 0.10, hy + ny * 0.10, hz + nz * 0.10, hx - nx * 0.32, hy - ny * 0.32, hz - nz * 0.32)
        if h and dist(h.x, h.y, h.z, sx, sy, sz) <= longest then
            h.gap = dist(h.x, h.y, h.z, hx, hy, hz)
            h.score = h.gap - 0.2
            best = h
        end
    end
    if aim_x then                                    -- extra looks along the wall in that direction
        for k = 0, 7 do
            local x, y, z = aim_x - other.nx * k * 0.17, aim_y - other.ny * k * 0.17, aim_z - other.nz * k * 0.17
            local n = math.sqrt(x * x + y * y + z * z)
            if n > 0.1 then
                try(x / n * REACH, y / n * REACH, z / n * REACH)
            end
        end
    end
    local first, last = -20, 120
    if down then
        first, last = 0, 330
    end
    for yaw = first, last, down and 30 or 20 do
        for pitch = -75, 45, down and 30 or 20 do
            local a, p = math.rad(yaw), math.rad(pitch)
            local x, y, z = math.sin(a) * math.cos(p) * REACH, math.cos(a) * math.cos(p) * REACH, math.sin(p) * REACH
            if down then
                -- Straight down only counts for objects, such as the plane you lie on.
                -- Otherwise you would just hold the ground.
                try(x, y, z, pitch < -60)
            else
                local tx, ty, tz = to_world(ped, side.sign * x, y, z)
                if tx then
                    try(tx - ox, ty - oy, tz - oz)
                end
            end
        end
    end
    if not best then
        return nil, nearest and string.format("nearest surface is %.2f m away", nearest) or "nothing in reach"
    end
    return best
end

local un_nail_hook = nil
local function release(label, reason)
    local g = grips[label]
    if g then
        grips[label] = nil
        if un_nail_hook then
            un_nail_hook(label)
        end
        log(string.format("%s let go: %s. held %.1f s, closest %.2f m, top pull %.0f N", label, reason,
            clock - g.started, g.closest or -1.0, g.top_pull))
        if not grips.LEFT and not grips.RIGHT then
            protect_until = clock + 4.0
        end
    end
end

-- Turns a probe hit into a grip spot that travels with the object.
local function spot_from(hit, hx, hy, hz)
    local x, y, z = hit.x, hit.y, hit.z
    if hx then                              -- a real contact: the spot is where the hand is right now
        if not vise.native.handle_valid(hit.entity) then
            return { is_world = true, entity = hit.entity, lx = hx, ly = hy, lz = hz }
        end
        local ok, lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", hit.entity, hx, hy, hz)
        local _, mx, my, mz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", hit.entity,
            hx + hit.nx, hy + hit.ny, hz + hit.nz)
        return ok and { is_world = false, entity = hit.entity, lx = lx, ly = ly, lz = lz, mx = mx, my = my, mz = mz } or nil
    end
    local n = math.sqrt(hit.nx * hit.nx + hit.ny * hit.ny + hit.nz * hit.nz)
    if n > 0.5 then
        x, y, z = x + hit.nx / n * HAND_THICKNESS, y + hit.ny / n * HAND_THICKNESS, z + hit.nz / n * HAND_THICKNESS
    end
    if not vise.native.handle_valid(hit.entity) then
        return { is_world = true, entity = hit.entity, lx = x, ly = y, lz = z }
    end
    local ok, lx, ly, lz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", hit.entity, x, y, z)
    if ok then
        local _, mx, my, mz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", hit.entity,
            x + hit.nx, y + hit.ny, z + hit.nz)
        return { is_world = false, entity = hit.entity, lx = lx, ly = ly, lz = lz, mx = mx, my = my, mz = mz }
    end
    return nil
end

local function try_grab(ped, side, carry)
    local bones, why = get_bones(ped)
    if not bones then
        why_not[side.label] = why
        return
    end
    local down = is_down(ped)
    local hit
    hit, why = find_surface(ped, bones, side, down)
    if not hit then
        why_not[side.label] = why
        return
    end
    local spot = spot_from(hit)
    if not spot then
        why_not[side.label] = "could not use that surface"
        return
    end
    local is_world = spot.is_world
    grips[side.label] = {
        label = side.label,
        entity = spot.entity, is_world = spot.is_world, lx = spot.lx, ly = spot.ly, lz = spot.lz,
        mx = spot.mx, my = spot.my, mz = spot.mz, fell = down,
        nx = hit.nx, ny = hit.ny, nz = hit.nz, jam = 0.0,
        hand = bones[side.hand], shoulder = bones[side.shoulder], part = parts[side.hand],
        arm = known.arm[side.label], started = clock, state = "REACHING", boost = 1.0, stall = 0.0,
        bx = 0.0, by = 0.0, bz = 0.0, top_pull = 0.0, pull = 0.0, gap = hit.gap, torn = 0.0,
    }
    if carry then      -- choosing a new spot mid-catch: keep the pull that was already built up
        local g = grips[side.label]
        g.bx, g.by, g.bz, g.boost, g.started = carry.bx, carry.by, carry.bz, carry.boost, carry.started
        g.falling, g.top_pull, g.load = carry.falling, carry.top_pull, carry.load
    end
    why_not[side.label] = ""
    if INVINCIBLE then
        protect(ped)
    end
    note(string.format("%s grabs %s, start gap %.2f m, %s", side.label, is_world and "map" or "object",
        hit.gap, down and "while falling" or "standing"))
end

-- THE NAIL. The game can tie one part of a body to a point on something else with a physics joint.
-- The data for it is laid out like the game's own scripts do it. What its last two numbers do is not
-- documented, so a few settings are tried, and one only counts once the hand really stayed in
-- place with the body hanging from it. Nothing is ever read from or written to the game's memory.
local NAIL_TRIES = {           -- two unknown numbers, part of the anchor, is the anchor solid
    { 0.0, 0.0, -1, true }, { 0.0, 0.0, 0, true }, { -1.0, -1.0, -1, true }, { 0.0, 0.0, -1, false },
    { 0.0, 0.0, 0, false }, { -1.0, -1.0, 0, true }, { 1.0, 1.0, -1, true }, { 1.0, 1.0, 0, true },
    { 0.0, 1.0, -1, true }, { 1.0, 0.0, -1, true },
}
local ANCHOR_MODELS = { "prop_am_orn_clown_01b", "prop_am_camera_action_01a" }
local nails = {}               -- nails.LEFT / nails.RIGHT = { id, ... } while a joint exists
local anchors = {}             -- one hidden, frozen object per hand, for walls and other map parts
local nail = { on = NAILS, good = nil, next = 1, failed = {}, swap = nil, swap_failed = 0 }

-- The joint checks the size of its data in a small description of the type. This makes one, and
-- makes sure through a checked read that its address is right.
local function nail_type()
    if nail.type_at or not nail.on then
        return nail.type_at
    end
    local b = buffer.create(256)
    buffer.writeu32(b, 0x70, 0x40)
    buffer.writeu32(b, 0xF0, 0x4C49414E)
    buffer.writeu32(b, 0xF4, 0x33327667)
    local ok, at = pcall(function()
        return tonumber(string.match(tostring(b), "0x(%x+)") or "", 16)
    end)
    if ok and at and at > 0 and vise.memory then
        for offset = 0, 32, 8 do
            local fine, seen = pcall(vise.memory.read, at + offset, 256)
            if fine and seen and buffer.readu32(seen, 0xF0) == 0x4C49414E and buffer.readu32(seen, 0xF4) == 0x33327667
                and buffer.readu32(seen, 0x70) == 0x40 then
                nail.keep, nail.type_at = b, at + offset          -- keep: it must not be thrown away
                return nail.type_at
            end
        end
    end
    nail.on = false
    log("joints: the data could not be prepared, holding by force instead")
    return nil
end

local function un_nail(label)
    local n = nails[label]
    if n then
        nails[label] = nil
        call("PHYSICS::_REMOVE_CONSTRAINT", "i32->", n.id)
    end
end

un_nail_hook = un_nail

-- Two hidden objects, made once, far below you until they are needed.
local function anchor_tick(ped, dt)
    if not nail.on or not nail_type() then
        return
    end
    for i, side in ipairs(SIDES) do
        local a = anchors[side.label]
        if not a then
            a = { phase = "load", since = clock, model = 1 }
            anchors[side.label] = a
        end
        if a.phase == "load" then
            local hash = vise.mm3_64(ANCHOR_MODELS[a.model])
            local ok, there = call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash)
            if ok and there then
                local x, y, z = to_world(ped, 0.0, 0.0, 0.0)
                if x then
                    local made, id = call("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", hash, x, y, z - 8.0 - 2.0 * i, false)
                    a.id, a.phase, a.since = id, made and id and id ~= 0 and "wait" or "off", clock
                end
            elseif clock - a.since > 12.0 then
                a.model, a.since = a.model + 1, clock
                a.phase = ANCHOR_MODELS[a.model] and "load" or "off"
            elseif clock >= (a.ask or 0.0) then
                a.ask = clock + 0.5
                call("STREAMING::REQUEST_MODEL", "u64,i32->", hash, 0)
            end
        elseif a.phase == "wait" then
            local ok, how, h = call("VISE::_CREATE_RESULT", "u32->i32,h", a.id)
            if ok and how == 2 and vise.native.handle_valid(h) then
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", h, ped, false)
                call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
                call("VISE::_CREATE_RELEASE", "u32->", a.id)
                a.h, a.phase = h, "ready"
                note(side.label .. " anchor ready")
            elseif not ok or how == 3 or clock - a.since > 10.0 then
                a.phase = "off"
                log("joints: no anchor object for the " .. side.label .. " hand, walls are held by force")
            end
        elseif a.phase == "ready" and clock >= (a.check or 0.0) then
            a.check = clock + 1.0
            local ok, there = call("ENTITY::DOES_ENTITY_EXIST", "h->b", a.h)
            if ok and not there and not nails[side.label] then
                anchors[side.label] = nil
            end
        end
    end
end

-- Which setting to use now: the proven one, or the next one that has not failed yet.
local function nail_setting()
    if nail.good then
        return nail.good
    end
    while NAIL_TRIES[nail.next] and nail.failed[nail.next] do
        nail.next = nail.next + 1
    end
    if not NAIL_TRIES[nail.next] then
        nail.on = false
        log("joints: none of the settings held, holding by force instead")
        return nil
    end
    return nail.next
end

local function drive_nail(ped, label, g)
    if not nail.on or nails[label] or (g.nail_tries or 0) >= #NAIL_TRIES or clock < (g.nail_wait or 0.0) then
        return false
    end
    local type_at, a = nail_type(), anchors[label]
    if not type_at or (g.is_world and not (a and a.phase == "ready")) then
        return false
    end
    if not g.is_world and nail.swap_failed >= 2 then
        return false
    end
    local other, ox, oy, oz = g.entity, g.lx, g.ly, g.lz
    if g.is_world then
        other, ox, oy, oz = a.h, 0.0, 0.0, 0.0
        local k = nail_setting()
        if not k then
            return false
        end
        local solid = NAIL_TRIES[k][4]
        if a.solid ~= solid then
            a.solid, a.spot = solid, nil
            call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", a.h, solid, solid, false)
            call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", a.h, ped, false)
        end
        -- Move it there, and only go on once the game says it has arrived and a frame has passed.
        if a.spot ~= g then
            a.spot, a.arrived = g, 0
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", a.h, g.lx, g.ly, g.lz, false, false, true, -1.0)
            return false
        end
        local x, y, z = to_world(a.h, 0.0, 0.0, 0.0)
        a.arrived = x and dist(x, y, z, g.lx, g.ly, g.lz) < 0.03 and a.arrived + 1 or 0
        if a.arrived < 2 then
            g.anchor_wait = (g.anchor_wait or 0) + 1
            if g.anchor_wait == 40 then
                note(string.format("%s anchor did not arrive, it is %.2f m away", label, x and dist(x, y, z, g.lx, g.ly, g.lz) or -1.0))
            end
            return false
        end
    end
    for _ = 1, #NAIL_TRIES do
        local k = nail_setting()
        if not k then
            return false
        end
        local v = NAIL_TRIES[k]
        local d = buffer.create(0x80)
        buffer.writeu32(d, 0x00, type_at % 4294967296)
        buffer.writeu32(d, 0x04, math.floor(type_at / 4294967296))
        buffer.writestring(d, 0x08, other, 16)
        local at = (not g.is_world and nail.swap) and 0x18 or 0x28
        buffer.writef32(d, at, ox)
        buffer.writef32(d, at + 4, oy)
        buffer.writef32(d, at + 8, oz)
        buffer.writei32(d, 0x38, g.hand)
        buffer.writei32(d, 0x3C, v[3])
        buffer.writef32(d, 0x40, v[1])
        buffer.writef32(d, 0x44, v[2])
        buffer.writeu32(d, 0x70, 0x40)
        if not nail.good and nail.marked ~= k then
            -- If the game stops during the first try, this one is never used again. The note is
            -- written to disk in the background, so the try itself waits a moment.
            nail.marked, nail.marked_at = k, clock
            pcall(vise.storage.set, "nail25_trying", k)
        end
        if not nail.good and clock - nail.marked_at < 0.3 then
            return false
        end
        g.nail_tries = (g.nail_tries or 0) + 1
        local ok, id = call("PHYSICS::_CONSTRAIN_ENTITY_TO_ENTITY", "h,sbuf->i32", ped, d)
        if ok and type(id) == "number" and id ~= 0 then
            nail.used = true
            nails[label] = { id = id, k = k, since = clock, carried = 0.0, first = g.gap or 0.0, world = g.is_world, ox = ox, oy = oy, oz = oz }
            note(string.format("%s nailed with setting %d", label, k))
            return true
        end
        if nail.good or not g.is_world then
            note(label .. " joint refused, holding by force")
            g.nail_tries = #NAIL_TRIES
            return false
        end
        note(string.format("joint setting %d refused", k))
        nail.failed[k] = true
        if g.is_world then
            return false                          -- the next one may need the anchor changed first
        end
    end
    return false
end

-- A joint that let the hand move is worth nothing: take it out and, while testing, try the next.
local function nail_failed(label, g, gap)
    local n = nails[label]
    un_nail(label)
    note(string.format("%s joint setting %d let the hand move %.2f m, %.2f s after it was made", label, n.k, gap, clock - n.since))
    g.nail_wait = clock + 0.15
    if not n.world and nail.good then
        if clock - n.since < 0.6 then
            nail.swap, nail.swap_failed = not nail.swap, nail.swap_failed + 1
        end
    elseif not nail.good then
        nail.failed[n.k] = true
    end
end

local function nail_worked(label, n)
    n.proven = true
    if not n.world then
        nail.swap_failed = 0
    end
    if nail.good ~= n.k then
        nail.good = n.k
        pcall(vise.storage.set, "nail25_good", n.k)
        log(string.format("joints: setting %d holds. Hands are now really fixed", n.k))
    end
    pcall(vise.storage.set, "nail25_trying", 0)
end

local function nail_load()
    local good, trying = vise.storage.get("nail25_good"), vise.storage.get("nail25_trying")
    if type(trying) == "number" and NAIL_TRIES[trying] then
        nail.failed[trying] = true
        note(string.format("the game stopped during joint setting %d, not using it again", trying))
        pcall(vise.storage.set, "nail25_trying", 0)
    end
    if type(good) == "number" and NAIL_TRIES[good] and not nail.failed[good] then
        nail.good = good
    end
    if not nail.good then           -- trying out unproven joints is what cost grips; the arm does it now
        nail.on = false
        note("no proven joint, holding with the arm")
    end
end

-- The hand is stuck against something on its way to the spot, such as the lip of a roof.
-- Hold what it is really touching instead of a spot it cannot get to.
local function reseat(ped, label, g, hx, hy, hz, ax, ay, az, gap)
    local k = 0.28 / math.max(gap, 0.01)
    local hit = probe(ped, hx, hy, hz, hx + (ax - hx) * k, hy + (ay - hy) * k, hz + (az - hz) * k)
    if not hit then
        hit = probe(ped, hx, hy, hz, hx - g.nx * 0.28, hy - g.ny * 0.28, hz - g.nz * 0.28)
    end
    if not hit then
        hit = probe(ped, hx, hy, hz, hx, hy, hz + 0.28)      -- pressed up under a lip
    end
    local spot = hit and dist(hit.x, hit.y, hit.z, hx, hy, hz) <= TOUCH + 0.03 and spot_from(hit, hx, hy, hz)
    if not spot then
        return false
    end
    g.entity, g.is_world, g.lx, g.ly, g.lz = spot.entity, spot.is_world, spot.lx, spot.ly, spot.lz
    g.mx, g.my, g.mz = spot.mx, spot.my, spot.mz
    g.nx, g.ny, g.nz = hit.nx, hit.ny, hit.nz
    g.px, g.vx, g.qx, g.lax, g.jam, g.state, g.torn = nil, nil, nil, nil, 0.0, "GRIPPING", 0.0
    g.reseats = (g.reseats or 0) + 1
    note(string.format("%s was jammed %.2f m short, now holds what it touches", label, gap))
    return true
end

local function anchor(g)
    if g.is_world then
        return g.lx, g.ly, g.lz
    end
    return to_world(g.entity, g.lx, g.ly, g.lz)
end

-- The moment the hand is next to ANY surface it grips right where it is, instead of being
-- drawn on toward the spot it was aiming for.
local function touch(ped, g, hx, hy, hz)
    if dist(g.nx, g.ny, g.nz, 0.0, 0.0, 0.0) < 0.5 then
        return false                        -- surface direction unknown
    end
    local hit = probe(ped, hx + g.nx * 0.10, hy + g.ny * 0.10, hz + g.nz * 0.10,
        hx - g.nx * 0.22, hy - g.ny * 0.22, hz - g.nz * 0.22)
    local away = hit and dist(hit.x, hit.y, hit.z, hx, hy, hz)
    if not hit or away > TOUCH then               -- thin bars are easily missed: look straight at the spot too
        local ax, ay, az = anchor(g)
        local gap = ax and dist(ax, ay, az, hx, hy, hz) or 9.0
        if gap < TOUCH then
            local k = 0.14 / math.max(gap, 0.02)
            local dx, dy, dz = (ax - hx) * k, (ay - hy) * k, (az - hz) * k
            hit = probe(ped, hx - dx * 0.5, hy - dy * 0.5, hz - dz * 0.5, ax + dx, ay + dy, az + dz)
            away = hit and dist(hit.x, hit.y, hit.z, hx, hy, hz)
        end
    end
    if not hit or away > TOUCH then
        return false
    end
    local spot = spot_from(hit, hx, hy, hz)
    if not spot then
        return false
    end
    g.entity, g.is_world, g.lx, g.ly, g.lz = spot.entity, spot.is_world, spot.lx, spot.ly, spot.lz
    g.mx, g.my, g.mz, g.nx, g.ny, g.nz = spot.mx, spot.my, spot.mz, hit.nx, hit.ny, hit.nz
    return true
end

-- Is there something under him that could be holding him up?
local ground_at, ground_is = -1.0, false
local function over_ground(ped)
    if clock - ground_at > 0.1 then
        ground_at, ground_is = clock, false
        local x, y, z = bone(ped, known.bones.pelvis)
        for _, d in ipairs(x and { { 0.0, 0.0 }, { 0.25, 0.0 }, { -0.25, 0.0 }, { 0.0, 0.25 }, { 0.0, -0.25 } } or {}) do
            ground_is = ground_is or probe(ped, x + d[1], y + d[2], z, x + d[1], y + d[2], z - 1.15) ~= nil
        end
    end
    return ground_is
end

-- A person has two bodies in the game's physics, one for standing and one for being limp, and each has
-- its own gravity switch. Noclip used while he is limp leaves the limp one switched off, and from then
-- on every ragdoll floats. So whenever he is limp because of this mod, gravity is switched on again.
local gravity_at = -1.0
local function gravity_on(ped)
    if clock >= gravity_at then
        gravity_at = clock + 0.25
        call("ENTITY::SET_ENTITY_HAS_GRAVITY", "h,b->", ped, true)
        call("PED::SET_PED_GRAVITY", "h,b->", ped, true)
    end
end

-- WATCHDOG. In the air with no hand holding, he has to fall like everything else. If he does not,
-- and joints have been used, they are switched off until the script is loaded again. Judged early in
-- a fall, because the air slows a fast one.
local weight = { time = 0.0, last = nil }
local function weigh(ped, dt)
    local holding = false
    for _, g in pairs(grips) do
        holding = holding or g.state ~= "REACHING"
    end
    if holding or not is_down(ped) or not known or dt < 0.002 or dt > 0.1 or over_ground(ped) or not weight.start and math.abs(body_fall) > 2.0 then
        weight.time, weight.start = 0.0, nil
        return
    end
    weight.start = weight.start or body_fall
    weight.time = weight.time + dt
    if weight.time >= 0.35 then
        local pull = (body_fall - weight.start) / weight.time
        weight.strikes = pull < 3.5 and (weight.strikes or 0) + 1 or 0
        if pull < 3.5 then
            note(string.format("falls too slowly with no hand holding: %.1f instead of 9.8 m/s2%s", pull,
                nail.used and nail.on and weight.strikes >= 2 and ", joints switched off" or ""))
            if nail.used and nail.on and weight.strikes >= 2 then
                nail.on = false
            end
        end
        weight.time, weight.start = 0.0, nil
    end
end

-- Reads both sticks and moves each arm's pull along. Only while a hand really holds.
function arms.read(ped, dt)
    local l, rr = grips.LEFT, grips.RIGHT
    local on = l and l.state == "GRIPPING" or rr and rr.state == "GRIPPING"
        or arms.active and (l or rr)            -- a short slip does not take the controls away
    -- Switched off or on while hanging, it counts from the next grab on, so nobody drops by surprise.
    if not on or not CLIMB.on and not arms.active or menu.open then
        for _, side in ipairs(SIDES) do
            local a = arms[side.label]
            a.x, a.y, a.now, a.from = 0.0, 0.0, 0.0, nil
        end
        arms.active = arms.active and on and menu.open         -- the menu only pauses the arms
        return
    end
    if not arms.active then
        arms.active, arms.camera = true, false
    end
    local input = vise.input
    if input.pad_just_pressed("R3") and LEFT_PAD.value ~= "R3" and RIGHT_PAD.value ~= "R3" and HOLD_PAD.value ~= "R3" then
        arms.camera = not arms.camera
    end
    local function axis(stick, more, less, off)
        if input.is_down(more) ~= input.is_down(less) then
            return input.is_down(more) and 1.0 or -1.0
        end
        local v = off and 0.0 or input.pad_axis(stick)
        return math.abs(v) > 0.25 and math.max(-1.0, math.min(1.0, (v - (v > 0.0 and 0.25 or -0.25)) / 0.65)) or 0.0
    end
    arms.LEFT.x, arms.LEFT.y = axis("LX", "D", "A"), axis("LY", "W", "S")
    arms.RIGHT.x = axis("RX", "RIGHT", "LEFT", arms.camera)
    arms.RIGHT.y = axis("RY", "UP", "DOWN", arms.camera)

    -- Right on the screen: square to the line from the camera to him.
    local px, py, pz = bone(ped, known.bones.pelvis)
    local ok, cx, cy = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    if px and ok and type(cx) == "number" then
        local fx, fy = px - cx, py - cy
        local n = math.sqrt(fx * fx + fy * fy)
        if n > 0.3 then
            arms.rx, arms.ry = fy / n, -fx / n
        end
    end
    for _, side in ipairs(SIDES) do
        local a, g = arms[side.label], grips[side.label]
        local want = g and g.state == "GRIPPING" and math.max(0.0, a.y) or 0.0
        if a.now < want then
            a.now = math.min(want, a.now + dt / ARM.pull_seconds)
        else
            a.now = math.max(want, a.now - dt / ARM.lower_seconds)
        end
        if want > 0.0 and pz then                    -- for the log: how far did it really lift him?
            a.from = a.from or pz
            a.best = math.max(a.best, pz - a.from)
        elseif a.from then
            note(string.format("%s arm lifted him %.2f m", side.label, a.best))
            a.from, a.best = nil, 0.0
        end
    end
end

-- The direction a stick points, on the wall in front of him. nil while it is let go.
function arms.aim(label)
    local a, other = arms[label], grips[label == "LEFT" and "RIGHT" or "LEFT"]
    if a.x * a.x + a.y * a.y < 0.06 then
        return nil
    end
    local x, y, z = arms.rx * a.x, arms.ry * a.x, a.y
    if other and other.nx then                       -- and a little toward the wall
        local press = held[label] and 0.6 or 0.35
        x, y = x - other.nx * press, y - other.ny * press
    end
    local n = math.sqrt(x * x + y * y + z * z)
    if n < 0.1 then
        return nil
    end
    return x / n, y / n, z / n
end

-- One smooth pull of a body part toward a point, never stronger than most. Returns what it pushed.
function arms.drive(ped, a, key, part, x, y, z, tx, ty, tz, most, dt)
    local last = a[key]
    a[key] = { x, y, z }
    if not last or not part then
        return 0.0, 0.0, 0.0
    end
    local wx, wy, wz = clamp_length((tx - x) * 12.0, (ty - y) * 12.0, (tz - z) * 12.0, 4.5)
    local k = 1.2 * a.boost
    local fx, fy, fz = clamp_length((wx - (x - last[1]) / dt) * k, (wy - (y - last[2]) / dt) * k,
        (wz - (z - last[3]) / dt) * k + 22.0 * dt, most * dt)
    if fx ~= fx or fy ~= fy or fz ~= fz then
        return 0.0, 0.0, 0.0
    end
    push(ped, part, fx, fy, fz)
    return fx, fy, fz
end

-- A free hand goes where its stick points. It swings there around the shoulder with a straight arm, out
-- to its own side and off the wall, instead of being dragged in a line through its own folded elbow.
-- If it gets stuck it pushes harder. His chest gets the push back, so this can never lift him.
function arms.steer(ped, side, dt)
    local a = arms[side.label]
    local ux, uy, uz = arms.aim(side.label)
    local other = grips[side.label == "LEFT" and "RIGHT" or "LEFT"]
    a.free = other ~= nil and other.state == "GRIPPING" and not grips[side.label]
    if not ux or not a.free or dt < 0.002 or dt > 0.1 then
        a.hand, a.elbow, a.boost, a.off, a.room, a.caught = nil, nil, 1.0, nil, nil, nil
        return
    end
    local hx, hy, hz = bone(ped, known.bones[side.hand])
    local sx, sy, sz = bone(ped, known.bones[side.shoulder])
    if not hx or not sx then
        a.hand, a.elbow = nil, nil
        return
    end
    local cx, cy, cz = hx - sx, hy - sy, hz - sz
    local n = math.max(0.02, math.sqrt(cx * cx + cy * cy + cz * cz))
    cx, cy, cz = cx / n, cy / n, cz / n
    local dot = cx * ux + cy * uy + cz * uz
    local gx, gy, gz = ux, uy, uz
    local ox, oy = arms.outward(ped, other)
    -- Room for the arm: hold the chest off the wall while reaching, or the arm has nowhere to go in front.
    local ax, ay = anchor(other)
    if ax then
        local room = (sx - ax) * ox + (sy - ay) * oy
        local speed = a.room and (room - a.room) / dt or 0.0
        a.room = room
        if room < 0.33 then
            local f = math.max(0.0, math.min(320.0, (0.33 - room) * 1600.0 - speed * 220.0)) * dt
            push(ped, parts.chest or BODY_PART, ox * f, oy * f, 0.0)
        end
    end
    if dot < 0.75 then                                 -- far to go: aim a step ahead along the arc
        local vx, vy, vz = ux - cx * dot, uy - cy * dot, uz - cz * dot
        local out = (dot < -0.2 and 0.7 or 0.1) * (held[side.label] and 0.4 or 1.0)
        -- Up through the front, like a person. If the hand gets caught on the wall there: around the side.
        a.caught = (a.boost > 1.25 or a.caught and dot < 0.6) and true or nil
        local sideways, front = a.caught and 1.0 or 0.5, a.caught and -0.3 or 0.3
        if a.caught then
            out = math.max(out, 0.5)
        end
        vx, vy = vx + arms.rx * side.sign * out * sideways - ox * out * front,
            vy + arms.ry * side.sign * out * sideways - oy * out * front
        local d = vx * cx + vy * cy + vz * cz
        vx, vy, vz = vx - cx * d, vy - cy * d, vz - cz * d
        local m = math.max(0.05, math.sqrt(vx * vx + vy * vy + vz * vz))
        gx, gy, gz = cx * 0.64 + vx / m * 0.77, cy * 0.64 + vy / m * 0.77, cz * 0.64 + vz / m * 0.77
    end
    local arm = (known.arm[side.label] or 0.55) * 1.08          -- a little too far on purpose: that straightens the elbow
    a.off = dist(hx, hy, hz, sx + ux * arm, sy + uy * arm, sz + uz * arm)
    local moved = a.hand and dist(hx, hy, hz, a.hand[1], a.hand[2], a.hand[3]) / dt or 1.0
    a.boost = a.off > 0.15 and moved < 0.4 and math.min(3.0, a.boost * (1.0 + 4.0 * dt)) or math.max(1.0, a.boost * (1.0 - 3.0 * dt))
    local most = REACH_FORCE * (0.9 + 0.45 * a.boost)
    local fx, fy, fz = arms.drive(ped, a, "hand", parts[side.hand], hx, hy, hz,
        sx + gx * arm, sy + gy * arm, sz + gz * arm, most, dt)
    local key = side.label == "LEFT" and "l_forearm" or "r_forearm"
    if parts[key] and known.bones[key] then
        local ex, ey, ez = bone(ped, known.bones[key])
        if ex then
            local qx, qy, qz = arms.drive(ped, a, "elbow", parts[key], ex, ey, ez,
                sx + gx * arm * 0.54, sy + gy * arm * 0.54, sz + gz * arm * 0.54, most, dt)
            fx, fy, fz = fx + qx, fy + qy, fz + qz
        end
    end
    push(ped, parts.chest or BODY_PART, -fx, -fy, -fz)
end

-- CLIMBING OVER. Which way is out from the wall, seen from a hand that holds.
function arms.outward(ped, g)
    local nx, ny = g.nx or 0.0, g.ny or 0.0
    local n = math.sqrt(nx * nx + ny * ny)
    if n < 0.5 then                                  -- the hand is on top of the ledge already
        local ax, ay = anchor(g)
        local px, py = bone(ped, known.bones.pelvis)
        if ax and px then
            nx, ny = px - ax, py - ay
            n = math.sqrt(nx * nx + ny * ny)
        end
        if n < 0.12 then
            nx, ny, n = arms.ry, -arms.rx, 1.0           -- toward the camera
        end
    end
    return nx / n, ny / n
end

-- Looks for the top of the wall: something flat to lie on, with free space above it and behind the edge.
function arms.ledge(ped, g)
    local sx, sy, sz = bone(ped, g.shoulder)
    local ax, ay = anchor(g)
    if not sx or not ax then
        return nil
    end
    local ox, oy = arms.outward(ped, g)
    local d = (sx - ax) * ox + (sy - ay) * oy          -- from the wall to the shoulder
    local wx, wy = sx - ox * d, sy - oy * d             -- the wall, right in front of the shoulder
    local top, hit = nil, nil
    for _, deep in ipairs({ 0.10, 0.25, 0.42 }) do
        local h = probe(ped, wx - ox * deep, wy - oy * deep, sz + 1.25, wx - ox * deep, wy - oy * deep, sz - 0.30)
        if h and h.nz > 0.7 and (not top or h.z > top) then
            top, hit = h.z, h
        end
    end
    if not top or top > sz + 0.80 then
        return nil
    end
    local up = math.max(top + 0.45, sz + 0.1)
    local out = math.max(0.2, d)
    if probe(ped, wx + ox * out, wy + oy * out, sz, wx + ox * out, wy + oy * out, up + 0.15)
        or probe(ped, wx + ox * out, wy + oy * out, up, wx - ox * 0.65, wy - oy * 0.65, up) then
        return nil                                   -- a roof over her head, or a window behind a sill
    end
    hit.x, hit.y, hit.z = wx, wy, top
    hit.nx, hit.ny, hit.nz = 0.0, 0.0, 0.0
    local spot = spot_from(hit)
    if spot then
        spot.ox, spot.oy = ox, oy
    end
    return spot
end

function arms.stop_over(why)
    if arms.over then
        note("climbing over: " .. why)
        arms.over = nil
    end
end

-- Guides one part of the body. mass_share: how much of the body's weight it is given.
function arms.guide(ped, o, key, part, x, y, z, tx, ty, tz, fastest, weight_share, dt)
    local last = o[key]
    o[key] = { x, y, z }
    if not last then
        return
    end
    local wx, wy, wz = clamp_length((tx - x) * 6.0, (ty - y) * 6.0, (tz - z) * 6.0, fastest)
    local fx, fy, fz = (wx - (x - last[1]) / dt) * 700.0, (wy - (y - last[2]) / dt) * 700.0,
        (wz - (z - last[3]) / dt) * 700.0 + 785.0 * weight_share
    fx, fy, fz = clamp_length(fx, fy, fz, 1500.0)
    if fx == fx and fy == fy and fz == fz then
        push(ped, part, fx * dt, fy * dt, fz * dt)
    end
end

-- True while she is climbing over. Then the normal holding rests: her hands are planted on the edge, her
-- chest goes up, then over, then her hips follow. It stops when the triggers or, early on, the stick is let go.
function arms.climb_over(ped, dt)
    local pulling, holding = false, nil
    for _, side in ipairs(SIDES) do
        local g, a = grips[side.label], arms[side.label]
        if g and g.state == "GRIPPING" then
            holding = holding or g
            if a.y > 0.5 then
                holding = g
                pulling = pulling or a.now > 0.45
            end
        end
    end
    local o = arms.over
    if not arms.active then
        arms.top_near = false
        return false
    end
    if not o then
        arms.top_near = arms.top_near and holding ~= nil
        if not holding or clock < (arms.look_at or 0.0) then
            return false
        end
        arms.look_at = clock + 0.15
        local spot = arms.ledge(ped, holding)
        arms.top_near = spot ~= nil
        if not spot or not pulling then
            arms.ready = 0
            return false
        end
        arms.ready = (arms.ready or 0) + 1
        if arms.ready < 3 then
            return false
        end
        arms.ready = 0
        o = { spot = spot, phase = 1, since = clock }
        arms.over = o
        note("climbing over: start")
    end
    if dt < 0.002 or dt > 0.1 then
        return true
    end
    local ex, ey, ez = anchor(o.spot)
    local px, py, pz = bone(ped, known.bones.pelvis)
    if not ex or not px or not holding then
        arms.stop_over("lost the edge")
        return false
    end
    local cx, cy, cz = bone(ped, known.bones.chest or known.bones.l_shoulder)
    if not cx then
        arms.stop_over("lost the body")
        return false
    end
    if o.phase == 1 and arms.LEFT.y < 0.3 and arms.RIGHT.y < 0.3 then
        arms.stop_over("stick let go")
        release("LEFT", "climbing over stopped")             -- grabs again by itself, the triggers are still held
        release("RIGHT", "climbing over stopped")
        return true
    end
    if clock - o.since > 3.0 then
        arms.stop_over(string.format("stuck in step %d, chest %.2f and hips %.2f m above the edge", o.phase, cz - ez, pz - ez))
        release("LEFT", "climbing over stopped")
        release("RIGHT", "climbing over stopped")
        arms.look_at = clock + 1.0
        return true
    end
    -- Everything relative to the edge, so it also works on something that moves.
    local ox, oy = o.spot.ox, o.spot.oy
    cx, cy, cz, px, py, pz = cx - ex, cy - ey, cz - ez, px - ex, py - ey, pz - ez
    local chest_in, hips_in = -(cx * ox + cy * oy), -(px * ox + py * oy)
    local chest = parts.chest or BODY_PART
    -- Sideways she stays where she is.
    local cs, ps = cx * -oy + cy * ox, px * -oy + py * ox
    local function at(inside, side)
        return -ox * inside - oy * side, -oy * inside + ox * side
    end
    if o.phase == 1 then
        local tx, ty = at(-0.24, cs)
        arms.guide(ped, o, "chest", chest, cx, cy, cz, tx, ty, 0.42, 1.4, 0.95, dt)
        if cz > 0.30 then
            o.phase, o.since = 2, clock
        end
    elseif o.phase == 2 then
        local tx, ty = at(0.45, cs)
        arms.guide(ped, o, "chest", chest, cx, cy, cz, tx, ty, 0.38, 1.6, 0.45, dt)
        tx, ty = at(pz > 0.05 and 0.20 or -0.20, ps)
        arms.guide(ped, o, "hips", BODY_PART, px, py, pz, tx, ty, 0.24, 1.6, 0.60, dt)
        if pz > 0.10 and chest_in > 0.2 then
            o.phase, o.since = 3, clock
        end
    else
        local tx, ty = at(1.60, cs)
        arms.guide(ped, o, "chest", chest, cx, cy, cz, tx, ty, 0.28, 1.8, 0.40, dt)
        tx, ty = at(1.20, ps)
        arms.guide(ped, o, "hips", BODY_PART, px, py, pz, tx, ty, 0.24, 1.8, 0.55, dt)
        if hips_in > 0.90 then
            arms.stop_over("made it")
            release("LEFT", "climbed over")
            release("RIGHT", "climbed over")
            next_search.LEFT, next_search.RIGHT = clock + 1.5, clock + 1.5     -- triggers still held: do not grab the roof
            arms.look_at = clock + 1.5
            return true
        end
    end
    for _, side in ipairs(SIDES) do                          -- both hands planted on the edge
        local a, g = arms[side.label], grips[side.label]
        local hx, hy, hz = bone(ped, known.bones[side.hand])
        if hx then
            local tx, ty = at(0.12, cs + side.sign * 0.22)
            local tz = 0.08
            a.hand = a.over_hand
            arms.drive(ped, a, "hand", parts[side.hand], hx - ex, hy - ey, hz - ez, tx, ty, tz, REACH_FORCE, dt)
            a.over_hand, a.hand = a.hand, nil
        end
        if g then
            g.px, g.qx, g.arm_length, g.lax, g.torn = nil, nil, nil, nil, 0.0
            g.load, g.arm_load, g.pull = BODY_WEIGHT * 0.5, 0.0, BODY_WEIGHT * 0.5
        end
    end
    return true
end

-- FINGERS. Open while a hand reaches, a fist while it holds. This is only how the hand looks: the bend is
-- added through VISE's pose service and runs out by itself. How far each finger is bent already is worked
-- out from where its joints are, and only the difference to the wanted pose is added. So an open hand is
-- straight and never bent backwards, whatever the hand was doing before.
arms.fist = { LEFT = { now = 0.0 }, RIGHT = { now = 0.0 }, on = true,
    axis = -1,                                   -- closing turns a finger joint around -Z (seen in the game)
    closed = { 72, 92, 55 }, open = { 4, 8, 4 }, -- degrees at the knuckle, middle and last joint
    thumb_closed = { 8, 22, 28 }, thumb_open = { 0, 0, 0 },      -- the thumb is simply turned this much
}

-- The three joints of each finger that bend, in order. nil if this skeleton has no such bones.
function arms.finger_bones(ped, side)
    local f = arms.fist[side.label]
    if f.ped == ped then
        return f.bones
    end
    f.ped, f.bones, f.bent = ped, nil, nil
    local letter, hand = side.label == "LEFT" and "L" or "R", known.bones[side.hand]
    local hx, hy, hz = bone(ped, hand)
    if not hx then
        f.ped = nil
        return nil
    end
    local fingers, words = {}, ""
    for finger = 0, 4 do
        local chain = {}
        for joint = 0, 3 do
            local ok, index = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped,
                vise.joaat(string.format("SKEL_%s_Finger%d%d", letter, finger, joint)))
            local x, y, z
            if ok and type(index) == "number" and index >= 0 then
                x, y, z = bone(ped, index)
            end
            if not x then
                break
            end
            table.insert(chain, { index = index, away = dist(x, y, z, hx, hy, hz) })
        end
        words = words .. string.format(" %d:", finger)
        for _, c in ipairs(chain) do
            words = words .. string.format(" %.0f", c.away * 1000.0)
        end
        -- A first bone right at the wrist lies inside the palm. Bending that would fold the palm itself.
        if finger > 0 and #chain >= 4 and chain[1].away < 0.055 then
            table.remove(chain, 1)
        end
        if #chain < 3 then
            note(side.label .. " fingers not found, mm from the wrist" .. words)
            return nil
        end
        fingers[finger] = { chain[1].index, chain[2].index, chain[3].index }
    end
    note(side.label .. " fingers, mm from the wrist" .. words)
    f.bones = fingers
    return fingers
end

-- How far each finger is bent now, in degrees toward the palm, before anything is added.
function arms.measure_fingers(ped, side)
    local f = arms.fist[side.label]
    local function at(index)
        local x, y, z = bone(ped, index)
        return x and { x, y, z }
    end
    local function minus(a, b)
        local x, y, z = a[1] - b[1], a[2] - b[2], a[3] - b[3]
        local n = math.max(1e-4, math.sqrt(x * x + y * y + z * z))
        return { x / n, y / n, z / n }
    end
    local function cross(a, b)
        return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
    end
    local function dot(a, b)
        return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    end
    local wrist, first, last = at(known.bones[side.hand]), at(f.bones[1][1]), at(f.bones[4][1])
    if not wrist or not first or not last then
        return false
    end
    -- Closing turns around the line across the knuckles; which way round depends on the hand.
    local across = minus(last, first)
    if side.label == "RIGHT" then
        across = { -across[1], -across[2], -across[3] }
    end
    f.bent = {}
    local words = ""
    for finger = 1, 4 do
        local a, b, c = at(f.bones[finger][1]), at(f.bones[finger][2]), at(f.bones[finger][3])
        if not a or not b or not c then
            f.bent = nil
            return false
        end
        local palm, one, two = minus(a, wrist), minus(b, a), minus(c, b)
        local function angle(u, v)
            return math.deg(math.atan2(dot(cross(u, v), across), dot(u, v)))
        end
        local knuckle, middle = angle(palm, one), angle(one, two)
        f.bent[finger] = { math.max(-30, math.min(90, knuckle)), math.max(-20, math.min(110, middle)),
            math.max(-10, math.min(60, middle * 0.5)) }
        words = words .. string.format(" %d: %.0f/%.0f", finger, knuckle, middle)
    end
    note(side.label .. " fingers are bent" .. words)
    return true
end

-- Adds one hand to the batch. amount: 1 fist, 0 as the game has it, -1 open.
function arms.bend(batch, f, amount)
    local fist = arms.fist
    for finger = 0, 4 do
        for joint = 1, 3 do
            local add
            if finger == 0 then
                add = (amount > 0.0 and fist.thumb_closed or fist.thumb_open)[joint]
            else
                add = (amount > 0.0 and fist.closed or fist.open)[joint] - f.bent[finger][joint]
                add = amount > 0.0 and math.max(0.0, add) or math.max(-45.0, math.min(0.0, add))
            end
            local half = math.rad(add * math.abs(amount)) / 2
            batch[f.bones[finger][joint]] = { rot = { x = 0.0, y = 0.0, z = fist.axis * math.sin(half), w = math.cos(half) } }
        end
    end
end

function arms.fingers(ped, dt)
    local fist = arms.fist
    local pose = fist.on and vise.anim and vise.anim.pose
    if not pose or not known then
        return
    end
    if not fist.checked then
        fist.checked = true
        local ok, there = pcall(pose.is_available)
        if not ok or not there then
            fist.on = false
            note("fingers: this VISE has no pose service, hands stay as they are")
            return
        end
    end
    local busy = (grips.LEFT or grips.RIGHT) ~= nil and is_down(ped)
    local batch, any = {}, false
    for _, side in ipairs(SIDES) do
        local f, g = fist[side.label], grips[side.label]
        local want = busy and (g and g.state == "GRIPPING" and not arms.over and 1.0 or -1.0) or 0.0
        local step = dt / (want > 0.0 and 0.12 or 0.2)
        f.now = f.now < want and math.min(want, f.now + step) or math.max(want, f.now - step)
        if (busy or f.now ~= 0.0) and arms.finger_bones(ped, side) then
            -- Measured once per climb, on the first moment, while nothing is added yet.
            if not f.bent or busy and not fist.used then
                f.now = 0.0
                arms.measure_fingers(ped, side)
            end
            if f.bent then
                any = true
                arms.bend(batch, f, f.now)
            end
        end
    end
    if any and next(batch) then
        local ok, good, why = pcall(pose.set_many, ped, batch, { additive = true, weight = 1.0, ttl = 400 })
        fist.used = true
        if not ok or not good then
            fist.on = false
            note("fingers switched off: " .. tostring(ok and why or good))
        end
    elseif fist.used and not busy then
        fist.used = false
        pcall(pose.clear_all)
    end
end

-- THE ARM: a spring from the shoulder to the grip that can only pull. It acts on the chest, so the body
-- is towed by its own weight's worth of muscle instead of by the hand. Returns false if ripped off.
local function pull_arm(ped, g, ax, ay, az, gap, dt)
    local cx, cy, cz = bone(ped, g.shoulder)
    if not cx then
        return true
    end
    local dx, dy, dz = ax - cx, ay - cy, az - cz
    local length = math.sqrt(dx * dx + dy * dy + dz * dz)
    local last = g.arm_length
    g.arm_length = length
    if not last or length < 0.05 or length ~= length then
        return true
    end
    local full = known and known.arm[g.label] or g.arm
    local want = ARM.hang
    if not g.is_world and over_ground(ped) then
        -- Strong: bent, held up against the car. Tired: stretched out behind it.
        local strength = math.max(0.0, math.min(1.0, (stamina - 10.0) / 60.0))
        want = ARM.hang + (ARM.bent - ARM.hang) * strength
    end
    -- Only a grip above the shoulder can lift. One below would pull him down, so that arm stays loose.
    local lift = arms[g.label].now * math.max(0.0, math.min(1.0, (dz + 0.05) / 0.2))
    want = want + (math.max(want, ARM.hang) - want) * math.max(0.0, -arms[g.label].y)     -- stick down: let him down
    local mate = arms[g.label == "LEFT" and "RIGHT" or "LEFT"]
    local shortest = mate.off and ARM.pullup + 0.12 or ARM.pullup       -- not squeezed to the wall while the other arm reaches
    want = want + (math.min(want, shortest) - want) * lift
    local stick = arms[g.label]
    local side_push = math.abs(stick.x) > math.abs(stick.y) and ARM.swing * stick.x * dt or 0.0   -- pulling up slightly askew is not swinging
    if side_push ~= 0.0 and gap < 0.3 then
        push(ped, parts.chest or BODY_PART, arms.rx * side_push, arms.ry * side_push, 0.0)
    end
    if side_push == 0.0 and g.is_world then
        -- His feet and hips against the wall: takes the swing out of him while he climbs.
        local hx, hy = bone(ped, known.bones.pelvis)
        if hx and g.steady then
            local two_hands = grips.LEFT and grips.RIGHT and 0.5 or 1.0
            for _, p in ipairs({ { cx, cy, g.steady[1], g.steady[2], parts.chest or BODY_PART }, { hx, hy, g.steady[3], g.steady[4], BODY_PART } }) do
                local v = ((p[1] - p[3]) * arms.rx + (p[2] - p[4]) * arms.ry) / dt
                local f = math.max(-300.0, math.min(300.0, -ARM.steady * v)) * two_hands * dt
                if f == f then
                    push(ped, p[5], arms.rx * f, arms.ry * f, 0.0)
                end
            end
        end
        g.steady = hx and { cx, cy, hx, hy } or nil
    else
        g.steady = nil
    end
    local rate = math.max(-6.0, math.min(12.0, (length - last) / dt))
    local over = length - full * want
    if over <= 0.0 then
        g.arm_force, g.jolt = 0.0, 0.0
        g.arm_load = (g.arm_load or 0.0) * math.max(0.0, 1.0 - 4.0 * dt)
        return true
    end
    local need = ARM.spring * over + ARM.stop * math.max(0.0, length - full) + ARM.damp * rate
        + ARM.pull_force * lift * math.min(1.0, over / 0.05)      -- fades out at the top, so he does not bob
    g.jolt = need > ARM.jolt and (g.jolt or 0.0) + dt or 0.0
    if g.jolt > 0.1 then
        return false
    end
    -- Only as real as the grip: a hand that is not on the spot pulls less, and far away not at all.
    local real = math.max(0.0, math.min(1.0, (0.65 - gap) / 0.35))
    local two = grips.LEFT and grips.RIGHT and grips.LEFT.state == "GRIPPING" and grips.RIGHT.state == "GRIPPING"
    local force = math.max(0.0, math.min(ARM.most * tired_strength(), need)) * real * (two and 0.6 or 1.0)
    g.arm_force = force
    g.arm_load = (g.arm_load or 0.0) + (force - (g.arm_load or 0.0)) * math.min(1.0, dt * 4.0)
    local k = force * dt / length
    push(ped, parts.chest or BODY_PART, dx * k, dy * k, dz * k)
    return true
end

-- One hand, one tick. Nothing here knows about the other hand except its share of the load.
local function hold(ped, label, g, dt, share)
    local hx, hy, hz = bone(ped, g.hand)
    local ax, ay, az = anchor(g)
    if not hx or not ax then
        release(label, "object is gone")
        return
    end
    local object_speed = 0.0
    if g.lax and dt > 0.002 then
        object_speed = dist(ax, ay, az, g.lax, g.lay, g.laz) / dt
    end
    g.lax, g.lay, g.laz = ax, ay, az
    local ex, ey, ez = ax - hx, ay - hy, az - hz
    local gap = math.sqrt(ex * ex + ey * ey + ez * ez)
    if gap ~= gap then                      -- never push with an invalid number
        release(label, "lost the spot")
        return
    end
    g.gap = gap
    if dt < 0.002 or dt > 0.1 or not g.px then
        g.px, g.py, g.pz, g.vx, g.qx = ex, ey, ez, nil, nil
        return
    end

    local vx, vy, vz = (g.px - ex) / dt, (g.py - ey) / dt, (g.pz - ez) / dt
    g.px, g.py, g.pz = ex, ey, ez
    local speed = math.sqrt(vx * vx + vy * vy + vz * vz)
    g.fast = speed > MAX_HAND_SPEED and (g.fast or 0.0) + dt or 0.0
    if g.fast > 0.12 then                      -- one jolt is not a lost grip
        release(label, "moving too fast")
        return
    end
    if not g.is_world and g.mx then           -- the surface turns with the vehicle
        local mx, my, mz = to_world(g.entity, g.mx, g.my, g.mz)
        if mx then
            g.nx, g.ny, g.nz = mx - ax, my - ay, mz - az
        end
    end
    if g.state == "SLIPPING" and gap < CONTACT_GAP then       -- back on the very same spot
        g.state, g.torn = "GRIPPING", 0.0
    end
    if (g.state == "REACHING" or g.state == "SLIPPING" and g.torn > 0.2) and touch(ped, g, hx, hy, hz) then
        note(string.format("%s contact after %.2f s", label, clock - g.started))
        g.state, g.torn, g.stall = "GRIPPING", 0.0, 0.0
        ax, ay, az = anchor(g)
        if not ax then
            release(label, "object is gone")
            return
        end
        ex, ey, ez = ax - hx, ay - hy, az - hz
        gap = math.sqrt(ex * ex + ey * ey + ez * ez)
        g.px, g.py, g.pz, g.gap, g.qx = ex, ey, ez, gap, nil
        g.lax, g.lay, g.laz = ax, ay, az
    end
    g.closest = math.min(g.closest or gap, gap)
    if g.state == "GRIPPING" and gap > TEAR_GAP + math.min(0.2, object_speed * 0.04) then
        g.state = "SLIPPING"
    end
    if g.state ~= "GRIPPING" then
        g.torn = g.torn + dt
        if g.state == "SLIPPING" and g.torn > (g.is_world and TEAR_SECONDS or OBJECT_TEAR_SECONDS) then
            release(label, "slipped off")
            return
        elseif g.state == "REACHING" and (g.torn > (g.stood and 0.6 or REACH_SECONDS) or gap > LOST_GAP) then
            -- Not there quickly: look again from where the hand is now.
            if clock - g.started > 1.5 then
                release(label, "could not reach")
                return
            end
            grips[label] = nil
            try_grab(ped, label == "LEFT" and SIDES[1] or SIDES[2], g)
            if not grips[label] then
                why_not[label] = "out of reach"
            end
            return
        end
    end

    g.object_speed = object_speed
    local sx, sy, sz = bone(ped, g.shoulder)
    local reach = sx and dist(hx, hy, hz, sx, sy, sz) or 0.0
    -- A jolt can stretch the ragdoll's arm for a moment. Forget that again, or the arm would never
    -- count as straight afterwards and the hand would barely pull. Seen on the tower and the pickup.
    local real = known and known.arm[label] or g.arm
    g.arm = math.max(real, math.min(real * 1.12, math.max(g.arm - (g.arm - real) * math.min(1.0, 3.0 * dt), reach)))
    local shaking = g.vx and speed > 0.8 and vx * g.vx + vy * g.vy + vz * g.vz < 0
    g.vx, g.vy, g.vz = vx, vy, vz

    -- How the body moves compared with the spot: away means it still has to be caught.
    local coming, leaving = 0.0, 0.0
    if known then
        local bx, by, bz = bone(ped, known.bones.pelvis)
        if bx then
            local qx, qy, qz = ax - bx, ay - by, az - bz
            if g.qx then
                local rate = (math.sqrt(qx * qx + qy * qy + qz * qz)
                    - math.sqrt(g.qx * g.qx + g.qy * g.qy + g.qz * g.qz)) / dt
                coming, leaving = math.max(0.0, -rate), math.max(0.0, rate)
            end
            g.qx, g.qy, g.qz = qx, qy, qz
        end
    end

    -- 0 while the arm is bent, 1 once it is straight and carries the body.
    local taut = math.max(0.0, math.min(1.0, (reach / g.arm - 0.91) / 0.06))
    g.stretched = taut > 0.5
    local holding = g.state ~= "REACHING"
    if g.state == "GRIPPING" then
        local n = nails[label]
        if n and clock > n.since and gap > math.max(0.12, n.first + 0.08) + math.min(0.25, object_speed * dt) then
            nail_failed(label, g, gap)
            n = nil
        end
        if not n and gap < 0.12 and drive_nail(ped, label, g) then
            n = nails[label]
        end
        if n then
            -- The joint does the work. Nothing is pushed any more.
            -- In the air with a bent arm and not falling: then it is not his arm that holds him.
            local floating = taut < 0.2 and math.abs(body_fall) < 0.8 and clock - n.since > 0.5 and not over_ground(ped)
                and arms[label].now < 0.05
            n.floating = floating and (n.floating or 0.0) + dt or 0.0
            if n.floating > 0.7 then
                note(string.format("%s joint setting %d makes him float", label, n.k))
                nail.good, nail.failed[n.k] = nil, true
                pcall(vise.storage.set, "nail25_good", nil)
                un_nail(label)
                g.nail_wait = clock + 0.15
                return
            end
            if not n.proven then
                n.carried = n.carried + (taut > 0.3 and dt or 0.0)
                if n.carried > 0.6 then
                    nail_worked(label, n)
                end
            end
            local other = grips[label == "LEFT" and "RIGHT" or "LEFT"]
            local share_now = other and other.state == "GRIPPING" and 0.5 or 1.0
            g.bx, g.by, g.bz, g.boost, g.jam, g.jam_gap = 0.0, 0.0, 0.0, 1.0, 0.0, nil
            g.load = (g.load or 0.0) + (BODY_WEIGHT * share_now * (0.15 + 0.85 * taut) - (g.load or 0.0)) * math.min(1.0, dt * 4.0)
            g.pull = g.load
            g.nailed = true
            if ARM.on and (arms[label].now > 0.0 or arms[label].x ~= 0.0) and not pull_arm(ped, g, ax, ay, az, gap, dt) then
                release(label, "ripped off by a jolt")
            elseif arms[label].now <= 0.0 and arms[label].x == 0.0 then
                g.arm_length, g.arm_force, g.arm_load = nil, 0.0, 0.0
            end
            return
        end
    end
    g.nailed = false
    local catching = g.stood and g.state == "REACHING" and clock - g.started < 0.6
    if ARM.on and (holding or catching) and not pull_arm(ped, g, ax, ay, az, gap, dt) then
        release(label, "ripped off by a jolt")
        return
    end
    local newtons
    if g.state == "SLIPPING" and g.torn > (g.is_world and 0.6 or OBJECT_TEAR_SECONDS) then
        holding = false
    end
    if holding then
        newtons = math.min(MOST_FORCE, GRIP_FORCE * share + MOVING_EXTRA * math.min(1.0, object_speed / 3.0)
            + CATCH_EXTRA * math.min(1.0, math.max(0.0, leaving - 0.5) / 2.0))
    else
        newtons = REACH_FORCE + (TOW_FORCE - REACH_FORCE) * taut
        newtons = newtons * math.min(1.0, 0.4 + (clock - g.started) / 0.1)
    end
    if coming > 6.0 then                        -- never fling the body at the object
        newtons = newtons * 0.3
    end
    local limit = newtons * tired_strength() * dt

    -- Stuck short of the spot with a bent arm, for example under the body: push harder.
    if gap > CLOSE_ENOUGH * 1.5 and speed < 0.5 then
        g.boost = math.min(3.0, g.boost * (1.0 + 5.0 * dt))
    elseif shaking then
        g.boost = math.max(1.0, g.boost * 0.7)
    else
        g.boost = math.max(1.0, g.boost * (1.0 - 1.5 * dt))
    end

    -- Two hands share the body, otherwise each would stop all of it and together they would overshoot.
    local body_gain = BODY_GAIN * (share == TWO_HAND_SHARE and SHARED or 1.0)
    local light = GAIN_PER_BOOST * g.boost
    local wx, wy, wz = clamp_length(ex * 14.0, ey * 14.0, ez * 14.0, holding and 4.0 or 7.0)
    local dx, dy, dz = wx - vx, wy - vy, wz - vz
    -- Along a straight arm the hand carries the whole body, so there it resists at full strength
    -- at once. Every other way it only has to move itself.
    local ux, uy, uz, along = 0.0, 0.0, 0.0, 0.0
    if holding and taut > 0.0 and reach > 0.05 then
        ux, uy, uz = (hx - sx) / reach, (hy - sy) / reach, (hz - sz) / reach
        along = (dx * ux + dy * uy + dz * uz) * taut
        if along < 0.0 and g.bx * ux + g.by * uy + g.bz * uz <= 0.0 then
            along = 0.0
        end
    end
    if holding and (taut > 0.0 or gap > CLOSE_ENOUGH) then
        local k, m = 10.0 * light * dt, body_gain * along * dt
        g.bx, g.by, g.bz = clamp_length(g.bx + dx * k + ux * m, g.by + dy * k + uy * m, g.bz + dz * k + uz * m, limit)
    end
    if holding and taut > 0.0 then
        -- Only the pull along the arm is kept. Sideways it would build up against the surface.
        local n, keep = g.bx * ux + g.by * uy + g.bz * uz, math.max(0.0, 1.0 - 4.0 * dt)
        g.bx, g.by, g.bz = ux * n + (g.bx - ux * n) * keep, uy * n + (g.by - uy * n) * keep, uz * n + (g.bz - uz * n) * keep
    end
    if not holding or taut <= 0.0 then
        local fade = math.max(0.0, 1.0 - 6.0 * dt)
        g.bx, g.by, g.bz = g.bx * fade, g.by * fade, g.bz * fade
    end
    if coming > 1.0 then
        local ease = math.max(0.0, 1.0 - 4.0 * dt)
        g.bx, g.by, g.bz = g.bx * ease, g.by * ease, g.bz * ease
    end
    local heavy = body_gain * math.max(0.0, along)
    local fx, fy, fz, size = clamp_length(g.bx + dx * light + ux * heavy, g.by + dy * light + uy * heavy,
        g.bz + dz * light + uz * heavy + 9.81 * dt * (1.0 - taut), limit)
    if size ~= size then
        release(label, "lost the spot")
        return
    end
    g.pull = size / dt
    g.top_pull = math.max(g.top_pull, g.pull)
    g.load = (g.load or 0.0) + (g.pull - (g.load or 0.0)) * math.min(1.0, dt * 4.0)
    -- Pulling hard for a third of a second without getting any closer: jammed.
    if gap > CONTACT_GAP and gap < LOST_GAP then
        g.jam = g.jam + dt
        g.jam_pull = (g.jam_pull or 0.0) + size / limit * dt
        g.jam_gap = g.jam_gap or gap
        if g.jam > 0.33 then
            local stuck = math.abs(gap - g.jam_gap) < 0.06 and g.jam_pull / g.jam > 0.45
            g.jam, g.jam_pull, g.jam_gap = 0.0, 0.0, gap
            if stuck and g.state == "REACHING" and reseat(ped, label, g, hx, hy, hz, ax, ay, az, gap) then
                return
            end
        end
    else
        g.jam, g.jam_pull, g.jam_gap = 0.0, 0.0, nil
    end
    -- Only a straight arm hands the body's weight to the wall. Everything else is him moving his own
    -- arm, so his body gets the same push the other way. Without this he would float.
    local ux2, uy2, uz2, carry = 0.0, 0.0, 0.0, 0.0
    if reach > 0.05 then
        ux2, uy2, uz2 = (hx - sx) / reach, (hy - sy) / reach, (hz - sz) / reach
    end
    if holding and taut > 0.0 then
        carry = math.max(0.0, fx * ux2 + fy * uy2 + fz * uz2) * taut
    end
    local rx, ry, rz = fx - ux2 * carry, fy - uy2 * carry, fz - uz2 * carry
    rx, ry, rz = clamp_length(rx, ry, rz, (holding and BENT_FORCE or REACH_FORCE) * dt)
    fx, fy, fz = rx + ux2 * carry, ry + uy2 * carry, rz + uz2 * carry
    g.lift = uz2 * carry / dt
    push(ped, BODY_PART, -rx, -ry, -rz)
    local ok, err = push(ped, g.part, fx, fy, fz)
    if not ok then
        release(label, "force call error " .. tostring(err))
    end
end

-- The keys count once they are held, so tapping one still does its normal job in the game. In the air or
-- while already hanging on there is no wait.
local key_since = {}
local function watch_fall(ped, dt)
    local x, y, z = nil, nil, nil
    if known and known.ped == ped then
        x, y, z = bone(ped, known.bones.pelvis)
    end
    if x and y and body_z and dt > 0.002 then
        body_fall = (body_z - z) / dt
    end
    body_z = z
end

local function key_wants(ped, key)
    if not vise.input.is_down(key) then
        key_since[key] = nil
        return false
    end
    key_since[key] = key_since[key] or clock
    return clock - key_since[key] >= TAP_SECONDS or math.abs(body_fall) > 2.0
        or grips.LEFT ~= nil or grips.RIGHT ~= nil or is_down(ped)
end

local function wants(ped, trigger, key)
    local by_key = key_wants(ped, key)
    return by_key or ((vise.input.pad_is_down(HOLD_PAD.value) or arms.active) and vise.input.pad_is_down(trigger))
end

local state = "waiting for VISE to tick"
local dived = false            -- once per press

-- Standing on a plane, truck or boat with nothing in front of your hands: go limp, so the
-- hands can get down to what you are standing on.
local function lie_down_on_object(ped)
    local x, y, z = nil, nil, nil
    if known then
        x, y, z = bone(ped, known.bones.pelvis)
    end
    local hit = x and probe(ped, x, y, z, x, y, z - 1.5)
    if hit and vise.native.handle_valid(hit.entity) then
        dived = true
        ask_ragdoll(ped, 1, LIMP_MS)
        limp = limp or { ped = ped, since = clock, calm = 0.0 }
        limp.free, limp.asked, limp.calm = nil, nil, 0.0
        note("lying down on what you stand on")
    end
end
local announced = false

local function control(name)
    call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, name, false)
end

local AIM_CONTROLS, FIRE_CONTROLS, MENU_CONTROLS, KEY_CONTROLS = {}, {}, {}, {}
for _, n in ipairs({ "INPUT_AIM", "INPUT_DRAW_WEAPON", "INPUT_ATTACK", "INPUT_ACCURATE_AIM", "INPUT_AIM_IN_AIR",
    "INPUT_MELEE_ATTACK", "INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY", "INPUT_INTERACT_LOCKON" }) do
    table.insert(AIM_CONTROLS, vise.joaat(n))
end
for _, n in ipairs({ "INPUT_RELOAD", "INPUT_TOGGLE_HOLSTER" }) do
    table.insert(FIRE_CONTROLS, vise.joaat(n))
end
for _, n in ipairs({ "INPUT_RELOAD", "INPUT_CONTEXT", "INPUT_CONTEXT_SECONDARY", "INPUT_MELEE_ATTACK", "INPUT_TALK",
    "INPUT_JUMP", "INPUT_SPRINT", "INPUT_COVER", "INPUT_DUCK", "INPUT_ENTER", "INPUT_OPEN_WHEEL_MENU",
    "INPUT_SPECIAL_ABILITY", "INPUT_LOOK_BEHIND", "INPUT_SELECT_NEXT_WEAPON", "INPUT_SELECT_PREV_WEAPON" }) do
    table.insert(KEY_CONTROLS, vise.joaat(n))
end
for _, n in ipairs({ "INPUT_PHONE", "INPUT_CHARACTER_WHEEL", "INPUT_MULTIPLAYER_INFO", "INPUT_HUD_SPECIAL",
    "INPUT_JUMP", "INPUT_SPRINT", "INPUT_OPEN_WHEEL_MENU", "INPUT_RADAR_MODE" }) do
    table.insert(MENU_CONTROLS, vise.joaat(n))
end

-- L2 and R2 are also aim and fire. While they belong to a grab the game must not see them. This
-- starts with the hold button alone, so the weapon has no chance to come out first, and lasts until the
-- triggers are let go.
local guarding = false
local function keep_weapon_away()
    local pad = vise.input.pad_is_down
    local square, triggers = pad(HOLD_PAD.value), pad(LEFT_PAD.value) or pad(RIGHT_PAD.value)
    local grabbing = held.LEFT or held.RIGHT or grips.LEFT or grips.RIGHT
    if (grips.LEFT or grips.RIGHT) and (held.LEFT or held.RIGHT) then
        for _, c in ipairs(KEY_CONTROLS) do      -- the buttons belong to the grab now
            control(c)
        end
        for i = 1, 4 do                          -- arrow keys and D-pad: phone, character wheel
            control(MENU_CONTROLS[i])
        end
        if arms.active and not arms.camera and vise.input.pad_connected() then
            control(vise.joaat("INPUT_LOOK_LR"))
            control(vise.joaat("INPUT_LOOK_UD"))
        end
    end
    guarding = MOD.on and NO_WEAPON.on and (square or grabbing or (guarding and triggers))
    if not guarding then
        return
    end
    for _, c in ipairs(AIM_CONTROLS) do
        control(c)
    end
    if grabbing then
        for _, c in ipairs(FIRE_CONTROLS) do
            control(c)
        end
    end
end

local function anything_down()
    for _, n in ipairs(PADS) do
        if vise.input.pad_is_down(n) then
            return true
        end
    end
    for _, n in ipairs(KEYS) do
        if vise.input.is_down(n) then
            return true
        end
    end
    return vise.input.is_down("ENTER")
end

local function store_binds()
    for _, b in ipairs(binds) do
        pcall(vise.storage.set, b.name, b.value)
    end
end

local function choose(b, name)
    for _, other in ipairs(binds) do
        if other ~= b and other.pad == b.pad and other.value == name then
            other.value = b.value                  -- already used: the two swap
            menu.hint = "Swapped the two buttons"
        end
    end
    b.value = name
    store_binds()
    log((b.pad and "controller " or "keyboard ") .. b.label .. " is now " .. name)
    menu.pick, menu.wait = nil, true
end

-- Waiting for the new button. Everything has to be let go first, so the press that opened this
-- is not taken for the answer.
local function pick_tick()
    local b, down = menu.pick, vise.input.is_down
    if down("BACKSPACE") or clock - menu.since > 10.0 then
        menu.pick, menu.wait, menu.hint = nil, true, "Nothing changed"
        return
    end
    if not menu.ready then
        menu.ready = not anything_down()
        return
    end
    if b.pad then
        for _, n in ipairs(PADS) do
            if vise.input.pad_is_down(n) then
                choose(b, n)
                return
            end
        end
        return
    end
    for _, n in ipairs(KEYS) do
        if down(n) then
            choose(b, n)
            return
        end
    end
    for _, n in ipairs(REFUSED) do
        if down(n[1]) then
            menu.hint = n[2] .. ", try another"
        end
    end
end

-- Menu sounds, from the vice_grip folder. Only one can play at a time, so a small one
-- never cuts off the opening sound.
menu.lengths = { open = 0.9, close = 0.0, on = 0.15, off = 0.15, tab = 0.0, move = 0.0 }
function menu.say(name)
    local small = name == "move" or name == "tab"
    if not options[6].on or small and clock < (menu.busy or 0.0) then
        return
    end
    menu.busy = clock + menu.lengths[name]
    local ok, played = pcall(function()
        return vise.audio.play("vice_grip/" .. name .. ".wav")
    end)
    if not (ok and played) and not menu.silent then
        menu.silent = true
        log("menu sounds not found: put the vice_grip folder next to this script")
    end
end

local function flip(row)
    menu.hint = ""
    if menu.tab == 2 then
        if grips.LEFT or grips.RIGHT then
            menu.hint = "Let go first"
            menu.say("off")
        elseif row > #binds then
            for _, b in ipairs(binds) do
                b.value = b.default
            end
            store_binds()
            menu.hint, menu.wait = "Buttons are back to default", true
            menu.say("on")
        else
            menu.pick, menu.ready, menu.since = binds[row], false, clock
            menu.say("tab")
        end
        return
    elseif menu.tab ~= 1 then
        return
    end
    local o = options[row]
    o.on = not o.on
    pcall(vise.storage.set, o.name, o.on)
    menu.say(o.on and "on" or "off")
    log(o.label .. (o.on and ": on" or ": off"))
end

local function menu_tick()
    local key, pad = vise.input.just_pressed, vise.input.pad_just_pressed
    if menu.wait then
        menu.wait = anything_down()
    end
    menu.xbox = vise.input.pad_type() == "xbox"
    -- Hold button + D-pad up opens it from the controller; the phone stays away meanwhile.
    local combo = vise.input.pad_is_down(HOLD_PAD.value)
    -- Read every tick, so a press used for choosing a button is never left over for the menu.
    local up, down = pad("DPAD_UP"), pad("DPAD_DOWN")
    local go_up, go_down = key("UP"), key("DOWN")
    local go_left, go_right, left, right = key("LEFT"), key("RIGHT"), pad("DPAD_LEFT"), pad("DPAD_RIGHT")
    local enter, cross = key("ENTER"), pad("CROSS")
    local back, circle = key("BACKSPACE"), pad("CIRCLE")
    local opened = key(KEY_MENU)
    -- The help follows what was used last: keyboard or controller.
    if opened or go_up or go_down or go_left or go_right or enter then
        menu.keys = true
    elseif up or down or left or right or cross then
        menu.keys = false
    end
    local rows = menu.tab == 1 and #options or menu.tab == 2 and #binds + 1 or 1
    if opened or (combo and up and not menu.pick) then
        menu.open = not menu.open
        menu.release, menu.pick, menu.hint = not menu.open, nil, ""
        menu.say(menu.open and "open" or "close")
    elseif menu.pick then
        pick_tick()
        if not menu.pick then
            menu.say("on")
        end
    elseif menu.open and menu.wait then
        menu.release = false                       -- first let go of the button just chosen
    elseif menu.open then
        if go_up or up then
            menu.row, menu.hint = (menu.row - 2) % rows + 1, ""
            menu.say("move")
        elseif go_down or down then
            menu.row, menu.hint = menu.row % rows + 1, ""
            menu.say("move")
        elseif go_left or left or go_right or right then
            local by = (go_right or right) and 0 or -2
            menu.tab, menu.row, menu.hint = (menu.tab + by) % 3 + 1, 1, ""
            menu.say("tab")
        elseif enter or cross then
            flip(menu.row)
        elseif back or circle then
            menu.open, menu.release = false, true
            menu.say("close")
        end
    elseif menu.release then             -- the closing press must not reach the game
        menu.release = vise.input.pad_is_down("CIRCLE") or vise.input.is_down("BACKSPACE")
            or vise.input.pad_is_down("DPAD_UP")
    end
    if menu.open or menu.release or combo then
        for i, c in ipairs(MENU_CONTROLS) do
            if menu.open or menu.release or i <= 4 then      -- the first four sit on the D-pad
                control(c)
            end
        end
    end
    if menu.pick or menu.wait then
        for _, c in ipairs(KEY_CONTROLS) do
            control(c)
        end
        for _, c in ipairs(AIM_CONTROLS) do
            control(c)
        end
    end
end

local function tick(dt)
    clock = clock + dt
    if not vise.native.available() then
        state = "VISE cannot call game functions"
        return
    end
    local ped = player()
    if not ped then
        state = "waiting for your character"
        muted = nil
        pcall(un_nail, "LEFT")
        pcall(un_nail, "RIGHT")
        grips, known, shield = {}, nil, nil
        return
    end
    if known and known.ped ~= ped then            -- switched character
        release("LEFT", "character changed")
        release("RIGHT", "character changed")
        force_up()
        unmute()
        known = nil
    end
    menu_tick()
    if not announced then
        announced = true
        log("version 39 ready")
    end

    if protected and not run and not grips.LEFT and not grips.RIGHT and clock > protect_until then
        unprotect()
    end

    if run then
        state = "finding your hands"
        if run.phase == "ragdoll" then
            if is_down(run.ped) then
                run.phase, run.started = "hold", clock
            elseif clock - run.started > 0.6 then
                if run.attempt < #RAGDOLLS then
                    request_ragdoll()
                else
                    end_finder("FAIL you never fell. Turn off No Ragdoll in the VISE menu")
                end
            end
        elseif not is_down(run.ped) then             -- stood up halfway: lie down again and repeat that part
            run.up = (run.up or 0) + 1
            if run.up > 6 then
                end_finder("FAIL kept standing up")
                return
            end
            log("setup: stood up, lying down again")
            run.phase, run.attempt, run.tick, run.last = "ragdoll", 0, 0, nil
            if run.stage == "chest" then
                run.chest_part = run.chest_part - 1
                run.again = true
            elseif run.stage == "lift" then
                run.list, run.again = nil, true
            end
            request_ragdoll()
        else
            if clock >= (run.block_at or 0.0) then
                run.block_at = clock + 0.4
                block_getup(run.ped)
            end
            if run.again and clock - run.started > 1.6 then
                run.again = nil
                if run.stage == "chest" then
                    setup.next_chest()
                else
                    start_lift()
                end
            elseif not run.again then
                finder_step(dt)
            end
        end
        return
    end

    watch_fall(ped, dt)
    if not nail.loaded then
        nail.loaded = true
        nail_load()
    end
    if MOD.on then
        anchor_tick(ped, dt)
    end
    if (grips.LEFT or grips.RIGHT or limp) and is_down(ped) then
        gravity_on(ped)
    else
        gravity_at = -1.0
    end
    weigh(ped, dt)
    -- A joint never outlives its grip, and never holds a body that is on its feet.
    for _, side in ipairs(SIDES) do
        local g = grips[side.label]
        if nails[side.label] and (not g or g.state ~= "GRIPPING" or not is_down(ped)) then
            un_nail(side.label)
        end
    end
    held.LEFT, held.RIGHT = wants(ped, LEFT_PAD.value, LEFT_KEY.value), wants(ped, RIGHT_PAD.value, RIGHT_KEY.value)
    if not MOD.on or menu.pick or menu.wait then
        held.LEFT, held.RIGHT = false, false
    end
    keep_weapon_away()
    local ready = parts.l_hand and parts.r_hand and parts.chest
    if MOD.on and vise.input.just_pressed(KEY_FIND) then
        local bones, why = get_bones(ped)
        setup.pelvis = bones and bones.pelvis
        local blocked = bones and setup.blocked(ped)
        if blocked then
            setup.say(blocked, 5.0)
            log("setup: " .. blocked)
        elseif bones then
            setup.words = nil
            begin_finder(ped, bones)
        else
            setup.say("Setup cannot read this character", 5.0)
            log("cannot find hands: " .. tostring(why))
        end
        return
    elseif not ready then
        return                                       -- the screen says to press HOME; never start it beside a wall
    end

    local ok_v, in_vehicle = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    for _, side in ipairs(SIDES) do
        local label = side.label
        if not held[label] then
            release(label, "button released")
            dived = dived and (held.LEFT or held.RIGHT)
            why_not[label] = ""
        elseif not grips[label] and clock >= next_search[label] then
            local falling = is_down(ped)
            next_search[label] = clock + (falling and 0.035 or SEARCH_EVERY)
            if ok_v and in_vehicle then
                why_not[label] = "you are in a vehicle"
            elseif exhausted then
                why_not[label] = stamina > 25.0 and "let go of the buttons first" or "too tired, rest first"
            else
                try_grab(ped, side)
                if not grips[label] and not falling and not dived then
                    lie_down_on_object(ped)
                end
            end
        end
    end

    update_shield(ped, dt)
    update_mute(ped)
    arms.fingers(ped, dt)
    if not (grips.LEFT or grips.RIGHT) then
        arms.stop_over("let go")
        arms.top_near = false
        arms.read(ped, dt)
        recover_stamina(dt, limp ~= nil)
    end
    if grips.LEFT or grips.RIGHT then
        local down = is_down(ped)
        if not down and clock >= rag_try then
            local waited = limp and clock - limp.since or 0.0
            if limp and limp.was_down and block_works then
                block_works = false                         -- it let you up while you were holding on
                log("blocking the get-up did not keep you limp, using a long ragdoll instead")
            end
            ask_ragdoll(ped, waited > 0.6 and not limp.was_down and 2 or 1, block_works and LIMP_MS or LONG_LIMP_MS)
            limp = limp or { ped = ped, since = clock, calm = 0.0 }
            rag_try = clock + 0.25
        end
        if down and not limp then
            limp = { ped = ped, since = clock, calm = 0.0 }
        end
        if limp then
            limp.was_down = limp.was_down or down
            limp.asked = nil
            if clock >= (limp.block_at or 0.0) then
                limp.block_at = clock + 0.4
                block_getup(ped)
            end
        end
        if limp then
            limp.calm, limp.free = 0.0, nil
        end
        if down then
            arms.read(ped, dt)
            local over = arms.climb_over(ped, dt)
            local l, rr = grips.LEFT, grips.RIGHT
            local both = l and rr and l.state == "GRIPPING" and rr.state == "GRIPPING"
            local either = l and l.state == "GRIPPING" or rr and rr.state == "GRIPPING"
            for _, side in ipairs(SIDES) do
                local g = grips[side.label]
                if over then
                    g = nil                       -- climbing over: the hands are busy with the edge
                elseif g and not g.fell then
                    -- The ragdoll only starts now and the hands have moved: aim again from here.
                    g.fell, g.started, g.torn, g.px = true, clock, 0.0, nil
                    -- (v26) On a vehicle he keeps the high spot he chose standing: the arm catches his weight
                    -- at once, instead of him dropping first and grabbing something low.
                    g.stood = not g.is_world and ARM.on and g.gap < 0.55
                    if g.gap > 0.2 and not g.stood then
                        grips[side.label] = nil
                        try_grab(ped, side)
                        g = grips[side.label]
                    end
                end
                if g then
                    -- A hand that is still reaching must not take strength from the one that holds.
                    local share = 1.0
                    if both then
                        share = TWO_HAND_SHARE
                    elseif l and rr and g.state ~= "GRIPPING" then
                        share = either and 0.6 or 0.85
                    end
                    hold(ped, side.label, g, dt, share)
                end
            end
            if clock >= (limp and limp.trace or 0.0) then
                if limp then
                    limp.trace = clock + 0.5
                end
                local text = string.format("%s: falling %.1f m/s, stamina %.0f, arms L %.1f/%.1f R %.1f/%.1f", over_ground(ped) and "ground" or "air", body_fall, stamina,
                    arms.LEFT.x, arms.LEFT.y, arms.RIGHT.x, arms.RIGHT.y)
                for _, side in ipairs(SIDES) do
                    local a = arms[side.label]
                    if a.off then
                        text = text .. string.format(", %s free hand off %.2f push x%.1f", side.label, a.off, a.boost)
                    end
                end
                for _, side in ipairs(SIDES) do
                    local g = grips[side.label]
                    if g then
                        text = text .. string.format(", %s %s%s gap %.2f arm %s lift %.0f, arm %.2f m pulls %.0f N, object %.1f m/s", side.label, g.state,
                            nails[side.label] and " joint " .. nails[side.label].k or "", g.gap or -1.0,
                            g.stretched and "straight" or "bent", nails[side.label] and 0.0 or g.lift or 0.0,
                            g.arm_length or 0.0, g.arm_force or 0.0, g.object_speed or 0.0)
                    end
                end
                note(text)
            end
            for _, side in ipairs(SIDES) do
                if not over then
                    arms[side.label].over_hand = nil
                    arms.steer(ped, side, dt)
                end
            end
            use_stamina(dt)
            if stamina <= 0.0 then
                exhausted = true
                release("LEFT", "no strength left")
                release("RIGHT", "no strength left")
            end
        end
    elseif limp then
        -- Let go: stay limp while falling or rolling, stand up once the body is calm.
        limp.free = limp.free or clock
        local x, y, z = nil, nil, nil
        if known then
            x, y, z = bone(ped, known.bones.pelvis)
        end
        if x and limp.x and dt > 0.002 then
            local v = dist(x, y, z, limp.x, limp.y, limp.z) / dt
            limp.calm = v < 0.6 and limp.calm + dt or 0.0
        end
        limp.x, limp.y, limp.z = x, y, z
        if not limp.asked then
            if limp.calm > 0.25 or clock - limp.free > 6.0 then
                limp.asked = clock                              -- the game now gets you up itself
                call("PED::_UNBLOCK_PED_GETUP", "h->", ped)
                if not block_works or limp.long then
                    ask_ragdoll(ped, 2, 300)                    -- try to swap the long ragdoll for a short one
                end
            elseif clock >= (limp.block_at or 0.0) then
                limp.block_at = clock + 0.4
                block_getup(ped)                                -- still rolling or falling
            end
        elseif not is_down(ped) then
            log(string.format("got up by itself after %.1f s", clock - limp.asked))
            limp = nil
        elseif clock - limp.asked > 3.5 then
            log("had to be forced up")
            force_up()
        end
    end

    state = parts.l_hand and parts.chest and "ready" or "press HOME in an open spot to find your hands"
end

vise.on_tick(function(dt)
    local ok, err = pcall(tick, dt)
    if not ok then
        run, grips, arms.over = nil, {}, nil
        pcall(un_nail, "LEFT")
        pcall(un_nail, "RIGHT")
        pcall(force_up)
        pcall(shield_off)
        pcall(unmute)
        log("SCRIPT ERROR " .. tostring(err))
    end
end)

local function describe(label)
    local g = grips[label]
    if g then
        return string.format("%s: %s  gap %.2f m  pull %.0f N", label, g.state, g.gap, g.pull)
    elseif held[label] then
        return label .. ": SEARCHING  " .. why_not[label]
    end
    return label .. ": idle"
end

---------------------------------------------------------------------------------------------------
-- THE LOOK. Everything is laid out for a 1080p screen and scales with it.
---------------------------------------------------------------------------------------------------
local ui = {
    ink = { 0.082, 0.044, 0.135 },       -- panels
    raised = { 0.170, 0.090, 0.245 },    -- the selected row
    line = { 1.0, 1.0, 1.0 },
    white = { 1.0, 0.97, 0.96 },
    soft = { 0.76, 0.67, 0.82 },         -- secondary words
    hot = { 1.0, 0.20, 0.66 },           -- accent, from hot pink ...
    warm = { 1.0, 0.62, 0.33 },          -- ... to sunset orange
    open = 0.0, tab = 1.0, hud = 0.0, prompt = 0.0, tip = 0.0, tip_until = 0.0, row = nil, switch = {}, badge = { LEFT = 0.0, RIGHT = 0.0 },
    k = 1.0, dt = 1 / 60,
}
ui.tabs = { "Gameplay", "Controls", "Guide" }

function ui.text(x, y, words, size, color, alpha, weight, align)
    local ok, drawn = pcall(vise.ui.draw_text_px, x, y, words, size * ui.k, color[1], color[2], color[3], alpha, weight or 0, align or 0)
    if not ok or not drawn then
        vise.ui.draw_text(x, y, words, color[1], color[2], color[3], alpha)
    end
end

function ui.width(words, size, weight)
    local ok, w = pcall(vise.ui.measure_text_px, words, size * ui.k, weight or 0)
    return ok and type(w) == "number" and w > 0 and w or #words * size * ui.k * 0.52
end

function ui.box(x, y, w, h, color, alpha, round)
    vise.ui.draw_rect(x, y, w, h, color[1], color[2], color[3], alpha, round or 0.0)
end

function ui.edge(x, y, w, h, color, alpha, round, thick)
    pcall(vise.ui.draw_rect_outline, x, y, w, h, color[1], color[2], color[3], alpha, round or 0.0, thick or 1.0)
end

-- Pink to orange, left to right (0) or top to bottom (1).
function ui.glow(x, y, w, h, alpha, direction)
    local a, b = ui.hot, ui.warm
    local ok, drawn = pcall(vise.ui.draw_rect_gradient, x, y, w, h, a[1], a[2], a[3], alpha, b[1], b[2], b[3], alpha, direction or 0)
    if not ok or not drawn then
        ui.box(x, y, w, h, a, alpha)
    end
end

function ui.mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

-- Moves a value smoothly toward another, the same at every frame rate.
function ui.ease(now, want, speed)
    local v = now + (want - now) * (1.0 - math.exp(-speed * ui.dt))
    return math.abs(want - v) < 0.002 and want or v
end

function ui.panel(x, y, w, h, alpha, round)
    for i = 6, 1, -1 do                              -- a soft shadow
        local s = i * 2 * ui.k
        ui.box(x - s, y - s + 4 * ui.k, w + 2 * s, h + 2 * s, { 0, 0, 0 }, 0.035 * alpha, round + s)
    end
    ui.box(x, y, w, h, ui.ink, 0.95 * alpha, round)
    ui.edge(x, y, w, h, ui.line, 0.08 * alpha, round, 1.0)
end

-- A small key cap. Returns its width.
function ui.cap(x, y, words, alpha, lit, right)
    local k = ui.k
    local w = math.max(30 * k, ui.width(words, 16, 1) + 20 * k)
    x = right and x - w or x
    ui.box(x, y, w, 28 * k, lit and ui.hot or ui.line, (lit and 0.22 or 0.09) * alpha, 7 * k)
    ui.edge(x, y, w, 28 * k, lit and ui.hot or ui.line, (lit and 0.9 or 0.16) * alpha, 7 * k, 1.0)
    ui.text(x + w / 2, y + 4.5 * k, words, 16, ui.white, alpha, 1, 1)
    return w
end

-- Key caps in a row, right edge at x. "+" and other joining words stay plain.
function ui.caps(x, y, list, alpha)
    for i = #list, 1, -1 do
        local words = list[i]
        if words == "+" or words == "or" then
            ui.text(x - 7 * ui.k, y + 5 * ui.k, words, 15, ui.soft, alpha, 0, 2)
            x = x - ui.width(words, 15) - 14 * ui.k
        else
            x = x - ui.cap(x, y, words, alpha, false, true)
        end
    end
end

-- The sunset over the water at the top of the menu, painted from plain shapes.
ui.focus = {}                                           -- how far each row is opened
ui.name = "Vice Grip"                                   -- the title, if its picture is missing

-- The title is a picture (vice_grip/title.png). Plain text takes over if it is not there.
function ui.title(x, y, alpha)
    local k = ui.k
    local ok, drawn = pcall(function()
        return vise.ui.draw_image("vice_grip/title.png", math.floor(x - 10 * k + 0.5), math.floor(y + 15 * k + 0.5),
            math.floor(278 * k + 0.5), math.floor(67.5 * k + 0.5), 1.0, 1.0, 1.0, alpha)
    end)
    if ok and drawn then
        ui.no_title = nil
        return
    end
    ui.no_title = ui.no_title or ui.now
    if ui.now - ui.no_title > 0.5 then                   -- it may only be loading still
        ui.text(x, y + 28 * k, ui.name, 38, ui.white, alpha, 2, 0)
    end
end
ui.sky = { { 0.00, 0.17, 0.07, 0.36 }, { 0.38, 0.50, 0.13, 0.52 }, { 0.70, 0.96, 0.30, 0.56 }, { 1.00, 1.00, 0.63, 0.36 } }
function ui.sky_color(t)
    for i = 2, #ui.sky do
        local p, q = ui.sky[i - 1], ui.sky[i]
        if t <= q[1] or i == #ui.sky then
            return ui.mix({ p[2], p[3], p[4] }, { q[2], q[3], q[4] }, math.max(0.0, math.min(1.0, (t - p[1]) / (q[1] - p[1]))))
        end
    end
end

-- One strip of the picture, a little darker toward the left so the title stands out.
function ui.strip(x, y, w, h, color, alpha)
    local left = ui.mix(color, { 0.16, 0.05, 0.30 }, 0.55)
    local ok, drawn = pcall(vise.ui.draw_rect_gradient, x, y, w, h, left[1], left[2], left[3], alpha, color[1], color[2], color[3], alpha, 0)
    if not ok or not drawn then
        ui.box(x, y, w, h, color, alpha)
    end
end

function ui.palm(x, y, height, lean, alpha, phase)
    local k, dark = ui.k, { 0.15, 0.04, 0.22 }
    local sway = math.sin(ui.now * 0.9 + phase) * 1.6 * k
    local function line(x1, y1, x2, y2, thick)
        pcall(vise.ui.draw_line, x1, y1, x2, y2, dark[1], dark[2], dark[3], alpha, thick)
    end
    local px, py = x, y
    for i = 1, 8 do                                      -- the trunk, bent like palms are
        local t = i / 8
        local nx, ny = x + lean * t * t + sway * t, y - height * t
        line(px, py, nx, ny + 0.5, (4.2 - 1.8 * t) * k)
        px, py = nx, ny
    end
    -- Leaves: out, then down under their own weight. Each is widest in the middle.
    for i, f in ipairs({ { -1.0, 0.10 }, { -0.92, -0.55 }, { -0.50, -1.0 }, { 0.10, -1.05 }, { 0.62, -0.90 }, { 0.98, -0.40 }, { 0.92, 0.22 }, { -0.66, 0.50 } }) do
        local size = height * 0.40
        local wave = sway * 0.6 + math.sin(ui.now * 1.3 + i) * 0.5 * k
        local lx, ly = px, py
        for j = 1, 9 do
            local t = j / 9
            local nx, ny = px + f[1] * size * t + wave * t, py + f[2] * size * 0.60 * t + size * 0.62 * t * t
            line(lx, ly, nx, ny, (1.0 + 4.2 * math.sin(math.pi * math.min(1.0, t * 0.92 + 0.08))) * height / 74)
            lx, ly = nx, ny
        end
    end
end

function ui.sunset(x, y, w, h, alpha, round)
    local k = ui.k
    local sea = h * 0.74                                 -- where the water starts
    local step = math.max(1.0, math.floor(2 * k + 0.5))
    local top = 0.0
    while top < sea do
        local tall = math.min(step, sea - top)
        local inset = 0.0
        if top < round then                              -- follows the round corners of the panel
            local d = round - top - tall * 0.5
            inset = round - math.sqrt(math.max(0.0, round * round - d * d))
        end
        ui.strip(x + inset, y + top, w - 2 * inset, tall, ui.sky_color(top / sea), alpha)
        top = top + tall
    end
    local sx, sy, sr = x + w - 142 * k, y + sea - 12 * k, 31 * k
    for i = 4, 1, -1 do                                  -- the glow around the sun
        local g = sr + i * 8 * k
        ui.box(sx - g, sy - g, 2 * g, 2 * g, { 1.0, 0.75, 0.50 }, 0.07 * alpha, g)
    end
    ui.box(sx - sr, sy - sr, 2 * sr, 2 * sr, { 1.0, 0.89, 0.66 }, alpha, sr)
    top = sea
    while top < h + 26 * k do                            -- the water, fading into the panel
        local t = (top - sea) / (h + 26 * k - sea)
        ui.strip(x, y + top, w, math.min(step, h + 26 * k - top), ui.mix({ 0.66, 0.19, 0.47 }, ui.ink, math.min(1.0, t * 1.25)), alpha)
        top = top + step
    end
    for i = 0, 5 do                                      -- sunlight on the water
        local wide = (50 - i * 6 + math.sin(ui.now * 1.7 + i * 1.9) * 7) * k
        ui.box(sx - wide / 2 + math.sin(ui.now * 0.8 + i) * 3 * k, y + sea + (3 + i * 6) * k, wide, 2 * k, { 1.0, 0.80, 0.55 },
            (0.75 - i * 0.12) * alpha, 1 * k)
    end
    ui.palm(x + w - 66 * k, y + sea + 5 * k, 74 * k, -10 * k, alpha, 0.0)
    ui.palm(x + w - 38 * k, y + sea + 7 * k, 52 * k, 6 * k, alpha, 1.4)
end

function ui.menu()
    ui.open = ui.ease(ui.open, menu.open and 1.0 or 0.0, menu.open and 14 or 20)
    if ui.open <= 0.004 then
        ui.row = nil
        return
    end
    local a, k = ui.open, ui.k
    local w, h, pad = 560 * k, 700 * k, 28 * k
    local x, y = ui.vw - w - 64 * k + (1.0 - a) * 36 * k, (ui.vh - h) / 2
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    ui.panel(x, y, w, h, a, 22 * k)
    -- The artwork (vice_grip/panel.png). The painted sunset takes over if it is not there.
    local ok, art = pcall(function()
        return vise.ui.draw_image("vice_grip/panel.png", x, y, w, h, 1.0, 1.0, 1.0, a)
    end)
    art = ok and art
    if not art then
        ui.sunset(x + 1, y + 1, w - 2, 118 * k, a, 21 * k)
    end
    -- Controls and Guide use the full width, so the picture steps back there.
    ui.veil = ui.ease(ui.veil or 0.0, menu.tab == 1 and 0.0 or 1.0, 14)
    if art and ui.veil > 0.004 then
        pcall(vise.ui.draw_image, "vice_grip/veil.png", x, y + 124 * k, w, h - 124 * k, 1.0, 1.0, 1.0, ui.veil * a)
    end
    ui.edge(x - 1 * k, y - 1 * k, w + 2 * k, h + 2 * k, ui.hot, 0.95 * a, 23 * k, 2.5 * k)
    ui.title(x + pad, y, a)
    ui.box(x + pad + 1 * k, y + 98 * k, 8 * k, 8 * k, MOD.on and ui.warm or ui.soft, a, 4 * k)
    ui.text(x + pad + 17 * k, y + 91 * k, MOD.on and "Active" or "Off", 17, ui.white, a, 1, 0)

    -- Tabs, with an underline that slides along
    local tx, spots = x + pad, {}
    for i, name in ipairs(ui.tabs) do
        local tw = ui.width(name, 18, 1)
        ui.text(tx, y + 138 * k, name, 18, i == menu.tab and ui.white or ui.soft, a, 1, 0)
        spots[i] = { tx, tw }
        tx = tx + tw + 30 * k
    end
    ui.tab = ui.ease(ui.tab, menu.tab, 16)
    local low = math.max(1, math.min(#spots, math.floor(ui.tab)))
    local high = math.min(#spots, low + 1)
    local part = ui.tab - low
    ui.box(x + pad, y + 169 * k, w - 2 * pad, 1.0, ui.line, 0.10 * a)
    ui.glow(spots[low][1] + (spots[high][1] - spots[low][1]) * part, y + 167 * k,
        spots[low][2] + (spots[high][2] - spots[low][2]) * part, 3 * k, a, 0)

    local top = y + 184 * k
    local function highlight(ry, height, wide)
        ui.row = ui.row and ui.ease(ui.row, ry - y, 22) or ry - y
        ui.box(x + 14 * k, y + ui.row, (wide or w - 28 * k), height, ui.raised, 0.92 * a, 10 * k)
        ui.glow(x + 21 * k, y + ui.row + 13 * k, 3 * k, height - 26 * k, a, 1)
    end

    if menu.tab == 1 then
        local rh = 68 * k
        local now = options[menu.row]
        ui.wide = ui.ease(ui.wide or 0.0, 92 * k + math.max(ui.width(now.label, 20, 1), ui.width(now.about, 15)), 18)
        highlight(top + (menu.row - 1) * rh, rh - 6 * k, ui.wide + 12 * k)
        for i, o in ipairs(options) do
            local ry = top + (i - 1) * rh
            local dim = (MOD.on or i == 1 or i == 6) and 1.0 or 0.42
            -- The switch: colour and position both say whether it is on.
            local t = ui.ease(ui.switch[i] or (o.on and 1.0 or 0.0), o.on and 1.0 or 0.0, 18)
            ui.switch[i] = t
            local sx, sy = x + pad + 6 * k, ry + 18 * k
            ui.box(sx, sy, 46 * k, 26 * k, ui.mix({ 0.29, 0.21, 0.37 }, ui.hot, t), a * dim, 13 * k)
            ui.box(sx + (3 + 20 * t) * k, sy + 3 * k, 20 * k, 20 * k, ui.white, a * dim, 10 * k)
            -- The chosen row lifts its name and says what it does.
            local f = ui.ease(ui.focus[i] or 0.0, i == menu.row and 1.0 or 0.0, 18)
            ui.focus[i] = f
            ui.text(sx + 60 * k, ry + (18 - 10 * f) * k, o.label, 20, ui.white, a * dim, 1, 0)
            if f > 0.02 then
                ui.text(sx + 60 * k, ry + 35 * k, o.about, 15, ui.soft, a * dim * f * f, 0, 0)
            end
        end
    elseif menu.tab == 2 then
        local ry, row = top + 4 * k, 0
        local places = {}
        for i, b in ipairs(binds) do
            if i == 1 or b.pad ~= binds[i - 1].pad then
                ry = ry + (i == 1 and 0 or 12 * k)
                table.insert(places, { ry, b.pad and "Controller" or "Keyboard" })
                ry = ry + 30 * k
            end
            places[b] = ry
            ry = ry + 50 * k
        end
        local reset = ry + 14 * k
        highlight(menu.row > #binds and reset or places[binds[menu.row]], 46 * k)
        for _, p in ipairs(places) do
            ui.text(x + pad + 6 * k, p[1] + 4 * k, p[2], 15, ui.warm, a, 1, 0)
        end
        for _, b in ipairs(binds) do
            row = places[b]
            ui.text(x + pad + 6 * k, row + 10 * k, b.label, 19, ui.white, a, 0, 0)
            local picking = menu.pick == b
            ui.cap(x + w - pad - 6 * k, row + 9 * k, picking and (b.pad and "Press a button" or "Press a key") or shown_name(b),
                a * (picking and 0.72 + 0.28 * math.sin(ui.now * 6.0) or 1.0), picking, true)
        end
        ui.text(x + pad + 6 * k, reset + 10 * k, "Reset to default", 19, ui.white, a, 0, 0)
    else
        ui.row = nil
        local keys = menu.keys
        local hold = pad_name(HOLD_PAD.value)
        local list = {
            { "Grab with the left hand", keys and { shown_name(LEFT_KEY) } or { hold, "+", shown_name(LEFT_PAD) } },
            { "Grab with the right hand", keys and { shown_name(RIGHT_KEY) } or { hold, "+", shown_name(RIGHT_PAD) } },
            { "Let go", { keys and "Release the key" or "Release the trigger" } },
            { "Move or pull the left arm", keys and { "W A S D" } or { "Left stick" } },
            { "Move or pull the right arm", keys and { "Arrow keys" } or { "Right stick" } },
            { "Climb over a ledge", { "Keep pulling up" } },
            { "Look around while climbing", keys and { "Mouse" } or { pad_name("R3") } },
            { "Open this menu", keys and { "F1" } or { hold, "+", "D-pad up" } },
        }
        for i, line in ipairs(list) do
            local ry = top + 4 * k + (i - 1) * 50 * k
            if i > 1 then
                ui.box(x + pad, ry - 1, w - 2 * pad, 1.0, ui.line, 0.06 * a)
            end
            ui.text(x + pad + 6 * k, ry + 13 * k, line[1], 18, ui.white, a, 0, 0)
            ui.caps(x + w - pad - 6 * k, ry + 11 * k, line[2], a)
        end
    end

    -- Footer: what the buttons do here, or a message
    local fy = y + h - 58 * k
    ui.box(x + pad, fy, w - 2 * pad, 1.0, ui.line, 0.10 * a)
    if menu.hint ~= "" or menu.pick then
        ui.text(x + w / 2, fy + 19 * k, menu.hint ~= "" and menu.hint
            or string.format("Backspace cancels, or wait %d s", math.ceil(math.max(0.0, 10.0 - (clock - menu.since)))), 17, ui.warm, a, 1, 1)
        return
    end
    local fx = x + pad
    local help = menu.keys and { { "Arrows", "Move" }, { "Enter", "Select" }, { "Backspace", "Close" } }
        or { { "D-pad", "Move" }, { pad_name("CROSS"), "Select" }, { pad_name("CIRCLE"), "Close" } }
    for _, p in ipairs(help) do
        fx = fx + ui.cap(fx, fy + 15 * k, p[1], a, false, false) + 9 * k
        ui.text(fx, fy + 20 * k, p[2], 16, ui.soft, a, 0, 0)
        fx = fx + ui.width(p[2], 16) + 20 * k
    end
end

-- A floating line of words above the hands display.
function ui.pill(cy, words, alpha, lit, cap)
    local k = ui.k
    local cw = cap and math.max(30 * k, ui.width(cap, 16, 1) + 20 * k) + 10 * k or 0
    local tw = ui.width(words, 18, 1)
    local w = tw + cw + 40 * k
    local x = (ui.vw - w) / 2
    ui.panel(x, cy, w, 44 * k, alpha, 22 * k)
    if lit then
        ui.edge(x, cy, w, 44 * k, ui.hot, 0.85 * alpha, 22 * k, 1.5)
    end
    if cap then
        ui.cap(x + 16 * k, cy + 8 * k, cap, alpha, false, false)
    end
    ui.text(x + 20 * k + cw, cy + 10.5 * k, words, 18, ui.white, alpha, 1, 0)
end

-- The hands and the strength that is left, in one piece at the bottom of the screen.
function ui.hands()
    local k = ui.k
    local hanging = grips.LEFT or grips.RIGHT
    local want = MOD.on and (hanging or not ENDLESS.on and stamina < 99.5) and 1.0 or 0.0
    ui.hud = ui.ease(ui.hud, want, want > 0 and 14 or 5)
    local a = ui.hud
    local bottom = ui.vh - 92 * k
    if a > 0.004 then
        local w, h = (ENDLESS.on and 100 or 372) * k, 52 * k
        local x, y = (ui.vw - w) / 2, bottom - h + (1.0 - a) * 12 * k
        ui.panel(x, y, w, h, a, 26 * k)
        for i, side in ipairs(SIDES) do
            local g = grips[side.label]
            local on = g and g.state == "GRIPPING"
            local t = ui.ease(ui.badge[side.label], on and 1.0 or 0.0, 20)
            ui.badge[side.label] = t
            local bx, by, s = i == 1 and x + 8 * k or x + w - 44 * k, y + 8 * k, 36 * k
            ui.box(bx, by, s, s, ui.mix({ 0.22, 0.14, 0.30 }, i == 1 and ui.hot or ui.warm, t), a, s / 2)
            if not on and held[side.label] and hanging then           -- reaching: a ring
                ui.edge(bx, by, s, s, i == 1 and ui.hot or ui.warm, a, s / 2, 2.0)
            end
            ui.text(bx + s / 2, by + 7 * k, i == 1 and "L" or "R", 18, ui.mix(ui.soft, { 0.13, 0.03, 0.13 }, t), a, 2, 1)
        end
        if not ENDLESS.on then
            local bw, bh = w - 120 * k, 8 * k
            local bx, by = x + 60 * k, y + (h - bh) / 2
            local f = math.max(0.0, math.min(1.0, stamina / 100.0))
            local low = exhausted or f < 0.25
            ui.box(bx, by, bw, bh, ui.line, 0.13 * a, bh / 2)
            if f > 0.01 then
                local fw = math.max(bh, bw * f)
                if low then
                    ui.box(bx, by, fw, bh, { 1.0, 0.22, 0.30 }, a * (hanging and 0.65 + 0.35 * math.sin(ui.now * 9.0) or 1.0), bh / 2)
                else                                 -- pink to orange, with round ends
                    ui.box(bx, by, bh, bh, ui.hot, a, bh / 2)
                    ui.box(bx + fw - bh, by, bh, bh, ui.warm, a, bh / 2)
                    ui.glow(bx + bh / 2, by, fw - bh, bh, a, 0)
                end
            end
        end
    end

    -- Hints above it
    local ledge = MOD.on and arms.active and (arms.over or arms.top_near)
    ui.prompt = ui.ease(ui.prompt, ledge and 1.0 or 0.0, 14)
    if ledge then
        ui.prompt_words = arms.over and "Climbing over" or "Keep pulling up to climb over"
    end
    local camera = MOD.on and arms.active and vise.input.pad_connected()
    if camera and (ui.camera ~= arms.camera or not ui.was_active) then
        ui.tip_until = ui.now + 3.5                  -- only when it starts or changes, not all the time
    end
    ui.camera, ui.was_active = arms.camera, camera
    ui.tip = ui.ease(ui.tip, camera and ui.now < ui.tip_until and not ledge and 1.0 or 0.0, 12)
    local cy = bottom - (52 + 58) * k
    if ui.prompt > 0.004 and ui.prompt_words then
        ui.pill(cy, ui.prompt_words, ui.prompt, true)
    elseif ui.tip > 0.004 then
        ui.pill(cy, arms.camera and "Right stick: camera" or "Right stick: right arm", ui.tip, false, pad_name("R3"))
    end
    if run then                -- only the first time, while the mod learns which parts are your hands
        ui.pill(64 * k, string.format("Setting up, hands off for a moment... %d%%", setup.progress()), 1.0, false)
    elseif setup.words and clock < setup.until_time then
        ui.pill(64 * k, setup.words, 1.0, true)
    elseif MOD.on and not (parts.l_hand and parts.r_hand and parts.chest) then
        ui.pill(64 * k, "One-time setup: stand on flat, open ground and press this", 1.0, true, "HOME")
    end
end

pcall(function()
    vise.ui.on_hud(function()
        local vw, vh = vise.ui.viewport_size()
        if vw < 100 then
            vw, vh = 1920, 1080
        end
        ui.vw, ui.vh, ui.k = vw, vh, vh / 1080
        local ok, now = pcall(function()
            return vise.time.clock()
        end)
        now = ok and type(now) == "number" and now or clock
        ui.dt = math.max(0.0, math.min(0.1, now - (ui.now or now)))
        ui.now = now
        ui.hands()
        ui.menu()
        if not SHOW_DETAILS then
            return
        end
        vise.ui.draw_rect(12, 84, 560, 130 + #details * 24, 0.0, 0.0, 0.0, 0.55, 4.0)
        vise.ui.draw_text(20, 90, "VICE GRIP v39: " .. state, 0.2, 1.0, 0.4, 1.0)
        vise.ui.draw_text(20, 116, describe("LEFT"), 1.0, 1.0, 1.0, 1.0)
        vise.ui.draw_text(20, 140, describe("RIGHT"), 1.0, 1.0, 1.0, 1.0)
        vise.ui.draw_text(20, 164, string.format("stamina %.0f  using %.1f per second", stamina, drain_now), 1.0, 1.0, 1.0, 1.0)
        vise.ui.draw_text(20, 188, last_message, 0.8, 0.8, 0.8, 1.0)
        for i, line in ipairs(details) do
            vise.ui.draw_text(20, 188 + i * 24, line, 0.8, 0.8, 0.8, 1.0)
        end
    end)
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then
        return
    end
    run, grips = nil, {}
    pcall(un_nail, "LEFT")
    pcall(un_nail, "RIGHT")
    pcall(force_up)
    pcall(unprotect)
    pcall(shield_off)
    pcall(unmute)
    if arms.fist.used then
        pcall(vise.anim.pose.clear_all)
    end
    for _, a in pairs(anchors) do
        if a.h then
            local b = buffer.create(16)
            buffer.writestring(b, 0, a.h, 16)
            pcall(call, "ENTITY::DELETE_ENTITY", "buf->", b)
        end
    end
end)
