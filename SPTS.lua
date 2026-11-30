--// =====================================================================================================
--// WORST Hub (Super Power Training Simulator)
--//   * Home     : welcome line, PLAYER STATUS card (your 5 SPTS stats), 4 right-hand status cards, Discord card (Ping / FPS / Executor)
--//   * Main     : Train (Main / Sub Train, BT Chain, Death Grind, Auto Train ...), Quest (Auto Quest, Auto Claim), Teleport
--//   * Stats    : Buy (Auto Buy Multipliers), Estimate (time to reach a stat goal)
--//   * Hunt     : Kill (Auto Kill)
--//   * Shop     : Exclusive (the Shard shop, with pictures), Trade (Auto Open Packs), Collectibles (pictures + auto claim)
--//   * Players  : spectate / teleport to a player
--//   * Logs     : everything the hub did, newest first
--//   * Settings : Ui page (background, keybind, configs, FPS, Anti Afk, rejoin, server hop) + General page, Reset Script button
--// Add a tab: add a row to `navItems`, then give it an entry list in `TAB_SCRIPTS`.
--// =====================================================================================================

------------------------------------------------------------------ SPECIAL USERS
-- These user ids see the [Main] tab as [Special] (Fist Weight + Body Chains Main Trains).
-- Add one:    put  [123456789] = true,  on its own line inside the { }
-- Remove one: delete its line
local SPECIAL_IDS = {
	[2339544253] = true,
}

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local player = Players.LocalPlayer

------------------------------------------------------------------ SPTS STAT READER (read-only)
-- Reads the numbers the game already shows you (it never changes anything):
--   PlayerGui.ScreenGui.ProgressTrack_Frame.<Stat>.PercentLabel   "Next Aura: 4.668K/10K (46%)"  (live on screen)
--   PlayerGui.ScreenGui.MenuFrame.InfoFrame.FSTxt ...              "Fist Strength : 4.668K"        (the stats menu)
local SPTS = {}
SPTS.STATS = {
	{ key = "FS", short = "FS", caption = "FIST STRENGTH",  track = "FistStrength" },
	{ key = "BT", short = "BT", caption = "BODY TOUGHNESS", track = "BodyToughness" },
	{ key = "MS", short = "MS", caption = "MOVEMENT SPEED", track = "MovementSpeed" },
	{ key = "JF", short = "JF", caption = "JUMP FORCE",     track = "JumpForce" },
	{ key = "PP", short = "PP", caption = "PSYCHIC POWER",  track = "PsychicPower" },
}
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local SPTS_SUFFIX = { K = 1e3, M = 1e6, B = 1e9, T = 1e12, Qa = 1e15, Qi = 1e18, Sx = 1e21,
	Sp = 1e24, Oc = 1e27, No = 1e30, Dc = 1e33 }
local SPTS_ORDER = { { 1e33, "Dc" }, { 1e30, "No" }, { 1e27, "Oc" }, { 1e24, "Sp" }, { 1e21, "Sx" }, { 1e18, "Qi" },
	{ 1e15, "Qa" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }

-- "4.668K" -> 4668, "1e15" -> 1e15, "2,500" -> 2500
function SPTS.parse(s)
	if not s then return nil end
	s = tostring(s):gsub("<[^>]->", ""):gsub(",", ""):gsub("%s", "")
	local num, suf = s:match("^([%d%.]+[eE]?[%+%-]?%d*)(%a*)$")
	num = tonumber(num)
	if not num then return nil end
	if suf ~= "" then
		local m = SPTS_SUFFIX[suf]
		if not m then return nil end
		num = num * m
	end
	return num
end

-- 4668 -> "4.67K"
function SPTS.fmt(n)
	if not n then return "--" end
	local a = math.abs(n)
	for _, u in ipairs(SPTS_ORDER) do
		if a >= u[1] then return string.format("%.3g%s", n / u[1], u[2]) end
	end
	return tostring(math.floor(n + 0.5))
end

local function sptsText(parent, name)
	local l = parent and parent:FindFirstChild(name)
	return (l and l:IsA("TextLabel")) and l.Text or nil
end
local function sptsFrames()
	local pg = player:FindFirstChild("PlayerGui")
	local sg = pg and pg:FindFirstChild("ScreenGui")
	local menu = sg and sg:FindFirstChild("MenuFrame")
	return sg and sg:FindFirstChild("ProgressTrack_Frame"), menu and menu:FindFirstChild("InfoFrame")
end

-- current value, next aura goal, next aura percent (any of them can be nil)
function SPTS.read(st)
	local track, info = sptsFrames()
	local cur, goal, pct
	local t = sptsText(track and track:FindFirstChild(st.track), "PercentLabel")
	if t then
		local a, b, p = t:match(":%s*([^/]+)/([^%s%(]+)%s*%(([%d%.]+)%%%)")
		cur, goal, pct = SPTS.parse(a), SPTS.parse(b), tonumber(p)
	end
	if not cur then
		local m = sptsText(info, st.key .. "Txt")
		cur = m and SPTS.parse(m:match(":%s*(.+)$"))
	end
	return cur, goal, pct
end
-- "x4" (the multiplier shown in the stats menu)
function SPTS.mult(st)
	local _, info = sptsFrames()
	return sptsText(info, st.key .. "MultiplierTxt")
end
-- "0" (from "Reputation : 0")
function SPTS.rep()
	local _, info = sptsFrames()
	local t = sptsText(info, "RepTxt")
	return t and t:match(":%s*(.+)$")
end

end
------------------------------------------------------------------ MAIN TRAIN ADVICE (read-only: it only READS your stats, it never changes the game)
-- Leg weights, in the order of the game's weight menu (WeightFrame TxtBtn2..TxtBtn10).
-- jf / ms = what the game asks for before you can wear it.  sure = how sure we are: "guess", "likely" or "sure".
-- Found a better number? Just change it here.
SPTS.LEGS = {
	{ name = "100 LB",   jf = 500,             sure = "guess" },
	{ name = "1 TON",    ms = 5e3,             sure = "guess" },
	{ name = "10 TON",   jf = 10e3,            sure = "likely" },
	{ name = "100 TON",  jf = 20e3,            sure = "likely" },
	{ name = "1K TON",   jf = 50e3,  ms = 50e3,  sure = "sure" },
	{ name = "10K TON",  jf = 250e3, ms = 250e3, sure = "sure" },
	{ name = "100K TON", jf = 1e6,   ms = 1e6,   sure = "sure" },
	{ name = "1M TON",   jf = 5e6,   ms = 5e6,   sure = "sure" },
	{ name = "10M TON",  jf = 25e6,  ms = 25e6,  sure = "sure" },
}
SPTS.mainTrain = "Movement Speed"   -- the Train tab's "Main Train" dropdown changes this
-- SUB TRAIN: only for Main Train = Body Toughness or Fist. It decides what you do AT that spot.
-- Body Toughness never uses push-ups (key 2): standing in the BT area already trains BT, so your hands are free.
--   Fist + Move/Jump -> punch (key 1) + leg weight + W / S taps + jumps   = BT, Fist, Speed and Jump all at once (BT only)
--   Fist Strength    -> punch (key 1)
--   Movement/Jump    -> leg weight that lets you move AND jump + W / S taps (you barely move) + Space
--   Psychic          -> meditate (key 3). You must sit for it, so it is the ONLY sub (no moving, no weight)
--   None             -> nothing extra (Fist main: just the fist)
SPTS.FIST_MOVE = "Fist + Move/Jump"
SPTS.MOVE_SUB = "Movement/Jump"
SPTS.SUB_OPTIONS = { "Fist + Move/Jump", "Fist Strength", "Movement/Jump", "Psychic", "Chain", "None" }   -- every option (each Main Train shows its own part)
SPTS.SUB_FOR = { ["Body Toughness"] = true, Fist = true }   -- Main Train options that have a Sub Train
SPTS.subTrain = "Fist + Move/Jump"
-- which Sub Train options each Main Train has
SPTS.SUB_BY_MAIN = {
	["Body Toughness"] = { "Fist + Move/Jump", "Fist Strength", "Movement/Jump", "Psychic", "Chain", "None" },
	Fist = { "Fist Strength", "Movement/Jump", "None" },   -- Fist Strength shows grey (it's already the Main Train)
}
-- SPECIAL: these user ids see the [Main] tab as [Special]: everything is the same, only the Main / Sub Train lists change.
SPTS.SPECIAL = SPECIAL_IDS[player.UserId] == true   -- (the list is at the very top of the script)
SPTS.SPECIAL_MODES = { "Fist Strength", "Fist Weight", "Body Toughness", "Body Chains", "Psychic", "Movement Speed", "Jump Power" }
-- [Special] Main Train -> the training it really is (its spots / stat)
SPTS.SPECIAL_MAIN = {
	["Fist Strength"] = "Fist", ["Fist Weight"] = "Fist", Fist = "Fist",
	["Body Toughness"] = "Body Toughness", ["Body Chains"] = "Body Toughness",
	Psychic = "Psychic", ["Movement Speed"] = "Movement Speed", ["Jump Power"] = "Jump Power",
}
-- [Special] Sub Train options of each Main Train (Movement Speed / Jump Power have none)
SPTS.SPECIAL_SUB = {
	["Fist Strength"] = { "Fist Strength", "Movement/Jump", "None" },   -- (Fist Strength grey: it's already the Main Train)
	-- the dumbbell works anywhere, so with Fist Weight the Sub Train decides WHERE you go:
	--   Psychic -> Psychic spot + Meditate   Body Chains -> BT area + chain   Movement/Jump / None -> Fist spot
	["Fist Weight"] = { "Fist Weight", "Psychic", "Body Chains", "Movement/Jump", "None" },   -- (Fist Weight grey: it's already the Main Train)
	["Body Toughness"] = { "Fist Strength", "Fist Weight", "Movement/Jump", "Psychic" },
	["Body Chains"] = { "Fist Weight", "None" },
	Psychic = { "Fist Weight", "None" },
}
-- EVERYONE ELSE uses the same Main Train list, but never holds two tools at once: no Fist Weight + Body Chains / Psychic,
-- the chain is only a Main Train (Body Chains has no Sub Train), Psychic has no Sub Train.
SPTS.NORMAL_SUB = {
	["Fist Strength"] = { "Fist Strength", "Movement/Jump", "None" },
	["Fist Weight"] = { "Fist Weight", "Movement/Jump", "None" },
	["Body Toughness"] = { "Fist Strength", "Fist Weight", "Movement/Jump", "Psychic" },
}
if SPTS.SPECIAL then SPTS.SUB_FOR.Psychic = true end
-- the Sub Train list of the Main Train shown now (nil = no Sub Train)
function SPTS.subList() return (SPTS.SPECIAL and SPTS.SPECIAL_SUB or SPTS.NORMAL_SUB)[SPTS.mainShown] end
-- HIDDEN UNTIL YOU HAVE THEM: Fist Weight / Body Chains only show when the tool is in your inventory AND your stat is
-- enough to use it (Fist Weight: 250T FS, the chain: 25T BT). true / false, or nil while your stats can't be read yet.
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local function hasTool(name)
	local bp, c = player:FindFirstChild("Backpack"), player.Character
	return (bp and bp:FindFirstChild(name)) ~= nil or (c and c:FindFirstChild(name)) ~= nil
end
function SPTS.canUse(what)
	local key = (what == "Fist Weight") and "FS" or "BT"
	local have
	for _, st in ipairs(SPTS.STATS) do
		if st.key == key then local ok, v = pcall(SPTS.read, st) have = ok and v or nil end
	end
	if have == nil then return nil end
	if what == "Fist Weight" then return hasTool("Fist Training2") and have >= SPTS.FIST_WEIGHTS[1] end
	return hasTool("BTWeight") and have >= 25e12
end
SPTS.hasTool = hasTool   -- (true when that tool is in your backpack or hand)
end
-- a list without what you can't use yet ("keep" stays in it: the one picked right now)
function SPTS.usable(list, keep)
	local out = {}
	for _, o in ipairs(list) do
		local gate = (o == "Fist Weight" and "Fist Weight") or (o == "Body Chains" and "Body Chains") or nil
		if not gate or o == keep or SPTS.canUse(gate) ~= false then out[#out + 1] = o end
	end
	return out
end
SPTS.mainShown = "Movement Speed"   -- what the Main Train dropdown shows ([Special] names; the same as mainTrain for everyone else)
SPTS.fistWeight = false   -- [Special] Main Train "Fist Weight": the dumbbell instead of the Fist tool
SPTS.bodyChains = false   -- [Special] Main Train "Body Chains": always the best chain you can equip
SPTS.chainFirst = true    -- [Special] Chain + Dumbbell order ("Switch Strategy" button): true = chain first (normal), false = dumbbell first
-- FIST WEIGHT (the dumbbell, tool "Fist Training2", slot 6): FS needed for Weight I..VII. The hub lifts the highest one you can.
SPTS.FIST_WEIGHTS = { 250e12, 30e15, 3e18, 300e18, 35e21, 3.5e24, 300e24 }
SPTS.ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII" }
-- [Special]: works out the real training from the Main + Sub Train (Fist Weight's Sub Train can move you to Psychic / BT)
function SPTS.applySpecial()
	local shown, sub = SPTS.mainShown, SPTS.subTrain
	SPTS.fistWeight = shown == "Fist Weight"
	SPTS.bodyChains = shown == "Body Chains" or (SPTS.fistWeight and sub == "Body Chains")
	if SPTS.fistWeight and sub == "Psychic" then
		SPTS.mainTrain = "Psychic"
	elseif SPTS.fistWeight and sub == "Body Chains" then
		SPTS.mainTrain = "Body Toughness"
	else
		SPTS.mainTrain = SPTS.SPECIAL_MAIN[shown] or "Movement Speed"
	end
end
-- LOGS: SPTS.log(kind, text) adds a line to the Logs tab (newest first). kind picks the icon:
--   stage, weight, death, quest, talk, buy, retreat, info
SPTS.logs = {}            -- { { t = os.time(), kind = "...", text = "..." }, ... } (oldest first, max LOG_MAX)
SPTS.logListeners = {}
SPTS.LOG_MAX = 200
function SPTS.log(kind, text)
	local e = { t = os.time(), kind = kind, text = tostring(text) }
	table.insert(SPTS.logs, e)
	if #SPTS.logs > SPTS.LOG_MAX then table.remove(SPTS.logs, 1) end
	for _, f in ipairs(SPTS.logListeners) do pcall(f, e) end
end
SPTS.currentSpot = nil    -- { mode = "...", name = "..." }: where Auto Train has you right now (used to explain deaths)

-- true when the Sub Train wears the leg weight and moves / jumps
function SPTS.subMoves(sub)
	sub = sub or SPTS.subTrain
	return sub == SPTS.MOVE_SUB or sub == SPTS.FIST_MOVE
end

-- TRAINING SPOTS: one list per Main Train option. at = the stat you need before the hub sends you there
-- (Body Toughness, numbers from the game's owner: real = "Req" (recommended), at = "Min" (you survive one tick: Death Grind ON
--  goes there), afk = "AFK" (you never die there: Death Grind OFF goes there).
--  Game names: 100 = Ice Pool, 10K = Fire Pool, 100K = Iceberg, 1M = Tornado, 10M = Volcano, 1B = Green Fire,
--  100B = Green BT Pool, 10T = Red BT Pool)
-- (the hub picks the LAST spot in the list you have enough for; with less than the first one, it still uses the first one).
-- Testing values - change "at" or the CFrames any time.
SPTS.MODE_KEY = { ["Movement Speed"] = "MS", ["Jump Power"] = "JF", Fist = "FS", ["Body Toughness"] = "BT", Psychic = "PP" }
SPTS.SPOTS = {
	["Movement Speed"] = {
		{ name = "Movement Speed spot", at = 0, cf = CFrame.new(-445.86761474609375, 266.22662353515625, 1451.6551513671875, 0.9992891550064087, -2.5590658481178252e-09, 0.03769897297024727, 4.660538621692467e-09, 1, -5.565562943843361e-08, -0.03769897297024727, 5.5791762321177885e-08, 0.9992891550064087) },
	},
	["Jump Power"] = {
		{ name = "Jump Power spot", at = 0, cf = CFrame.new(-460.069091796875, 261.6107177734375, 1483.9888916015625, 0.8484405279159546, -7.561325077176662e-08, -0.5292907357215881, 1.0850984466515001e-07, 1, 3.1081025753110225e-08, 0.5292907357215881, -8.380366267601858e-08, 0.8484405279159546) },
	},
	["Body Toughness"] = {
		{ name = "100 BT area", real = 100,         at = 40,    afk = 300,  cf = CFrame.new(365.3988952636719, 249.73130798339844, -444.9299011230469, 0.16098934412002563, 2.9979730697959894e-08, -0.9869561195373535, -3.048168295549658e-08, 1, 2.5403869230444798e-08, 0.9869561195373535, 2.599433202021828e-08, 0.16098934412002563) },
		{ name = "10K BT area", real = 10e3,         at = 500,   afk = 35e3,  cf = CFrame.new(358.66314697265625, 263.7174987792969, -492.30523681640625, 0.9736571907997131, -1.785441838819679e-08, 0.22801673412322998, 7.923990352765031e-10, 1, 7.49194697391431e-08, -0.22801673412322998, -7.276519653487412e-08, 0.9736571907997131) },
		{ name = "100K BT area (Igloo)", real = 100e3, at = 5e3,   afk = 360e3,  cf = CFrame.new(1634.7552490234375, 268.7886962890625, 2248.580810546875, -0.482649564743042, 8.601809753372436e-08, -0.8758135437965393, -2.4854697855403174e-08, 1, 1.119121861847816e-07, 0.8758135437965393, 7.578245231343317e-08, -0.482649564743042) },
		{ name = "1M BT area", real = 1e6,          at = 50e3,  afk = 3.6e6,  cf = CFrame.new(-2302.684326171875, 992.5628662109375, 1070.8544921875, -0.21917246282100677, -8.346239610546036e-08, 0.9756861329078674, 5.3294794355451813e-08, 1, 9.751409635327946e-08, -0.9756861329078674, 7.337139606988785e-08, -0.21917246282100677) },
		{ name = "10M BT area", real = 10e6,         at = 500e3, afk = 38e6,  cf = CFrame.new(-1986.154052734375, 714.2738037109375, -1875.56884765625, -0.12522459030151367, 1.021867390704756e-07, -0.9921284317970276, 3.808199977584081e-09, 1, 1.0251682880380031e-07, 0.9921284317970276, 9.059403893729723e-09, -0.12522459030151367) },
		{ name = "1B BT area", real = 1e9,          at = 50e6,  afk = 3.8e9,  cf = CFrame.new(-245.6688232421875, 286.7898864746094, 983.9356079101562, -0.9992689490318298, 4.152802262069599e-07, 0.038231078535318375, 5.846742965331941e-07, 1, 0.0000044196144699526485, -0.038231078535318375, 0.0000044387361413100734, -0.9992689490318298) },
		{ name = "100B BT area", real = 100e9,        at = 5e9,   afk = 380e9,  cf = CFrame.new(-275.1102294921875, 281.4194030761719, 993.6593017578125, -0.7065390944480896, 2.836717349907758e-08, 0.7076740264892578, -1.3914760010891314e-08, 1, -5.397753000124794e-08, -0.7076740264892578, -4.798435071506901e-08, -0.7065390944480896) },
		{ name = "10T BT area", real = 10e12,         at = 500e9, afk = 38e12, cf = CFrame.new(-281.7051696777344, 281.4198913574219, 1010.7372436523438, -0.8232418298721313, 4.433037759099534e-08, 0.5676908493041992, -1.911399571952188e-08, 1, -1.058072740534044e-07, -0.5676908493041992, -9.795581235039208e-08, -0.8232418298721313) },
	},
	Fist = {
		{ name = "100 FS area",  at = 100,   cf = CFrame.new(434.526123046875, 249.18885803222656, 989.2938232421875, -0.7952089905738831, -7.408980451373282e-08, 0.6063354015350342, -7.372101862301861e-08, 1, 2.550764044428888e-08, -0.6063354015350342, -2.4415760080387372e-08, -0.7952089905738831) },
		{ name = "100K FS area", at = 100e3, cf = CFrame.new(-2277.75439453125, 1943.3721923828125, 1055.758056640625, -0.8072282671928406, 7.91422039014833e-08, -0.590239405632019, 6.769670335415867e-08, 1, 4.150097510091655e-08, 0.590239405632019, -6.456501111529178e-09, -0.8072282671928406) },
		{ name = "1B FS area",   at = 1e9,    cf = CFrame.new(1175.86376953125, 4789.2919921875, -2292.242919921875, 0.6040416955947876, -8.034231768760947e-08, -0.7969527244567871, -3.657450342586799e-09, 1, -1.0358402846577519e-07, 0.7969527244567871, 6.548388853389042e-08, 0.6040416955947876) },
		{ name = "100B FS area", at = 100e9,  cf = CFrame.new(1380.1976318359375, 9274.3681640625, 1647.2611083984375, 0.9998252391815186, -1.478908884244845e-09, 0.01869574375450611, 3.917909052741919e-10, 1, 5.815154935362443e-08, -0.01869574375450611, -5.81340593441837e-08, 0.9998252391815186) },
		{ name = "10T FS area",  at = 10e12,  cf = CFrame.new(-332.7669372558594, 15709.26953125, -38.104576110839844, -0.8209667205810547, 5.377710010634473e-08, 0.5709760785102844, 4.082184901221808e-08, 1, -3.54896165788432e-08, -0.5709760785102844, -5.827497151500438e-09, -0.8209667205810547) },
	},
	Psychic = {
		{ name = "1M Psychic area",   at = 1e6,    cf = CFrame.new(-2531.962158203125, 5486.89306640625, -535.586181640625, 0.23920510709285736, 0.011279427446424961, 0.9709035158157349, 2.292190222352719e-11, 0.9999325275421143, -0.011616670526564121, -0.9709690809249878, 0.0027787669096142054, 0.23918896913528442) },
		{ name = "1B Psychic area",   at = 1e9,    cf = CFrame.new(-2562.392333984375, 5500.9541015625, -445.9342041015625, -0.7236263751983643, 1.0341241107880705e-07, 0.690191924571991, 2.762233464181918e-08, 1, -1.2087096479262982e-07, -0.690191924571991, -6.840070199132242e-08, -0.7236263751983643) },
		{ name = "1T Psychic area",   at = 1e12,   cf = CFrame.new(-2582.4892578125, 5516.4521484375, -496.24163818359375, 0.2731572985649109, 2.4962242051174144e-08, 0.9619693756103516, -1.7705903410103474e-09, 1, -2.544633126433382e-08, -0.9619693756103516, 5.247597467672449e-09, 0.2731572985649109) },
		{ name = "1Qa Psychic area",  at = 1e15,   cf = CFrame.new(-2545.40966796875, 5412.46337890625, -495.148681640625, -0.3961786925792694, -2.803849952215387e-08, -0.9181734323501587, -2.8428791765122696e-08, 1, -1.827064366466402e-08, 0.9181734323501587, 1.8864120931993966e-08, -0.3961786925792694) },
		{ name = "100Qa Psychic area", at = 100e15, cf = CFrame.new(-2566.296630859375, 5517.9736328125, -548.0701293945312, -0.6863207221031189, -5.6795464331571566e-08, -0.7272989749908447, 5.638788547202012e-09, 1, -8.341202573092232e-08, 0.7272989749908447, -6.134848717920249e-08, -0.6863207221031189) },
		{ name = "10Qi Psychic area", at = 10e18,  cf = CFrame.new(-2599.36962890625, 5517.5126953125, -450.9493408203125, -0.42007943987846375, 3.483572186269157e-08, -0.9074873328208923, 6.323393475504702e-10, 1, 3.809429216516946e-08, 0.9074873328208923, 1.5428788913141034e-08, -0.42007943987846375) },
		{ name = "1Sx Psychic area",  at = 1e21,   cf = CFrame.new(-2597.354248046875, 5553.58349609375, -554.2191162109375, -0.5275428891181946, -2.5607540976579912e-08, -0.849528431892395, -9.320413596469734e-08, 1, 2.7734959218150834e-08, 0.849528431892395, 9.381093946103647e-08, -0.5275428891181946) },
		{ name = "250Sx Psychic area", at = 250e21, cf = CFrame.new(-2631.37646484375, 5570.654296875, -422.435546875, 0.31996044516563416, 3.954846761189401e-08, -0.9474309086799622, -4.624658700436157e-08, 1, 2.612474325758285e-08, 0.9474309086799622, 3.545656213077564e-08, 0.31996044516563416) },
		{ name = "60Sp Psychic area", at = 60e24,  cf = CFrame.new(-2629.18505859375, 5550.43310546875, -503.2735290527344, -0.31465035676956177, -2.33671269000979e-08, -0.9492076635360718, -1.74567382771329e-08, 1, -1.883082134668257e-08, 0.9492076635360718, 1.0644944481441598e-08, -0.31465035676956177) },
		{ name = "150Oc Psychic area", at = 150e27, cf = CFrame.new(-2741.880615234375, 5630.5556640625, -548.2213134765625, -0.36389607191085815, -3.371819934372411e-09, -0.9314395785331726, -2.4018483202326024e-08, 1, 5.763563848404374e-09, 0.9314395785331726, 2.446910407627456e-08, -0.36389607191085815) },
	},
}
local SPTS_STAT_NAME = { MS = "Movement Speed", JF = "Jump Force", FS = "Fist Strength", BT = "Body Toughness", PP = "Psychic Power" }

-- current value of one stat ("JF", "MS" ...) or nil
local function sptsStat(key)
	for _, st in ipairs(SPTS.STATS) do
		if st.key == key then
			local ok, cur = pcall(SPTS.read, st)
			return ok and cur or nil
		end
	end
end

-- Works out the best leg weight you can wear now and what the next one needs.
-- Returns { best = "...", next = "...", short = "..." } or nil when your stats can't be read yet.
-- Training mode -> { idx = highest spot that is safe, retryAt = stat value }: set when you die at a spot.
SPTS.spotCap = {}

-- Picks the training spot for a Main Train option from your stat.
-- Returns { spot = {...}, nextSpot = {...} or nil, have = number, key = "BT" ..., best = "...", next = "..." } or nil.
-- BODY TOUGHNESS has two ways to pick the area (the "Death Grind" toggle under Main Train):
--   Death Grind ON  : an area from its "at" number (= the owner's "Min": you survive one tick; you die now and then, that's the point)
--   Death Grind OFF : an area only from its "afk" number (= the owner's "AFK") - there you don't die. Low HP -> one area back.
SPTS.deathGrind = true
SPTS.SAFE_X = 3   -- CHAINS only (no AFK numbers for chains yet): Death Grind OFF = 3x the chain's recommended
-- BT CHAINS (new game system): hold the chain tool (slot 5), THEN RemoteEvent "BTWeight_Request" n starts chain n (the game answers
-- "OnEquipBTWeight" with the chain's weight, Chain 1 = 25T). A chain multiplies BT gains a LOT (100 BT area: 40.96K -> 12.29B a tick)
-- but every BT area's recommended BT goes way up. Unequipping the chain tool ends it.
SPTS.chain = 1   -- which chain (the "BT Chain" dropdown); it is only used while Sub Train = "Chain"
-- No chain can be equipped under 25T Body Toughness.
SPTS.CHAIN_MIN = 25e12
-- true while a chain is used: Main Train Body Toughness + Sub Train "Chain" + enough BT for the chain's first area
-- (Death Grind ON: its recommended, OFF: 3x it; never under CHAIN_MIN). Under that, BT is trained normally without the chain.
-- the name of what you train, for status lines ("Fist Weight" instead of "Fist", "Body Chains" with a chain)
function SPTS.modeName(mode)
	if mode == "Fist" and SPTS.fistWeight then return "Fist Weight" end
	if mode == "Body Toughness" and SPTS.chainActive and SPTS.chainActive(mode) then return "Body Chains (Chain " .. tostring(SPTS.chain) .. ")" end
	return mode
end
-- the highest chain your BT is enough for (Death Grind ON: its first area's number, OFF: 3x it; never under CHAIN_MIN). 0 = none
function SPTS.bestChain()
	local bt = sptsStat("BT")
	if not (bt and SPTS.CHAIN_REAL) then return 0 end
	local best = 0
	for n, t in ipairs(SPTS.CHAIN_REAL) do
		local first = t["100 BT area"]
		if first and bt >= math.max(SPTS.deathGrind and first or first * SPTS.SAFE_X, SPTS.CHAIN_MIN) then best = n end
	end
	return best
end
function SPTS.chainActive(mode)
	do
		-- "Body Chains": the highest chain your BT is enough for (same rule as below), no chain under Chain 1
		if not ((mode or SPTS.mainTrain) == "Body Toughness" and SPTS.bodyChains) then return false end
		local best = SPTS.bestChain()
		if best == 0 then return false end
		SPTS.chain = best
		return true
	end
	if not ((mode or SPTS.mainTrain) == "Body Toughness" and SPTS.subTrain == "Chain" and SPTS.chain > 0) then return false end
	local t = SPTS.CHAIN_REAL and SPTS.CHAIN_REAL[SPTS.chain]
	local first = t and t["100 BT area"]
	if not first then return false end
	local need = math.max(SPTS.deathGrind and first or first * SPTS.SAFE_X, SPTS.CHAIN_MIN)
	local bt = sptsStat("BT")
	return bt ~= nil and bt >= need
end
SPTS.CHAIN_REAL = {
	-- recommended BT of every area per chain stage (from the game's owner). Chain 2-4 are not tested in-game yet.
	[1] = { ["100 BT area"] = 25e12, ["10K BT area"] = 66.25e12, ["100K BT area (Igloo)"] = 175.5e12, ["1M BT area"] = 465.2e12,
		["10M BT area"] = 1.232e15, ["1B BT area"] = 3.267e15, ["100B BT area"] = 8.657e15, ["10T BT area"] = 22.94e15 },
	[2] = { ["100 BT area"] = 60e15, ["10K BT area"] = 159e15, ["100K BT area (Igloo)"] = 421.3e15, ["1M BT area"] = 1.116e18,
		["10M BT area"] = 2.958e18, ["1B BT area"] = 7.841e18, ["100B BT area"] = 20.77e18, ["10T BT area"] = 55.06e18 },
	[3] = { ["100 BT area"] = 150e18, ["10K BT area"] = 397.5e18, ["100K BT area (Igloo)"] = 1.053e21, ["1M BT area"] = 2.791e21,
		["10M BT area"] = 7.397e21, ["1B BT area"] = 19.60e21, ["100B BT area"] = 51.94e21, ["10T BT area"] = 137.6e21 },
	[4] = { ["100 BT area"] = 399.9e21, ["10K BT area"] = 1.059e24, ["100K BT area (Igloo)"] = 2.808e24, ["1M BT area"] = 7.443e24,
		["10M BT area"] = 19.72e24, ["1B BT area"] = 52.27e24, ["100B BT area"] = 138.5e24, ["10T BT area"] = 367.0e24 },
}
-- the recommended BT of a spot (with your chain, if one is on)
function SPTS.spotReal(mode, s)
	local ch = mode == "Body Toughness" and SPTS.chainActive(mode) and SPTS.CHAIN_REAL[SPTS.chain]
	if ch then return ch[s.name] end
	return s.real
end
function SPTS.spotNeed(mode, s)
	local ch = mode == "Body Toughness" and SPTS.chainActive(mode) and SPTS.CHAIN_REAL[SPTS.chain]
	if ch and ch[s.name] then   -- with a chain: Death Grind ON = from the recommended, OFF = SAFE_X x the recommended
		return SPTS.deathGrind and ch[s.name] or ch[s.name] * SPTS.SAFE_X
	end
	if mode == "Body Toughness" and not SPTS.deathGrind and s.afk then return s.afk end   -- the area's AFK number (never dies there)
	if mode == "Body Toughness" and not SPTS.deathGrind and s.real then return s.real * SPTS.SAFE_X end   -- (fallback: no afk number)
	return s.at
end
function SPTS.spotAdvice(mode)
	mode = mode or SPTS.mainTrain
	local list, key = SPTS.SPOTS[mode], SPTS.MODE_KEY[mode]
	if not (list and key) then return nil end
	local have = sptsStat(key)
	if not have then return nil end
	local idx = 1
	for i, s in ipairs(list) do
		if have >= SPTS.spotNeed(mode, s) then idx = i end
	end
	-- you died at a spot: stay below it until the stat has grown (no death grinding)
	local cap = SPTS.spotCap[mode]
	local blockedSpot = cap and list[cap.idx + 1]
	if cap and blockedSpot and blockedSpot.real and have >= blockedSpot.real and not SPTS.chainActive(mode) then
		SPTS.spotCap[mode] = nil   -- (you're strong enough for that area: a block there was a mistake)
		cap = nil
	end
	if cap and have >= cap.retryAt then
		SPTS.spotCap[mode] = nil
		cap = nil
	end
	local capped = cap and idx > cap.idx
	if capped then idx = cap.idx end
	local spot, nxt = list[idx], list[idx + 1]
	local a = { spot = spot, nextSpot = nxt, have = have, key = key, idx = idx, list = list }
	a.below = have < SPTS.spotNeed(mode, list[1]) and mode ~= "Movement Speed" and mode ~= "Jump Power"   -- not strong enough for the first spot yet
	a.best = a.below and ("Training where you stand (the first spot needs " .. SPTS.fmt(SPTS.spotNeed(mode, list[1])) .. ").") or ("Training spot: " .. spot.name .. ".")
	if capped then
		a.next = ("Died in one hit at %s - tries again at %s %s (you have %s, %s to go)"):format(
			nxt.name, SPTS.fmt(cap.retryAt), SPTS_STAT_NAME[key], SPTS.fmt(have), SPTS.fmt(cap.retryAt - have))
	elseif nxt then
		local need = SPTS.spotNeed(mode, nxt)
		a.next = ("%s opens at %s %s - you have %s, %s to go"):format(
			nxt.name, SPTS.fmt(need), SPTS_STAT_NAME[key], SPTS.fmt(have), SPTS.fmt(math.max(need - have, 0)))
	else
		a.next = "This is the last spot in the list."
	end
	return a
end

-- What the game told us: "Your leg weight is too heavy to train <stat>!"  Training mode -> { idx = biggest weight that worked, retryAt = stat value }
-- A weight can be fine to WEAR but still too heavy to TRAIN a stat, so every mode keeps its own limit.
-- The limit goes away by itself when the stat reaches retryAt (then the bigger weight is tried again).
SPTS.legCap = {}
SPTS.MODE_STAT = { ["Movement Speed"] = "ms", ["Jump Power"] = "jf" }
local RETRY_GROWTH = 1.3   -- try the heavier weight again after the stat grew by 30 %

function SPTS.legAdvice(mode)
	mode = mode or SPTS.mainTrain
	local have = { jf = sptsStat("JF"), ms = sptsStat("MS") }
	if not (have.jf and have.ms) then return nil end
	local NAME = { jf = "Jump Force", ms = "Movement Speed" }

	-- walk the weights in order and stop at the first one you can't wear yet
	local bestIdx = 0
	for i, w in ipairs(SPTS.LEGS) do
		if (w.jf and have.jf < w.jf) or (w.ms and have.ms < w.ms) then break end
		bestIdx = i
	end

	-- the game said a weight is too heavy to train this mode's stat: stay below it until the stat has grown
	local sk = SPTS.MODE_STAT[mode]
	local cap = sk and SPTS.legCap[mode]
	if cap and have[sk] >= cap.retryAt then
		SPTS.legCap[mode] = nil
		cap = nil
	end
	if cap and bestIdx > cap.idx then
		local best, heavy = SPTS.LEGS[cap.idx], SPTS.LEGS[cap.idx + 1]
		return {
			bestIdx = cap.idx, bestName = best and best.name,
			best = best and ("Best weight: " .. best.name .. ".") or "Best weight: none yet (train without a weight first).",
			next = ("%s is too heavy to train %s for now - tries again at %s (you have %s, %s to go)"):format(
				heavy.name, NAME[sk], SPTS.fmt(cap.retryAt), SPTS.fmt(have[sk]), SPTS.fmt(cap.retryAt - have[sk])),
			short = ("Legs: %s now  ·  %s too heavy, retry at %s %s"):format(
				best and best.name or "none", heavy.name, SPTS.fmt(cap.retryAt), sk:upper()),
		}
	end
	local best, nxt = SPTS.LEGS[bestIdx], SPTS.LEGS[bestIdx + 1]

	local a = { bestIdx = bestIdx, bestName = best and best.name }
	a.best = best and ("Best weight: " .. best.name .. ".") or "Best weight: none yet (train without a weight first)."
	if not nxt then
		a.next = "You can wear the biggest leg weight (" .. best.name .. "). Nothing left to unlock!"
		a.short = "Legs: " .. best.name .. " (biggest one)"
		return a
	end

	local keys = {}
	for _, k in ipairs({ "jf", "ms" }) do if nxt[k] then keys[#keys + 1] = k end end
	local needs, parts, shortParts = {}, {}, {}
	for _, k in ipairs(keys) do
		local req = nxt[k]
		local miss = req - have[k]
		local prefix = (#keys > 1) and (k:upper() .. ": ") or ""
		needs[#needs + 1] = SPTS.fmt(req) .. " " .. NAME[k]
		if miss > 0 then
			parts[#parts + 1] = ("%syou have %s, %s to go"):format(prefix, SPTS.fmt(have[k]), SPTS.fmt(miss))
			shortParts[#shortParts + 1] = SPTS.fmt(miss) .. " " .. k:upper()
		else
			parts[#parts + 1] = prefix .. "done ✓"
		end
	end
	local note = (nxt.sure ~= "sure") and (" (" .. nxt.sure .. ")") or ""
	a.next = ("%s opens at %s%s - %s"):format(nxt.name, table.concat(needs, " + "), note, table.concat(parts, "  ·  "))
	a.short = ("Legs: %s now  ·  %s needs %s more"):format(best and best.name or "none", nxt.name, table.concat(shortParts, " + "))
	return a
end


------------------------------------------------------------------ RECORD SYSTEM
local env = (typeof(getgenv) == "function" and getgenv()) or _G
local previous = env.WORSTHubRecord

local alive = true
local gui                  -- the ScreenGui (assigned below)
local connections = {}     -- every global connection, disconnected on close
local cleanupHooks = {}    -- functions run on close (toggles switch themselves off here)

-- Connects a signal and remembers the connection so it gets disconnected when the hub is unloaded.
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

-- Unloads the hub: stops every feature, disconnects everything and destroys the UI.
local function cleanup()
	if not alive then return end
	alive = false
	for _, hook in ipairs(cleanupHooks) do pcall(hook) end
	for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
	if gui then pcall(function() gui:Destroy() end) end
end

local record = {
	runs = previous and ((previous.runs or 1) + 1) or 1,
	firstRun = previous and previous.firstRun or os.time(),
	lastRun = os.time(),
	cleanup = cleanup,
}

if previous then
	print(("[WORST Hub] Already executed (run #%d). Closing the previous instance..."):format(record.runs))
	if typeof(previous.cleanup) == "function" then pcall(previous.cleanup) end
else
	print("[WORST Hub] First execution (run #1).")
end
env.WORSTHubRecord = record

-- safety net: remove any leftover UI from a hub that didn't register itself
for _, parent in ipairs({
	player:WaitForChild("PlayerGui"),
	(typeof(gethui) == "function" and gethui()) or nil,
	(function() local ok, cg = pcall(function() return game:GetService("CoreGui") end) return ok and cg or nil end)(),
}) do
	local old = parent and parent:FindFirstChild("WORSTHubUI")
	if old then pcall(function() old:Destroy() end) end
end

------------------------------------------------------------------ PERFORMANCE TUNING
-- The UI effects (spinning borders, ash particles, glow) used to update on EVERY frame. They now update at most UI_FX_HZ times a second.
local PERF = {
	UI_FX_HZ = 30,         -- effect updates per second (lower = faster game, choppier effects)
	ASH_COUNT = 14,        -- floating ash particles in the window (was 30)
	EXTRA_RIM = false,     -- the second spinning border light (AshRim2)
	TEXT_OUTLINE = false,  -- dark outline on EVERY text (expensive to draw)
	OUTLINE_MIN_SIZE = 20, -- with TEXT_OUTLINE off, only texts this big (titles / headers) get the outline
	DIM = 0.5,             -- darkness of the layer behind the UI text (0.7 was the old value; lower = darker)
}
local function throttled(fn)
	local acc, minStep = 0, 1 / PERF.UI_FX_HZ
	return function(dt)
		acc = acc + dt
		if acc < minStep then return end
		local d = acc
		acc = 0
		fn(d)
	end
end

-- True if this input is a left mouse button press.
local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

-- True if this input is mouse movement.
local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch
end

-- Optional: paste Roblox image asset ids ("rbxassetid://123") to replace glyph icons.
-- GAME PICTURES used as icons (the game's own images). An entry's icon can be one of these instead of an emoji.
local GAME_ICONS = {
	fist = "rbxassetid://2197020684", bt = "rbxassetid://2197021260", ms = "rbxassetid://2197021644",
	arm = "rbxassetid://2197021850", pp = "rbxassetid://2197021455", skull = "rbxassetid://2122205495",
	shard = "rbxassetid://73382495894782", chain = "rbxassetid://106991813980563", legWeight = "rbxassetid://2326682047",
	dumbbell = "rbxassetid://133022228146581", sword = "rbxassetid://2429890961", fistPin = "rbxassetid://131399693550415",
	money = "rbxassetid://12225708987", alert = "rbxassetid://132615732633353", rank = "rbxassetid://113249214528260",
	sun = "rbxassetid://106976693699692",
}
local function isPicture(g) return type(g) == "string" and (g:find("^rbxassetid://") or g:find("^https?://") or g:find("^rbxthumb://")) ~= nil end
local ICON_IMAGES = {
	logo = "", home = "", egg = "", character = "", esp = "", server = "", webhook = "", settings = "",
	autoSteal = "", autoReturn = "", treadmill = "", upgrade = "", flight = "", antiTrap = "", bolt = "",
}

local WINDOW_W, WINDOW_H = 1435, 869
local DEFAULT_TAB = "Home"

-- how see-through the cards / rows are (0 = solid, 1 = invisible). Raise it to show more of the background.
local CARD_T = 0.4   -- (was 0.7: the rows blended into the background) how see-through the cards / rows are (0 = solid, 1 = invisible): higher shows more of the animated background

-- Colors
local C = {
	window    = Color3.fromRGB(8, 8, 8),
	panel     = Color3.fromRGB(11, 11, 11),
	card      = Color3.fromRGB(14, 14, 14),
	stroke    = Color3.fromRGB(130, 130, 130),   -- (was 105)
	text      = Color3.fromRGB(255, 255, 255),   -- (was 242)
	sub       = Color3.fromRGB(228, 228, 228),   -- (was 205) secondary text   -- secondary text (was 150: too dim over the animated background)
	accent    = Color3.fromRGB(120, 120, 120),
	iconBg    = Color3.fromRGB(36, 36, 36),
	iconFg    = Color3.fromRGB(205, 205, 205),
	green     = Color3.fromRGB(90, 90, 90),
	greenText = Color3.fromRGB(225, 225, 225),
	cyan      = Color3.fromRGB(210, 210, 210),
}

-- Creates an Instance of `class`, applies the `props` table to it and parents it.
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

-- Adds rounded corners (UICorner) to a GUI object.
local function corner(parent, r)
	return new("UICorner", { CornerRadius = r or UDim.new(0, 8) }, parent)
end

-- Adds an outline (UIStroke) to a GUI object.
local function stroke(parent, color, thickness, transparency)
	return new("UIStroke", {
		Color = color or C.stroke, Thickness = thickness or 1,
		Transparency = transparency or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- Creates a Frame at x,y with size w,h, a colour and a transparency.
local function frame(parent, x, y, w, h, color, transparency)
	return new("Frame", {
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = color or C.card, BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
	}, parent)
end

-- Text label whose (x, y) is the left-center point
local function label(parent, text, x, y, size, color, font, align)
	align = align or Enum.TextXAlignment.Left
	local anchorX = align == Enum.TextXAlignment.Left and 0 or (align == Enum.TextXAlignment.Center and 0.5 or 1)
	return new("TextLabel", {
		AnchorPoint = Vector2.new(anchorX, 0.5),
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(700, size + 8),
		BackgroundTransparency = 1, Text = text, RichText = true,
		TextColor3 = color or C.text, TextSize = size, Font = font or Enum.Font.Gotham,
		TextXAlignment = align, TextYAlignment = Enum.TextYAlignment.Center,
	}, parent)
end

-- Glyph or image icon centered at (cx, cy)
local function icon(parent, key, glyph, cx, cy, size, color)
	if isPicture(glyph) then   -- a game picture: shown in its own colours, a bit bigger than a text glyph
		return new("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
			Size = UDim2.fromOffset(size * 1.4, size * 1.4), BackgroundTransparency = 1, Image = glyph,
			ScaleType = Enum.ScaleType.Fit, ImageColor3 = color or Color3.new(1, 1, 1),
		}, parent)
	end
	local id = ICON_IMAGES[key]
	if id and id ~= "" then
		return new("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
			Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1, Image = id,
			ImageColor3 = color or Color3.new(1, 1, 1),
		}, parent)
	end
	return new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(size * 1.6, size * 1.6), BackgroundTransparency = 1,
		Text = glyph, TextColor3 = color or C.iconFg, TextSize = size, Font = Enum.Font.GothamBold,
	}, parent)
end

-- Recolours a sidebar icon, whatever kind it is (image, frame or text).
local function setIconColor(ic, color)
	if ic:IsA("ImageLabel") then ic.ImageColor3 = color
	elseif ic:IsA("Frame") then ic.BackgroundColor3 = color
	else ic.TextColor3 = color end
end

-- shape icons (no font glyph needed): "egg" and "diamond"
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local function shapeIcon(parent, kind, cx, cy, color)
	local f
	if kind == "egg" then
		f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
			Size = UDim2.fromOffset(18, 24), BackgroundColor3 = color, BorderSizePixel = 0 }, parent)
		corner(f, UDim.new(0.5, 0))
	else
		f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
			Size = UDim2.fromOffset(18, 18), Rotation = 45, BackgroundColor3 = color, BorderSizePixel = 0 }, parent)
		corner(f, UDim.new(0, 3))
	end
	return f
end
end

-- Round icon badge (circle) with glyph
local function badge(parent, key, glyph, cx, cy, d)
	local b = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(d, d), BackgroundColor3 = C.iconBg, BorderSizePixel = 0,
	}, parent)
	corner(b, UDim.new(1, 0))
	new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(51, 51, 51), Color3.fromRGB(33, 33, 33)),
		Rotation = 90,
	}, b)
	icon(b, key, glyph, d / 2, d / 2, d * 0.46, isPicture(glyph) and Color3.new(1, 1, 1) or C.iconFg)
	return b
end

-- Draws a small check-mark shape at cx,cy.
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local function check(parent, cx, cy)
	local c = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(26, 26), BackgroundColor3 = C.green, BorderSizePixel = 0,
	}, parent)
	corner(c, UDim.new(1, 0))
	new("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "✓",
		TextColor3 = Color3.new(1, 1, 1), TextSize = 17, Font = Enum.Font.GothamBold,
	}, c)
end
end

------------------------------------------------------------------ ScreenGui
gui = new("ScreenGui", {
	Name = "WORSTHubUI", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 2147483647, -- highest possible: above the game's HUD AND its forced-event / cutscene screens
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})

-- Where the hub lives. The game hides its own screens (forced events, cutscenes) by disabling / clearing PlayerGui, which also
-- hid the hub. gethui() / CoreGui are outside of PlayerGui, so the game can't touch it there. PlayerGui is only the last fallback.
do
	-- Tries to put the hub's ScreenGui into a parent (gethui / CoreGui / PlayerGui); false if that parent is not allowed.
	local function tryParent(p)
		if not p then return false end
		local ok = pcall(function() gui.Parent = p end)
		return ok and gui.Parent == p
	end
	local hui = (typeof(gethui) == "function") and select(2, pcall(gethui)) or nil
	local okCG, coreGui = pcall(function() return game:GetService("CoreGui") end)
	if not (tryParent(hui) or tryParent(okCG and coreGui or nil)) then
		if typeof(syn) == "table" and typeof(syn.protect_gui) == "function" then pcall(syn.protect_gui, gui) end
		gui.Parent = player:WaitForChild("PlayerGui")
	end
	record.guiHome = gui.Parent

	-- watchdog: whatever switches the hub off or moves it away (and is not the hub itself) is undone straight away
	connect(gui:GetPropertyChangedSignal("Enabled"), function()
		if alive and not gui.Enabled and not record.guiSuspended then gui.Enabled = true end
	end)
	connect(gui:GetPropertyChangedSignal("DisplayOrder"), function()
		if alive and gui.DisplayOrder ~= 2147483647 then gui.DisplayOrder = 2147483647 end
	end)
	connect(gui:GetPropertyChangedSignal("Parent"), function()
		if alive and gui.Parent ~= record.guiHome and record.guiHome and record.guiHome.Parent then
			pcall(function() gui.Parent = record.guiHome end)
		end
	end)
	task.spawn(function()
		while alive do
			task.wait(0.5)
			if gui.Parent ~= record.guiHome and record.guiHome and record.guiHome.Parent then pcall(function() gui.Parent = record.guiHome end) end
			if not gui.Enabled and not record.guiSuspended then gui.Enabled = true end
		end
	end)
end

local window = new("Frame", {
	AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundColor3 = C.window,
	BorderSizePixel = 0, ClipsDescendants = true,
	Visible = false,   -- hidden until the opening animation has made everything transparent (no flash before the intro)
}, gui)
record.introPending = true
-- failsafe: if the script ever breaks before the opening animation starts, still show the window after a while
task.delay(25, function()
	if alive and record.introPending then record.introPending = false window.Visible = true end
end)
corner(window, UDim.new(0, 28))
new("UIGradient", {
	Name = "ShimmerGradient",
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(35, 35, 35)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 215)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(35, 35, 35)),
	}),
}, stroke(window, Color3.fromRGB(200, 200, 200), 2))

-- Initial fit + centering (after this, the user controls scale/position)
local uiScale = new("UIScale", {}, window)
do
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
	uiScale.Scale = math.min(vp.X * 0.85 / WINDOW_W, vp.Y * 0.85 / WINDOW_H)
	window.Position = UDim2.fromOffset(
		(vp.X - WINDOW_W * uiScale.Scale) / 2,
		(vp.Y - WINDOW_H * uiScale.Scale) / 2
	)
end

------------------------------------------------------------------ Title bar
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local logo = label(window, "W", 56, 52, 78, Color3.new(1, 1, 1), Enum.Font.GothamBlack, Enum.TextXAlignment.Center)
logo.Size = UDim2.fromOffset(90, 90)
new("UIGradient", {
	Color = ColorSequence.new(Color3.fromRGB(2, 2, 2), Color3.fromRGB(191, 191, 191)),
	Rotation = 90,
}, logo)
end
icon(window, "logo", "", 56, 52, 60) -- only shows if an image id is set

label(window, 'WORST •<font color="rgb(170,170,170)">Super Power Training Sim</font>', 108, 39, 33, C.text, Enum.Font.GothamBold)
label(window, SPECIAL_IDS[player.UserId] and "Special" or "Ultimate", 108, 72, 19, C.sub, Enum.Font.Gotham)   -- (Special users see "Special")

local minLabel = label(window, "—", 1347, 37, 20, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
minLabel.Size = UDim2.fromOffset(40, 30)
local closeLabel = label(window, "X", 1403, 37, 22, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
closeLabel.Size = UDim2.fromOffset(40, 30)

------------------------------------------------------------------ SPINNING ASH BORDER (same look as the outer window ring)
local ashStroke
local ghostShowing = false   -- true while the drag ghost is on screen (the window is hidden then, the ghost's border still spins)
do
	local list = {}
	-- gives a UIStroke a blackish-ash gradient with a light ash glow that orbits around it.
	-- opts: speed (degrees / second, default 60), dir (1 or -1), paused.  Returns the stroke and a handle
	-- { rot, speed, stopAt, onDone, paused } so callers can make it finish a lap and stop.
	ashStroke = function(st, opts)
		opts = opts or {}
		st.Color = Color3.new(1, 1, 1)
		local g = new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.00, Color3.fromRGB(38, 38, 38)),
				ColorSequenceKeypoint.new(0.30, Color3.fromRGB(48, 48, 48)),
				ColorSequenceKeypoint.new(0.46, Color3.fromRGB(125, 125, 125)),
				ColorSequenceKeypoint.new(0.50, Color3.fromRGB(235, 235, 235)),
				ColorSequenceKeypoint.new(0.54, Color3.fromRGB(125, 125, 125)),
				ColorSequenceKeypoint.new(0.70, Color3.fromRGB(48, 48, 48)),
				ColorSequenceKeypoint.new(1.00, Color3.fromRGB(38, 38, 38)),
			}),
		}, st)
		local e = { g = g, rot = math.random() * 360, speed = opts.speed or 60, dir = opts.dir or 1, paused = opts.paused == true }
		table.insert(list, e)
		return st, e
	end
	connect(game:GetService("RunService").Heartbeat, throttled(function(dt)
		if not window.Visible and not ghostShowing then return end
		dt = math.min(dt, 0.1)
		for i = #list, 1, -1 do   -- (a border whose card was removed, like an old Home card, is dropped from the list)
			if not list[i].g.Parent then table.remove(list, i) end
		end
		for _, e in ipairs(list) do
			if e.g.Parent and not e.paused then
				e.rot = e.rot + dt * e.speed * e.dir
				e.g.Rotation = e.rot % 360
				if e.stopAt and e.rot >= e.stopAt then
					e.stopAt = nil
					if e.onDone then e.onDone() end
				end
			end
		end
	end))
end

------------------------------------------------------------------ Main panel background
local panel = frame(window, 295, 77, 1122, 774, C.panel)
corner(panel, UDim.new(0, 22))
ashStroke(stroke(panel, Color3.new(1, 1, 1), 3, 0.05))


------------------------------------------------------------------ Ash / ember effects (UI background + minimized bubble)
local FX = { bg = true }   -- Settings > Animated Background switches the window part
-- LIVE STATUS: every feature reports what it is doing right now with FX.Status.set("key", "text") (nil text removes the line).
-- The Home tab shows the lines in the order they first appeared.
FX.Status = { order = {}, text = {}, untilAt = {}, ver = 0 }
-- FX.Status.set(key, text [, secs]): text = what it is doing. A text starting with "Waiting", or a secs countdown, counts as "waiting"
-- (the Home cards show those after the ones that are working right now).
function FX.Status.set(key, text, secs)
	local S = FX.Status
	if text == nil then
		if S.text[key] ~= nil then
			S.text[key] = nil
			S.untilAt[key] = nil
			local i = table.find(S.order, key)
			if i then table.remove(S.order, i) end
			S.ver += 1
		end
		return
	end
	if S.text[key] == nil then table.insert(S.order, key) end
	if S.text[key] ~= text then
		S.text[key] = text
		S.ver += 1
	end
	S.untilAt[key] = secs and (os.clock() + secs) or nil
end
local newEmitter = (function()
	local RunService = game:GetService("RunService")
	local rand = function(a, b) return a + math.random() * (b - a) end
	local COOL = Color3.fromRGB(110, 110, 110)
	-- cfg: count, parent, z, spawn() -> x, y, speed {min,max}, life {min,max}, size {min,max}, drift, sway {min,max},
	--      warm (chance of a glowing ember), maxAlpha, topFade (px from the top where particles fade out)
	return function(cfg)
		local parts = {}
		for i = 1, cfg.count do
			local f = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, BorderSizePixel = 0,
				Size = UDim2.fromOffset(3, 3), ZIndex = cfg.z or 1, Visible = false,
			}, cfg.parent)
			corner(f, UDim.new(1, 0))
			parts[i] = { f = f, t = 0, life = 1 }
		end
		-- Resets one ash / ember particle (new lifetime and start position).
		local function respawn(p, initial)
			p.life = rand(cfg.life[1], cfg.life[2])
			p.t = initial and rand(0, p.life) or 0
			p.x0, p.y0 = cfg.spawn()
			p.speed = rand(cfg.speed[1], cfg.speed[2])
			p.drift = rand(-cfg.drift, cfg.drift)
			p.phase = rand(0, 6.28)
			p.sway = rand(cfg.sway[1], cfg.sway[2])
			p.size = rand(cfg.size[1], cfg.size[2])
			p.warm = math.random() < cfg.warm
			local g = math.floor(rand(175, 255))
			p.col = p.warm and Color3.fromRGB(255, math.floor(rand(135, 190)), math.floor(rand(70, 110))) or Color3.fromRGB(g, g, g)
		end
		for _, p in ipairs(parts) do respawn(p, true) end
		return function(dt)
			for _, p in ipairs(parts) do
				p.t = p.t + dt
				if p.t >= p.life then respawn(p, false) end
				local k = p.t / p.life
				local x = p.x0 + p.drift * p.t + math.sin(p.phase + p.t * 1.4) * p.sway
				local y = p.y0 - p.speed * p.t
				local a = math.min(k / 0.12, 1) * (1 - math.max((k - 0.35) / 0.65, 0))
				if cfg.topFade then a = a * math.clamp((y - cfg.topFade) / 160, 0, 1) end
				local f = p.f
				f.Position = UDim2.fromOffset(x, y)
				local sz = p.size * (1 - 0.45 * k)
				f.Size = UDim2.fromOffset(sz, sz)
				f.BackgroundColor3 = p.warm and p.col:Lerp(COOL, math.min(k * 1.6, 1)) or p.col
				f.BackgroundTransparency = 1 - a * cfg.maxAlpha * (FX.introA or 1)
				f.Visible = a > 0.01
			end
		end
	end
end)()

-- the window's own background: slow rising ash + a soft glow along the bottom
do
	local layer = new("Frame", {
		Name = "AshLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
		ClipsDescendants = true, ZIndex = 1,
	}, window)
	FX.layer = layer

	local glow = new("Frame", {
		Position = UDim2.fromOffset(0, WINDOW_H - 300), Size = UDim2.fromOffset(WINDOW_W, 300),
		BackgroundColor3 = Color3.fromRGB(230, 230, 230), BackgroundTransparency = 0.93, BorderSizePixel = 0, ZIndex = 1,
	}, layer)
	corner(glow, UDim.new(0, 28))
	new("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }),
	}, glow)

	local step = newEmitter({
		count = PERF.ASH_COUNT, parent = layer, z = 1, maxAlpha = 0.55, warm = 0.12, drift = 5, topFade = 90,
		speed = { 26, 62 }, life = { 8, 15 }, size = { 2, 5 }, sway = { 6, 22 },
		spawn = function() return math.random(0, WINDOW_W), math.random(math.floor(WINDOW_H * 0.55), WINDOW_H + 12) end,
	})

	local clock = 0
	connect(game:GetService("RunService").Heartbeat, throttled(function(dt)
		if not (FX.bg and window.Visible) then return end
		dt = math.min(dt, 0.1)
		clock = clock + dt
		step(dt)
		-- the glow breathes between cool white and a faint warm tint
		local pulse = math.sin(clock * 0.6) * 0.5 + 0.5
		glow.BackgroundTransparency = 1 - (1 - (0.95 - pulse * 0.04)) * (FX.introA or 1)
		glow.BackgroundColor3 = Color3.fromRGB(235, 235, 235):Lerp(Color3.fromRGB(255, 175, 120), (math.sin(clock * 0.23) * 0.5 + 0.5) * 0.45)
	end))
end


------------------------------------------------------------------ FLAME BURST (click effect for buttons / toggles / sliders / tabs)
-- Press anything and a short burst of ash + ember sparks rises from it, with a soft flash ring.
-- Tweak: FLAME.warm = 0 for pure black/white/ash, raise it for more orange embers.
local flame
do
local FLAME = { enabled = true, warm = 0.18, sparks = 14, maxLive = 140 }
local flameLayer = new("Frame", {
	Name = "FlameLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 500,
}, gui)
local flameLive = 0
-- Random decimal number between a and b.
local function frand(a, b) return a + math.random() * (b - a) end

-- obj: the GuiObject that was pressed.  power: 0.5 small .. 2 big.  rising: false = ash falls/drifts down (toggle off)
function flame(obj, power, rising)
	if not (FLAME.enabled and alive and obj and obj.Parent and window.Visible) then return end
	do -- a control on a hidden page has a stale position: its sparks would pop up in random places
		local p = obj
		while p and p ~= gui do
			if p:IsA("GuiObject") and not p.Visible then return end
			p = p.Parent
		end
	end
	power = power or 1
	rising = rising ~= false
	local pos, size = obj.AbsolutePosition, obj.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then return end
	local cx, cy = pos.X + size.X / 2, pos.Y + size.Y / 2
	local scale = (uiScale and uiScale.Scale) or 1

	-- soft flash ring that matches the control's shape
	local ring = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(size.X, size.Y), BackgroundColor3 = Color3.fromRGB(235, 235, 235),
		BackgroundTransparency = 0.78, BorderSizePixel = 0, ZIndex = 500,
	}, flameLayer)
	local rc = obj:FindFirstChildOfClass("UICorner")
	corner(ring, rc and rc.CornerRadius or UDim.new(0, 12))
	local rs = stroke(ring, Color3.fromRGB(255, 255, 255), 2, 0.2)
	local info = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, info, {
		Size = UDim2.fromOffset(size.X + 26 * scale, size.Y + 26 * scale), BackgroundTransparency = 1,
	}):Play()
	TweenService:Create(rs, info, { Transparency = 1 }):Play()
	task.delay(0.5, function() ring:Destroy() end)

	-- sparks / ash
	local n = math.floor(FLAME.sparks * power)
	for _ = 1, n do
		if flameLive >= FLAME.maxLive then break end
		flameLive += 1
		local warm = math.random() < FLAME.warm
		local g = math.floor(frand(190, 255))
		local startCol = warm and Color3.fromRGB(255, math.floor(frand(170, 215)), math.floor(frand(110, 150))) or Color3.fromRGB(g, g, g)
		local endCol = warm and Color3.fromRGB(150, 70, 40) or Color3.fromRGB(70, 70, 70)
		local sz = frand(3, 8) * (0.8 + power * 0.2)
		local sx = cx + frand(-size.X * 0.42, size.X * 0.42)
		local sy = cy + frand(-size.Y * 0.2, size.Y * 0.3)
		local sp = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(sx, sy), Size = UDim2.fromOffset(sz, sz),
			BackgroundColor3 = startCol, BackgroundTransparency = 0.05, BorderSizePixel = 0, ZIndex = 501,
			Rotation = math.random(0, 90),
		}, flameLayer)
		corner(sp, UDim.new(math.random() < 0.5 and 1 or 0.3, 0))
		local rise = frand(40, 110) * power * scale * (rising and -1 or 0.55)
		local drift = frand(-34, 34) * scale
		local life = frand(0.45, 0.95)
		-- flames lick upward and wobble: ease out on the rise, shrink + fade as they cool
		TweenService:Create(sp, TweenInfo.new(life, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(sx + drift, sy + rise),
			Rotation = sp.Rotation + frand(-140, 140),
		}):Play()
		TweenService:Create(sp, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = UDim2.fromOffset(sz * 0.2, sz * 0.2), BackgroundTransparency = 1, BackgroundColor3 = endCol,
		}):Play()
		task.delay(life + 0.05, function() sp:Destroy(); flameLive -= 1 end)
	end
end
end

do -- slowly sweeping ash-colored shimmer around the window border
	local rot = 0
	local grad
	for _, ch in ipairs(window:GetChildren()) do
		if ch:IsA("UIStroke") and ch:FindFirstChild("ShimmerGradient") then grad = ch.ShimmerGradient end
	end
	connect(game:GetService("RunService").Heartbeat, throttled(function(dt)
		if not (grad and window.Visible) then return end
		rot = (rot + dt * 28) % 360
		grad.Rotation = rot
	end))
end

do -- dark ash border (as thick as the gap around the sidebar) with a light ash glow spinning around it
	local T = 14                                   -- ring thickness in pixels
	local rim = new("Frame", {
		Name = "AshRim", Position = UDim2.fromOffset(T, T), Size = UDim2.fromOffset(WINDOW_W - T * 2, WINDOW_H - T * 2),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 90, Active = false,
	}, window)
	corner(rim, UDim.new(0, 28 - T))               -- stroke grows outward, so the outer edge ends up 28 px round
	-- the blackish ash ring itself (spinning highlight is its gradient)
	local ringStroke = new("UIStroke", {
		Color = Color3.new(1, 1, 1), Thickness = T, Transparency = 0.04,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, rim)
	local grad = new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, Color3.fromRGB(22, 22, 22)),
			ColorSequenceKeypoint.new(0.30, Color3.fromRGB(30, 30, 30)),
			ColorSequenceKeypoint.new(0.46, Color3.fromRGB(120, 120, 120)),
			ColorSequenceKeypoint.new(0.50, Color3.fromRGB(235, 235, 235)),
			ColorSequenceKeypoint.new(0.54, Color3.fromRGB(120, 120, 120)),
			ColorSequenceKeypoint.new(0.70, Color3.fromRGB(30, 30, 30)),
			ColorSequenceKeypoint.new(1.00, Color3.fromRGB(22, 22, 22)),
		}),
	}, ringStroke)
	-- a second, softer light going the other way so the border always feels alive
	local grad2Holder = new("Frame", {
		Name = "AshRim2", Position = UDim2.fromOffset(T, T), Size = UDim2.fromOffset(WINDOW_W - T * 2, WINDOW_H - T * 2),
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 91, Active = false,
	}, window)
	corner(grad2Holder, UDim.new(0, 28 - T))
	local stroke2 = new("UIStroke", {
		Color = Color3.new(1, 1, 1), Thickness = 3, Transparency = 0.2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, grad2Holder)
	local grad2 = new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(30, 30, 30)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(190, 190, 190)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(30, 30, 30)),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1), NumberSequenceKeypoint.new(0.35, 1),
			NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(0.65, 1), NumberSequenceKeypoint.new(1.0, 1),
		}),
	}, stroke2)
	local r1, r2 = 0, 0
	grad2Holder.Visible = PERF.EXTRA_RIM
	connect(game:GetService("RunService").Heartbeat, throttled(function(dt)
		if not window.Visible then return end
		r1 = (r1 + dt * 70) % 360
		grad.Rotation = r1
		if PERF.EXTRA_RIM then
			r2 = (r2 - dt * 45) % 360
			grad2.Rotation = r2
		end
	end))
end

------------------------------------------------------------------ Tabs / pages
local navItems = {
	{ "Home",       "home",       "⌂", 135 },
	{ "Main",       "train",      GAME_ICONS.fist, 199 },
	{ "Stats",      "stats",      GAME_ICONS.skull, 262 },
	{ "Hunt",       "hunt",       GAME_ICONS.sword, 325 },
	{ "Shop",       "shop",       GAME_ICONS.shard, 388 },
	{ "Players",    "players",    "👥", 451 },
	{ "Logs",       "logs",       "📝", 514 },
	{ "Settings",   "settings",   "⚙", 577 },   -- next tab = previous y + 63
}

local content = new("Frame", {
	Name = "Content", Position = UDim2.fromOffset(295, 77), Size = UDim2.fromOffset(1122, 774),
	BackgroundTransparency = 1, ClipsDescendants = true,
}, window)
local PAGE_HOME = UDim2.fromOffset(-295, -77)

local pages = {}
for _, item in ipairs(navItems) do
	pages[item[1]] = new("Frame", {
		Name = item[1] .. "Page", Position = PAGE_HOME, Size = UDim2.fromOffset(WINDOW_W, WINDOW_H),
		BackgroundTransparency = 1, Visible = (item[1] == DEFAULT_TAB),
	}, content)
end

local veil = new("Frame", {
	Name = "TabVeil", Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.panel,
	BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 5,
}, content)
corner(veil, UDim.new(0, 22))

------------------------------------------------------------------ Sidebar
-- The tab list lives in a scrolling area (mouse wheel / drag). With the tabs that exist now everything fits and nothing scrolls; once there
-- are more tabs than fit, a thin scrollbar shows up and the selected tab is scrolled into view by itself. Add a tab to navItems with the
-- next y value (63 px apart) and the scroll length follows by itself.
local NAV = { top = 100, h = 656 }   -- top = y of the list inside the window, h = visible height
do
	local lastY = 0
	for _, item in ipairs(navItems) do lastY = math.max(lastY, item[4]) end
	NAV.canvasH = lastY + 27 + 14 - NAV.top
	NAV.scroll = new("ScrollingFrame", {
		Name = "NavScroll", Position = UDim2.fromOffset(0, NAV.top), Size = UDim2.fromOffset(294, NAV.h),
		BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true, Active = true,
		ScrollBarThickness = 3, ScrollBarImageColor3 = Color3.fromRGB(110, 110, 110),
		ScrollingDirection = Enum.ScrollingDirection.Y, ElasticBehavior = Enum.ElasticBehavior.Never,
		CanvasSize = UDim2.fromOffset(0, NAV.canvasH),
	}, window)
	-- scrolls the list so the tab at window-y `y` is fully visible (does nothing when everything fits)
	function NAV.reveal(y, instant)
		local maxY = NAV.canvasH - NAV.h
		if maxY <= 0 then return end
		local top = y - 30 - NAV.top
		local cur = NAV.scroll.CanvasPosition.Y
		local goal
		if top < cur + 6 then goal = top - 8
		elseif top + 54 > cur + NAV.h - 6 then goal = top + 54 - NAV.h + 8 end
		if not goal then return end
		goal = math.clamp(goal, 0, maxY)
		if instant then
			NAV.scroll.CanvasPosition = Vector2.new(0, goal)
		else
			TweenService:Create(NAV.scroll, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CanvasPosition = Vector2.new(0, goal) }):Play()
		end
	end
end
local sel = frame(NAV.scroll, 18, 169 - NAV.top, 258, 54, Color3.fromRGB(200, 200, 200))
corner(sel, UDim.new(0, 16))
new("UIGradient", {
	Color = ColorSequence.new(Color3.fromRGB(1, 1, 1), Color3.fromRGB(1, 1, 1)),
	Rotation = 0,
}, sel)
ashStroke(stroke(sel, Color3.new(1, 1, 1), 2.5, 0.1))

local ACTIVE_ICON, IDLE_ICON = Color3.fromRGB(255, 255, 255), Color3.fromRGB(205, 205, 205)   -- (idle was 166)
local ACTIVE_TEXT, IDLE_TEXT = Color3.new(1, 1, 1), Color3.fromRGB(232, 232, 232)   -- (idle was 213)

local navIcons, navLabels = {}, {}
for _, item in ipairs(navItems) do
	local name, key, glyph, y = item[1], item[2], item[3], item[4]
	-- (for a shape instead of a glyph: shapeIcon(NAV.scroll, "egg" or "diamond", 50, y - NAV.top, IDLE_ICON))
	navIcons[name] = icon(NAV.scroll, key, glyph, 50, y - NAV.top, 26, IDLE_ICON)
	navLabels[name] = label(NAV.scroll, (name == "Main" and SPTS.SPECIAL) and "Special" or name, 87, y - NAV.top, 22, IDLE_TEXT, Enum.Font.Gotham)
	navLabels[name].RichText = false   -- (a name with & would break rich text)
	if #name > 12 then navLabels[name].TextSize = 16 end   -- long names must fit the sidebar
end

local pageTweens = {}
local veilTween
-- Plays the fade-in animation of a tab page (cancels a running one first).
local function animatePageIn(pg)
	if pageTweens[pg] then pageTweens[pg]:Cancel() end
	if veilTween then veilTween:Cancel() end
	pg.Position = PAGE_HOME + UDim2.fromOffset(0, -46)
	veil.BackgroundTransparency = 0.05
	local info = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local t = TweenService:Create(pg, info, { Position = PAGE_HOME })
	veilTween = TweenService:Create(veil, info, { BackgroundTransparency = 1 })
	pageTweens[pg] = t
	t:Play()
	veilTween:Play()
end

local currentTab
-- Switches to another tab: moves the sidebar highlight and shows that tab's page.
local function setTab(name, instant)
	if currentTab == name then return end
	currentTab = name
	for _, item in ipairs(navItems) do
		local n, y = item[1], item[4]
		local on = (n == name)
		setIconColor(navIcons[n], on and ACTIVE_ICON or IDLE_ICON)
		navLabels[n].TextColor3 = on and ACTIVE_TEXT or IDLE_TEXT
		navLabels[n].Font = on and Enum.Font.GothamMedium or Enum.Font.Gotham
		local pg = pages[n]
		if on then
			if not pg.Visible then
				pg.Visible = true
				if not instant then animatePageIn(pg) end
			end
			if n == "Home" and record.homeIntro then task.defer(record.homeIntro) end
		else
			if pageTweens[pg] then pageTweens[pg]:Cancel() end
			pg.Visible = false
			pg.Position = PAGE_HOME
		end
		if on then
			local target = UDim2.fromOffset(18, y - 30 - NAV.top)
			NAV.reveal(y, instant)
			if instant then
				sel.Position = target
			else
				TweenService:Create(sel, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Position = target }):Play()
			end
		end
	end
end

for _, item in ipairs(navItems) do
	local name, y = item[1], item[4]
	local btn = new("TextButton", {
		Name = name .. "Tab", Position = UDim2.fromOffset(18, y - 30 - NAV.top), Size = UDim2.fromOffset(258, 54),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Active = true,
	}, NAV.scroll)
	btn.MouseButton1Click:Connect(function() flame(sel, 0.7); setTab(name) end)
end

-- Start on the default tab: the highlight (sel) is drawn at the second tab's spot by default, so without this the sidebar
-- showed the second tab selected while the Home page was on screen.
setTab(DEFAULT_TAB, true)

-- footer: Roblox avatar + username + how long the script has been running
local foot = frame(window, 18, 764, 258, 84, Color3.fromRGB(8, 8, 8), 0.3)
corner(foot, UDim.new(0, 20))
ashStroke(stroke(foot, Color3.new(1, 1, 1), 2.5, 0.1))
do   -- (own do-block: keeps the main script under Luau's 200-local limit)
local avatar = new("ImageLabel", {
	Position = UDim2.fromOffset(14, 18), Size = UDim2.fromOffset(48, 48),
	BackgroundColor3 = Color3.fromRGB(174, 174, 174), BorderSizePixel = 0, Image = "",
}, foot)
corner(avatar, UDim.new(1, 0))
stroke(avatar, C.greenText, 2)
task.spawn(function()
	local ok, img = pcall(function()
		return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	end)
	if ok and alive and avatar.Parent then avatar.Image = img end
end)
-- status dot on the avatar: green, glowing, and gently pulsing
do
	local DX, DY = 57, 61
	local glow = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(DX, DY), Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.greenText, BackgroundTransparency = 0.55, BorderSizePixel = 0,
	}, foot)
	corner(glow, UDim.new(1, 0))
	local statusDot = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(DX, DY), Size = UDim2.fromOffset(11, 11),
		BackgroundColor3 = C.greenText, BorderSizePixel = 0,
	}, foot)
	corner(statusDot, UDim.new(1, 0))
	stroke(statusDot, Color3.fromRGB(12, 12, 12), 2) -- dark ring so the dot stands out from the avatar
	local pulse = TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	TweenService:Create(glow, pulse, { Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 0.9 }):Play()
	TweenService:Create(statusDot, pulse, { Size = UDim2.fromOffset(13, 13) }):Play()
end
local userLbl = label(foot, player.Name, 74, 29, 17, C.text, Enum.Font.GothamMedium)
userLbl.RichText = false
userLbl.Size = UDim2.fromOffset(108, 24)
userLbl.TextTruncate = Enum.TextTruncate.AtEnd

-- Name privacy: the avatar always shows, but your username is hidden until you press Show (remembered between executes, separate from configs).
-- Everything that would print your name inside the hub (footer, Home welcome / signed-in lines, status tooltip) is registered here.
do
	local N = { shown = false, items = {} }
	FX.names = N
	-- Registers a name label so it can switch between the real and the hidden username.
	function N.add(lbl, full, masked)
		N.items[#N.items + 1] = { lbl = lbl, full = full, masked = masked }
		lbl.Text = N.shown and full or masked
	end
	local btn = new("TextButton", {
		Name = "ShowNameButton", Position = UDim2.fromOffset(190, 16), Size = UDim2.fromOffset(56, 26),
		BackgroundColor3 = Color3.fromRGB(44, 44, 44), BorderSizePixel = 0, AutoButtonColor = false,
		Text = "Show", TextColor3 = C.text, TextSize = 15, Font = Enum.Font.GothamMedium,
	}, foot)
	corner(btn, UDim.new(1, 0))
	stroke(btn, Color3.fromRGB(80, 80, 80), 1)
	-- Updates every registered label to show the real or the hidden username.
	local function refresh()
		for _, it in ipairs(N.items) do
			if it.lbl.Parent then it.lbl.Text = N.shown and it.full or it.masked end
		end
		btn.Text = N.shown and "Hide" or "Show"
		btn.BackgroundColor3 = N.shown and Color3.fromRGB(96, 96, 96) or Color3.fromRGB(44, 44, 44)
	end
	-- Turns "show username" on or off (and saves the choice when `save` is true).
	function N.set(on, save)
		N.shown = on == true
		refresh()
		if save and N.save then N.save(N.shown) end
	end
	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = N.shown and Color3.fromRGB(116, 116, 116) or Color3.fromRGB(64, 64, 64) }):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = N.shown and Color3.fromRGB(96, 96, 96) or Color3.fromRGB(44, 44, 44) }):Play()
	end)
	btn.MouseButton1Click:Connect(function() N.set(not N.shown, true) end)
	N.add(userLbl, player.Name, "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
end
local timeLbl = label(foot, "Running 00:00:00", 74, 56, 15, C.greenText, Enum.Font.Gotham)
timeLbl.Size = UDim2.fromOffset(172, 22)
local startedAt = os.time()
task.spawn(function()
	while alive and timeLbl.Parent do
		local t = os.time() - startedAt
		timeLbl.Text = string.format("Running %02d:%02d:%02d", math.floor(t / 3600), math.floor(t / 60) % 60, t % 60)
		task.wait(1)
	end
end)
end

------------------------------------------------------------------ CONTROLS (button / toggle / slider / dropdown / input / keybind)
--[[
	type = "button"   run = function() ... end  OR  url = "https://..."
	type = "toggle"   default = false, callback = function(on) ... end
	type = "slider"   min, max, default, step, suffix, callback = function(value) ... end
	type = "dropdown" options = { "A", "B" }, default = "A", width = 220, callback = function(option) ... end
	                  multi = true, picked = {}, clearOption = "A"  -> tick several options (ticked ones are the keys of entry.picked)
	                  Every multi / counter dropdown uses "+  name  -" rows: left click = add, right click = reduce, the + and - buttons do the same for touch.
	                  counter = true, counts = {}, limitOf = function(option) return max end, maxTotal = n, onOpen = function() end,
	                  clearOption, emptyText, isClearActive  -> every option has a number (option -> n in entry.counts); callback(option, delta, newCount)
	type = "input"    placeholder, default, numeric, clearOnSubmit, callback = function(text) ... end
	type = "keybind"  (Settings tab - minimize key)
	Optional on any entry: icon = "⚡", noSave = true
]]
local HttpService = game:GetService("HttpService")
local STORE_DIR = "WORST - SPTS"   -- folder in the executor workspace where everything is saved
local hasFiles = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"

local Store = {}
-- Saves text to WORST/<name> (kept in memory only when the executor has no file functions).
function Store.write(name, text)
	if hasFiles then
		if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder(STORE_DIR) then
			makefolder(STORE_DIR)
		end
		writefile(STORE_DIR .. "/" .. name, text)
		return true
	end
	env.WORSTHubStore = env.WORSTHubStore or {}
	env.WORSTHubStore[name] = text
	warn("[WORST Hub] writefile isn't available here - saved in memory only (lost when the game closes).")
	return false
end
-- Reads a file from the WORST folder; returns nil if it does not exist.
function Store.read(name)
	if hasFiles then
		local path = STORE_DIR .. "/" .. name
		if isfile(path) then return readfile(path) end
		return nil
	end
	return env.WORSTHubStore and env.WORSTHubStore[name]
end

-- One time only: copies your saved settings from the old "WORST" folder into "WORST - SPTS" (the old folder is left as it is).
do
	local OLD = "WORST"
	pcall(function()
		if not (hasFiles and typeof(isfolder) == "function" and isfolder(OLD)) then return end
		if isfile(STORE_DIR .. "/config.json") or isfile(STORE_DIR .. "/configs_index.json") then return end   -- already moved
		local names = { "config.json", "configs_index.json", "autosave.txt", "showname.txt" }
		if isfile(OLD .. "/configs_index.json") then   -- + every named configuration file
			local ok, list = pcall(function() return HttpService:JSONDecode(readfile(OLD .. "/configs_index.json")) end)
			if ok and type(list) == "table" then
				for _, it in ipairs(list) do
					if type(it) == "table" and type(it.file) == "string" then names[#names + 1] = it.file end
				end
			end
		end
		local moved = 0
		for _, n in ipairs(names) do
			if isfile(OLD .. "/" .. n) then
				Store.write(n, readfile(OLD .. "/" .. n))
				moved = moved + 1
			end
		end
		if moved > 0 then print(("[WORST Hub] Copied %d saved file(s) from 'WORST' to '%s'."):format(moved, STORE_DIR)) end
	end)
end

-- Show / Hide name choice (footer button): saved on its own, whatever the configuration / Auto Save settings are. Default = hidden.
if FX.names then
	FX.names.save = function(on) pcall(Store.write, "showname.txt", on and "1" or "0") end
	FX.names.set(Store.read("showname.txt") == "1", false)
end

------------------------------------------------------------------ ANIMATED BACKGROUND (GIF cut into image sheets)
-- Roblox can't play GIFs, so the GIF is cut into frames packed into 10 image sheets (bg_1.jpg ... bg_10.jpg) and flipped like a flipbook.
-- Put the 10 files into  <executor workspace>/WORST - SPTS/   -OR- upload them somewhere and set BG_URL to that folder link (ending with "/").
-- If the files can't be found the hub simply keeps its normal plain background.
do
	local BG_URL = "https://raw.githubusercontent.com/WORSTAsaiya/Background/main/"
	local SHEETS, COLS, ROWS, TOTAL = 10, 3, 5, 150
	local FRAME_W, FRAME_H, FPS = 320, 194, 30
	local getAsset = getcustomasset or getsynasset

	task.spawn(function()
		if not (hasFiles and getAsset and typeof(isfile) == "function") then return end
		pcall(function()
			if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder(STORE_DIR) then makefolder(STORE_DIR) end
		end)

		local ids = {}
		for i = 1, SHEETS do
			local path = STORE_DIR .. "/bg_" .. i .. ".jpg"
			if not isfile(path) and BG_URL ~= "" then
				local ok, data = pcall(function() return game:HttpGet(BG_URL .. "bg_" .. i .. ".jpg") end)
				if ok and type(data) == "string" and #data > 1000 then pcall(writefile, path, data) end
			end
			if not isfile(path) then
				warn("[WORST Hub] Background: " .. path .. " not found - using the plain background.")
				return
			end
			local okA, id = pcall(getAsset, path)
			if not okA then return end
			ids[i] = id
		end
		if not alive then return end

		local holder = new("Frame", {
			Name = "AnimatedBackground", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 0, ClipsDescendants = true,
		}, window)
		corner(holder, UDim.new(0, 28))
		-- while the loading screen is still showing, the background plays inside it
		local loadingScreen = window:FindFirstChild("Loader")
		if loadingScreen then holder.Parent = loadingScreen end
		local imgs = {}
		for i, id in ipairs(ids) do
			imgs[i] = new("ImageLabel", {
				Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = id, ZIndex = 0,
				ImageRectSize = Vector2.new(FRAME_W, FRAME_H), ImageRectOffset = Vector2.new(0, 0),
				ScaleType = Enum.ScaleType.Stretch, Visible = (i == 1),
			}, holder)
			corner(imgs[i], UDim.new(0, 28))
		end
		corner(new("Frame", { -- dark layer so the text stays readable
			Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.window, BackgroundTransparency = PERF.DIM, BorderSizePixel = 0, ZIndex = 0,
		}, holder), UDim.new(0, 28))
		-- PreloadAsync can take minutes (or never return) with executor files, and everything below waits for it: the panel stayed
		-- solid and the animation never started. Preload in the background instead of waiting for it.
		task.spawn(function() pcall(function() game:GetService("ContentProvider"):PreloadAsync(imgs) end) end)
		FX.holder, FX.panel = holder, panel
		FX.panelTrans = 0.5   -- (was 0.8) main panel (higher = more of the animated background shows through)
		panel.BackgroundTransparency = FX.bg and FX.panelTrans or 0 -- lets the animation show through the main panel
		holder.Visible = FX.bg

		local PER = COLS * ROWS
		local t0, cur, lastF = os.clock(), 1, -1
		while alive and holder.Parent do
			if window.Visible and FX.bg then
				local f = math.floor((os.clock() - t0) * FPS) % TOTAL
				local sheet, k = math.floor(f / PER) + 1, f % PER
				if f ~= lastF and imgs[sheet] then
					lastF = f
					imgs[sheet].ImageRectOffset = Vector2.new((k % COLS) * FRAME_W, math.floor(k / COLS) * FRAME_H)
					if sheet ~= cur then
						imgs[sheet].Visible = true
						imgs[cur].Visible = false
						cur = sheet
					end
				end
				task.wait()   -- every frame (a fixed 0.04s wait caps the flipbook at 25 steps/s, so 30 FPS would skip frames)
			else
				task.wait(0.5)   -- window hidden (Mini Ui) or background off: nothing to animate, so don't wake up every frame
			end
		end
	end)
end

local Config = {}
-- Readability for EVERY text of the window: Gotham (thin) -> GothamMedium and a soft dark outline, so text stays clear
-- over the animated background. Called for all existing texts before the open animation and for every text added later.
function Config.readable(d)
	if not (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) then return end
	if d.Text == "✓" or d.Text == "X" then return end
	if d.Font == Enum.Font.Gotham then d.Font = Enum.Font.GothamMedium end
	if d.TextStrokeTransparency >= 1 and (PERF.TEXT_OUTLINE or d.TextSize >= PERF.OUTLINE_MIN_SIZE) then
		d.TextStrokeColor3 = Color3.new(0, 0, 0)
		d.TextStrokeTransparency = 0.55
	end
end
Config.override  = {}   -- control id -> value that is SAVED instead of the live one (empty here)
Config.pageLists = {}   -- tab name -> the scrolling list of a one-page tab
Config.execName = function()   -- the executor's name as it reports itself ("Unknown" when it doesn't)
	local name = "Unknown"
	pcall(function()
		if typeof(identifyexecutor) == "function" then
			local n = identifyexecutor()
			if n then name = tostring(n) end
		end
	end)
	return name
end
-- (the FPS cap was removed: the script never changes the FPS)
local controls = {}

------------------------------------------------------------------ TAB CONTENTS
-- Calls fn safely (an error in it never breaks the hub).
local function safe(fn, ...)
	if typeof(fn) ~= "function" then return true end
	local ok, err = pcall(fn, ...)
	if not ok then warn("[WORST Hub] error: " .. tostring(err)) end
	return ok, err
end

-- Home is drawn by hand further down. Settings is a list of pages, each page a list of rows.
-- Row types: toggle (callback(on)), dropdown (callback(option)), slider, input, button (run()), keybind, configsave, configlist.
-- SERVER HOP (Settings > Ui): Server Count, Hop if, Auto Server Hop, Hop Now.
--   Server Count = how many players the server you JOIN should have (the closest one is used when none has exactly that many)
--   Hop if       = hop away when the CURRENT server reaches this many players (can't be lower than Server Count)
-- The server list comes from Roblox's public server list (needs the executor's game:HttpGet).
local HOP = (function()
	local TeleportService = game:GetService("TeleportService")
	local NUMS = {}
	for i = 1, 30 do NUMS[i] = tostring(i) end
	local serverCount, hopIf = 5, 10
	local hopping = false
	local countEntry, hopIfEntry

	-- RECENT SERVERS: every server you were in during the last hour is remembered (WORST - SPTS/recent_servers.json),
	-- so a hop never puts you back into one you just left.
	local RECENT_FILE, RECENT_KEEP = "recent_servers.json", 60 * 60
	local function loadRecent()
		local t = {}
		local okR, raw = pcall(Store.read, RECENT_FILE)
		if okR and raw then
			local okJ, data = pcall(function() return HttpService:JSONDecode(raw) end)
			if okJ and type(data) == "table" then
				for id, at in pairs(data) do
					if type(at) == "number" and os.time() - at < RECENT_KEEP then t[id] = at end
				end
			end
		end
		return t
	end
	local recent = loadRecent()
	recent[game.JobId] = os.time()
	pcall(Store.write, RECENT_FILE, HttpService:JSONEncode(recent))

	-- AUTO EXECUTE: the hub is queued to run again after a teleport (server hop, auto rejoin...), loaded from SCRIPT_URL
	-- (so it is always the newest version). Turning the toggle off writes autoexec.txt = 0 and the queued code then does nothing.
	local SCRIPT_URL = "https://raw.githubusercontent.com/sinstick/SinstickSPTS/refs/heads/main/SPTS.lua"
	local autoExec = true
	local function queueSelf()
		local q = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
		if typeof(q) ~= "function" then return false end
		if env.WORSTQueuedFor == game.JobId then return true end   -- (queued once per server, even if you execute again)
		env.WORSTQueuedFor = game.JobId
		pcall(q, ([[
if game.PlaceId ~= %d then return end
if not game:IsLoaded() then game.Loaded:Wait() end
local f = %q
if isfile and readfile and isfile(f) and readfile(f) == "0" then return end
task.wait(3)
loadstring(game:HttpGet(%q))()
]]):format(game.PlaceId, STORE_DIR .. "/autoexec.txt", SCRIPT_URL))
		return true
	end

	-- the public servers of this game: { { id, playing, maxPlayers }, ... } (up to 5 pages of 100)
	local function serverList()
		local out, cursor = {}, ""
		for _ = 1, 5 do
			local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s"):format(
				game.PlaceId, cursor ~= "" and ("&cursor=" .. cursor) or "")
			local ok, body = pcall(function() return game:HttpGet(url) end)
			if not ok then break end
			local okJ, data = pcall(function() return HttpService:JSONDecode(body) end)
			if not (okJ and type(data) == "table" and type(data.data) == "table") then break end
			for _, sv in ipairs(data.data) do
				if type(sv) == "table" and sv.id and tonumber(sv.playing) then
					out[#out + 1] = { id = sv.id, playing = tonumber(sv.playing), maxPlayers = tonumber(sv.maxPlayers) or 99 }
				end
			end
			cursor = data.nextPageCursor
			if not cursor or cursor == "" then break end
		end
		return out
	end

	-- joins the server whose player count is closest to Server Count (never this one, never a full one)
	SPTS.isHopping = function() return hopping end   -- (Auto Rejoin ignores error messages while a hop is teleporting)
	local function hop(reason)
		if hopping then return false, "already hopping" end
		hopping = true
		local list = serverList()
		local good = {}
		for _, sv in ipairs(list) do
			if sv.id ~= game.JobId and not recent[sv.id] and sv.playing < sv.maxPlayers then good[#good + 1] = sv end
		end
		table.sort(good, function(a, b)
			local da, db = math.abs(a.playing - serverCount), math.abs(b.playing - serverCount)
			if da ~= db then return da < db end
			return a.playing < b.playing
		end)
		if #good == 0 then
			hopping = false
			return false, (#list == 0) and "couldn't get the server list" or "no other server found (recent ones are skipped)"
		end
		if autoExec then queueSelf() end
		for i = 1, math.min(#good, 5) do   -- if a teleport fails, the next closest one is tried
			local sv = good[i]
			SPTS.log("info", ("Server hop%s: joining a server with %d players"):format(reason and (" (" .. reason .. ")") or "", sv.playing))
			pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, sv.id, player) end)
			task.wait(8)   -- still here after 8 s = that teleport didn't work
			if not alive then break end
		end
		hopping = false
		return false, "teleports didn't go through"
	end

	countEntry = {
		-- DROPDOWN "Server Count": players in the server you join
		type = "dropdown", name = "Server Count", icon = "👥", options = NUMS, default = tostring(serverCount), width = 120,
		desc = "How many players the server you join should have.",
		callback = function(opt)
			serverCount = tonumber(opt) or serverCount
			if hopIf < serverCount and not Config.applying then   -- Hop if can't be lower: it moves up with it
				hopIf = serverCount
				if hopIfEntry._refresh then hopIfEntry._refresh(tostring(hopIf)) end
			end
		end,
	}
	hopIfEntry = {
		-- DROPDOWN "Hop if": hop when the current server has this many players (numbers under Server Count are grey)
		type = "dropdown", name = "Hop if", icon = "🚪", options = NUMS, default = tostring(hopIf), width = 120,
		desc = "Hop away when the current server reaches this many players (not lower than Server Count).",
		isDisabled = function(opt) return (tonumber(opt) or 0) < serverCount end,
		callback = function(opt) hopIf = math.max(tonumber(opt) or hopIf, serverCount) end,
	}
	local autoOn, autoRun = false, 0
	local autoEntry = {
		-- TOGGLE "Auto Server Hop": checks the player count every 5 seconds
		type = "toggle", name = "Auto Server Hop", icon = "🔀",
		desc = "Hops to another server by itself when this one reaches the Hop if number.",
		callback = function(v)
			autoOn = v == true
			autoRun = autoRun + 1
			if not autoOn then return end
			local my = autoRun
			task.spawn(function()
				task.wait(10)   -- give the server time to load everyone first
				local HOP_RETRY = 60   -- seconds to wait after a hop that didn't work (no server / teleport failed)
				local retryAt = 0
				while autoOn and alive and my == autoRun do
					local n = #Players:GetPlayers()
					if n >= hopIf and not hopping and os.clock() >= retryAt then
						FX.Status.set("hop", ("Server has %d players (Hop if %d) - hopping"):format(n, hopIf))
						local _, why = hop(("%d players here"):format(n))
						if alive and autoOn and my == autoRun then   -- (still here: the hop didn't work)
							retryAt = os.clock() + HOP_RETRY
							FX.Status.set("hop", ("Waiting: couldn't hop (%s) - trying again"):format(tostring(why or "?")), HOP_RETRY)
						end
					elseif n < hopIf and os.clock() >= retryAt then
						FX.Status.set("hop", nil)   -- (nothing to do: no card on Home)
					end
					task.wait(5)
				end
				FX.Status.set("hop", nil)
			end)
		end,
	}
	local nowEntry = {
		-- BUTTON "Hop Now"
		type = "button", name = "Hop Now", icon = "🚀", btnText = "Hop", noSave = true,
		desc = "Joins another server right now (the one closest to Server Count).",
		run = function()
			local ok, why = hop("Hop Now")
			if not ok then error(why) end   -- (shows "Failed" on the button)
			return true
		end,
	}
	local execEntry = {
		-- TOGGLE "Auto Execute after Hop / Rejoin": the hub starts again by itself in the new server
		type = "toggle", name = "Auto Execute after Hop / Rejoin", icon = "♻", default = true,
		desc = "Runs the hub again by itself after a server hop or rejoin (newest version from GitHub).",
		callback = function(v)
			autoExec = v == true
			pcall(Store.write, "autoexec.txt", autoExec and "1" or "0")
			if autoExec then
				if not queueSelf() then warn("[WORST Hub] Your executor has no queue_on_teleport - Auto Execute can't work here.") end
			end
		end,
	}
	SPTS.queueSelf = function() if autoExec then return queueSelf() end end
	return { countEntry, hopIfEntry, autoEntry, nowEntry, execEntry }
end)()

local TAB_SCRIPTS = {
	Home = {},
	Settings = { pages = { { name = "Ui", entries = {
		{
			-- TOGGLE "Animated Background": floating ash and the animated image behind the UI.
			type = "toggle", name = "Animated Background", icon = "🎨", default = true,
			desc = "Floating ash and a soft glow behind the UI. Turn it off if you want the UI as light as possible.",
			callback = function(on)
				FX.bg = on == true
				if FX.layer then FX.layer.Visible = FX.bg end
				if FX.holder then FX.holder.Visible = FX.bg end   -- the animated GIF background
				if FX.panel then FX.panel.BackgroundTransparency = FX.bg and (FX.panelTrans or 0.8) or 0 end   -- solid panel when off
			end,
		},
		{
			type = "keybind", name = "Minimize Keybind", icon = "🔑",
			desc = "Click the box, then press any key. Default: Left Ctrl.",
		},
		{
			-- TOGGLE "Auto Save Configuration": saves every toggle you change and loads it again on the next execute.
			type = "toggle", name = "Auto Save Configuration", icon = "S", noSave = true, default = true,
			desc = "Saves every toggle you change. Switches on by itself and loads your saved settings every time you execute.",
			callback = function(on) Config.setAuto(on) end,
		},
		(function()
			-- TOGGLE "Show FPS": a small FPS / ping read-out in the top right corner of the screen (outside the hub window)
			local RunService = game:GetService("RunService")
			local lbl, conn
			-- Removes the read-out.
			local function stop()
				if conn then conn:Disconnect() conn = nil end
				if lbl then lbl:Destroy() lbl = nil end
			end
			-- Reads your ping.
			local function getPing()
				local ok, v = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
				if ok and tonumber(v) then return math.floor(v + 0.5) end
				return nil
			end
			return {
				type = "toggle", name = "Show FPS", icon = "📊",
				desc = "Shows your FPS and ping in the top right corner of the screen.",
				callback = function(on)
					stop()
					if not on then return end
					lbl = new("TextLabel", {
						Name = "FpsOverlay", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 10),
						Size = UDim2.fromOffset(190, 28), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.4,
						BorderSizePixel = 0, Text = "FPS ...", TextColor3 = Color3.new(1, 1, 1), TextSize = 16,
						Font = Enum.Font.GothamMedium, ZIndex = 600,
					}, gui)
					corner(lbl, UDim.new(0, 8))
					local frames, acc = 0, 0
					conn = RunService.Heartbeat:Connect(function(dt)
						frames += 1
						acc += dt
						if acc >= 0.5 and lbl then
							local ping = getPing()
							lbl.Text = ("FPS %d  |  Ping %s"):format(math.floor(frames / acc + 0.5), ping and (ping .. " ms") or "--")
							frames, acc = 0, 0
						end
					end)
				end,
			}
		end)(),
		(function()
			-- TOGGLE "Anti Afk": Roblox kicks you after 20 minutes without input. When it notices you are idle,
			-- this sends a tiny fake click so the kick never happens.
			local conn
			return {
				type = "toggle", name = "Anti Afk", icon = "⏰", default = true,
				desc = "Stops Roblox from kicking you for being idle (20 minutes).",
				callback = function(on)
					if conn then conn:Disconnect() conn = nil end
					if not on then return end
					conn = connect(player.Idled, function()
						pcall(function()
							local vu = game:GetService("VirtualUser")
							vu:CaptureController()
							vu:ClickButton2(Vector2.new())
						end)
					end)
				end,
			}
		end)(),
		(function()
			-- TOGGLE "Auto Rejoin when kicked": when Roblox shows a kick / disconnect message, joins the game again
			-- (tries every 5 seconds until it works).
			local on, watching, rejoining = false, false, false
			local function rejoin()
				if rejoining then return end   -- one rejoin loop at a time
				if SPTS.isHopping and SPTS.isHopping() then return end   -- a server hop's own teleport, not a kick
				rejoining = true
				task.spawn(function()
					local TS = game:GetService("TeleportService")
					if SPTS.queueSelf then pcall(SPTS.queueSelf) end   -- the hub starts again after the rejoin
					while on and alive do
						pcall(function() TS:Teleport(game.PlaceId, player) end)
						task.wait(5)
					end
					rejoining = false
				end)
			end
			local function watch()
				if watching then return end
				watching = true
				connect(game:GetService("GuiService").ErrorMessageChanged, function(msg)
					if on and type(msg) == "string" and msg ~= "" then rejoin() end
				end)
				pcall(function()   -- the kick screen itself (CoreGui), in case the message signal is quiet
					local overlay = game:GetService("CoreGui"):FindFirstChild("RobloxPromptGui")
					overlay = overlay and overlay:FindFirstChild("promptOverlay")
					if overlay then
						connect(overlay.ChildAdded, function(ch)
							if on and ch.Name == "ErrorPrompt" then rejoin() end
						end)
					end
				end)
			end
			return {
				type = "toggle", name = "Auto Rejoin when kicked", icon = "🔁", default = false,
				desc = "Joins the game again by itself when you get kicked or disconnected.",
				callback = function(v)
					on = v == true
					if on then watch() end
				end,
			}
		end)(),
		HOP[1], HOP[2], HOP[3], HOP[4], HOP[5],
		{
			-- BUTTON "Mini Ui": shrinks the hub into the small bubble (click the bubble or press the minimize key to come back).
			type = "button", name = "Mini Ui", icon = "📱", noSave = true,
			desc = "Shrinks the hub into the small bubble. Click the bubble, or press the minimize key, to come back.",
			run = function()
				local f = record.miniUi
				if not f then return false, "Mini Ui isn't available" end
				return f()
			end,
		},
		{
			type = "configsave", name = "Save Configuration", icon = "💾", noSave = true,
			desc = "Type a name, then Save to add it to the list below.",
		},
		{
			type = "configlist", name = "Configuration List", icon = "📂", noSave = true,
			desc = "Press a configuration to see its toggles. Load applies it, x deletes it.",
		},
	} },
	{ name = "General", entries = (function()
		local RS = game:GetService("ReplicatedStorage")
		local function fire(args)
			local remote = RS:FindFirstChild("RemoteEvent") or RS:WaitForChild("RemoteEvent", 5)
			if remote then remote:FireServer(args) end
		end

		-- AURA: showing when your character has any SPTS_..._AURA effect
		local function auraShowing()
			local char = player.Character
			if not char then return false end
			for _, o in ipairs(char:GetDescendants()) do
				if o.Name:match("^SPTS_%u+_AURA$") then return true end
			end
			return false
		end

		-- INVISIBLE: follows the server's "Invisible" message ({ "Invisible", true/false, player })
		local isInvisible, invisWatch = false, false
		local function watchInvisible()
			if invisWatch then return end
			invisWatch = true
			local remote = RS:FindFirstChild("RemoteEvent") or RS:WaitForChild("RemoteEvent", 5)
			if remote then
				connect(remote.OnClientEvent, function(data)
					if type(data) == "table" and data[1] == "Invisible" and data[3] == player then
						isInvisible = data[2] == true
					end
				end)
			end
			connect(player.CharacterAdded, function() isInvisible = false end)   -- a new character starts visible
		end

		local hideEntry, fakeEntry = (function()
				-- HIDE NAME + FAKE USERNAME (only on YOUR screen - other players still see the real names)
				-- Looks at the name tags above every character (BillboardGui texts that contain the player's name or display name):
				--   Hide Name     -> those texts are hidden (yours and everyone's), and Roblox's own name tag too
				--   Fake Username -> in YOUR tag, your name is shown as the fake one instead
				-- The original texts are remembered, so switching off puts everything back.
				local hide, fake = false, ""
				local function plainReplace(text, find, with)
					local i, j = text:find(find, 1, true)
					if not i then return text end
					return text:sub(1, i - 1) .. with .. text:sub(j + 1)
				end
				local function apply()
					for _, p in ipairs(Players:GetPlayers()) do
						local char = p.Character
						if char then
							local hum = char:FindFirstChildOfClass("Humanoid")
							if hum then
								if hide and hum.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
									if hum:GetAttribute("WORSTDist") == nil then hum:SetAttribute("WORSTDist", hum.DisplayDistanceType.Name) end
									hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
								elseif not hide and hum:GetAttribute("WORSTDist") then
									pcall(function() hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType[hum:GetAttribute("WORSTDist")] end)
									hum:SetAttribute("WORSTDist", nil)
								end
							end
							for _, d in ipairs(char:GetDescendants()) do
								if (d:IsA("TextLabel") or d:IsA("TextButton")) and d:FindFirstAncestorWhichIsA("BillboardGui") then
									local orig = d:GetAttribute("WORSTOrig")
									local text = orig or d.Text
									local hasName = text:find(p.Name, 1, true) or (p.DisplayName ~= "" and text:find(p.DisplayName, 1, true))
									if hasName then
										if not orig then d:SetAttribute("WORSTOrig", d.Text) orig = d.Text end
										if hide then
											d.Visible = false
										else
											d.Visible = true
											local want = orig
											if p == player and fake ~= "" then
												want = plainReplace(plainReplace(orig, p.Name, fake), p.DisplayName, fake)
											end
											if d.Text ~= want then d.Text = want end
											if want == orig then d:SetAttribute("WORSTOrig", nil) end   -- back to normal: forget it
										end
									end
								end
							end
						end
					end
				end
				local running = false
				local function ensureLoop()
					if running then return end
					running = true
					task.spawn(function()
						while alive and (hide or fake ~= "") do
							pcall(apply)
							task.wait(1)
						end
						pcall(apply)   -- one last pass puts the real names back
						running = false
					end)
				end
				table.insert(cleanupHooks, function() hide, fake = false, "" pcall(apply) end)
				return {
					type = "toggle", name = "Hide Name", icon = "🙈",
					desc = "Hides the names above every player (yours too). Only on your screen.",
					callback = function(v)
						hide = v == true
						if hide or fake ~= "" then ensureLoop() else pcall(apply) end
					end,
				}, {
					type = "input", name = "Fake Username", icon = "🎭", placeholder = "Type a fake name", default = "",
					desc = "Shows this instead of your name above your character (empty = your real name). Only on your screen.",
					callback = function(text)
						fake = (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")):sub(1, 30)
						if hide or fake ~= "" then ensureLoop() else pcall(apply) end
					end,
				}
			end)()
		local auraOn, auraRun = false, 0
		local invisOn, invisRun = false, 0
		return {
			{
				-- TOGGLE "Auto Hide Aura": hides your aura whenever it shows (also after respawning)
				type = "toggle", name = "Auto Hide Aura", icon = "🌫",
				desc = "Hides your aura whenever it is showing (checked every 2 seconds).",
				callback = function(v)
					auraOn = v == true
					auraRun = auraRun + 1
					if not auraOn then return end
					local my = auraRun
					task.spawn(function()
						while auraOn and alive and my == auraRun do
							if auraShowing() then
								pcall(fire, { "ConcealRevealAura" })
								task.wait(3)   -- give the server time before checking again (the remote switches it on / off)
							end
							task.wait(2)
						end
					end)
				end,
			},
			{
				-- TOGGLE "Auto Invisible": keeps you invisible (uses the Invisible skill when you are visible)
				type = "toggle", name = "Auto Invisible", icon = "👻",
				desc = "Keeps you invisible: uses the Invisible skill whenever you are visible (checked every 2 seconds).",
				callback = function(v)
					invisOn = v == true
					invisRun = invisRun + 1
					if not invisOn then return end
					watchInvisible()
					local my = invisRun
					task.spawn(function()
						while invisOn and alive and my == invisRun do
							if not isInvisible and player.Character then
								pcall(fire, { "Skill_Invisible" })
								task.wait(5)   -- wait for the server's answer (and the skill cooldown) before trying again
							end
							task.wait(2)
						end
					end)
				end,
			},
			hideEntry, fakeEntry,
			(function()
				-- TOGGLE "Limitless Teleport": press V to teleport to where your mouse points (no limit).
				-- On: the game's own Teleport skill is moved from V to 9 (so V is free). Off: the skill goes back to V.
				local on, conn = false, nil
				local mouse = player:GetMouse()
				local function tpToMouse()
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if not hrp or not mouse.Target then return end   -- (pointing at the sky: nothing to stand on)
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.CFrame = CFrame.new(mouse.Hit.Position + Vector3.new(0, 5, 0))
				end
				return {
					type = "toggle", name = "Limitless Teleport", icon = "⚡",
					desc = "Press V to teleport to your mouse. The game's own Teleport skill moves to 9 while this is on.",
					callback = function(v)
						local was = on
						on = v == true
						if on and not was then
							pcall(fire, { "Register_Hotkey_Request", Enum.KeyCode.Nine, "Teleport" })
						elseif was and not on then
							pcall(fire, { "Register_Hotkey_Request", Enum.KeyCode.V, "Teleport" })
						end
						if conn then conn:Disconnect() conn = nil end
						if not on then return end
						conn = connect(UserInputService.InputBegan, function(input, gpe)
							if gpe or not on or UserInputService:GetFocusedTextBox() then return end   -- (not while typing)
							if input.KeyCode == Enum.KeyCode.V then pcall(tpToMouse) end
						end)
					end,
				}
			end)(),
		}
	end)() },
} },
}


------------------------------------------------------------------ TABS (empty: add your own rows)
-- Each tab is a list of rows. Example row:
--   { type = "toggle", name = "My Toggle", icon = "⚡", default = false, desc = "What it does.", callback = function(on) end },
-- Row types: toggle, button (run), dropdown, slider, input, info. A tab can also have pages: { pages = { { name = "Page", entries = { ... } } } }
-- TRAIN tab: two pages. "Train" (Main Train, Auto Train, advice rows) and "Quest" (Auto Quest).
do
	local MODES = table.clone(SPTS.SPECIAL_MODES)   -- (edited in place: Fist Weight / Body Chains only once you can use them)
	local bestRow = { type = "info", name = "Best Right Now", icon = GAME_ICONS.bt, noSave = true, desc = "Reading your stats..." }
	local nextRow = { type = "info", name = "Next Unlock", icon = GAME_ICONS.rank, noSave = true, desc = "" }

	-- SUB TRAIN row: shown for Body Toughness / Fist, slides up (closes) for Psychic / Movement Speed / Jump Power
	local subOpts = table.clone(SPTS.SUB_OPTIONS)   -- this table is edited in place when Main Train changes (the dropdown follows it)
	local subEntry = {
		type = "dropdown", name = "Sub Train", icon = "➕", options = subOpts, default = SPTS.subTrain, width = 240,
		desc = "What you do at the Main Train spot (tool, or the leg weight for speed + jump).",
		-- grey (can't be picked) when it is already the Main Train
		isDisabled = function(opt) return (SPTS.mainTrain == "Fist" and opt == "Fist Strength" and not SPTS.fistWeight) or opt == SPTS.mainShown end,
		callback = function(opt)
			SPTS.subTrain = opt; SPTS.wakeEquip = true
			SPTS.applySpecial()
			SPTS.spotCap["Body Toughness"] = nil
			if SPTS.onSubChanged then SPTS.onSubChanged() end   -- slides "BT Chain" down / up
		end,
	}
	-- gives the Sub Train dropdown the options of this Main Train (an option that isn't there anymore -> the first one)
	local function updateSubOptions(main)
		local want = SPTS.subList()
		if not want then
			-- no Sub Train for this Main Train (e.g. Body Chains for everyone else): nothing extra is done
			if SPTS.SUB_FOR[SPTS.mainTrain] then SPTS.subTrain = "None" end
			return
		end
		table.clear(subOpts)
		for _, o in ipairs(SPTS.usable(want, SPTS.subTrain)) do subOpts[#subOpts + 1] = o end
		local pickOpt = table.find(subOpts, SPTS.subTrain) and SPTS.subTrain or subOpts[1]
		-- Main Train Fist (picked by you OR by Auto Quest) -> Sub Train becomes Movement/Jump by itself
		-- (not while a saved configuration is loading: then your saved Sub Train is kept)
		if main == "Fist" and not Config.applying then pickOpt = SPTS.MOVE_SUB end
		if main == "Fist" and (pickOpt == "Fist Strength" or pickOpt == "Fist Weight") then pickOpt = SPTS.MOVE_SUB end
		SPTS.subTrain = pickOpt
		SPTS.wakeEquip = true
		if subEntry._refresh then subEntry._refresh(pickOpt) end
		if SPTS.onSubChanged then SPTS.onSubChanged() end
	end
	-- TOGGLE "Death Grind": only shown for Main Train = Body Toughness (slides down / up like Sub Train)
	local grindEntry = {
		type = "toggle", name = "Death Grind", icon = GAME_ICONS.skull, default = true,
		desc = "ON: harder BT areas, dies then rests one area lower (Rest Time). OFF: safe areas only (the area's AFK number), heals one area back.",
		callback = function(v)
			SPTS.deathGrind = v == true
			SPTS.spotCap["Body Toughness"] = nil
			SPTS.wakeEquip = true
		end,
	}
	-- SLIDER "Rest Time": seconds Death Grind rests one area lower after a death (only shown with Body Toughness)
	SPTS.restTime = 30
	local restEntry = {
		type = "slider", name = "Rest Time", icon = "⏱", min = 0, max = 120, default = 30, step = 5, suffix = " s",
		desc = "Death Grind: how long it trains one area lower after dying, before going back to die again.",
		callback = function(v) SPTS.restTime = tonumber(v) or 30 end,
	}
	-- DROPDOWN "BT Chain": the game's new chains for Body Toughness (only shown with Body Toughness)
	-- DROPDOWN "BT Chain": which chain - only slides down when Sub Train = "Chain"
	local CHAIN_OPTS = { "Chain 1 (25T)", "Chain 2 (60Qa)", "Chain 3 (150Qi)", "Chain 4 (399.9Sx)" }   -- (the BT each chain needs; 2-4 not tested yet)
	local chainEntry = {
		type = "dropdown", name = "BT Chain", icon = GAME_ICONS.chain, options = CHAIN_OPTS, default = CHAIN_OPTS[1], width = 220,
		desc = "Holds this chain (slot 5) while training BT. Much bigger gains, much harder areas.",
		callback = function(opt)
			local n = 1
			for i, o in ipairs(CHAIN_OPTS) do if o == opt then n = i end end
			SPTS.chain = n
			SPTS.chainSent = nil
			SPTS.spotCap["Body Toughness"] = nil
		end,
	}
	local slideState = {}
	local function slideRow(entry, show, animate)
		local row = entry._row
		local stt = slideState[entry] or { shown = nil, n = 0 }
		slideState[entry] = stt
		if not row or stt.shown == show then return end
		stt.shown = show
		stt.n = stt.n + 1
		local my = stt.n
		row.ClipsDescendants = true
		local st = row:FindFirstChildOfClass("UIStroke")
		local function tw(o, props, t, style, dir)
			TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
		end
		if not animate then
			row.Visible = show
			row.Size = UDim2.fromOffset(1066, 84)
			if st then st.Transparency = 0 end
		elseif show then   -- slides down (opens)
			row.Size = UDim2.fromOffset(1066, 0)
			if st then st.Transparency = 1 end
			row.Visible = true
			tw(row, { Size = UDim2.fromOffset(1066, 84) }, 0.35, Enum.EasingStyle.Quint)
			if st then tw(st, { Transparency = 0 }, 0.35) end
		else               -- slides up (closes)
			tw(row, { Size = UDim2.fromOffset(1066, 0) }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			if st then tw(st, { Transparency = 1 }, 0.18) end
			task.delay(0.24, function() if my == stt.n and row.Parent then row.Visible = false end end)
		end
	end
	local subShown
	local function showSub(show, animate)
		if subEntry._row then subShown = show end
		slideRow(subEntry, show, animate)
		slideRow(grindEntry, SPTS.mainTrain == "Body Toughness", animate)
		slideRow(restEntry, SPTS.mainTrain == "Body Toughness", animate)
		slideRow(chainEntry, false, animate)   -- (the chain is picked by itself now: Main Train "Body Chains")
	end
	SPTS.onSubChanged = function()
		slideRow(chainEntry, false, true)
		-- (Fist Weight's Sub Train can move you to the BT area or away from it)
		slideRow(grindEntry, SPTS.mainTrain == "Body Toughness", true)
		slideRow(restEntry, SPTS.mainTrain == "Body Toughness", true)
	end
	-- every few seconds: Fist Weight / Body Chains appear in the lists once you can use them (the picked ones stay)
	local function refreshLists()
		local m = SPTS.usable(SPTS.SPECIAL_MODES, SPTS.mainShown)
		local same = #m == #MODES
		if same then for i, o in ipairs(m) do if MODES[i] ~= o then same = false break end end end
		if not same then
			table.clear(MODES)
			for _, o in ipairs(m) do MODES[#MODES + 1] = o end
		end
		local want = SPTS.subList()
		if want then
			local sl = SPTS.usable(want, SPTS.subTrain)
			local sameS = #sl == #subOpts
			if sameS then for i, o in ipairs(sl) do if subOpts[i] ~= o then sameS = false break end end end
			if not sameS then
				table.clear(subOpts)
				for _, o in ipairs(sl) do subOpts[#subOpts + 1] = o end
			end
		end
	end
	task.spawn(function()
		while alive do
			pcall(refreshLists)
			task.wait(3)
		end
	end)

	-- writes the advice into the two rows (their description line)
	local function refresh()
		if subShown == nil and subEntry._row then   -- first run: no animation
			updateSubOptions(SPTS.mainTrain)
			showSub(SPTS.subList() ~= nil, false)
		end
		if not (bestRow._desc and nextRow._desc) then return end   -- rows not built yet
		local mode = SPTS.mainTrain
		local t1, t2
		if mode == "Movement Speed" or mode == "Jump Power" then
			local a = SPTS.legAdvice()
			if a then
				t1, t2 = a.best, a.next
			else
				t1, t2 = "Can't read your stats yet.", "Open the game's stats menu once, then wait a second."
			end
		else
			local a = SPTS.spotAdvice(mode)
			if a then
				t1, t2 = a.best, a.next
			else
				t1, t2 = "Can't read your stats yet.", "Open the game's stats menu once, then wait a second."
			end
		end
		if bestRow._desc.Text ~= t1 then bestRow._desc.Text = t1 end
		if nextRow._desc.Text ~= t2 then nextRow._desc.Text = t2 end
	end

	local trainEntries = {
		{
			-- DROPDOWN "Main Train": where you train (and what the rows below show)
			type = "dropdown", name = "Main Train", icon = GAME_ICONS.arm, options = MODES, default = "Movement Speed", width = 240,
			desc = "Where you train. Auto Train follows it (Auto Quest can take over).",
			callback = function(opt)
				-- the shown name -> the real training (+ Fist Weight / Body Chains)
				if opt == "Fist" then opt = "Fist Strength" end   -- (an old saved "Fist")
				SPTS.mainShown = SPTS.SPECIAL_MAIN[opt] and opt or "Movement Speed"
				SPTS.mainTrain = SPTS.SPECIAL_MAIN[SPTS.mainShown]   -- (the Sub Train can still change it, see applySpecial)
				SPTS.fistWeight = SPTS.mainShown == "Fist Weight"
				SPTS.chainSent = nil
				SPTS.spotCap["Body Toughness"] = nil
				SPTS.wakeEquip = true
				updateSubOptions(SPTS.mainTrain)
				SPTS.applySpecial()
				showSub(SPTS.subList() ~= nil, true)
				refresh()
			end,
		},
		subEntry,
		chainEntry,
		grindEntry,
		restEntry,
		(function()
			-- TOGGLE "Auto Equip Best Weight": wears the best leg weight for your Main Train and switches when needed.
			-- Uses the game's own remote: RemoteEvent:FireServer({ "EquipWeight_Request", n })  n = 1 for 100 LB, 2 for 1 TON ... (order of SPTS.LEGS), 0 = take it off
			-- * It only fires when the weight it wants CHANGES (sending the same weight again might take it off).
			-- * Switching the Main Train dropdown makes it check right away (Jump Power and Movement Speed can need different weights).
			-- * When the game says "Your leg weight is too heavy to train <stat>!", it goes one weight lower for that mode
			--   and tries the heavier one again once the stat has grown 30 %.
			local on, lastSent, lastSentAt, runId = false, nil, 0, 0
			-- after dying the game takes your weight off: forget what was sent, so it is equipped again after the respawn
			connect(player.CharacterAdded, function()
				lastSent = nil
				SPTS.chainSent = nil   -- the chain comes off when you die too
				SPTS.chainReadyAt = os.clock() + 1.5
				task.delay(1.5, function() lastSent = nil; SPTS.wakeEquip = true end)
			end)
			-- training spots live in SPTS.SPOTS (top of the script): the hub keeps you within SPOT_RADIUS of the right one (checked every SPOT_CHECK s)
			local SPOT_RADIUS, SPOT_CHECK = 20, 5
			-- SPOTS CLOSE TOGETHER (like the 1B / 100B / 10T BT rooms, only 18-42 studs apart): a 20-stud leash would let you
			-- wander into the next (deadly) room. So every spot gets its own leash: a third of the way to the nearest OTHER
			-- spot (between 3 and SPOT_RADIUS studs), and spots with a leash under 15 studs are checked every second.
			local TIGHT_CHECK = 1
			local leashOf = {}
			do
				local all = {}
				for _, list in pairs(SPTS.SPOTS) do for _, sp in ipairs(list) do all[#all + 1] = sp end end
				for _, sp in ipairs(all) do
					local nearest = math.huge
					for _, other in ipairs(all) do
						local d = (other.cf.Position - sp.cf.Position).Magnitude
						if d > 1 and d < nearest then nearest = d end   -- (d <= 1: the same place used twice, like 100 BT / MS)
					end
					leashOf[sp.cf] = math.clamp(nearest / 3, 3, SPOT_RADIUS)
				end
			end
			local lastSpotCheck, lastMode = 0, nil
			-- Movement Speed / Jump Power: teleported to their spot ONCE (turning on / switching), then only again after you die
			local respawnTp = false
			connect(player.CharacterAdded, function() respawnTp = true end)
			-- HEALTH SAFETY (Body Toughness only):
			--   A BT area hurts you in "ticks". The hub remembers how much one tick takes (the biggest of the last few).
			--   When your HP could not survive the next 2 ticks -> go back one spot, heal to HP_BACK (70 %), then return.
			--   You go to an area at its "at" number (10M area at 3M ...). Died there in ONE hit (no tick survived)?
			--   Then that area is too strong for now: it is skipped until the stat grew ONE_HIT_RETRY (10 %).
			local HP_BACK       = 0.70   -- HP needed to go (back) to the better spot
			local TICKS_LEFT    = 2      -- go back when your HP can't survive this many more ticks
			local ONE_HIT_RETRY = 1.10   -- after a one-hit death, try that area again at +10 % stat
			local HP_MODES = { ["Body Toughness"] = true }   -- only BT areas hurt you
			local atIdx, healing, diedChar = nil, false, nil
			-- DEATH GRIND (Body Toughness, see spotStep): train at your spot until you die, Rest Time seconds one spot lower, again.
			local grindDied, restUntil = false, 0
			local spotTick = {}   -- spot index -> the biggest damage tick seen there (Death Grind OFF: when it is safe to go back)
			local spotCF = nil   -- the exact spot you were sent to (the W / S tapping stays close to it)
			-- BELOW THE FIRST SPOT (BT / Fist under 100, Psychic under 1M): no teleport. You train right where you stand
			-- (BT uses push-ups, key 2), and if your HP is about to run out you are put back where training started.
			local belowAnchor = nil
			local lastHealth, ticks = nil, {}   -- damage of the last ticks at the current spot (cleared on every teleport)

			-- records a tick when HP went down since the last check; returns the biggest recent tick (0 = none seen yet)
			local function tickDamage(hum)
				local h = hum.Health
				if lastHealth and h < lastHealth - hum.MaxHealth * 0.002 then
					ticks[#ticks + 1] = lastHealth - h
					if #ticks > 4 then table.remove(ticks, 1) end
				end
				lastHealth = h
				local big = 0
				for _, d in ipairs(ticks) do big = math.max(big, d) end
				return big
			end

			-- Teleports you to the spot when you are further away than SPOT_RADIUS.
			local function keepAtSpot(spot)
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if not hrp then return end
				if (hrp.Position - spot.Position).Magnitude > (leashOf[spot] or SPOT_RADIUS) then
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.CFrame = spot
				end
			end

			-- your health as 0..1 (+ humanoid, character), or nil
			local function hpInfo()
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not hum or hum.MaxHealth <= 0 then return nil end
				return hum.Health / hum.MaxHealth, hum, char
			end

			-- Picks the spot for this moment (stat + health) and keeps you there. force = teleport check right now.
			local function spotStep(mode, force)
				-- [Special] Fist Weight with Sub Train Movement/Jump or None: the dumbbell works anywhere -> no teleport
				-- (no dumbbell yet = the normal Fist tool, which still goes to the Fist spot)
				if SPTS.fistWeight and mode == "Fist" then
					local fs = sptsStat("FS")
					if fs and fs >= SPTS.FIST_WEIGHTS[1] then
						atIdx, spotCF, SPTS.belowMin, belowAnchor = nil, nil, nil, nil
						SPTS.currentSpot = { mode = mode, name = "where you are" }
						FX.Status.set("equip", "Lifting the dumbbell where you are (no teleport)")
						return
					end
				end
				local okS, sa = pcall(SPTS.spotAdvice, mode)
				if not (okS and sa) then
					if not SPTS.MODE_STAT[mode] then FX.Status.set("equip", "Waiting for your stats...") end
					return
				end
				local list, target = sa.list, sa.idx
				local hp, hum, char = hpInfo()
				if not hp then return end

				if sa.below and hum.Health > 0 then
					local hrp = char:FindFirstChild("HumanoidRootPart")
					if not belowAnchor and hrp then belowAnchor = hrp.CFrame end   -- where training starts
					SPTS.belowMin = mode
					atIdx, spotCF = nil, belowAnchor
					local tick = tickDamage(hum)
					if tick > 0 and hum.Health <= tick * TICKS_LEFT and hrp and belowAnchor then
						-- about to die: back to where training started
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.CFrame = belowAnchor
						lastHealth, ticks = nil, {}
						SPTS.log("retreat", ("HP %d%% - moved back to where %s training started"):format(math.floor(hp * 100), mode))
					elseif belowAnchor and os.clock() - lastSpotCheck >= SPOT_CHECK then
						lastSpotCheck = os.clock()
						pcall(keepAtSpot, belowAnchor)
					end
					SPTS.currentSpot = { mode = mode, name = "the spot where you started" }
					FX.Status.set("equip", ("Training %s where you are - %s opens at %s"):format(SPTS.modeName(mode), list[1].name, SPTS.fmt(list[1].at)))
					return
				end
				if SPTS.belowMin then SPTS.belowMin, belowAnchor = nil, nil end

				-- BODY TOUGHNESS: NO HEALING. You stay at your BT spot until you DIE. After you respawn you train Rest Time seconds at
				-- the spot one lower (the "okay" one), then back to your spot. Repeat.
				--   Your spot = the best one your BT is at (its "at" number: 100B area from 15M).
				--   Died there in ONE hit (not a single tick survived, and not killed by a player) -> that spot is too strong for
				--   now: skipped until your BT grew ONE_HIT_RETRY (10 %).
				if HP_MODES[mode] and SPTS.deathGrind then
					local tgt = sa.idx
					local restIdx = math.max(tgt - 1, 1)
					if hum.Health <= 0 then
						if diedChar ~= char then
							diedChar = char
							local spotNow = atIdx and list[atIdx]
							local tag = hum:FindFirstChild("creator")
							local byPlayer = tag and tag:IsA("ObjectValue") and tag.Value ~= nil
							if spotNow and atIdx > 1 and #ticks == 0 and not byPlayer then
								SPTS.spotCap[mode] = { idx = atIdx - 1, retryAt = sa.have * ONE_HIT_RETRY }
								SPTS.log("death", ("Died in one hit at %s - too strong for now, skipped until %s BT"):format(spotNow.name, SPTS.fmt(sa.have * ONE_HIT_RETRY)))
							elseif spotNow then
								SPTS.log("death", ("Died at %s%s - %ds at %s, then back"):format(spotNow.name,
									byPlayer and (" (killed by " .. tostring(tag.Value) .. ")") or "", math.floor(SPTS.restTime or 30), list[math.max(atIdx - 1, 1)].name))
							end
							grindDied = true
						end
						atIdx, healing, lastHealth, ticks = nil, false, nil, {}
						return
					end
					if grindDied then grindDied, restUntil = false, os.clock() + (SPTS.restTime or 30) end   -- respawned: the rest starts now
					local resting = os.clock() < restUntil and tgt > 1
					local want = resting and restIdx or tgt
					local changed = want ~= atIdx
					if changed then lastHealth, ticks = nil, {} end   -- new spot: count its ticks from scratch
					local tick = tickDamage(hum)
					atIdx, healing = want, false
					spotCF = list[want].cf
					SPTS.currentSpot = { mode = mode, name = list[want].name }
					local every = ((leashOf[list[want].cf] or SPOT_RADIUS) < 15) and TIGHT_CHECK or SPOT_CHECK
					if changed or force or os.clock() - lastSpotCheck >= every then
						lastSpotCheck = os.clock()
						pcall(keepAtSpot, list[want].cf)
					end
					if not SPTS.MODE_STAT[mode] then
						if resting then
							FX.Status.set("equip", ("Resting at %s after dying - back to %s in %ds"):format(list[want].name, list[tgt].name, math.ceil(restUntil - os.clock())))
						else
							FX.Status.set("equip", ("Training " .. (SPTS.chainActive(mode) and ("BT (Chain " .. SPTS.chain .. ")") or "BT") .. " at %s until you die  ·  HP %d%%%s"):format(list[want].name, math.floor(hp * 100),
								tick > 0 and (", " .. math.min(math.floor(hum.Health / tick), 999) .. " ticks left") or ""))
						end
					end
					return
				end

				-- died: only a ONE-HIT death (not a single tick survived there) marks the area as too strong
				if hum.Health <= 0 then
					if diedChar ~= char then
						diedChar = char
						-- a ONE-HIT death only blocks the area when the AREA could have done it:
						--   not killed by a player (the game's "creator" tag), and your BT is under what the area is made for
						local tag = hum:FindFirstChild("creator")
						local byPlayer = tag and tag:IsA("ObjectValue") and tag.Value ~= nil
						local spotNow = atIdx and list[atIdx]
						local sReal = spotNow and SPTS.spotReal(mode, spotNow)
						local areaCould = spotNow and (not sReal or sa.have < sReal or SPTS.chainActive(mode))
						if HP_MODES[mode] and atIdx and atIdx > 1 and #ticks == 0 then
							if byPlayer or not areaCould then
								SPTS.log("death", ("Died at %s, but not from the area (%s) - keeps training there"):format(
									spotNow.name, byPlayer and ("killed by " .. tostring(tag.Value)) or "your BT is far above it"))
							else
								SPTS.spotCap[mode] = { idx = atIdx - 1, retryAt = sa.have * ONE_HIT_RETRY }
								SPTS.log("retreat", ("Died in one hit at %s - skipped until %s %s"):format(
									list[atIdx].name, SPTS.fmt(sa.have * ONE_HIT_RETRY), sa.key))
							end
						end
						atIdx, healing, lastHealth, ticks = nil, false, nil, {}
					end
					return
				end

				-- one tick of damage here, and how many ticks your HP can still take
				local tick = tickDamage(hum)
				if tick > 0 and atIdx then spotTick[atIdx] = tick end   -- the latest biggest tick of each spot
				local ticksLeft = tick > 0 and math.floor(hum.Health / tick) or math.huge
				local danger = tick > 0 and hum.Health <= tick * TICKS_LEFT

				-- RISKY = the target area is stronger than you are made for (your BT under the BT it is made for: the early
				-- "death grind" thresholds). Only then is low HP a reason to heal one area lower first. If you are above it
				-- (e.g. 10B BT at the 1B area) you go straight there, even with low HP (after Hunt for example) - the 2-tick
				-- check still pulls you out if it ever really gets dangerous.
				local tSpot = list[target]
				local tReal = tSpot and SPTS.spotReal(mode, tSpot)
				local risky = tReal and (sa.have < tReal or SPTS.chainActive(mode)) or false
				local want
				if not HP_MODES[mode] then
					-- Fist / Psychic / Movement Speed / Jump Power: no HP safety, just the best spot
					healing, want = false, target
				elseif not atIdx then
					-- just started (or respawned / switched mode): HP under 70 % -> heal one spot lower first
					if risky and hp < HP_BACK and target > 1 then want, healing = target - 1, true else want, healing = target, false end
				elseif danger and atIdx > 1 then
					healing, want = true, atIdx - 1   -- about to die here: one spot back
					SPTS.log("retreat", ("HP %d%% at %s (%d ticks left) - went back to %s to heal"):format(
						math.floor(hp * 100), list[atIdx].name, math.min(ticksLeft, 999), list[atIdx - 1].name))
				elseif healing then
					-- back up at 70 %, AND with enough HP to take one of that spot's ticks (10T at 500B: you survive only 1)
					local bigTick = spotTick[target]
					if hp >= HP_BACK and (not bigTick or hum.Health > bigTick * 1.1) then
						healing, want = false, target
						if target > atIdx then SPTS.log("retreat", ("HP back to %d%% - returned to %s"):format(math.floor(hp * 100), list[target].name)) end
					else
						want = math.min(atIdx, target)
					end
				elseif risky and target > atIdx and hp < HP_BACK then
					healing, want = true, atIdx   -- a new spot is open: move up once HP is 70 %+
				else
					want = target
				end
				want = math.clamp(want, 1, #list)

				local changed = want ~= atIdx
				if changed then lastHealth, ticks = nil, {} end   -- new spot: measure its ticks from scratch
				atIdx = want
				spotCF = list[want].cf
				SPTS.currentSpot = { mode = mode, name = list[want].name }
				local every = ((leashOf[list[want].cf] or SPOT_RADIUS) < 15) and TIGHT_CHECK or SPOT_CHECK
				if mode == "Movement Speed" or mode == "Jump Power" then
					-- once only: you can walk / run anywhere after that (back to the spot only after a death)
					if changed or force or respawnTp then
						if char:FindFirstChild("HumanoidRootPart") then
							respawnTp = false
							lastSpotCheck = os.clock()
							pcall(keepAtSpot, list[want].cf)
						end
					end
				elseif changed or force or os.clock() - lastSpotCheck >= every then
					lastSpotCheck = os.clock()
					pcall(keepAtSpot, list[want].cf)
				end

				if not SPTS.MODE_STAT[mode] then
					if healing and want < target then
						FX.Status.set("equip", ("Healing at %s (HP %d%%) - back to %s at %d%%"):format(list[want].name, math.floor(hp * 100), list[target].name, math.floor(HP_BACK * 100 + 0.5)))
					elseif healing then
						FX.Status.set("equip", ("Healing (HP %d%%) - moving up at %d%%"):format(math.floor(hp * 100), math.floor(HP_BACK * 100 + 0.5)))
					elseif HP_MODES[mode] and tick > 0 then
						FX.Status.set("equip", ("Training " .. (SPTS.chainActive(mode) and ("BT (Chain " .. SPTS.chain .. ")") or "BT") .. " at %s  ·  HP %d%%, %d ticks left"):format(list[want].name, math.floor(hp * 100), math.min(ticksLeft, 999)))
					else
						FX.Status.set("equip", "Training " .. SPTS.modeName(mode) .. " at " .. list[want].name)
					end
				end
			end

			-- TOOL KEYS: the hotbar key pressed for each Main Train option
			--   Movement Speed / Jump Power -> 1 (Fist, side training)   Fist -> 1 (the game auto-clicks it)
			--   Body Toughness -> no tool (the area trains it; the Sub Train decides)   Psychic -> 3 (then it is pressed once to start the grind)
			local TOOL_KEY = {
				["Movement Speed"] = Enum.KeyCode.One, ["Jump Power"] = Enum.KeyCode.One, Fist = Enum.KeyCode.One,
				Psychic = Enum.KeyCode.Three,
			}
			local VK = { One = 0x31, Two = 0x32, Three = 0x33 }
			local lastKey = nil   -- the key the hub pressed last (nil = none yet)

			-- Presses a key like your keyboard would.
			local function pressKey(kc)
				local ok = pcall(function()
					local vim = game:GetService("VirtualInputManager")
					vim:SendKeyEvent(true, kc, false, game)
					task.wait(0.05)
					vim:SendKeyEvent(false, kc, false, game)
				end)
				if not ok and typeof(keypress) == "function" and typeof(keyrelease) == "function" then
					keypress(VK[kc.Name]); task.wait(0.05); keyrelease(VK[kc.Name])
				end
			end

			-- TOOLS BY NAME: the hotbar slots are NOT the same for everyone (a new player has the Leg Weight on 3, no Meditate yet),
			-- so the tool is equipped by its name, never by pressing its number. Missing tool = nothing is equipped.
			local KEY_TOOL = { One = "Fist Training", Two = "Push Up", Three = "Meditate", Five = "BTWeight" }
			local missingTool = nil
			-- puts the tool of that key in your hand; false when you don't have that tool
			local function equipKey(kc)
				local name = KEY_TOOL[kc.Name]
				local char, bp = player.Character, player:FindFirstChild("Backpack")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not (name and hum) then pressKey(kc) return true end
				if char:FindFirstChild(name) then return true end
				local t = bp and bp:FindFirstChild(name)
				if not t then
					if missingTool ~= name then
						missingTool = name
						SPTS.log("info", ("No %s tool in your backpack yet - can't train that right now"):format(name))
					end
					return false
				end
				missingTool = nil
				pcall(function() hum:EquipTool(t) end)
				return true
			end

			-- Makes sure the right tool is in your hand: presses its key when you hold nothing or the mode needs another key.
			-- (If a press ever takes the tool off instead, the next check sees an empty hand and presses again.)
			-- with a Sub Train (Main = Body Toughness / Fist) the Sub Train picks the tool
			local SUB_KEY = { ["Fist Strength"] = Enum.KeyCode.One, ["Fist + Move/Jump"] = Enum.KeyCode.One, Psychic = Enum.KeyCode.Three,
				["Fist Weight"] = Enum.KeyCode.One }   -- (Fist Weight with no dumbbell yet = the normal Fist)
			local function keyFor(mode)
				if SPTS.belowMin == mode then
					if mode == "Body Toughness" then return Enum.KeyCode.Two, false end   -- push-ups until 100 BT
					return TOOL_KEY[mode], mode == "Psychic"
				end
				if SPTS.SUB_FOR[mode] and mode ~= "Psychic" then   -- (Psychic's Sub Train is only the dumbbell, see DUMBBELL)
					local k = SUB_KEY[SPTS.subTrain]
					if k then return k, SPTS.subTrain == "Psychic" end
				end
				return TOOL_KEY[mode], mode == "Psychic"
			end

			-- DUMBBELL ([Special] only): the dumbbell ("Fist Training2") is put straight into your hand next to the other tool
			-- (a hotbar key would put the other one away), then "FistWeight_Request" n starts Weight n.
			--   Fist Weight main / Body Toughness + Fist Weight -> the dumbbell only
			--   Body Chains + Fist Weight                     -> the dumbbell, then the chain ("BTWeight" + "BTWeight_Request")
			--   Psychic + Fist Weight                         -> the dumbbell, then Meditate ("Meditation_Request" true)
			-- Every request waits for the game's answer and is sent again when it doesn't come (ping can lose one), and when
			-- no gain tick came for a while. With no dumbbell yet (under 250T FS) it is the normal training instead.
			local DUMB, CHAIN_TOOL, MED_TOOL = "Fist Training2", "BTWeight", "Meditate"
			local NO_TICK = { FS = 3, BT = 4, PP = 4 }   -- seconds without a gain tick -> that request is sent again
			local dualWant, wasDual = nil, false
			-- sent = what was asked for last (weight n, chain n, meditating) so a request is never sent twice for nothing
			local dz = { sentAt = { FS = 0, BT = 0, PP = 0 }, okAt = { FS = 0, BT = 0 }, tickAt = { FS = 0, BT = 0, PP = 0 }, sent = {},
				boost = {}, area = nil, areaAt = 0, equipAt = 0, switchAt = 0 }
			-- CHAIN BOOST CHECK (Body Chains + Fist Weight): the Body gain (without bonus) of every tick is remembered per BT area +
			-- chain (the highest one seen = what the chain gives there; growing = your multiplier went up, that is fine).
			-- A tick under half of it in the same area (or under CHAIN_FLOOR, which a working chain never is) = the chain is held
			-- but not boosting -> the strategy is switched (chain first <-> dumbbell first) and both are put on again.
			-- No checks for 3 s after the chain is (re)equipped or you moved to another area; at most one switch every 10 s.
			local CHAIN_FLOOR = 1e9
			-- the highest dumbbell weight your FS can lift (0 = none yet)
			local function bestDumbbell()
				local fs = sptsStat("FS")
				local n = 0
				if fs then for i, need in ipairs(SPTS.FIST_WEIGHTS) do if fs >= need then n = i end end end
				return n
			end
			-- what the hands should hold right now, or nil = the normal tool code
			local function dumbbellWant(mode)
				if SPTS.belowMin == mode then return nil end
				local n = bestDumbbell()
				if n == 0 then return nil end
				if not (SPTS.fistWeight or SPTS.subTrain == "Fist Weight") then return nil end
				if mode == "Fist" then return SPTS.fistWeight and { weight = n } or nil end
				if mode == "Body Toughness" then
					if SPTS.bodyChains and SPTS.chainActive(mode) then
						if not SPTS.SPECIAL then return nil end   -- (two tools at once: Special only)
						return { weight = n, partner = CHAIN_TOOL, chain = SPTS.chain }
					end
					return { weight = n }
				end
				if mode == "Psychic" then
					if not SPTS.SPECIAL then return nil end   -- (two tools at once: Special only)
					return { weight = n, partner = MED_TOOL }
				end
				return nil
			end
			task.spawn(function()
				local rs = game:GetService("ReplicatedStorage")
				local rem = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 30)
				if not rem then return end
				connect(rem.OnClientEvent, function(d)
					if type(d) ~= "table" then return end
					local a = d[1]
					if a == "OnEquipFSWeight" then dz.okAt.FS = os.clock()
					elseif a == "OnEquipBTWeight" then dz.okAt.BT = os.clock()
					elseif a == "FS_Gained_Handler" then dz.tickAt.FS = os.clock()
					elseif a == "BT_Gained_Handler" then dz.tickAt.BT = os.clock() dz.newBT = tonumber(d[3])   -- (d[3] = the gain without bonus)
					elseif a == "PP_Gained_Handler" then dz.tickAt.PP = os.clock() end
				end)
			end)
			local function dzRequest(k, w)
				local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
				if not rem then return end
				dz.sentAt[k] = os.clock()
				if k == "BT" then dz.equipAt = os.clock() end
				dz.sent[k] = (k == "FS" and w.weight) or (k == "BT" and w.chain) or true
				pcall(function()
					if k == "FS" then rem:FireServer({ "FistWeight_Request", w.weight })
					elseif k == "BT" then rem:FireServer({ "BTWeight_Request", w.chain })
					else rem:FireServer({ "Meditation_Request", true }) end
				end)
			end
			local function startDumbbell(my)
				task.spawn(function()
					while on and alive and my == runId do
						local w = dualWant
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						if w and not SPTS.huntActive and hum and hum.Health > 0 and os.clock() >= (SPTS.chainReadyAt or 0) then
							local pk = (w.partner == CHAIN_TOOL and "BT") or (w.partner == MED_TOOL and "PP") or nil
							local keep = { [DUMB] = true }
							if w.partner then keep[w.partner] = true end
							-- anything else in your hand goes back (the Fist tool, push-ups ...)
							for _, t in ipairs(char:GetChildren()) do
								if t:IsA("Tool") and not keep[t.Name] then t.Parent = player.Backpack end
							end
							local bp = player:FindFirstChild("Backpack")
							-- 1) + 2) the tools go in one by one, each followed by its request:
							--    dumbbell first, then the chain / Meditate ("Switch Strategy": chain first, then the dumbbell)
							local order = { DUMB, w.partner }
							if pk == "BT" and SPTS.chainFirst then order = { w.partner, DUMB } end
							local missing
							for _, name in ipairs(order) do
								if not char:FindFirstChild(name) then missing = name break end
							end
							if missing then
								local mk = (missing == DUMB) and "FS" or pk
								if missing == DUMB and order[1] ~= DUMB and dz.okAt.BT < dz.sentAt.BT then
									-- chain first: the dumbbell waits until the server answered the chain (asks again after 1 s)
									if os.clock() - dz.sentAt.BT > 1 then dzRequest("BT", w) end
								else
									local t = bp and bp:FindFirstChild(missing)
									if t then
										t.Parent = char
										task.wait(0.3)
										dzRequest(mk, w)
										dz.tickAt[mk] = os.clock()
									end
								end
							elseif dz.sent.FS ~= w.weight or (pk and dz.sent[pk] ~= (pk == "BT" and w.chain or true)) then
								-- 3) a new weight / chain (your stat grew) or just switched here: send only what changed
								if dz.sent.FS ~= w.weight then dzRequest("FS", w) dz.tickAt.FS = os.clock() end
								if pk and dz.sent[pk] ~= (pk == "BT" and w.chain or true) then dzRequest(pk, w) dz.tickAt[pk] = os.clock() end
							else
								-- 4) no answer within 0.6 s -> again (dumbbell / chain)
								for _, k in ipairs({ "FS", pk == "BT" and "BT" or nil }) do
									if dz.sentAt[k] > 0 and dz.okAt[k] < dz.sentAt[k] and os.clock() - dz.sentAt[k] > 0.6 then dzRequest(k, w) end
								end
								-- 5) no gain tick for too long -> again
								for _, k in ipairs({ "FS", pk }) do
									if os.clock() - dz.tickAt[k] > NO_TICK[k] and os.clock() - dz.sentAt[k] > NO_TICK[k] then dzRequest(k, w) end
								end
							end
							-- CHAIN BOOST CHECK (see CHAIN_FLOOR)
							local area = SPTS.currentSpot and SPTS.currentSpot.name or "?"
							if area ~= dz.area then dz.area, dz.areaAt, dz.newBT = area, os.clock(), nil end
							if pk == "BT" and dz.newBT and char:FindFirstChild(CHAIN_TOOL) and char:FindFirstChild(DUMB) then
								local base = dz.newBT
								dz.newBT = nil
								local settled = os.clock() - dz.areaAt > 3 and os.clock() - dz.equipAt > 3 and dz.okAt.BT >= dz.sentAt.BT
								if settled then
									local key = area .. "|" .. tostring(w.chain)
									local best = dz.boost[key]
									if base >= CHAIN_FLOOR and (not best or base >= best) then
										dz.boost[key] = base   -- (first time here, or it grew: remember the new amount)
									elseif (base < CHAIN_FLOOR or (best and base < best * 0.5)) and os.clock() - dz.switchAt > 10 then
										dz.switchAt = os.clock()
										SPTS.chainFirst = not SPTS.chainFirst
										if SPTS.onStrategy then pcall(SPTS.onStrategy) end
										SPTS.log("weight", ("Chain wasn't boosting (Body +%s at %s%s) - switched to %s"):format(SPTS.fmt(base), area,
											best and (", normally +" .. SPTS.fmt(best)) or "", SPTS.chainFirst and "Chain first" or "Dumbbell first"))
										if SPTS.redoDual then pcall(SPTS.redoDual) end
									end
								end
							end
						elseif not w then
							dz.sent = {}   -- (coming back later sends everything again)
						end
						-- one log line when what is held changes
						local logSig = w and (tostring(w.weight) .. "|" .. tostring(w.partner) .. "|" .. tostring(w.chain)) or nil
						if logSig ~= dz.logSig then
							dz.logSig = logSig
							if w then
								SPTS.log("weight", "Holding Dumbbell Weight " .. SPTS.ROMAN[w.weight]
									.. (w.partner == CHAIN_TOOL and (" + BT Chain " .. w.chain) or w.partner == MED_TOOL and " + Meditate" or ""))
							end
						end
						task.wait(0.5)
					end
				end)
			end
			connect(player.CharacterAdded, function() dz.sent = {} end)   -- (after a respawn everything is sent again)
			-- "Switch Strategy": puts the dumbbell + chain away so the keeper puts them back in the new order
			function SPTS.redoDual()
				local w = dualWant
				if not (w and w.partner == CHAIN_TOOL) then return end
				local c = player.Character
				if not c then return end
				for _, t in ipairs(c:GetChildren()) do
					if t:IsA("Tool") then t.Parent = player.Backpack end
				end
				dz.sent, dz.equipAt, dz.newBT = {}, os.clock(), nil
			end

			-- BT CHAIN: the chain is the tool on slot 5 (equipping it puts you in a sitting state like Psychic, unequipping it
			-- cancels the chain). With a chain picked there is NO Sub Train: only the chain is held.
			local CHAIN_KEY = Enum.KeyCode.Five
			-- the chain only starts when it is IN YOUR HAND first: press 5, then ask for chain n
			local function chainOnNow(n)
				equipKey(CHAIN_KEY)
				task.wait(0.5)
				local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
				if rem then pcall(function() rem:FireServer({ "BTWeight_Request", n }) end) end
			end
			local function holdTool(mode)
				-- DUMBBELL: when the dumbbell is wanted, the dumbbell keeper (below) does the hands
				local dw = dumbbellWant(mode)
				dualWant = dw
				if dw then
					wasDual, lastKey, SPTS.chainSent = true, nil, nil
					return
				end
				if wasDual then
					-- not wanted anymore: empty hands first (the dumbbell + chain / Meditate), then the normal tool below
					wasDual = false
					local c = player.Character
					if c then
						for _, t in ipairs(c:GetChildren()) do
							if t:IsA("Tool") then t.Parent = player.Backpack end
						end
					end
					lastKey, SPTS.chainSent = nil, nil
					return
				end
				local kc, isPsy = keyFor(mode)
				local char = player.Character
				if not char then return end
				local hum0 = char:FindFirstChildOfClass("Humanoid")
				local chainOn = SPTS.chainActive(mode) and SPTS.belowMin ~= mode
				if chainOn then
					if not (hum0 and hum0.Health > 0) or os.clock() < (SPTS.chainReadyAt or 0) then return end
					local held = char:FindFirstChildOfClass("Tool")
					if SPTS.chainSent ~= SPTS.chain then
						-- start (or just respawned): empty hands first, then the chain (slot 5)
						if held then pcall(function() hum0:UnequipTools() end) task.wait(0.3) end
						chainOnNow(SPTS.chain)
						SPTS.chainSent, lastKey = SPTS.chain, CHAIN_KEY
						SPTS.log("weight", "Put on BT Chain " .. SPTS.chain .. " (slot 5)")
					elseif not held then
						chainOnNow(SPTS.chain)   -- the chain came off: back on
						lastKey = CHAIN_KEY
						SPTS.log("weight", "BT Chain was off - put it back on")
					end
					return
				elseif (SPTS.chainSent or 0) > 0 then
					-- the chain is not wanted anymore: take it off (that ends the chain), then the normal tool below
					if hum0 then pcall(function() hum0:UnequipTools() end) end
					SPTS.chainSent, lastKey = nil, nil
					SPTS.log("weight", "Took the BT chain off")
					return
				end
				if not kc then
					-- this training needs empty hands (e.g. Body Toughness + Movement/Jump): put away whatever is held (the push-ups too)
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum and char:FindFirstChildOfClass("Tool") then pcall(function() hum:UnequipTools() end) end
					lastKey = nil
					return
				end
				local wantName = KEY_TOOL[kc.Name]
				if char:FindFirstChildOfClass("Tool") and lastKey == kc and (not wantName or char:FindFirstChild(wantName)) then return end
				if not equipKey(kc) then
					-- you don't have that tool (yet): hold nothing instead of a wrong tool
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum and char:FindFirstChildOfClass("Tool") then pcall(function() hum:UnequipTools() end) end
					lastKey = nil
					return
				end
				lastKey = kc
				if isPsy then   -- Psychic only starts after the tool is pressed once
					task.wait(0.4)
					local tool = char:FindFirstChildOfClass("Tool")
					if tool then pcall(function() tool:Activate() end) end
				end
			end
			local HEAVY_COOLDOWN = 5   -- seconds after an equip before a "too heavy" message counts (old messages stay on screen a bit)

			-- Sends the equip request for weight n.
			local function equip(n)
				local rs = game:GetService("ReplicatedStorage")
				local remote = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 5)
				if not remote then return false end
				remote:FireServer({ "EquipWeight_Request", n })
				return true
			end

			-- MOVE + JUMP: while Sub Train is "Movement/Jump", tap W and S quickly one after the other
			-- (you barely leave your spot) and press Space now and then to jump.
			local WIGGLE_HOLD, JUMP_EVERY = 0.07, 0.6   -- seconds a W / S tap is held, seconds between jumps
			-- jumping only helps in a few areas: everywhere else it only taps W / S (Movement Speed), no Space
			local JUMP_OK = { ["1M BT area"] = true, ["10M BT area"] = true, ["1B BT area"] = true, ["10T FS area"] = true, ["100K FS area"] = true }   -- the ONLY areas where it jumps (everywhere else: W / S only)
			local STEER = 1      -- studs: further than this in front of / behind the spot -> only the key that walks you back is tapped
			local LEASH = 4      -- studs: further than this from the spot -> put back on the spot right away
			local MOVE_VK = { W = 0x57, S = 0x53, Space = 0x20 }
			local function keyState(kc, down)
				local ok = pcall(function() game:GetService("VirtualInputManager"):SendKeyEvent(down, kc, false, game) end)
				if not ok then
					local f = down and keypress or keyrelease
					if typeof(f) == "function" then pcall(f, MOVE_VK[kc.Name]) end
				end
			end
			local function wiggleWanted()
				return SPTS.SUB_FOR[SPTS.mainTrain] and SPTS.subMoves() and not SPTS.belowMin and not SPTS.huntActive
			end
			-- STEADY CAMERA: while the W / S + jump moving runs, the camera follows a calm invisible point instead of your
			-- character: the point slides smoothly to where you are and ignores jumps, so the view never shakes.
			-- The normal camera controls keep working (right-click drag = look around, scroll = zoom).
			local RunService = game:GetService("RunService")
			local steadyConn, steadyPart = nil, nil
			local function steadyStop()
				if steadyConn then steadyConn:Disconnect() steadyConn = nil end
				local cam = workspace.CurrentCamera
				local c = player.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				if cam and steadyPart and cam.CameraSubject == steadyPart then
					cam.CameraSubject = h or cam.CameraSubject
				end
				if steadyPart then steadyPart:Destroy() steadyPart = nil end
			end
			local function steadyStart()
				if steadyConn or not SPTS.steadyCam then return end
				local cam = workspace.CurrentCamera
				local c = player.Character
				local hrp = c and c:FindFirstChild("HumanoidRootPart")
				if not (cam and hrp) then return end
				steadyPart = Instance.new("Part")
				steadyPart.Name = "WORST_SteadyCam"
				steadyPart.Anchored, steadyPart.CanCollide, steadyPart.CanQuery, steadyPart.CanTouch = true, false, false, false
				steadyPart.Transparency, steadyPart.Size = 1, Vector3.new(0.2, 0.2, 0.2)
				steadyPart.CFrame = CFrame.new(hrp.Position)
				steadyPart.Parent = workspace
				cam.CameraType = Enum.CameraType.Custom
				cam.CameraSubject = steadyPart
				local look = hrp.Position
				steadyConn = RunService.RenderStepped:Connect(function(dt)
					if not SPTS.steadyCam then task.defer(steadyStop) return end   -- (switched off: camera goes back to normal)
					local ch = player.Character
					local r = ch and ch:FindFirstChild("HumanoidRootPart")
					if not (r and steadyPart) then return end
					local groundY = (spotCF and spotCF.Position.Y) or r.Position.Y
					local target = Vector3.new(r.Position.X, groundY + 1.5, r.Position.Z)   -- (jump height ignored)
					look = look:Lerp(target, math.clamp(dt * 3, 0, 1))                      -- smooth, no shaking
					steadyPart.CFrame = CFrame.new(look)
					if cam.CameraSubject ~= steadyPart then cam.CameraSubject = steadyPart end
				end)
			end
			table.insert(cleanupHooks, steadyStop)

			local function startWiggle(my)
				task.spawn(function()
					local lastJump = 0
					while on and alive and my == runId do
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						-- (never while you type in a text box, or the letters would end up in it)
						if wiggleWanted() and hum and hum.Health > 0 then steadyStart() else steadyStop() end
						if wiggleWanted() and hum and hum.Health > 0 and not UserInputService:GetFocusedTextBox() then
							-- how far from the spot, and how far in front of it (W walks where the CAMERA looks, S walks back)
							local hrp = char:FindFirstChild("HumanoidRootPart")
							local along = 0
							if hrp and spotCF then
								local off = hrp.Position - spotCF.Position
								local flat = Vector3.new(off.X, 0, off.Z)
								if flat.Magnitude > LEASH then   -- drifted too far: back on the spot
									hrp.AssemblyLinearVelocity = Vector3.zero
									hrp.CFrame = spotCF
									flat = Vector3.zero
								end
								local cam = workspace.CurrentCamera
								local look = cam and Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
								if look and look.Magnitude > 0.01 then along = flat:Dot(look.Unit) end
							end
							local function tap(kc) keyState(kc, true); task.wait(WIGGLE_HOLD); keyState(kc, false) end
							if along > STEER then
								tap(Enum.KeyCode.S)          -- too far forward: step back only
							elseif along < -STEER then
								tap(Enum.KeyCode.W)          -- too far back: step forward only
							else
								tap(Enum.KeyCode.W); tap(Enum.KeyCode.S)
							end
							local here = SPTS.currentSpot and SPTS.currentSpot.name
							if os.clock() - lastJump >= JUMP_EVERY and JUMP_OK[here or ""] then
								lastJump = os.clock()
								keyState(Enum.KeyCode.Space, true); task.wait(0.05); keyState(Enum.KeyCode.Space, false)
							end
						else
							task.wait(0.3)
						end
					end
					-- let go of every key when it stops, and give the camera back
					keyState(Enum.KeyCode.W, false); keyState(Enum.KeyCode.S, false); keyState(Enum.KeyCode.Space, false)
					steadyStop()
				end)
			end

			-- which weight rules apply now: Movement Speed / Jump Power main -> that one,
			-- Body Toughness / Fist main with Sub Train "Movement/Jump" -> both (the weight must work for moving AND jumping)
			local function weightModes(mode)
				if SPTS.MODE_STAT[mode] then return { mode } end
				if SPTS.SUB_FOR[mode] and SPTS.subMoves() and not SPTS.belowMin then return { "Movement Speed", "Jump Power" } end
				return nil
			end

			-- Looks for the game's "too heavy to train ..." message on screen. Returns "jf", "ms" or nil.
			local function tooHeavyStat()
				local pg = player:FindFirstChild("PlayerGui")
				if not pg then return nil end
				for _, d in ipairs(pg:GetDescendants()) do
					if d:IsA("TextLabel") and d.Visible and d.TextTransparency < 0.9 then
						local t = d.Text
						if #t < 200 and t:lower():find("too heavy to train", 1, true) then
							local low = t:gsub("<[^>]->", ""):lower()
							if low:find("jump") then return "jf" end
							if low:find("movement") or low:find("speed") then return "ms" end
						end
					end
				end
				return nil
			end

			return {
				type = "toggle", name = "Auto Train", icon = GAME_ICONS.bt,
				desc = "Keeps you at the right training spot for your Main Train, with the right tool (and leg weight).",
				callback = function(v)
					on = v == true
					lastSent = nil   -- turning it on always equips once
					lastMode = nil   -- ...and teleports once
					lastKey = nil    -- ...and checks the tool
					atIdx, healing, belowAnchor, SPTS.belowMin = nil, false, nil, nil
					runId = runId + 1
					dualWant, wasDual = nil, false
					if not on then FX.Status.set("equip", nil) SPTS.currentSpot, SPTS.belowMin = nil, nil return end
					local my = runId   -- (off + on quickly never leaves two loops running)
					startWiggle(my)
					startDumbbell(my)
					task.spawn(function()
						while on and alive and my == runId do
							if SPTS.huntActive then   -- Auto Kill Bully is running: Auto Train waits (and goes back to its spot after)
								FX.Status.set("equip", "Paused while Auto Kill Bully runs")
								lastMode = nil
								task.wait(0.5)
								continue
							end
							SPTS.wakeEquip = false
							local mode = SPTS.mainTrain

							-- 1) did the game just say the weight is too heavy? -> remember a lower limit for that stat's mode
							if lastSent and lastSent > 0 and os.clock() - lastSentAt > HEAVY_COOLDOWN then
								local okH, sk = pcall(tooHeavyStat)
								if okH and sk then
									local capMode = (sk == "jf") and "Jump Power" or "Movement Speed"
									local have = sptsStat(sk:upper())
									local wm = weightModes(mode)
									if have and wm and table.find(wm, capMode) then
										SPTS.legCap[capMode] = { idx = lastSent - 1, retryAt = have * RETRY_GROWTH }
										lastSentAt = os.clock()   -- (don't count the same message twice)
									end
								end
							end

							-- 2) wear the weight: the smallest "best weight" of the rules that apply (so every one of them works)
							local wm = weightModes(mode)
							if wm then
								local best, okAll = nil, true
								for _, m in ipairs(wm) do
									local okA, a = pcall(SPTS.legAdvice, m)
									if okA and a then
										if not best or a.bestIdx < best.bestIdx then best = a end
									else
										okAll = false
									end
								end
								local isMain = SPTS.MODE_STAT[mode] ~= nil   -- (for BT / Fist the spot code writes the status)
								if not (okAll and best) then
									if isMain then FX.Status.set("equip", "Waiting for your stats...") end
								elseif best.bestIdx == 0 then
									if lastSent ~= 0 then   -- no weight fits yet: take off whatever you wear
										local okE, sent = pcall(equip, 0)
										if okE and sent then lastSent, lastSentAt = 0, os.clock() end
									end
									if isMain then FX.Status.set("equip", "Waiting: no leg weight fits yet") end
								else
									if best.bestIdx ~= lastSent then
										local okE, sent = pcall(equip, best.bestIdx)
										if okE and sent then lastSent, lastSentAt = best.bestIdx, os.clock() end
									end
									if isMain then FX.Status.set("equip", "Wearing " .. best.bestName .. " for " .. mode) end
								end
							elseif lastSent ~= 0 then
								-- this training needs no leg weight (e.g. Sub Train is not Movement/Jump): take it off
								-- (EquipWeight_Request 0 = no weight)
								local okE, sent = pcall(equip, 0)
								if okE and sent then lastSent, lastSentAt = 0, os.clock() end
							end

							-- 3) training spot: right away after turning on / switching the dropdown, then every SPOT_CHECK seconds
							if mode ~= lastMode then atIdx, healing, belowAnchor, SPTS.belowMin = nil, false, nil, nil end
							pcall(spotStep, mode, mode ~= lastMode)
							lastMode = mode

							-- 4) the right tool in your hand (Fist / push-ups / Psychic)
							pcall(holdTool, mode)

							-- wait 2 s, or less when the dropdown was switched
							-- (health is checked 10 times a second meanwhile, so every damage tick is seen and a retreat happens fast)
							local t0, nextHp = os.clock(), os.clock() + 0.1
							while os.clock() - t0 < 2 and not SPTS.wakeEquip and not SPTS.huntActive and on and alive do
								if os.clock() >= nextHp then
									nextHp = os.clock() + 0.1
									pcall(spotStep, mode, false)
								end
								task.wait(0.1)
							end
						end
					end)
				end,
			}
		end)(),
		{
			-- TOGGLE "Steady Camera": the camera stays still while Movement/Jump moves you (see STEADY CAMERA)
			type = "toggle", name = "Steady Camera", icon = GAME_ICONS.sun, default = true,
			desc = "While Movement/Jump moves you, the camera follows you calmly (no shaking). You can still look around and zoom.",
			callback = function(v) SPTS.steadyCam = v == true end,
		},
		bestRow,
		nextRow,
	}

	-- row order: Auto Train sits where Death Grind was, Death Grind where Auto Train was
	trainEntries[4], trainEntries[6] = trainEntries[6], trainEntries[4]
	local mainEntry, autoEntry = trainEntries[1], trainEntries[4]   -- (index 4 = Auto Train after the swap above)
	-- BUTTON "Switch Strategy" ([Special] only): the order Chain + Dumbbell go on (dumbbell first <-> chain first)
	if SPTS.SPECIAL then
		local function strategyText()
			return SPTS.chainFirst and "Now: Chain first, then Dumbbell. Press to switch." or "Now: Dumbbell first, then Chain. Press to switch."
		end
		local strategyEntry
		strategyEntry = {
			type = "button", name = "Switch Strategy", icon = GAME_ICONS.chain, btnText = "Switch", noSave = true,
			desc = strategyText(),
			run = function()
				SPTS.chainFirst = not SPTS.chainFirst
				if SPTS.onStrategy then SPTS.onStrategy() end
				if SPTS.redoDual then pcall(SPTS.redoDual) end   -- (holding both right now: put on again in the new order)
				SPTS.log("weight", SPTS.chainFirst and "Strategy: Chain first, then Dumbbell" or "Strategy: Dumbbell first, then Chain")
				return true
			end,
		}
		-- (also called when the chain boost check switches by itself)
		SPTS.onStrategy = function() if strategyEntry._desc then strategyEntry._desc.Text = strategyText() end end
		table.insert(trainEntries, #trainEntries - 1, strategyEntry)   -- (just above Best Right Now)
	end

	------------------------------------------------------------------ QUEST page: Auto Quest
	-- Reads the game's quest panels (PlayerGui.ScreenGui.<Panel>.MaxFrame1..20 -> QuestTxt / ProgTxt / RewardTxt) and trains
	-- the unfinished "Train <stat>" quests by driving Main Train + Auto Train.
	--   Main    : when every Main Quest is done -> talks to Sath through the remote, then trains the next Main Quest
	--   Daily / Weekly / Special : trains the unfinished ones; finished Daily quests are claimed by themselves (Weekly: later)
	local QUEST_FRAMES = { Main = "MainQuestFrame", Daily = "DailyQuestFrame", Weekly = "WeeklyQuestFrame", Special = "SpecialQuestFrame" }
	local QUEST_TYPES = { "Main", "Daily", "Weekly", "Special", "All" }
	local QUEST_MODE = {   -- words in the quest name -> Main Train option
		["fist strength"] = "Fist", ["body toughness"] = "Body Toughness", ["movement speed"] = "Movement Speed",
		["jump force"] = "Jump Power", ["psychic power"] = "Psychic",
	}
	-- Main Quest done -> talk to Sath through the game's remote (no teleport needed)
	local TALK_TRIES, TALK_RETRY = 3, 10   -- talk up to 3 times, 10 seconds apart, until the next Main Quest shows up
	local talkTries, lastTalkAt = 0, 0
	local function talkToSath()
		local rs = game:GetService("ReplicatedStorage")
		local remote = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 5)
		if not remote then return end
		remote:FireServer({ "QuestTalkStart" })
		task.wait(0.3)
		remote:FireServer({ "QuestTalkEnd", "Sath" })
	end

	local questOn, questType = false, "Main"
	local questPriority = "None"   -- "Prioritize" dropdown: quests of this STAT are always done first (then it switches back to None)
	-- dropdown text -> the quest's training (q.mode)
	local PRIO_MODE = { ["Fist Strength"] = "Fist", ["Body Toughness"] = "Body Toughness", ["Psychic Power"] = "Psychic",
		["Movement Speed"] = "Movement Speed", ["Jump Force"] = "Jump Power" }
	local prioEntry
	-- SMART UPGRADES (toggle below): only works with Auto Quest ON and Quest Type "Main"
	SPTS.smartOn = false
	function SPTS.smartActive() return SPTS.smartOn and questOn and questType == "Main" end
	-- the Main Quest's unfinished "Train ..." parts: { { key = "MS", name = "...", t = seconds left (nil = unknown) }, ... }
	local SMART_KEY = { Fist = "FS", ["Body Toughness"] = "BT", Psychic = "PP", ["Movement Speed"] = "MS", ["Jump Power"] = "JF" }
	function SPTS.mainQuestParts()
		local out = {}
		for _, q in ipairs((SPTS._readQuests and SPTS._readQuests("Main")) or {}) do
			local key = q.mode and SMART_KEY[q.mode]
			if key and not q.done and q.cur and q.goal then
				local okT, t = pcall(function() return SPTS.estimateTime and SPTS.estimateTime(key, q.cur, q.goal) end)
				out[#out + 1] = { key = key, name = q.name, t = okT and t or nil }
			end
		end
		return out
	end
	local stickKey = nil          -- the quest being trained right now (stays until it's done)
	local startedAT = false       -- true when Auto Quest switched Auto Train on (so it also switches it off)

	-- text of parent.A.B.C, or nil
	local function qtext(parent, path)
		local o = parent
		for name in path:gmatch("[^%.]+") do o = o and o:FindFirstChild(name) end
		return (o and (o:IsA("TextLabel") or o:IsA("TextButton"))) and o.Text or nil
	end

	-- every visible quest of a panel: { key, name, prog, cur, goal, done, mode, pct }, or nil when the panel isn't there
	local function readQuests(kind)
		local pg = player:FindFirstChild("PlayerGui")
		local sg = pg and pg:FindFirstChild("ScreenGui")
		local f = sg and sg:FindFirstChild(QUEST_FRAMES[kind])
		if not f then return nil end
		local list = {}
		for i = 1, 20 do
			local row = f:FindFirstChild("MaxFrame" .. i)
			if row and row:IsA("GuiObject") and row.Visible then
				local name = (qtext(row, "QuestTxt") or "?"):gsub("<[^>]->", "")
				local prog = qtext(row, "ProgTxt") or ""
				local a, b = prog:match("^%s*(.-)%s*/%s*(.-)%s*$")
				local cur, goal = SPTS.parse(a), SPTS.parse(b)
				local low = name:lower()
				local mode
				for words, m in pairs(QUEST_MODE) do
					if low:find(words, 1, true) then mode = m end
				end
				local q = { key = kind .. "|" .. row.Name .. "|" .. name, name = name, prog = prog, cur = cur, goal = goal, mode = mode }
				-- "Defeat ..." quests: Defeat City Bully is done with Hunt > Auto Kill Bully once you have 100M BT + 50M Fist
				-- (under that you'd get obliterated, so it waits). Other Defeat quests: "Later, Hunt".
				if low:find("defeat", 1, true) then
					q.mode = nil
					if low:find("bully", 1, true) and SPTS.canHuntBully and SPTS.canHuntBully() then
						q.hunt = "bully"
					else
						q.later = true
						q.laterWhy = low:find("bully", 1, true) and "too strong for now (needs 100M BT + 50M Fist)" or "Later, Hunt"
					end
				end
				q.done = (cur and goal and goal > 0 and cur >= goal) and true or false
				q.claimed = ((qtext(row, "ClaimBtn") or ""):lower():find("done", 1, true)) ~= nil   -- (Daily / Weekly: the button says Done once claimed)
				q.reward = qtext(row, "RewardTxt.GemImgBtn.AmountTxt")
				q.pct = (cur and goal and goal > 0) and math.min(cur / goal, 1) or 0
				list[#list + 1] = q
			end
		end
		return list
	end
	SPTS._readQuests = readQuests   -- (for Smart Upgrades above)

	-- switches Main Train / Sub Train (the dropdowns show it too)
	local function setMainTrain(opt)
		if opt == "Fist" then opt = "Fist Strength" end   -- (the Main Train list calls it Fist Strength)
		if SPTS.mainShown == opt then return end
		if mainEntry._refresh then mainEntry._refresh(opt) end
		mainEntry.callback(opt)
	end
	local function setSubTrain(opt)
		-- ([Special] Body Toughness has no "Fist + Move/Jump": Movement/Jump instead)
		if opt == SPTS.FIST_MOVE then opt = SPTS.MOVE_SUB end
		if not opt or SPTS.subTrain == opt then return end
		if subEntry._refresh then subEntry._refresh(opt) end
		subEntry.callback(opt)
	end

	-- QUESTS TAKE PRIORITY over your own Train choice. While a quest is being trained your Main / Sub Train are kept aside
	-- and come back when Auto Quest has nothing left to train (or is switched off).
	local driving, userMain, userSub = false, nil, nil
	local function takeOver()
		if driving then return end
		driving, userMain, userSub = true, SPTS.mainShown, SPTS.subTrain
	end
	local function giveBack()
		if not driving then return end
		driving = false
		if userMain then setMainTrain(userMain) end
		if userSub then setSubTrain(userSub) end
	end

	-- the smart plan for a quest: Main Train (where) + Sub Train (what you do there)
	--   Speed / Jump quests never go to the Movement area: they are trained at a Body Toughness / Fist spot with the leg weight
	--   (you can move and jump there). Psychic needs to sit, so it has no Sub Train.
	--   A second unfinished quest is trained at the same time through the Sub Train when it can.
	local function questPlan(pick, list)
		-- [Special]: Body quest -> Body Chains (if a chain is possible), Psychic quest -> Psychic, both with the
		-- Fist Weight Sub Train when you have the dumbbell (250T FS). Without them: the normal plan below.
		if SPTS.SPECIAL and (pick.mode == "Psychic" or pick.mode == "Body Toughness") then
			local hasDumbbell = (sptsStat("FS") or 0) >= SPTS.FIST_WEIGHTS[1]
			if pick.mode == "Psychic" then
				return "Psychic", hasDumbbell and "Fist Weight" or "None"
			end
			if SPTS.bestChain() > 0 then
				return "Body Chains", hasDumbbell and "Fist Weight" or "None"
			end
			if hasDumbbell then
				return "Body Toughness", "Fist Weight"
			end
		end
		local U = {}
		for _, q in ipairs(list) do
			if not q.done and q.mode and q.cur then U[q.mode] = true end
		end
		if pick.mode == "Psychic" then return "Psychic", nil end
		-- Speed / Jump quests: their own spot near the gym (treadmill / trampoline: it moves / jumps you by itself)
		if pick.mode == "Movement Speed" or pick.mode == "Jump Power" then return pick.mode, nil end
		local move = pick.mode == "Movement Speed" or pick.mode == "Jump Power"
		local main
		if pick.mode == "Body Toughness" or (move and U["Body Toughness"]) then
			main = "Body Toughness"   -- BT area: BT + Fist + Speed + Jump at once
		else
			main = "Fist"             -- Fist quest (the Fist crystal is better for it), or speed / jump without a BT quest
		end
		return main, (main == "Body Toughness") and SPTS.FIST_MOVE or SPTS.MOVE_SUB
	end
	-- switches Hunt > Auto Kill Bully on / off (off only if Auto Quest switched it on)
	local startedBully = false
	local function bullyHunt(v)
		local e = SPTS.ui and SPTS.ui.bully
		if not (e and e._setUI and e._get) then return end
		if v and SPTS.ui.setHuntTarget then SPTS.ui.setHuntTarget("Bully") end   -- (the quest is Defeat City Bully)
		if v and not e._get() then
			e._setUI(true)
			startedBully = true
		elseif not v and startedBully then
			if e._get() then e._setUI(false) end
			startedBully = false
		end
	end
	local function autoTrain(v)
		if not autoEntry._setUI then return end
		if v and not autoEntry._get() then
			autoEntry._setUI(true)
			startedAT = true
		elseif not v and startedAT then
			if autoEntry._get() then autoEntry._setUI(false) end
			startedAT = false
		end
	end

	local workRow = { type = "info", name = "Working On", icon = GAME_ICONS.alert, noSave = true, desc = "Auto Quest is off." }
	local listRow = { type = "info", name = "Quest List", icon = "📋", noSave = true, desc = "Reading your quests..." }
	local function setDesc(row, t) if row._desc and row._desc.Text ~= t then row._desc.Text = t end end

	-- one check of the quests
	local ALL_KINDS = { "Main", "Daily", "Weekly", "Special" }
	local doneSeen, questBaseline = {}, false   -- for the Logs: which quests were already done

	local function questTick()
		-- PRIORITY: Hunt > Quest > Main Farm. While Auto Kill Bully runs and YOU switched it on, Auto Quest waits.
		if questOn and SPTS.huntActive and not startedBully then
			setDesc(workRow, "Waiting - Auto Kill Bully (Hunt) comes first.")
			FX.Status.set("quest", "Waiting: Hunt comes first")
			return
		end
		-- read the chosen panel, or every panel for "All"
		local kinds = (questType == "All") and ALL_KINDS or { questType }
		local list, found = {}, false
		for _, kind in ipairs(kinds) do
			local l = readQuests(kind)
			if l then
				found = true
				for _, q in ipairs(l) do q.panel = kind; list[#list + 1] = q end
			end
		end
		if not found then
			setDesc(listRow, "Can't find the " .. questType .. " Quest panel.")
			if questOn then FX.Status.set("quest", "Waiting: no " .. questType .. " Quest panel") end
			return
		end

		local left, ready, later, cant, claimed = 0, 0, 0, 0, 0
		local mainCount, mainReady = 0, 0
		for _, q in ipairs(list) do
			if q.done and q.claimed then claimed = claimed + 1
			elseif q.done then ready = ready + 1
			elseif q.later then later = later + 1
			elseif (q.mode or q.hunt) and q.cur then left = left + 1
			else cant = cant + 1 end
			if q.panel == "Main" then
				mainCount = mainCount + 1
				if q.done then mainReady = mainReady + 1 end
			end
		end
		local parts = { left .. " to train" }
		if ready > 0 then parts[#parts + 1] = ready .. " done" end
		if claimed > 0 then parts[#parts + 1] = claimed .. " claimed" end
		if later > 0 then parts[#parts + 1] = later .. " for later (Hunt)" end
		if cant > 0 then parts[#parts + 1] = cant .. " the hub can't do yet" end
		setDesc(listRow, #list == 0 and ("No " .. questType .. " quests right now.") or table.concat(parts, "  ·  "))

		-- pick the quest to train: the FASTEST one first (shortest estimated time), from any panel (with "All" they're mixed).
		-- The current quest is kept unless another one is clearly faster.
		local function trainable(q)
			-- (Psychic needs the Meditate tool: a new player doesn't have it yet -> that quest is skipped)
			if q.mode == "Psychic" and SPTS.hasTool and not SPTS.hasTool("Meditate") then return false end
			return not q.done and (q.mode or q.hunt) and q.cur
		end
		-- effort = estimated seconds left (SPTS.estimateTime: your speed, the area jumps and your multipliers).
		-- No estimate yet for a stat (never trained this session and nothing to compare) -> it goes after the known ones.
		-- Defeat quests: about 17 s per 10 kills (one Bully round).
		local QKEY = { Fist = "FS", ["Body Toughness"] = "BT", Psychic = "PP", ["Movement Speed"] = "MS", ["Jump Power"] = "JF" }
		local function effort(q)
			if q.hunt then return ((q.goal or 0) - (q.cur or 0)) / 10 * 17 end
			local t = SPTS.estimateTime and QKEY[q.mode] and SPTS.estimateTime(QKEY[q.mode], q.cur, q.goal)
			if t then return t end
			return 1e12 + (q.goal or math.huge) / math.max(q.cur or 0, 1)   -- unknown: after every estimated one
		end
		-- PRIORITIZE: quests of that stat come first, however long they take (then the fastest one as usual).
		-- When no unfinished quest of that stat is left, Prioritize goes back to None by itself.
		local prioMode = PRIO_MODE[questPriority]
		if prioMode then
			local left = false
			for _, q in ipairs(list) do
				if trainable(q) and q.mode == prioMode then left = true break end
			end
			if not left then
				SPTS.log("quest", ("Every %s quest is done - Prioritize back to None"):format(questPriority))
				questPriority, prioMode = "None", nil
				if prioEntry and prioEntry._refresh then prioEntry._refresh("None") end
			end
		end
		local function pri(q) return (prioMode and q.mode == prioMode) and 0 or 1 end
		local pick, current
		for _, q in ipairs(list) do
			if trainable(q) then
				if q.key == stickKey then current = q end
				if not pick or pri(q) < pri(pick) or (pri(q) == pri(pick) and effort(q) < effort(pick)) then pick = q end
			end
		end
		if current and pick and pri(current) == pri(pick) and effort(pick) > effort(current) * 0.8 then pick = current end   -- (not clearly faster: keep going)
		stickKey = pick and pick.key or nil

		-- every Main Quest done (also inside "All")
		local mainDone = mainCount > 0 and mainReady == mainCount
		if not mainDone then talkTries, lastTalkAt = 0, 0 end

		if not questOn then
			setDesc(workRow, pick and ("Next: %s  %s  (%d%%)"):format(pick.name, pick.prog, math.floor(pick.pct * 100)) or "Nothing to train.")
			return
		end

		-- Main Quest done: talk to Sath from where you are (no teleport). The next Main Quest then shows up by itself.
		if mainDone and talkTries < TALK_TRIES and os.clock() - lastTalkAt >= TALK_RETRY then
			lastTalkAt = os.clock()
			talkTries = talkTries + 1
			local okT = pcall(talkToSath)
			if okT then SPTS.log("talk", ("Talked to Sath for the next Main Quest (try %d/%d)"):format(talkTries, TALK_TRIES)) end
		end
		local noNewMain = mainDone and talkTries >= TALK_TRIES and os.clock() - lastTalkAt >= TALK_RETRY

		if pick and pick.hunt then
			-- Defeat City Bully: Auto Kill Bully does it (Auto Train pauses by itself meanwhile)
			bullyHunt(true)
			setDesc(workRow, ("%s%s  %s  ·  Auto Kill Bully is on"):format(questType == "All" and (pick.panel .. ": ") or "", pick.name, pick.prog))
			FX.Status.set("quest", ("%s  (%s)"):format(pick.name, pick.prog))
		elseif pick then
			bullyHunt(false)
			local main, sub = questPlan(pick, list)
			takeOver()
			setMainTrain(main)
			setSubTrain(sub)
			autoTrain(true)
			setDesc(workRow, ("%s%s  %s  (%d%%)  ·  at %s%s"):format(questType == "All" and (pick.panel .. ": ") or "", pick.name, pick.prog,
				math.floor(pick.pct * 100), main, sub and (" + " .. sub) or ""))
			FX.Status.set("quest", ("%s  (%d%%)"):format(pick.name, math.floor(pick.pct * 100)))
		elseif mainDone and not noNewMain then
			bullyHunt(false)
			setDesc(workRow, ("Main Quest done - talked to Sath (%d/%d), waiting for the next one..."):format(talkTries, TALK_TRIES))
			FX.Status.set("quest", "Main Quest done - talking to Sath")
		else
			bullyHunt(false)
			autoTrain(false)
			giveBack()
			local why
			if #list == 0 then why = "No quests right now."
			elseif noNewMain then why = "Main Quest done, but no new Main Quest came after talking to Sath."
			elseif later > 0 and left == 0 then
				local lq
				for _, q in ipairs(list) do if q.later and not q.done then lq = q break end end
				why = ("Only Defeat quests left (%s: %s)."):format(lq and lq.name or "Defeat", lq and lq.laterWhy or "Later, Hunt")
			elseif ready > 0 then why = "All trainable quests are done (Daily ones get claimed by themselves; Weekly: claim them yourself for now)."
			else why = "Nothing the hub can train here right now." end
			setDesc(workRow, why)
			FX.Status.set("quest", "Waiting: " .. why)
		end
	end

	-- AUTO CLAIM (Daily): RemoteEvent:FireServer({ "DLQ", <key>, "Claim" }). The keys (MS, MS2, BT3 ...) and whether each one
	-- is claimed come from the game's UpdateBasicStats -> QuestData message. A finished row is matched to the keys of its stat
	-- (Train Movement Speed -> MS, MS2 ...): every unclaimed key of that stat is tried (the server only accepts finished ones),
	-- each key at most once every CLAIM_RETRY seconds.
	local CLAIM_RETRY = 20
	local STAT_KEY = { ["fist strength"] = "FS", ["body toughness"] = "BT", ["movement speed"] = "MS", ["jump force"] = "JF", ["psychic power"] = "PP" }
	local questData = nil
	local claimTried = {}
	task.spawn(function()
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:WaitForChild("RemoteEvent", 30)
		if not remote then return end
		connect(remote.OnClientEvent, function(data)
			if type(data) == "table" and data[1] == "UpdateBasicStats" and type(data[2]) == "table" and type(data[2].QuestData) == "table" then
				questData = data[2].QuestData
			end
		end)
	end)
	-- AUTO CLAIM runs on its own (its own toggle, any Quest Type, Auto Quest on or off): every finished quest is claimed
	-- right away, even if it isn't that quest's turn to be trained.
	--   Daily : { "DLQ", key, "Claim" } (from your capture)
	--   Weekly: the remote isn't captured yet. The hub TRIES { "WLQ", key, "Claim" }; if the game never marks it claimed,
	--           it stops after WEEKLY_TRIES tries and says so in the Logs (then capture one Weekly claim and send it).
	local autoClaim = true
	local claiming = false
	local WEEKLY_REMOTE, WEEKLY_TRIES = "WLQ", 3
	local weeklyFails, weeklyGaveUp = 0, false
	local function claimPanel(kind, data, remoteName)
		if type(data) ~= "table" then return 0 end
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:FindFirstChild("RemoteEvent")
		if not remote then return 0 end
		local sent = 0
		for _, q in ipairs(readQuests(kind) or {}) do
			if q.done and not q.claimed then
				local low = q.name:lower()
				local prefix
				for words, k in pairs(STAT_KEY) do if low:find(words, 1, true) then prefix = k end end
				if prefix then
					for key, v in pairs(data) do
						if type(v) == "table" and v.Claim == false and tostring(key):match("^" .. prefix .. "%d*$")
							and os.clock() - (claimTried[kind .. key] or -999) >= CLAIM_RETRY then
							claimTried[kind .. key] = os.clock()
							pcall(function() remote:FireServer({ remoteName, key, "Claim" }) end)
							sent = sent + 1
							task.wait(0.3)
						end
					end
				end
			end
		end
		return sent
	end
	local function claimTick()
		if not autoClaim or not questData then return end
		claimPanel("Daily", questData.DailyQuest, "DLQ")
		if not weeklyGaveUp then
			local before = 0
			for _, v in pairs(questData.WeeklyQuest or {}) do if type(v) == "table" and v.Claim then before = before + 1 end end
			if claimPanel("Weekly", questData.WeeklyQuest, WEEKLY_REMOTE) > 0 then
				task.wait(3)   -- did the game mark one as claimed?
				local after = 0
				for _, v in pairs((questData and questData.WeeklyQuest) or {}) do if type(v) == "table" and v.Claim then after = after + 1 end end
				if after > before then
					weeklyFails = 0
				else
					weeklyFails = weeklyFails + 1
					if weeklyFails >= WEEKLY_TRIES then
						weeklyGaveUp = true
						SPTS.log("quest", "Couldn't claim Weekly quests (remote unknown) - capture one Weekly claim and send it")
					end
				end
			end
		end
	end

	-- LOGS: watches every quest panel (even with Auto Quest off) and writes a line when a quest gets finished
	local function questWatch()
		for _, kind in ipairs(ALL_KINDS) do
			for _, q in ipairs(readQuests(kind) or {}) do
				local k = q.key
				if q.done and not doneSeen[k] then
					doneSeen[k] = true
					if questBaseline then SPTS.log("quest", ("Finished %s Quest: %s (%s)"):format(kind, q.name, q.prog)) end
				end
				if q.claimed and not doneSeen[k .. "|claimed"] then
					doneSeen[k .. "|claimed"] = true
					if questBaseline then SPTS.log("quest", ("Claimed %s Quest: %s%s"):format(kind, q.name, q.reward and (" (+" .. q.reward .. " tokens)") or "")) end
				end
			end
		end
		questBaseline = true   -- quests that were already done when the hub started are not logged
	end

	local questEntries = {
		{
			-- TOGGLE "Auto Quest": trains your unfinished quests (uses Main Train + Auto Train for you)
			type = "toggle", name = "Auto Quest", icon = GAME_ICONS.alert,
			desc = "Trains your quests first (before your own Train choice). Main: talks to Sath when all are done.",
			callback = function(v)
				questOn = v == true
				stickKey, talkTries, lastTalkAt = nil, 0, 0
				if not questOn then
					bullyHunt(false)
					autoTrain(false)
					giveBack()
					FX.Status.set("quest", nil)
				end
			end,
		},
		{
			-- DROPDOWN "Quest Type": which quest panel to work on
			type = "dropdown", name = "Quest Type", icon = "🗂", options = QUEST_TYPES, default = "Main", width = 240,
			desc = "Which quests to do. All = every panel (Main, Daily, Weekly, Special).",
			callback = function(opt) questType = opt; stickKey, talkTries, lastTalkAt = nil, 0, 0 end,
		},
		(function()
			-- DROPDOWN "Prioritize": quests of this stat are finished first, no matter how long they take
			prioEntry = {
				type = "dropdown", name = "Prioritize", icon = GAME_ICONS.rank, width = 240, default = "None",
				options = { "None", "Fist Strength", "Body Toughness", "Psychic Power", "Movement Speed", "Jump Force" },
				desc = "Quests of this stat are done first, however hard. When they're all done it goes back to None (easiest first).",
				callback = function(opt) questPriority = opt or "None"; stickKey = nil end,
			}
			return prioEntry
		end)(),
		{
			-- TOGGLE "Smart Upgrades": buys the multiplier that slows your Main Quest down the most (Stats > Buy Stat pauses)
			type = "toggle", name = "Smart Upgrades", icon = GAME_ICONS.skull, default = false,
			desc = "Auto Quest ON + Quest Type Main: upgrades the stat slowing the Main Quest most (Speed/Jump max x256). Pauses Buy Stat.",
			callback = function(v) SPTS.smartOn = v == true end,
		},
		{
			-- TOGGLE "Auto Claim": claims every finished quest right away (Daily; Weekly once its remote is known)
			type = "toggle", name = "Auto Claim", icon = "🎁", default = true,
			desc = "Claims every finished quest right away, whatever is being trained (works with Auto Quest on or off).",
			callback = function(v) autoClaim = v == true end,
		},
		workRow,
		listRow,
	}

	------------------------------------------------------------------ TELEPORT page: go to any training spot
	-- The list is built from SPTS.SPOTS (every Body Toughness / Fist / Psychic area + the Movement Speed / Jump Power spots).
	local TP_ORDER = { "Body Toughness", "Fist", "Psychic", "Movement Speed", "Jump Power" }
	local tpOptions, tpCF = { "Gym" }, {
		Gym = CFrame.new(-484.4190979003906, 249.15744018554688, 1406.144775390625, -0.9997267127037048, -4.207565129643598e-10, 0.023377571254968643, -1.6537321512188896e-10, 1, 1.0926219928819592e-08, -0.023377571254968643, 1.0919367632311605e-08, -0.9997267127037048),
	}
	for _, mode in ipairs(TP_ORDER) do
		for _, sp in ipairs(SPTS.SPOTS[mode] or {}) do
			if not tpCF[sp.name] then
				tpOptions[#tpOptions + 1] = sp.name
				tpCF[sp.name] = sp.cf
			end
		end
	end
	local tpChoice = tpOptions[1]
	local teleportEntries = {
		{
			-- DROPDOWN "Location": every training spot
			type = "dropdown", name = "Location", icon = "📍", options = tpOptions, default = tpChoice, width = 260,
			desc = "Pick a training spot (type in the search box to find one fast).",
			callback = function(opt) tpChoice = opt end,
		},
		{
			-- BUTTON "Teleport": takes you to the picked location
			type = "button", name = "Teleport", icon = "🚀", btnText = "Teleport", noSave = true,
			desc = "Takes you to the location above. (If Auto Train is on, it brings you back to its spot.)",
			run = function()
				local cf = tpCF[tpChoice]
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if not (cf and hrp) then error("no character to teleport yet") end   -- (shows "Failed" on the button)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.CFrame = cf
				return true
			end,
		},
	}

	TAB_SCRIPTS.Main = { pages = {
		{ name = "Train", entries = trainEntries },
		{ name = "Quest", entries = questEntries },
		{ name = "Teleport", entries = teleportEntries },
	} }

	task.spawn(function()
		while alive do
			local ok, err = pcall(questTick)
			if not ok then warn("[WORST Hub] Auto Quest: " .. tostring(err)) task.wait(3) end
			if not claiming then   -- (claiming runs on the side, so its short waits never slow down Auto Quest)
				claiming = true
				task.spawn(function() pcall(claimTick) claiming = false end)
			end
			pcall(questWatch)
			task.wait(2)
		end
	end)

	task.spawn(function()   -- your stats change while you train, so update every second
		while alive do
			pcall(refresh)
			task.wait(1)
		end
	end)
end
-- STATS tab: auto buy stat multipliers.
-- One RemoteEvent:FireServer({ "StatMultiplier", "FS" }) = pressing + once in the game's upgrade menu (FS / BT / MS / JF / PP).
-- Rows: Auto Buy Multipliers (toggle), Buy Stat (dropdown), Keep Tokens (input).
-- Picking "Multiple" in Buy Stat slides down Priority 1-5. A stat used by a higher priority is grey in the lower ones.
do
	-- multiplier -> token price (from the game's price table). The next buy is the first one bigger than what you have.
	local PRICES = {
		{ 2, 100 }, { 4, 200 }, { 8, 500 }, { 16, 1e3 }, { 32, 2e3 }, { 64, 5e3 }, { 128, 10e3 }, { 256, 15e3 }, { 512, 20e3 },
		{ 1024, 50e3 }, { 2048, 100e3 }, { 4096, 200e3 }, { 8192, 500e3 }, { 16384, 1e6 }, { 32768, 2e6 }, { 65536, 5e6 }, { 131072, 10e6 },
	}
	local KEY = { Fist = "FS", ["Body Toughness"] = "BT", Psychic = "PP", ["Movement Speed"] = "MS", ["Jump Power"] = "JF" }
	local BUY_OPTIONS = { "Fist", "Body Toughness", "Psychic", "Movement Speed", "Jump Power", "Multiple" }
	local PRIO_OPTIONS = { "Fist", "Body Toughness", "Psychic", "Movement Speed", "Jump Power", "None" }
	local picks = { "Fist", "Body Toughness", "Psychic", "Movement Speed", "Jump Power" }   -- Priority 1..5 (defaults)
	local buyMode = "Fist"   -- what the Buy Stat dropdown shows
	local keep = 0           -- tokens that are never spent
	local on = false
	local pending = {}       -- stat key -> { mult, at, cost, tokensBefore } while the game hasn't shown the new multiplier yet
	local turn = 1           -- Multiple: whose turn it is (Priority 1 -> 2 -> ... -> 5 -> 1, one upgrade each)

	-- your tokens (the gem counter), or nil
	local function tokens()
		local pg = player:FindFirstChild("PlayerGui")
		local sg = pg and pg:FindFirstChild("ScreenGui")
		local btn = sg and sg:FindFirstChild("CurrentGemImgBtn")
		local l = btn and btn:FindFirstChild("AmountTxtBtn")
		return l and SPTS.parse(l.Text) or nil
	end
	-- your current multiplier of a stat ("x8" -> 8), or nil
	local function curMult(key)
		for _, st in ipairs(SPTS.STATS) do
			if st.key == key then
				local ok, t = pcall(SPTS.mult, st)
				if ok and t then return SPTS.parse((t:gsub("^%s*[xX]", ""))) end
			end
		end
	end
	-- next multiplier you can buy and its price (nil = maxed)
	local function nextBuy(m)
		for _, p in ipairs(PRICES) do
			if p[1] > m then return p[1], p[2] end
		end
	end
	-- presses + once for a stat
	local function buy(key)
		local rs = game:GetService("ReplicatedStorage")
		local remote = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 5)
		if not remote then return false end
		remote:FireServer({ "StatMultiplier", key })
		return true
	end

	---------------- the priority rows (only shown for "Multiple")
	-- (the shared tween helpers are defined further down the script, so this block has its own)
	local function slide(obj, props, t, style, dir)
		TweenService:Create(obj, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
	end
	local prioRows = {}
	local prioShown = nil   -- nil = not set up yet
	local slideId = 0
	-- slides the 5 priority rows down (show) or up (hide)
	local function showPriorities(show, animate)
		if prioShown == show then return end
		prioShown = show
		slideId = slideId + 1
		local my = slideId
		for i, en in ipairs(prioRows) do
			local row = en._row
			if row then
				row.ClipsDescendants = true
				local st = row:FindFirstChildOfClass("UIStroke")
				if not animate then
					row.Visible = show
					row.Size = UDim2.fromOffset(1066, 84)
					if st then st.Transparency = 0 end
				elseif show then
					row.Size = UDim2.fromOffset(1066, 0)
					if st then st.Transparency = 1 end
					row.Visible = true
					task.delay((i - 1) * 0.06, function()   -- one after another, top to bottom
						if my ~= slideId or not row.Parent then return end
						slide(row, { Size = UDim2.fromOffset(1066, 84) }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
						if st then slide(st, { Transparency = 0 }, 0.35) end
					end)
				else
					task.delay((#prioRows - i) * 0.04, function()   -- bottom one folds first
						if my ~= slideId or not row.Parent then return end
						slide(row, { Size = UDim2.fromOffset(1066, 0) }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
						if st then slide(st, { Transparency = 1 }, 0.18) end
						task.delay(0.24, function()
							if my == slideId and row.Parent then row.Visible = false end
						end)
					end)
				end
			end
		end
	end

	for i = 1, 5 do
		local en
		en = {
			type = "dropdown", name = "Priority " .. i, icon = tostring(i), options = PRIO_OPTIONS, default = picks[i], width = 240,
			desc = "",
			-- grey = already picked by a higher priority (a smaller number)
			isDisabled = function(opt)
				if opt == "None" then return false end
				for j = 1, i - 1 do if picks[j] == opt then return true end end
				return false
			end,
			callback = function(opt)
				local old = picks[i]
				picks[i] = opt
				if Config.applying or opt == "None" then return end
				-- a lower priority had this stat: it gets this row's old stat instead (so every stat stays in one place)
				for j = i + 1, 5 do
					if picks[j] == opt then
						picks[j] = old
						if prioRows[j]._refresh then prioRows[j]._refresh(old) end
					end
				end
			end,
		}
		prioRows[i] = en
	end

	local buyRow, keepRow
	buyRow = {
		-- DROPDOWN "Buy Stat": one stat, or "Multiple" (opens the priority list)
		type = "dropdown", name = "Buy Stat", icon = "📈", options = BUY_OPTIONS, default = buyMode, width = 240,
		desc = "",
		callback = function(opt)
			buyMode = opt
			showPriorities(opt == "Multiple", true)
		end,
	}
	keepRow = {
		-- INPUT "Keep Tokens": this many tokens are never spent (5000, 1.5M ... both work)
		type = "input", name = "Keep Tokens", icon = GAME_ICONS.skull, placeholder = "e.g. 5000 or 1.5M", default = "0",
		desc = "Reading your tokens...",
		callback = function(text)
			local n = SPTS.parse(text)
			if n then keep = math.max(n, 0) end
		end,
	}

	-- SMART UPGRADES (Main > Quest): while it is on, Buy Stat / Priority don't buy - this decides instead.
	--   1. the Main Quest's unfinished "Train ..." parts, slowest first (time left = what's left / how fast it grows now)
	--   2. the slowest one gets ONE upgrade (it saves up for it). Movement Speed / Jump Force never above x256.
	--   3. waste guard: when even the slowest part finishes in under SMART_MIN_LEFT anyway, nothing is bought.
	local SMART_MIN_LEFT, SMART_CAP = 2 * 3600, 256
	local function smartTick(now, tk, planned)
		local st
		if not SPTS.smartActive() then
			st = "Smart Upgrades is on: waiting for Auto Quest ON + Quest Type Main. (Buy Stat is paused)"
		else
			local parts = SPTS.mainQuestParts()
			table.sort(parts, function(a, b) return (a.t or math.huge) > (b.t or math.huge) end)
			local pick
			for _, pt in ipairs(parts) do
				local m = curMult(pt.key)
				local nm, cost
				if m then nm, cost = nextBuy(m) end
				local capped = (pt.key == "MS" or pt.key == "JF") and nm and nm > SMART_CAP
				if m and nm and not capped then
					if pt.t and pt.t < SMART_MIN_LEFT then
						st = ("Smart: %s finishes in under 2 hours anyway - saving tokens."):format(pt.name)
						break
					end
					pick = { pt = pt, m = m, nm = nm, cost = cost }
					break
				end
			end
			if not pick then
				st = st or "Smart: the Main Quest needs no upgrade right now - saving tokens."
			elseif pending[pick.pt.key] then
				st = ("Smart: buying %s x%s..."):format(pick.pt.key, SPTS.fmt(pick.nm))
			elseif not planned then
				st = ("Smart: next is %s x%s (%s tokens) - can't read your tokens yet."):format(pick.pt.key, SPTS.fmt(pick.nm), SPTS.fmt(pick.cost))
			elseif planned - keep >= pick.cost then
				local okB, sent = pcall(buy, pick.pt.key)
				if okB and sent then
					pending[pick.pt.key] = { mult = pick.nm, at = now + 3, cost = pick.cost, tokensBefore = tk }
					st = ("Smart: bought %s x%s for %s (it slows \"%s\" the most)"):format(pick.pt.key, SPTS.fmt(pick.nm), SPTS.fmt(pick.cost), pick.pt.name)
					SPTS.log("buy", st)
				end
			else
				st = ("Smart: saving for %s x%s (%s) - %s more tokens to go"):format(pick.pt.key, SPTS.fmt(pick.nm), SPTS.fmt(pick.cost),
					SPTS.fmt(pick.cost - (planned - keep)))
			end
		end
		st = st or "Smart Upgrades"
		if buyRow._desc and buyRow._desc.Text ~= st then buyRow._desc.Text = st end
		FX.Status.set("buy", st)
	end

	-- one check: updates every text, and buys when the toggle is on
	local function tick()
		if prioShown == nil and prioRows[1]._row then showPriorities(buyMode == "Multiple", false) end   -- first run: no animation

		local now = os.clock()
		local tk = tokens()
		local planned = tk
		-- a buy the gem counter hasn't caught up with yet still counts as spent
		for k, p in pairs(pending) do
			local m = curMult(k)
			if (m and m >= p.mult) or now > p.at then
				pending[k] = nil
			elseif planned and planned >= p.tokensBefore then
				planned = planned - p.cost
			end
		end

		if keepRow._desc then
			local t = tk and ("You have %s tokens. The hub never spends below this amount."):format(SPTS.fmt(tk))
				or "Can't read your tokens yet. The hub never spends below this amount."
			if keepRow._desc.Text ~= t then keepRow._desc.Text = t end
		end

		if SPTS.smartOn then smartTick(now, tk, planned) return end   -- (Smart decides, Buy Stat waits)
		-- the stats to look at, in order (one, or Priority 1..5)
		local list = {}
		if buyMode == "Multiple" then
			local seen = {}
			for i = 1, 5 do
				local k = KEY[picks[i]]
				list[i] = { name = picks[i], key = (k and not seen[k]) and k or nil, row = prioRows[i] }
				if k then seen[k] = true end
			end
		else
			list[1] = { name = buyMode, key = KEY[buyMode], row = buyRow }
		end

		-- MULTIPLE = TAKING TURNS: Priority 1 gets one upgrade, then 2, 3, 4, 5, then 1 again. The hub saves up for whoever's
		-- turn it is (None / maxed / can't-read priorities are skipped).
		local turnIdx
		if buyMode == "Multiple" then
			for step = 0, 4 do
				local i = (turn - 1 + step) % 5 + 1
				local it = list[i]
				local m = it and it.key and curMult(it.key)
				if m and nextBuy(m) then turnIdx = i break end
			end
		end
		local waitFor, boughtAny = nil, false
		for i, it in ipairs(list) do
			local txt
			local k = it.key
			if not k then
				txt = (it.name == "None") and "Not used." or (it.name .. " is already used above - skipped.")
			else
				local m = curMult(k)
				local nm, cost
				if m then nm, cost = nextBuy(m) end
				if not m then
					txt = it.name .. ": can't read the multiplier yet (open the game's stats menu once)."
				elseif not nm then
					txt = ("%s: x%s - maxed!"):format(it.name, SPTS.fmt(m))
				elseif pending[k] then
					txt = ("%s: buying x%s..."):format(it.name, SPTS.fmt(nm))
				elseif turnIdx and i ~= turnIdx then
					txt = ("%s: x%s now - waiting (Priority %d's turn)"):format(it.name, SPTS.fmt(m), turnIdx)
				elseif waitFor then
					txt = ("%s: x%s now - waiting for Priority %d first"):format(it.name, SPTS.fmt(m), waitFor)
				elseif not planned then
					txt = ("%s: x%s now · x%s costs %s"):format(it.name, SPTS.fmt(m), SPTS.fmt(nm), SPTS.fmt(cost))
				else
					local spare = planned - keep - cost
					if spare >= 0 then
						if on then
							local okB, sent = pcall(buy, k)
							if okB and sent then
								pending[k] = { mult = nm, at = now + 3, cost = cost, tokensBefore = tk }
								planned = planned - cost
								boughtAny = true
								if turnIdx then turn = turnIdx % 5 + 1 end   -- (next priority's turn)
								txt = ("%s: bought x%s for %s"):format(it.name, SPTS.fmt(nm), SPTS.fmt(cost))
								SPTS.log("buy", ("Bought %s multiplier x%s for %s tokens"):format(it.name, SPTS.fmt(nm), SPTS.fmt(cost)))
							else
								txt = it.name .. ": couldn't find the game's RemoteEvent."
							end
						else
							txt = ("%s: x%s now · x%s costs %s - you can buy it"):format(it.name, SPTS.fmt(m), SPTS.fmt(nm), SPTS.fmt(cost))
						end
					else
						txt = ("%s: x%s now · x%s costs %s - %s more tokens to go"):format(it.name, SPTS.fmt(m), SPTS.fmt(nm), SPTS.fmt(cost), SPTS.fmt(-spare))
						waitFor = i   -- save up: nothing below this one is bought until it is
					end
				end
			end
			if it.row._desc and it.row._desc.Text ~= txt then it.row._desc.Text = txt end
		end
		if buyMode == "Multiple" and buyRow._desc then
			local t = "Takes turns: Priority 1 gets one upgrade, then 2, 3, 4, 5, then 1 again. Grey = already used above."
			if buyRow._desc.Text ~= t then buyRow._desc.Text = t end
		end

		if on then
			if boughtAny then FX.Status.set("buy", "Buying multipliers")
			elseif waitFor and buyMode == "Multiple" then FX.Status.set("buy", "Waiting: saving tokens for Priority " .. waitFor)
			else FX.Status.set("buy", "Waiting for enough tokens") end
		end
	end

	------------------------------------------------------------------ ESTIMATE page: when will you reach a stat goal?
	-- 1. measures your REAL speed for that stat (over the last minute, like the Home card)
	-- 2. if you'll reach a better training area on the way, it speeds up by that area's "Give" (the game's own numbers,
	--    from ReplicatedStorage.Modules.ClientDataStorage_Module): e.g. Psychic 1T area gives 100x the 1B area
	-- 3. adds the time spent in every area together. Movement Speed / Jump Force have no areas: measured speed only.
	local EST_STATS = {
		{ name = "Fist Strength", key = "FS", areas = {
			{ at = 0, give = 1 }, { at = 100, give = 10 }, { at = 100e3, give = 100 }, { at = 1e9, give = 2000 },
			{ at = 100e9, give = 40e3 }, { at = 10e12, give = 800e3 } } },
		{ name = "Body Toughness", key = "BT", areas = {   -- "at" = where Auto Train moves you: filled in from SPTS.SPOTS (see areaIndex)
			{ at = 0, give = 5 }, { spot = "100 BT area", give = 5 }, { spot = "10K BT area", give = 10 }, { spot = "100K BT area (Igloo)", give = 20 },
			{ spot = "1M BT area", give = 50 }, { spot = "10M BT area", give = 100 }, { spot = "1B BT area", give = 2000 },
			{ spot = "100B BT area", give = 40e3 }, { spot = "10T BT area", give = 800e3 } } },
		{ name = "Psychic Power", key = "PP", areas = {
			{ at = 0, give = 10 }, { at = 1e6, give = 100 }, { at = 1e9, give = 10e3 }, { at = 1e12, give = 1e6 }, { at = 1e15, give = 100e6 },
			{ at = 1e17, give = 2e9 }, { at = 1e19, give = 40e9 }, { at = 1e21, give = 800e9 }, { at = 2.5e23, give = 60e12 },
			{ at = 6e25, give = 5e15 }, { at = 1.5e29, give = 400e15 } } },
		{ name = "Movement Speed", key = "MS" },
		{ name = "Jump Force", key = "JF" },
	}
	local EST_NAMES, EST_BY = {}, {}
	for i, st in ipairs(EST_STATS) do EST_NAMES[i] = st.name; EST_BY[st.name] = st end
	local estStat, estGoal = EST_STATS[3], nil
	local estHist = {}   -- key -> { { time, value }, ... } (last 90 s)

	-- BT: every area's "at" is the number Auto Train uses right now (Death Grind ON = Min, OFF = AFK, a chain = the chain numbers)
	local BT_SPOT = {}
	for _, sp in ipairs(SPTS.SPOTS["Body Toughness"] or {}) do BT_SPOT[sp.name] = sp end
	local function refreshAt(st)
		for _, a in ipairs(st.areas or {}) do
			if a.spot and BT_SPOT[a.spot] then
				local ok, need = pcall(SPTS.spotNeed, "Body Toughness", BT_SPOT[a.spot])
				a.at = (ok and need) or a.at or 0
			end
		end
	end
	local function areaIndex(st, v)
		refreshAt(st)
		local idx = 1
		for i, a in ipairs(st.areas) do if v >= a.at then idx = i end end
		return idx
	end
	local function duration(sec)
		if sec == math.huge or sec ~= sec then return "never at this speed" end
		sec = math.floor(sec)
		local d, h, m = sec // 86400, (sec % 86400) // 3600, (sec % 3600) // 60
		if d > 0 then return ("%dd %dh %dm"):format(d, h, m) end
		if h > 0 then return ("%dh %dm"):format(h, m) end
		if m > 0 then return ("%dm %ds"):format(m, sec % 60) end
		return sec .. "s"
	end
	-- your speed for a stat: gain per second over the last minute (nil while it is still measuring)
	local function speedOf(key)
		local h = estHist[key]
		if not h or #h < 2 then return nil end
		local span = h[#h][1] - h[1][1]
		if span < 10 then return nil end
		return math.max((h[#h][2] - h[1][2]) / span, 0), span
	end

	-- SPEED MEMORY + TIME ESTIMATE for anyone (Auto Quest uses it to pick the fastest quest):
	--   every stat that gains is remembered (its speed + the value it had); a stat that was never trained yet is estimated
	--   from one that was: same speed per "area Give x multiplier" (all training ticks work the same way)
	SPTS.statRate = SPTS.statRate or {}
	local function multOf(key)
		for _, st in ipairs(SPTS.STATS) do
			if st.key == key then
				local ok, t = pcall(SPTS.mult, st)
				return (ok and t and SPTS.parse((t:gsub("^%s*[xX]", "")))) or 1
			end
		end
		return 1
	end
	local function giveAt(st, v) return st.areas and st.areas[areaIndex(st, v)].give or 1 end
	function SPTS.estimateTime(key, cur, goal)
		local st
		for _, s2 in ipairs(EST_STATS) do if s2.key == key then st = s2 end end
		if not (st and cur and goal) then return nil end
		if cur >= goal then return 0 end
		local base   -- gain per second for 1 point of "Give" in this stat's areas
		local mem = SPTS.statRate[key]
		if mem then
			base = mem.rate / giveAt(st, mem.value)
		elseif st.areas then
			for k2, m2 in pairs(SPTS.statRate) do
				local st2
				for _, s3 in ipairs(EST_STATS) do if s3.key == k2 then st2 = s3 end end
				if st2 and st2.areas then
					base = m2.rate / (giveAt(st2, m2.value) * multOf(k2)) * multOf(key)
					break
				end
			end
		end
		if not base or base <= 0 then return nil end
		if not st.areas then return (goal - cur) / base end
		local idx, v, total = areaIndex(st, cur), cur, 0
		while v < goal do
			local nextA = st.areas[idx + 1]
			local segEnd = nextA and math.min(goal, nextA.at) or goal
			total = total + (segEnd - v) / (base * st.areas[idx].give)
			v = segEnd
			if nextA and v >= nextA.at then idx = idx + 1 end
		end
		return total
	end

	local estSpeedRow = { type = "info", name = "Speed Now", icon = "⏱", noSave = true, desc = "Measuring..." }
	local estResultRow = { type = "info", name = "Estimate", icon = "📅", noSave = true, desc = "Type a goal above." }
	local estimateEntries = {
		{
			-- DROPDOWN "Stat"
			type = "dropdown", name = "Estimate Stat", icon = "📈", options = EST_NAMES, default = estStat.name, width = 240,
			desc = "Which stat to estimate. Train it for a minute so its speed can be measured.",
			callback = function(opt) estStat = EST_BY[opt] or estStat end,
		},
		{
			-- INPUT "Goal": 1Qa, 500B, 2.5e15 ...
			type = "input", name = "Goal", icon = "🎯", placeholder = "e.g. 1Qa or 500B", default = "",
			desc = "The amount you want to reach (K, M, B, T, Qa, Qi, Sx, Sp, Oc, No, Dc or 1e15 all work).",
			callback = function(text) estGoal = SPTS.parse(text) end,
		},
		estSpeedRow,
		estResultRow,
	}

	task.spawn(function()
		while alive do
			pcall(function()
				local now = os.clock()
				for _, st in ipairs(EST_STATS) do   -- keep a short history of every stat
					local v = sptsStat(st.key)
					if v then
						local h = estHist[st.key] or {}
						estHist[st.key] = h
						h[#h + 1] = { now, v }
						while #h > 2 and now - h[1][1] > 90 do table.remove(h, 1) end
					end
				end
				if not (estSpeedRow._desc and estResultRow._desc) then return end
				for _, s2 in ipairs(EST_STATS) do   -- remember every stat that is gaining right now
					local r2 = speedOf(s2.key)
					local v2 = sptsStat(s2.key)
					if r2 and r2 > 0 and v2 then SPTS.statRate[s2.key] = { rate = r2, value = v2 } end
				end
				local st = estStat
				local cur = sptsStat(st.key)
				local rate, span = speedOf(st.key)
				local t1, t2
				if not cur then
					t1, t2 = "Can't read your " .. st.name .. " yet.", "Open the game's stats menu once."
				elseif not rate then
					t1, t2 = "Measuring your speed... (" .. st.name .. " " .. SPTS.fmt(cur) .. ")", "Give it about 10 seconds."
				else
					t1 = ("%s %s  ·  +%s / sec  ·  +%s / min  (measured over %ds)"):format(st.name, SPTS.fmt(cur), SPTS.fmt(rate), SPTS.fmt(rate * 60), math.floor(span))
					if not estGoal then
						t2 = "Type a goal above."
					elseif cur >= estGoal then
						t2 = "You already have " .. SPTS.fmt(estGoal) .. "!"
					elseif rate <= 0 then
						t2 = "You aren't gaining " .. st.name .. " right now - train it and the estimate appears."
					elseif not st.areas then
						t2 = ("%s reached in about %s (at today's speed)"):format(SPTS.fmt(estGoal), duration((estGoal - cur) / rate))
					else
						-- walk through the areas: each one is faster by its Give compared to the area you're in now
						local idx = areaIndex(st, cur)
						local base = rate / st.areas[idx].give
						local v, total, firstJump = cur, 0, nil
						while v < estGoal do
							local nextA = st.areas[idx + 1]
							local segEnd = nextA and math.min(estGoal, nextA.at) or estGoal
							total = total + (segEnd - v) / (base * st.areas[idx].give)
							v = segEnd
							if nextA and v >= nextA.at then
								if not firstJump then firstJump = { at = nextA.at, t = total, x = nextA.give / st.areas[idx].give } end
								idx = idx + 1
							end
						end
						local finish = os.date("*t", os.time() + math.floor(total))
						t2 = ("Goal %s in ~%s (around %02d:%02d)"):format(SPTS.fmt(estGoal), duration(total), finish.hour, finish.min)
						if firstJump then
							t2 = t2 .. ("  ·  next area at %s in %s, then x%s faster"):format(SPTS.fmt(firstJump.at), duration(firstJump.t), SPTS.fmt(firstJump.x))
						end
					end
				end
				if estSpeedRow._desc.Text ~= t1 then estSpeedRow._desc.Text = t1 end
				if estResultRow._desc.Text ~= t2 then estResultRow._desc.Text = t2 end
			end)
			task.wait(1)
		end
	end)

	local buyEntries = {
		{
			-- TOGGLE "Auto Buy Multipliers": presses + whenever you have enough tokens
			type = "toggle", name = "Auto Buy Multipliers", icon = GAME_ICONS.skull,
			desc = "Buys the stat picked below whenever you have enough tokens.",
			callback = function(v)
				on = v == true
				if not on then FX.Status.set("buy", nil) end
			end,
		},
		buyRow,
		keepRow,
		prioRows[1], prioRows[2], prioRows[3], prioRows[4], prioRows[5],
	}
	TAB_SCRIPTS.Stats = { pages = {
		{ name = "Buy", entries = buyEntries },
		{ name = "Estimate", entries = estimateEntries },
	} }

	task.spawn(function()
		while alive do
			local ok, err = pcall(tick)
			if not ok then warn("[WORST Hub] Auto Buy: " .. tostring(err)) task.wait(4) end
			task.wait(1)
		end
	end)
end
-- HUNT tab: Target (which NPC) + Auto Kill.
-- Bully needs 100M Body Toughness AND 50M Fist Strength (Auto Kill is greyed out until then). The others have no requirement
-- (nobody knows their stats yet): the death safety below is what protects you. When on:
--   1. teleports you to the target's area (NPCs only load in when you are near), and back there if you wander off
--   2. every frame, stacks every alive target near you on ONE spot in front of you ("Hold" - the server keeps sending them back)
--   3. punches the middle of that stack again and again (the game's Sphere Punch remote, aimed at the NPCs: works on PC AND mobile)
--   4. all of them dead -> back to what you were doing (Auto Train / Auto Quest) for the RESPAWN time, then back to kill again
--   5. Fights to the death (no healing / leaving).
--      Only fights NPCs where your Fist + Body is at least the recommended TP. Died there -> not again until +50 % Fist + Body.
-- Auto Train pauses while this runs. Every kill goes to the Logs.
do
	-- every target: name in the dropdown, the NPC name(s) it kills, where to stand, and a requirement (only the Bully has one)
	local NEED_BT, NEED_FS = 100e6, 50e6
	local TARGETS = {   -- (in tier order: this is also the order of the Target dropdown)
		{ name = "Bully", names = { "bully" }, needs = true,
			cf = CFrame.new(494.4283752441406, 268.9897155761719, 705.9609985351562, 0.09498125314712524, 2.9253289568487162e-08, -0.9954790472984314, 4.549020715671759e-08, 1, 3.372648293975544e-08, 0.9954790472984314, -4.848793011547059e-08, 0.09498125314712524) },
		{ name = "Gangster", names = { "gangster" }, needBT = 16e9, needFS = 10e9,   -- (tested: no deaths from here)
			cf = CFrame.new(-378.16912841796875, 341.820556640625, -122.53710174560547, 0.9396765232086182, -3.701465089989142e-08, -0.34206444025039673, 4.3121994863781765e-09, 1, -9.636364950438292e-08, 0.34206444025039673, 8.907560555826421e-08, 0.9396765232086182) },
		{ name = "Crusher", names = { "crusher" },
			cf = CFrame.new(-345.5233154296875, 247.85638427734375, -704.4441528320312, -0.887032687664032, -8.821901786859598e-08, -0.46170663833618164, -9.640521625442489e-08, 1, -5.857477614057416e-09, 0.46170663833618164, 3.9315153799179825e-08, -0.887032687664032) },
		{ name = "Scarface", names = { "scarface" },
			cf = CFrame.new(-2277.4072265625, 245.50003051757812, 574.8131713867188, -0.9763060212135315, 6.704880206598318e-08, -0.21639451384544373, 5.089383492418165e-08, 1, 8.022774977689551e-08, 0.21639451384544373, 6.731368529244719e-08, -0.9763060212135315) },
		{ name = "The Bolt", names = { "the bolt" },
			cf = CFrame.new(-2293.8974609375, 245.9999542236328, 1398.7105712890625, -0.9935784935951233, -3.411557969457135e-08, -0.11314500868320465, -3.370533718793922e-08, 1, -5.538722813724917e-09, 0.11314500868320465, -1.6895648213832715e-09, -0.9935784935951233) },
		{ name = "Primal", names = { "primal" },
			cf = CFrame.new(846.3482666015625, 2677.086669921875, -2847.644775390625, 0.7071399092674255, 1.207236532962952e-08, 0.7070736885070801, 1.0890452983858268e-09, 1, -1.8162849002578696e-08, -0.7070736885070801, 1.3613711047355537e-08, 0.7071399092674255) },
		{ name = "Rogue", names = { "rogue" },
			cf = CFrame.new(1097.7193603515625, 247.5540313720703, -2365.404052734375, -0.4383314549922943, -4.048903079478805e-08, 0.8988134264945984, -3.7570899280581216e-08, 1, 2.6724706003733445e-08, -0.8988134264945984, -2.205494809004449e-08, -0.4383314549922943) },
		{ name = "Slayer", names = { "slayer" },
			cf = CFrame.new(960.0897827148438, 247.5523681640625, -2581.104736328125, -0.6360414028167725, 2.1900390834161954e-08, 0.7716549634933472, -2.0140950240943312e-08, 1, -4.498237160532881e-08, -0.7716549634933472, -4.415251453337987e-08, -0.6360414028167725) },
		{ name = "Rogue + Slayer", names = { "rogue", "slayer" },   -- same island: stands between them and kills both
			cf = CFrame.new(911.8757934570312, 247.55393981933594, -2395.6328125, 0.5542680621147156, 1.026644902424323e-08, -0.8323382139205933, -8.727758071813696e-09, 1, 6.522506090789193e-09, 0.8323382139205933, 3.6492295851786594e-09, 0.5542680621147156) },
		{ name = "Champion", names = { "champion" },
			cf = CFrame.new(-2195.031005859375, 244.46116638183594, -1861.9632568359375, -0.008677531033754349, 2.54501308916133e-08, 0.999962329864502, -6.392262719145947e-09, 1, -2.5506560419330526e-08, -0.999962329864502, -6.6133556408942695e-09, -0.008677531033754349) },
		{ name = "Overlord", names = { "overlord" },
			cf = CFrame.new(-2050.45947265625, 244.5620880126953, -1876.20654296875, 0.04356983304023743, 9.469917472415545e-08, -0.9990503787994385, 2.749612981745031e-08, 1, 9.598833372592708e-08, 0.9990503787994385, -3.1652213294819376e-08, 0.04356983304023743) },
	}
	local TARGET_NAMES, TARGET_BY = {}, {}
	for i, t in ipairs(TARGETS) do TARGET_NAMES[i] = t.name; TARGET_BY[t.name] = t end
	-- UNDER THE MAP: these NPCs are fought UNDER_DEPTH studs straight below their old spot (you float there - Hunt holds you
	-- in place every frame, so you never fall into the void). The others stay where they are.
	local UNDER_DEPTH = 45
	-- (empty now: every NPC is fought at its own CFrame above, nobody under the map. Add a name here to fight it under the map again.)
	local UNDER = {}
	for _, t in ipairs(TARGETS) do
		if UNDER[t.name] and t.cf then t.cf, t.under = t.cf - Vector3.new(0, UNDER_DEPTH, 0), true end
	end
	local target = TARGETS[1]

	-- MODES: one target, "Multiple" (your Priority 1-5 list) or "ALL" (every NPC, weakest first = the game's own set order)
	--   Multiple / ALL: when the target is cleared, its respawn timer starts and the hub goes to the NEXT target that is ready
	--   (instead of waiting); nothing ready -> trains until the soonest one is back.
	--   ALL: a kill marks the NPC "Possible"; dying there marks it "Not possible" (skipped until your Fist + Body
	--   grew RETEST_GROWTH, every mode). The results are saved in WORST - SPTS/hunt_results.json.
	local ALL_ORDER = { "Bully", "Gangster", "Crusher", "Scarface", "The Bolt", "Primal", "Rogue", "Slayer", "Champion", "Overlord" }
	local mode = "single"
	local picks = { "Bully", "Gangster", "None", "None", "None" }   -- Multiple: Priority 1..5
	local readyAt = {}      -- target name -> os.clock() when it has respawned
	local killsBy = {}      -- target name -> kills this session
	local RETEST_GROWTH = 1.5
	local SPAWN_WAIT = 20   -- Multiple / ALL: seconds at an area with nothing to fight before moving on
	local results = {}
	pcall(function()
		local raw = Store.read("hunt_results.json")
		if raw then
			local d = HttpService:JSONDecode(raw)
			if type(d) == "table" then results = d end
		end
	end)
	local function saveResults() pcall(Store.write, "hunt_results.json", HttpService:JSONEncode(results)) end

	-- THE GAME'S OWN NPC BOARDS: Workspace.MonsterSpawns.<tier>.CenterPart.DropRate_BBGUI
	--   Name_Txt "Gangster", Tier_Txt "[TIER: 2]", Req_Txt "Recommend: 12B TP", Diff_Txt "Difficulty: IMPOSSIBLE" (the game works
	--   the difficulty out for YOU), Shard / Armor drop rates. Loaded from anywhere, so the hub knows before going there.
	-- TP for fighting = Fist Strength + Body Toughness ONLY (Psychic, Speed and Jump don't help in a fight).
	-- The board's own "EASY / IMPOSSIBLE" is NOT used: the game counts Psychic too, so it says EASY when you'd get one-shot.
	-- An NPC counts as beatable when your Fist + Body is at least its recommended TP (the minimum).
	local FIGHT_MARGIN = 1
	local boards, boardsAt = {}, 0
	local function readBoards()
		if os.clock() - boardsAt < 5 then return boards end
		boardsAt = os.clock()
		local out = {}
		local folder = workspace:FindFirstChild("MonsterSpawns")
		for _, spawnF in ipairs(folder and folder:GetChildren() or {}) do
			local gui = spawnF:FindFirstChild("DropRate_BBGUI", true)
			if gui then
				local function txt(n)
					local l = gui:FindFirstChild(n, true)
					return l and (l:IsA("TextLabel") or l:IsA("TextButton")) and l.Text:gsub("<[^>]->", "") or ""
				end
				local name = txt("Name_Txt")
				if name ~= "" then
					out[name] = {
						tier = tonumber(txt("Tier_Txt"):match("(%d+)")),
						req = SPTS.parse(txt("Req_Txt"):match(":%s*([%d%.]+%a*)")),
						diff = (txt("Diff_Txt"):match(":%s*(.+)$") or ""):gsub("%s+$", ""):upper(),
						shard = txt("Shard"):match("([%d%.]+%%)"), armor = txt("Armor"):match("([%d%.]+%%)"),
					}
				end
			end
		end
		if next(out) then boards = out end
		return boards
	end
	local function myTP()
		local fs, bt = sptsStat("FS"), sptsStat("BT")
		if not (fs and bt) then return nil end
		return fs + bt
	end
	-- too strong for you (yet): your Fist + Body is under its recommended TP
	-- (no board / no reading -> not blocked here; the death check still protects you)
	local function impossible(name)
		local own = TARGET_BY[name]
		if own and own.needBT then   -- this NPC has its own tested minimum (Gangster: 16B Body + 10B Fist)
			local bt, fs = sptsStat("BT"), sptsStat("FS")
			return not (bt and fs and bt >= own.needBT and fs >= (own.needFS or 0))
		end
		local b = readBoards()[name]
		local tp = myTP()
		if not (b and b.req and tp) then return false end
		return tp < b.req * FIGHT_MARGIN
	end
	-- DEATH LOCK (every mode): you died at this NPC -> it is not visited again until your Fist + Body grew 50 %
	-- (RETEST_GROWTH) since that death. Saved in hunt_results.json, so it survives re-executing.
	local function retestTP(r)
		if r.tp then return r.tp * RETEST_GROWTH end
		if r.bt and r.fs then return (r.bt + r.fs) * RETEST_GROWTH end
		return nil
	end
	local function allowedInAll(name)
		local r = results[name]
		if not r or r.status ~= "no" then return true end
		local need, tp = retestTP(r), myTP()
		return (need and tp and tp >= need) and true or false
	end
	local function locked(name) return not allowedInAll(name) end
	local AREA_LEASH = 80    -- studs: further than this from the target's area -> back to it
	local HUNT_MIN_HP = 0.4  -- under 40 % HP it doesn't go (back) to a target: Auto Train (Death Grind too) keeps going meanwhile
	local PULL_RANGE = 300   -- studs: targets this close to you are pulled
	local R_EVERY    = 1.05  -- seconds between two punches (the game's Sphere Punch cooldown is 1 s)
	-- x2 SKILL SPEED gamepass (5145588): the game's cooldown is halved (0.5 s) -> punches every 0.55 s
	local X2_PASS, R_EVERY_X2 = 5145588, 0.55
	SPTS.x2Skill = false
	task.spawn(function()
		local ok, owns = pcall(function()
			return game:GetService("MarketplaceService"):UserOwnsGamePassAsync(player.UserId, X2_PASS)
		end)
		if ok and owns then
			SPTS.x2Skill = true
			SPTS.log("hunt", ("x2 Skill Speed gamepass found - Sphere Punch every %.2f s"):format(R_EVERY_X2))
		end
	end)
	local function rEvery() return SPTS.x2Skill and R_EVERY_X2 or R_EVERY end
	local SCAN_EVERY = 1.5   -- seconds between map scans for Bullies (scanning is slow)
	local STACK_DIST = 6     -- studs in front of you where every target is stacked
	local RESPAWN    = 15    -- default of the "Respawn Wait" slider: seconds you train after clearing a target, then come back
	SPTS.respawnWait = RESPAWN
	local VIM_ok, VIM = pcall(function() return game:GetService("VirtualInputManager") end)

	-- an NPC's real name: the label above its head ("Bully"), else its DisplayName / model / folder name
	local function isWord(t) return type(t) == "string" and t:match("%a") ~= nil end
	local function npcName(m, h)
		for _, d in ipairs(m:GetDescendants()) do
			if d:IsA("TextLabel") and d:FindFirstAncestorWhichIsA("BillboardGui") then
				local t = d.Text:gsub("<[^>]->", ""):gsub("^%s+", ""):gsub("%s+$", "")
				if isWord(t) and not t:match("^[%d%.,%s/%%%-%+KMBTQaiSxpOcND]+$") and #t <= 40 then return t end
			end
		end
		if isWord(h.DisplayName) then return h.DisplayName end
		if isWord(m.Name) and m.Name ~= "Model" then return m.Name end
		return m.Parent and m.Parent.Name or m.Name
	end
	-- every NPC of the current target on your client: { hum, root } (looks in Workspace.Monsters, where all of them live)
	local function findTargets(t)
		local out = {}
		local where = workspace:FindFirstChild("Monsters") or workspace
		for _, h in ipairs(where:GetDescendants()) do
			if h:IsA("Humanoid") then
				local m = h.Parent
				if m and m:IsA("Model") and not Players:GetPlayerFromCharacter(m) then
					local nm = npcName(m, h):lower()
					local match = false
					for _, w in ipairs(t.names) do if nm == w or nm:find(w, 1, true) then match = true break end end
					if match then
						local root = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart")
						if root then out[#out + 1] = { hum = h, root = root } end
					end
				end
			end
		end
		return out
	end

	local function canHunt()
		local bt, fs = sptsStat("BT"), sptsStat("FS")
		return (bt and fs and bt >= NEED_BT and fs >= NEED_FS) and true or false, bt, fs
	end
	SPTS.canHuntBully = canHunt

	-- HIERARCHY: weakest -> strongest (the game's tiers): Bully 1, Gangster 2, Crusher 3, Scarface 4, The Bolt 5, Primal 6,
	-- then Rogue, Slayer, Champion, Overlord. It is simply the ALL_ORDER list.
	local function hierarchy() return table.clone(ALL_ORDER) end

	-- PULL ENEMIES (toggle on the Kill page, OFF by default): ON = the NPCs are pulled to you and held there,
	-- OFF = they are punched where they really are (closest first). You decide - nothing switches it by itself.
	SPTS.pullEnemies = false

	-- TOO TOUGH (Strongest only): an NPC you can't damage fast enough. Saved in WORST - SPTS/hunt_tough.json:
	-- name -> { fs = your Fist when it failed, needFS = the Fist that should pass the test }
	local tough = {}
	pcall(function()
		local raw = Store.read("hunt_tough.json")
		if raw then
			local d = HttpService:JSONDecode(raw)
			if type(d) == "table" then tough = d end
		end
	end)
	local function saveTough() pcall(Store.write, "hunt_tough.json", HttpService:JSONEncode(tough)) end
	local tested = {}   -- name -> true: passed the damage test this session (no need to test again)
	-- true while the NPC is marked Too Tough and your Fist hasn't reached its needed Fist yet
	local function tooTough(name)
		local t = tough[name]
		if not t then return false end
		local fs = sptsStat("FS")
		if t.needFS and fs and fs >= t.needFS then return false end   -- enough Fist now: it gets tested again
		return true
	end

	-- the dropdown name of one part of a combined target ("rogue" -> "Rogue", "the bolt" -> "The Bolt")
	local function partName(part) return (part:gsub("^%l", string.upper):gsub(" %l", string.upper)) end

	-- STRONGEST: can this NPC be hunted right now? (requirement known and met, no death lock, not Too Tough)
	local fightable
	fightable = function(name)
		local t = TARGET_BY[name]
		if not t then return false end
		if #t.names > 1 then   -- "Rogue + Slayer": both of them must be fightable
			for _, part in ipairs(t.names) do if not fightable(partName(part)) then return false end end
			return not locked(name) and not tooTough(name)
		end
		if t.needs and not canHunt() then return false end
		if not (t.needs or t.needBT or (readBoards()[name] and readBoards()[name].req)) then return false end   -- requirement unknown: skipped
		if impossible(name) or locked(name) or tooTough(name) then return false end
		return true
	end
	-- your stats are enough for this NPC (requirement known and met, not Too Tough) - death locks NOT counted
	local reachable
	reachable = function(name)
		local t = TARGET_BY[name]
		if not t then return false end
		if #t.names > 1 then
			for _, part in ipairs(t.names) do if not reachable(partName(part)) then return false end end
			return not tooTough(name)
		end
		if t.needs and not canHunt() then return false end
		if not (t.needs or t.needBT or (readBoards()[name] and readBoards()[name].req)) then return false end
		return not impossible(name) and not tooTough(name)
	end
	-- the strongest target you can hunt right now (or nil). "Rogue + Slayer" counts as one step above the stronger of the two.
	-- NEVER MORE THAN ONE TIER DOWN: the top = the strongest NPC your stats are enough for (Too Tough ones don't count: you
	-- can't really fight those). If you died there (death lock), the one right below it is hunted; if that one is locked
	-- too, nothing is (training until one of the two opens).
	local function strongestPick()
		local h = hierarchy()
		local order = {}   -- strongest first
		for i = #h, 1, -1 do order[#order + 1] = h[i] end
		local ri, si = table.find(order, "Rogue"), table.find(order, "Slayer")
		if ri and si then table.insert(order, math.min(ri, si), "Rogue + Slayer") end
		for i, n in ipairs(order) do
			if reachable(n) then
				if fightable(n) then return TARGET_BY[n] end
				local below = order[i + 1]
				if below and fightable(below) then return TARGET_BY[below] end
				return nil
			end
		end
		return nil
	end
	-- the text shown when nothing can be hunted
	local function tooWeakText()
		local ok, bt, fs = canHunt()
		if not ok then
			return ("YOU ARE TOO WEAK TO HUNT - Bully needs %s Body Toughness + %s Fist (you have %s / %s)"):format(
				SPTS.fmt(NEED_BT), SPTS.fmt(NEED_FS), SPTS.fmt(bt), SPTS.fmt(fs))
		end
		return "Nothing to hunt right now (your top NPC and the one below it are locked, or everything is Too Tough) - training"
	end

	-- the targets to cycle through right now, in order (a target with a requirement you don't meet is left out)
	local function rotation()
		local list, seen = {}, {}
		if mode == "Strongest" then   -- only ONE target: the strongest you can hunt
			local best = strongestPick()
			return best and { best } or {}
		end
		if mode == "ALL" then
			-- HIERARCHY (weakest first): every NPC up to the first one you can't beat. That one is only re-tested once your
			-- BT or Fist grew RETEST_GROWTH since it beat you; nothing stronger than it is tried at all.
			for _, n in ipairs(hierarchy()) do
				local t = TARGET_BY[n]
				if t then
					if t.needs and not canHunt() then break end            -- (Bully's requirement not met: nothing after it either)
					if impossible(n) then break end                        -- the game says IMPOSSIBLE: stop here (re-checked all the time)
					local r = results[n]
					if r and r.status == "no" then
						if allowedInAll(n) then list[#list + 1] = t end   -- strong enough to try again?
						break
					end
					list[#list + 1] = t
				end
			end
			return list
		end
		local names = (mode == "Multiple") and picks or { target.name }
		for _, n in ipairs(names) do
			local t = TARGET_BY[n]
			-- (Multiple: an NPC the game calls IMPOSSIBLE is skipped until it isn't; "Rogue + Slayer" checks both)
			local blocked = false
			if mode == "Multiple" then
				for _, part in ipairs(t and t.names or {}) do
					local disp = part:gsub("^%l", string.upper):gsub(" %l", string.upper)
					if impossible(disp) then blocked = true end
				end
			end
			if t and locked(t.name) then blocked = true end   -- died there: not until +50 % Fist + Body
			if t and not seen[n] and not blocked and (not t.needs or canHunt()) then
				seen[n] = true
				list[#list + 1] = t
			end
		end
		return list
	end
	-- the first target in the rotation that has respawned (not `skip`); else nil + the one that comes back soonest
	local function pickNext(skip)
		local soonest
		for _, t in ipairs(rotation()) do
			if t ~= skip then
				if (readyAt[t.name] or 0) <= os.clock() then return t end
				if not soonest or readyAt[t.name] < readyAt[soonest.name] then soonest = t end
			end
		end
		if skip and (readyAt[skip.name] or 0) <= os.clock() then return skip end
		if skip and (not soonest or (readyAt[skip.name] or math.huge) < readyAt[soonest.name]) then soonest = skip end
		return nil, soonest
	end

	-- SPHERE PUNCH (the R skill): the game's own code does RemoteEvent:FireServer({ "Skill_SpherePunch", mouse.hit.p }) -
	-- ONE Vector3 (the spot it hits), after turning your character toward that spot. Its cooldown is 1 second.
	-- The hub sends it itself, aimed at the NPCs, so it needs no key and no mouse (PC and mobile). No remote found -> presses R.
	local function pressR()
		local ok = VIM_ok and pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.R, false, game)
			task.wait(0.05)
			VIM:SendKeyEvent(false, Enum.KeyCode.R, false, game)
		end)
		if not ok and typeof(keypress) == "function" and typeof(keyrelease) == "function" then
			keypress(0x52); task.wait(0.05); keyrelease(0x52)
		end
	end
	local function punchAt(pos)
		local remote = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
		if not (remote and pos) then pressR() return end
		-- like the game: turn toward the spot first (only the way you face, not where you stand)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then
			pcall(function() hrp.CFrame = CFrame.lookAt(hrp.Position, Vector3.new(pos.X, hrp.Position.Y, pos.Z)) end)
		end
		pcall(function() remote:FireServer({ "Skill_SpherePunch", pos }) end)   -- pos = ONE Vector3, like mouse.hit.p
	end
	-- turn toward the target and put the mouse on it (R aims where the mouse is)
	local function aimAt(hrp, pos)
		hrp.CFrame = CFrame.lookAt(hrp.Position, Vector3.new(pos.X, hrp.Position.Y, pos.Z))
		local cam = workspace.CurrentCamera
		if cam and VIM_ok then
			local v, onScreen = cam:WorldToViewportPoint(pos)
			if onScreen then pcall(function() VIM:SendMouseMoveEvent(v.X, v.Y, game) end) end
		end
	end

	local on, runId, kills = false, 0, 0
	local entry
	entry = {
		type = "toggle", name = "Auto Kill", icon = GAME_ICONS.sword, noSave = false,
		desc = "Goes to the Target's area and keeps punching them (fights to the death). Pull enemies decides if they're pulled to you. PC + mobile.",
		isLocked = function()
			if mode ~= "single" or not target.needs then return false, true end   -- only the Bully has a requirement
			local ok, bt, fs = canHunt()
			return not ok, (bt ~= nil and fs ~= nil)
		end,
		lockedDesc = function()
			local _, bt, fs = canHunt()
			return ("Bully needs %s Body Toughness and %s Fist Strength (you have %s / %s)."):format(
				SPTS.fmt(NEED_BT), SPTS.fmt(NEED_FS), SPTS.fmt(bt), SPTS.fmt(fs))
		end,
		callback = function(v)
			on = v == true
			runId = runId + 1
			if not on then
				SPTS.huntActive = false
				FX.Status.set("hunt", nil)
				return
			end
			SPTS.huntActive = true   -- (Auto Train and Auto Quest see this and wait)
			local my = runId
			local cache, cacheAt, lastR = nil, 0, 0
			local tracked = {}   -- Bully humanoid -> true while alive (to count kills)
			local pulled = 0
			local aimPos = nil   -- where the next punch goes (the middle of the stack, or the closest NPC's real spot)
			-- pulling follows the "Pull enemies" toggle. pullChecked = a punch at the pulled stack did damage this visit
			-- (the Strongest damage test waits for that when pulling, so a pull that doesn't land isn't counted as "Too Tough")
			local lastStack, lastPunch = {}, nil
			local pullChecked = false
			local function newVisit() lastPunch, pullChecked = nil, false end
			local function pulling() return SPTS.pullEnemies == true end
			local away, awayUntil, lastKillAt = false, 0, 0   -- away = training while the targets respawn
			local healing, hits, lastHp = false, {}, nil       -- (leftover, not used for leaving anymore)
			local deathsInRow, deadNow = 0, false
			local visitKills, arrivedAt = 0, os.clock()   -- kills at the current target this visit / when you got there
			local test = nil   -- the damage test running right now (Strongest only)
			-- Strongest: switch to another target
			local function switchTo(t, why)
				if not t or t == target then return end
				SPTS.log("hunt", ("%s - now hunting %s"):format(why, t.name))
				target = t
				cache, hits, lastHp, visitKills, arrivedAt, test = nil, {}, nil, 0, os.clock(), nil
				newVisit()
			end
			if mode ~= "single" then
				local first, soon = pickNext(nil)
				target = first or soon or target
			end
			-- Multiple / ALL: go to another target (or train until one is back)
			local function moveOn(why)
				local nxt, soon = pickNext(target)
				if nxt and nxt ~= target then
					SPTS.log("hunt", ("%s - next: %s"):format(why, nxt.name))
				end
				if nxt then
					target = nxt
					cache, hits, lastHp, visitKills, arrivedAt = nil, {}, nil, 0, os.clock()
					newVisit()
					return
				end
				if not soon then
					SPTS.log("hunt", "Nothing left to hunt in this list - Auto Kill switched off")
					task.defer(function() if entry._setUI then entry._setUI(false) end end)
					return
				end
				target = soon
				away, awayUntil = true, readyAt[soon.name] or os.clock()
				SPTS.huntActive = false
				SPTS.log("hunt", ("%s - training until %s respawns"):format(why, soon.name))
			end

			-- EVERY FRAME: all Bullies near you are put on ONE spot right in front of you, and the mouse stays on that spot.
			-- R always aims at the middle of them, so it hits all of them at once (also the new ones after a kill).
			local frameConn
			frameConn = game:GetService("RunService").Heartbeat:Connect(function()
				if not (on and alive and my == runId) then frameConn:Disconnect() return end
				if away or not SPTS.huntActive then pulled = 0 return end   -- Hunt has let go (respawn wait, or died there): don't hold you
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not (hrp and hum and hum.Health > 0) then pulled = 0 return end
				-- STAY ON THE CFRAME (also FLOATING under the map): put back on the target's spot every frame, from the moment you
				-- arrive - their hits push you around, and under the map gravity pulls you into the void.
				-- (only the position: the way you face and the camera stay yours)
				local off = hrp.Position - target.cf.Position
				if target.under then hrp.AssemblyLinearVelocity = Vector3.zero end   -- no falling speed builds up
				if off.Magnitude > 2 then
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.CFrame = CFrame.new(target.cf.Position) * (hrp.CFrame - hrp.CFrame.Position)
				end
				if not cache then pulled = 0 return end
				-- every target is stacked STACK_DIST studs in front of you (no mouse needed), and the punch is aimed at them
				local look = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
				if look.Magnitude < 0.01 then look = Vector3.new(target.cf.LookVector.X, 0, target.cf.LookVector.Z) end
				if look.Magnitude < 0.01 then look = Vector3.new(0, 0, -1) end
				local spot = CFrame.new(hrp.Position + look.Unit * STACK_DIST)
				local n, sum, stack, nearest, nd = 0, Vector3.zero, {}, nil, nil
				for _, b in ipairs(cache) do
					if b.hum.Parent and b.hum.Health > 0 and (b.root.Position - hrp.Position).Magnitude < PULL_RANGE then
						if pulling() then
							pcall(function()
								b.root.AssemblyLinearVelocity = Vector3.zero
								b.root.CFrame = spot * CFrame.Angles(0, math.pi, 0)   -- facing you
							end)
							sum = sum + b.root.Position
							stack[#stack + 1] = b.hum
						else
							local d = (b.root.Position - hrp.Position).Magnitude   -- not moved: its REAL spot
							if not nd or d < nd then nearest, nd = b.root.Position, d end
						end
						n = n + 1
					end
				end
				pulled = n   -- (the NPCs being fought right now, pulled or not)
				lastStack = stack
				if pulling() then
					aimPos = (n > 0) and (sum / n) or nil   -- the middle of the stack
				else
					aimPos = nearest                        -- the closest NPC where it really is
				end
			end)

			task.spawn(function()
				while on and alive and my == runId do
					-- training while the Bullies respawn: Auto Train / Auto Quest run again, then it comes back
					-- DIED HERE BEFORE (single target): don't go back until your Fist + Body grew 50 %. Train meanwhile.
					if mode == "single" and locked(target.name) then
						SPTS.huntActive = false
						local r, tp = results[target.name], myTP()
						local need = r and retestTP(r)
						FX.Status.set("hunt", ("Died at %s - back at %s TP (you have %s)"):format(target.name,
							need and SPTS.fmt(need) or "?", tp and SPTS.fmt(tp) or "?"))
						away, healing, cache = false, false, nil
						task.wait(1)
						continue
					end
					if away then
						local left = awayUntil - os.clock()
						if left <= 0 then
							away, cache, visitKills, arrivedAt = false, nil, 0, os.clock()
							newVisit()
							SPTS.huntActive = true   -- back to the target's area (the leash below teleports you)
							if mode == "Strongest" then switchTo(strongestPick(), "A stronger target is open") end
						else
							FX.Status.set("hunt", ("%s respawn in %ds - training meanwhile"):format(target.name, math.ceil(left)), left)
							task.wait(0.25)
							continue
						end
					end
					-- STRONGEST: nothing you can hunt -> train; the target can't be hunted anymore (died there / Too Tough) -> next strongest
					if mode == "Strongest" then
						local best = strongestPick()
						if not best then
							SPTS.huntActive = false
							cache, test = nil, nil
							FX.Status.set("hunt", tooWeakText())
							task.wait(1)
							continue
						end
						if best ~= target and not fightable(target.name) then
							switchTo(best, ("%s can't be hunted now"):format(target.name))
						end
					end
					-- LOW HP: under HUNT_MIN_HP it doesn't go (back) to the target - Auto Train keeps training (Death Grind too)
					-- until your HP is higher (or you died there and respawned full). A fight that already started is not stopped.
					do
						local c0 = player.Character
						local h0 = c0 and c0:FindFirstChildOfClass("Humanoid")
						local r0 = c0 and c0:FindFirstChild("HumanoidRootPart")
						if h0 and r0 and h0.Health > 0 and h0.MaxHealth > 0 and h0.Health / h0.MaxHealth < HUNT_MIN_HP
							and (r0.Position - target.cf.Position).Magnitude > AREA_LEASH then
							SPTS.huntActive = false
							cache = nil
							FX.Status.set("hunt", ("HP %d%% - hunting %s again at %d%%+ (training meanwhile)"):format(
								math.floor(h0.Health / h0.MaxHealth * 100), target.name, math.floor(HUNT_MIN_HP * 100 + 0.5)))
							task.wait(0.5)
							continue
						end
					end
					if not SPTS.huntActive then SPTS.huntActive = true end   -- (after a death lock ended: Hunt takes over again)
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hrp and hum and hum.Health > 0 then
						-- stay at the target's area
						if (hrp.Position - target.cf.Position).Magnitude > AREA_LEASH then
							hrp.AssemblyLinearVelocity = Vector3.zero
							hrp.CFrame = target.cf
							cache, hits, lastHp, arrivedAt = nil, {}, nil, os.clock()
							newVisit()
						end
						-- look for targets (new ones spawn after kills)
						if not cache or os.clock() - cacheAt > SCAN_EVERY then cache, cacheAt = findTargets(target), os.clock() end
						for _, b in ipairs(cache) do
							if b.hum.Parent and b.hum.Health > 0 then tracked[b.hum] = true end
						end
						-- kills: a tracked Bully whose health reached 0
						for h in pairs(tracked) do
							if h.Health <= 0 then
								tracked[h] = nil
								kills = kills + 1
								SPTS.log("hunt", ("Killed a %s (%d this run)"):format(target.name, kills))
								deathsInRow = 0
								visitKills = visitKills + 1
								killsBy[target.name] = (killsBy[target.name] or 0) + 1
								if not results[target.name] or results[target.name].status ~= "yes" then
									results[target.name] = { status = "yes" }
									saveResults()
									SPTS.log("hunt", target.name .. " is Possible (killed one)")
								end
								cacheAt = 0   -- look for the next ones right away
								lastKillAt = os.clock()
							elseif not h.Parent then
								tracked[h] = nil   -- despawned (not a kill)
							end
						end
						-- DAMAGE TEST (Strongest only, once per target per session): after 3 s the NPC must have lost 30 % of its HP
						-- (down to 70 %), after 5 s 50 %. If not -> "Too Tough": saved with the Fist that should pass (damage grows
						-- with Fist: 2x Fist = 2x damage), and Strongest goes to the next one until your Fist gets there.
						-- (it only starts once the punches are known to land: the pull worked, or the NPCs are punched where they are)
						if mode == "Strongest" and not tested[target.name] and (pullChecked or not pulling()) then
							if not test and pulled > 0 then
								test = { name = target.name, t0 = os.clock(), start = {}, passed3 = false }
								for _, b in ipairs(cache or {}) do
									if b.hum.Parent and b.hum.Health > 0 then test.start[b.hum] = b.hum.Health end
								end
							end
							if test and test.name == target.name then
								local el = os.clock() - test.t0
								local best, any = 0, false   -- the most HP any of them lost (0..1)
								for h, h0 in pairs(test.start) do
									any = true
									local mh = (h.MaxHealth > 0) and h.MaxHealth or h0
									local lost = (h.Health <= 0) and 1 or math.max(h0 - h.Health, 0) / math.max(mh, 1)
									if lost > best then best = lost end
								end
								local failAt
								if not any then
									test = nil   -- (nothing was there to test: tries again)
								elseif best >= 0.5 then
									-- passed
									tested[target.name] = true
									if tough[target.name] then
										tough[target.name] = nil
										saveTough()
										SPTS.log("hunt", target.name .. " is no longer Too Tough")
									end
									test = nil
								elseif el >= 3 and not test.passed3 then
									if best < 0.3 then failAt = 3 else test.passed3 = true end
								end
								if test and not failAt and el >= 5 then failAt = 5 end
								if test and failAt then
									local fs = sptsStat("FS")
									if fs then
										local rate = best / math.max(el, 0.1)   -- HP lost per second
										-- passing needs 10 % a second (30 % in 3 s, 50 % in 5 s)
										local needFS = (rate > 0) and fs * (0.1 / rate) or fs * RETEST_GROWTH
										needFS = math.max(needFS, fs * 1.05)
										tough[target.name] = { fs = fs, needFS = needFS, at = os.time() }
										saveTough()
										SPTS.log("hunt", ("%s is Too Tough (%d%% HP lost in %ds) - back at %s Fist (you have %s)"):format(
											target.name, math.floor(best * 100), failAt, SPTS.fmt(needFS), SPTS.fmt(fs)))
									end
									test = nil   -- (the next loop picks the next strongest)
								end
							end
						end
						-- press R
						if pulled > 0 then
							if os.clock() - lastR >= rEvery() then
								lastR = os.clock()
								-- did the LAST punch at the pulled stack take health off any of them? (only for the damage test)
								if pulling() and lastPunch and not pullChecked then
									for h, h0 in pairs(lastPunch) do
										if not h.Parent or h.Health <= 0 or h.Health < h0 - 1e-6 then pullChecked = true break end
									end
								end
								lastPunch = nil
								if pulling() then   -- remember the stack's health, checked at the next punch
									lastPunch = {}
									for _, h in ipairs(lastStack) do lastPunch[h] = h.Health end
								end
								task.spawn(punchAt, aimPos)
							end
							FX.Status.set("hunt", ("Fighting %s - %d %s, %d killed"):format(target.name, pulled, pulling() and "pulled" or "near (punched where they are)", kills))
						elseif os.clock() - lastKillAt < 3 and os.clock() - lastKillAt > 0.8 then
							-- just cleared every one here
							readyAt[target.name] = lastKillAt + SPTS.respawnWait
							if mode == "single" or mode == "Strongest" then
								away = true
								awayUntil = lastKillAt + SPTS.respawnWait
								SPTS.huntActive = false
								SPTS.log("hunt", ("Cleared %s (%d killed so far) - training until they respawn"):format(target.name, kills))
							else
								moveOn(("Cleared %s (%d killed so far)"):format(target.name, kills))
							end
							lastKillAt = 0
						elseif mode ~= "single" and mode ~= "Strongest" and visitKills == 0 and os.clock() - arrivedAt > SPAWN_WAIT then
							-- nothing here to fight: come back later
							readyAt[target.name] = os.clock() + SPTS.respawnWait
							moveOn(("No %s here"):format(target.name))
						else
							FX.Status.set("hunt", ("Waiting for %s to spawn"):format(target.name))
						end
					else
						-- dead: count deaths in a row; too many without a kill = too strong for now
						-- (a death somewhere else - e.g. Death Grind in a BT area while the targets respawn - is not the target's fault)
						local diedHere = hrp and (hrp.Position - target.cf.Position).Magnitude <= AREA_LEASH
						if hum and hum.Health <= 0 and not deadNow and not diedHere then
							deadNow = true
						end
						if hum and hum.Health <= 0 and not deadNow then
							deadNow = true
							deathsInRow = deathsInRow + 1
							hits, lastHp = {}, nil
							-- died here (any mode): not going back until your Fist + Body grew 50 %
							local tp = myTP()
							results[target.name] = { status = "no", bt = sptsStat("BT"), fs = sptsStat("FS"), tp = tp }
							saveResults()
							SPTS.log("death", ("Died at %s - not going back until your Fist + Body reaches %s (+50%%)"):format(
								target.name, tp and SPTS.fmt(tp * RETEST_GROWTH) or "?"))
							deathsInRow = 0
							away, healing = false, false
							test = nil
							if mode ~= "single" and mode ~= "Strongest" then moveOn("Died at " .. target.name) end   -- (Strongest: the next loop picks the next strongest)
						end
						FX.Status.set("hunt", "Waiting: respawning")
					end
					if hum and hum.Health > 0 then deadNow = false end
					task.wait(0.1)
				end
				if frameConn then frameConn:Disconnect() end
				if my == runId then SPTS.huntActive = false end
			end)
		end,
	}
	-- (the packs code sits in its own do-block so its locals don't count towards Luau's 200-local limit; these are shared)
	local shards, hideScreens, packRow, amountRow, packToggle
	do
	-------------------------------------------------- AUTO OPEN PACKS (Mystery Merchant at the Shard Collector)
	-- One open = RemoteEvent:FireServer({ "Craft_Request", { craftID = "<pack number>", MultipleRoll = 1 / 3 / 9, Type = "Set" } })
	-- Works from anywhere. Your shards come from the game's own message: Inv_Handler -> ItemUpdated -> { itemID = "Shard", amount = n }
	-- (the game only sends it when the number changes, so right after executing the hub learns it on the first kill / open).
	local PACKS = {   -- add more packs here: { id = craftID, name = shown in the dropdown, cost = shards per open }
		{ id = "1",  name = "Pack 1 (Demon Wings)",     cost = 50 },
		{ id = "2",  name = "Pack 2 (Obsidian Wings)",  cost = 250 },
		{ id = "3",  name = "Pack 3 (Frost Feather)",   cost = 600 },
		{ id = "4",  name = "Pack 4 (Phantom Wings)",   cost = 1.5e3 },
		{ id = "5",  name = "Pack 5 (Sunblades Wings)", cost = 4e3 },
		{ id = "6",  name = "Pack 6 (Loki Wings)",      cost = 16e3 },
		{ id = "7",  name = "Pack 7 (Phoenix Wings)",   cost = 25e3 },
		{ id = "8",  name = "Pack 8 (Valkyrie Wings)",  cost = 80e3 },
		{ id = "9",  name = "Pack 9 (Venom Fang)",      cost = 250e3 },
		{ id = "10", name = "Pack 10 (Archdemon)",      cost = 800e3 },
	}
	-- the dropdowns show the prices: "Pack 1 (Demon Wings)  ·  50 shards" and "x3  ·  150 shards" (follows the picked pack)
	local PACK_NAMES, PACK_BY = {}, {}
	for i, pk in ipairs(PACKS) do
		local label = ("%s  ·  %s shards"):format(pk.name, SPTS.fmt(pk.cost))
		PACK_NAMES[i] = label
		PACK_BY[label] = pk
	end
	local AMOUNT_N = { 1, 3, 9 }
	local AMOUNTS = {}   -- (edited in place when the pack changes, the Open dropdown follows it)
	local pickPack, pickAmount = PACKS[1], 3
	local function amountLabel(n) return ("x%d  ·  %s shards"):format(n, SPTS.fmt(pickPack.cost * n)) end
	local function fillAmounts()
		for i, n in ipairs(AMOUNT_N) do AMOUNTS[i] = amountLabel(n) end
	end
	fillAmounts()
	shards = nil                 -- nil = not known yet
	local packOn, packRun = false, 0
	local waitingResult = nil    -- text of the open that is waiting for its result (for the Logs)

	-- listen to the game: shard count + what each open gave you
	task.spawn(function()
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:WaitForChild("RemoteEvent", 30)
		if not remote then return end
		connect(remote.OnClientEvent, function(data)
			if type(data) ~= "table" then return end
			if data[1] == "Inv_Handler" and type(data[3]) == "table" and data[3].itemID == "Shard" then
				shards = tonumber(data[3].amount) or shards
			elseif data[1] == "RNG_Result_Handler" and type(data[2]) == "table" then
				local counts, order = {}, {}
				for _, it in ipairs(data[2]) do
					local info = type(it) == "table" and it[2]
					if type(info) == "table" then
						local key = ("%s (%s)"):format(tostring(info.Name or it[1]), tostring(info.Rarity or "?"))
						if not counts[key] then counts[key] = 0; order[#order + 1] = key end
						counts[key] = counts[key] + (tonumber(info.Quantity) or 1)
					end
				end
				local parts = {}
				for _, k in ipairs(order) do parts[#parts + 1] = (counts[k] > 1) and (k .. " x" .. counts[k]) or k end
				if #parts > 0 then SPTS.log("hunt", (waitingResult or "Pack") .. " -> " .. table.concat(parts, ", ")) end
				waitingResult = nil
			end
		end)
	end)

	-- HIDE PACK SCREENS: after a roll the game opens the Mystery Merchant (ScreenGui.CraftFrame) and the roll result
	-- (ScreenGui.Claim_Item_Frame). For HIDE_FOR seconds after each open the hub closes them again (only after its own opens).
	local HIDE_FOR = 8
	hideScreens = true
	local hideUntil = 0
	local function hidePackScreens()
		hideUntil = os.clock() + HIDE_FOR
		task.spawn(function()
			while alive and os.clock() < hideUntil do
				pcall(function()
					local sg = player.PlayerGui:FindFirstChild("ScreenGui")
					for _, n in ipairs({ "CraftFrame", "Claim_Item_Frame" }) do
						local f = sg and sg:FindFirstChild(n)
						if f and f:IsA("GuiObject") and f.Visible then f.Visible = false end
					end
				end)
				task.wait()
			end
		end)
	end

	local function openPack(pk, n)
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:FindFirstChild("RemoteEvent") or RS:WaitForChild("RemoteEvent", 5)
		if not remote then return false end
		waitingResult = ("%s x%d"):format(pk.name:match("^(Pack %d+)") or pk.name, n)
		SPTS.packsOpened = (SPTS.packsOpened or 0) + n
		remote:FireServer({ "Craft_Request", { craftID = pk.id, MultipleRoll = n, Type = "Set" } })
		if hideScreens then hidePackScreens() end
		return true
	end

	local function packDesc()
		local need = pickPack.cost * pickAmount
		if shards == nil then return ("Shards: unknown yet (learned on your next kill / open)  ·  x%d needs %s"):format(pickAmount, SPTS.fmt(need)) end
		return ("Shards: %s  ·  %s x%d needs %s%s"):format(SPTS.fmt(shards), pickPack.name:match("^(Pack %d+)") or pickPack.name, pickAmount, SPTS.fmt(need),
			shards >= need and " - you can open it" or (" - " .. SPTS.fmt(need - shards) .. " more to go"))
	end
	packRow = {
		-- DROPDOWN "Pack": which Mystery Merchant pack to open
		type = "dropdown", name = "Pack", icon = GAME_ICONS.money, options = PACK_NAMES, default = PACK_NAMES[1], width = 330,
		desc = "Which Mystery Merchant pack to open.",
		callback = function(opt)
			pickPack = PACK_BY[opt] or pickPack
			SPTS.packPicked = pickPack.id   -- (the Pack Contents pictures below follow it)
			if SPTS.onPackPicked then pcall(SPTS.onPackPicked, pickPack.id) end
			fillAmounts()   -- the Open prices follow the pack
			if amountRow and amountRow._refresh then amountRow._refresh(amountLabel(pickAmount)) end
		end,
	}
	amountRow = {
		-- DROPDOWN "Open": how many per open (x1 / x3 / x9)
		type = "dropdown", name = "Open", icon = "🔢", options = AMOUNTS, default = AMOUNTS[2], width = 230,
		desc = "How many packs per open (the price is for the picked pack).",
		callback = function(opt) pickAmount = tonumber(opt:match("^x(%d+)")) or pickAmount end,
	}
	packToggle = {
		-- TOGGLE "Auto Open Packs": opens the picked pack whenever you have enough shards
		type = "toggle", name = "Auto Open Packs", icon = GAME_ICONS.money,
		desc = "Opens the picked pack whenever you have enough shards (works from anywhere).",
		callback = function(v)
			packOn = v == true
			packRun = packRun + 1
			if not packOn then FX.Status.set("packs", nil) return end
			local my = packRun
			task.spawn(function()
				local lastProbe = 0
				while packOn and alive and my == packRun do
					local need = pickPack.cost * pickAmount
					if shards == nil then
						-- shards unknown yet: try once every 20 s (the game answers with the real number if it worked)
						if os.clock() - lastProbe > 20 then
							lastProbe = os.clock()
							pcall(openPack, pickPack, pickAmount)
						end
						FX.Status.set("packs", "Waiting to learn your shard count")
					elseif shards >= need then
						local before = shards
						pcall(openPack, pickPack, pickAmount)
						FX.Status.set("packs", ("Opening %s x%d"):format(pickPack.name, pickAmount))
						local t0 = os.clock()   -- wait for the new shard number before the next open
						while shards == before and os.clock() - t0 < 3 do task.wait(0.1) end
					else
						FX.Status.set("packs", ("Waiting: %s / %s shards"):format(SPTS.fmt(shards), SPTS.fmt(need)))
					end
					task.wait(0.5)
				end
			end)
		end,
	}
	-- the Pack row shows your shards live
	task.spawn(function()
		while alive do
			if packRow._desc then
				local t = packDesc()
				if packRow._desc.Text ~= t then packRow._desc.Text = t end
			end
			task.wait(1)
		end
	end)

	end   -- (packs)
	-------------------------------------------------- KILL page: Target (+ Multiple / ALL), priority rows, details
	local TARGET_OPTIONS = table.clone(TARGET_NAMES)
	table.insert(TARGET_OPTIONS, 1, "Strongest")   -- (above Bully)
	TARGET_OPTIONS[#TARGET_OPTIONS + 1] = "Multiple"
	TARGET_OPTIONS[#TARGET_OPTIONS + 1] = "ALL"
	local PRIO_OPTIONS = table.clone(TARGET_NAMES)
	PRIO_OPTIONS[#PRIO_OPTIONS + 1] = "None"

	-- Multiple: Priority 1..5 rows slide down (like the Stats tab). A target already used above shows grey.
	local prioRows, prioShown, prioSlide = {}, nil, 0
	local function showPrio(show, animate)
		if prioShown == show then return end
		prioShown = show
		prioSlide = prioSlide + 1
		local my = prioSlide
		for i, en in ipairs(prioRows) do
			local row = en._row
			if row then
				row.ClipsDescendants = true
				local st = row:FindFirstChildOfClass("UIStroke")
				local function tw(o, props, t, style, dir)
					TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
				end
				if not animate then
					row.Visible, row.Size = show, UDim2.fromOffset(1066, 84)
					if st then st.Transparency = 0 end
				elseif show then
					row.Size = UDim2.fromOffset(1066, 0)
					if st then st.Transparency = 1 end
					row.Visible = true
					task.delay((i - 1) * 0.06, function()
						if my ~= prioSlide or not row.Parent then return end
						tw(row, { Size = UDim2.fromOffset(1066, 84) }, 0.35, Enum.EasingStyle.Quint)
						if st then tw(st, { Transparency = 0 }, 0.35) end
					end)
				else
					task.delay((#prioRows - i) * 0.04, function()
						if my ~= prioSlide or not row.Parent then return end
						tw(row, { Size = UDim2.fromOffset(1066, 0) }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
						if st then tw(st, { Transparency = 1 }, 0.18) end
						task.delay(0.24, function() if my == prioSlide and row.Parent then row.Visible = false end end)
					end)
				end
			end
		end
	end
	for i = 1, 5 do
		prioRows[i] = {
			type = "dropdown", name = "Hunt Priority " .. i, icon = tostring(i), options = PRIO_OPTIONS, default = picks[i], width = 220,
			desc = (i == 1) and "Hunted first. When it's cleared, the next one that has respawned is hunted." or "",
			isDisabled = function(opt)
				if opt == "None" then return false end
				for j = 1, i - 1 do if picks[j] == opt then return true end end
				return false
			end,
			callback = function(opt) picks[i] = opt end,
		}
	end

	local targetRow = {
		-- DROPDOWN "Target": one NPC, Multiple (your priority list) or ALL (every NPC, weakest first)
		type = "dropdown", name = "Target", icon = GAME_ICONS.fistPin, options = TARGET_OPTIONS, default = "Bully", width = 220,
		desc = "Strongest (only the strongest you can beat), one NPC, Multiple (your list below) or ALL (weakest first).",
		callback = function(opt)
			if opt == "Multiple" or opt == "ALL" or opt == "Strongest" then
				mode = opt
			else
				mode = "single"
				target = TARGET_BY[opt] or target
			end
			showPrio(mode == "Multiple", true)
			if on then SPTS.log("hunt", "Target changed to " .. opt) end
		end,
	}

	-- details: kills this session per NPC, and the ALL results
	-- SLIDER "Respawn Wait": seconds you train after clearing a target before going back to it (every mode), 15 s - 5 min, steps of 5 s
	local pullRow = {
		-- TOGGLE "Pull enemies": pull the NPCs to you and hold them (OFF = punch them where they stand)
		type = "toggle", name = "Pull enemies", icon = "🧲", default = false,
		desc = "ON: pulls the NPCs to you and holds them there. OFF: punches them where they stand.",
		callback = function(v) SPTS.pullEnemies = v == true end,
	}
	local respawnRow = {
		type = "slider", name = "Respawn Wait", icon = "⏳", min = 15, max = 300, default = RESPAWN, step = 5, suffix = " s",
		desc = "After clearing a target, trains this long before going back to it (15 s to 5 minutes).",
		format = function(v)
			v = math.floor(v)
			if v < 60 then return v .. " s" end
			return ("%dm %02ds"):format(v // 60, v % 60)
		end,
		callback = function(v) SPTS.respawnWait = math.max(tonumber(v) or RESPAWN, 15) end,
	}
	local killInfo = { type = "info", name = "Kill Details", icon = "📊", noSave = true, desc = "No kills yet this session." }
	local allInfo = { type = "info", name = "What You Can Fight", icon = GAME_ICONS.sword, noSave = true, desc = "" }
	task.spawn(function()
		while alive do
			pcall(function()
				if prioShown == nil and prioRows[1]._row then showPrio(mode == "Multiple", false) end
				if killInfo._desc then
					local parts = {}
					for _, n in ipairs(ALL_ORDER) do if killsBy[n] then parts[#parts + 1] = n .. " " .. killsBy[n] end end
					local t = (#parts > 0) and ("Kills this session: " .. table.concat(parts, "  ·  ")) or "No kills yet this session."
					if on then t = "Now: " .. target.name .. "  ·  " .. t end
					if killInfo._desc.Text ~= t then killInfo._desc.Text = t end
				end
				if allInfo._desc then
					local b = readBoards()
					if next(b) then
						local tp = myTP()
						local can, nextN = {}, nil
						for _, n in ipairs(hierarchy()) do
							local bd = b[n]
							local okReq = not (TARGET_BY[n] and TARGET_BY[n].needs) or canHunt()   -- (Bully: 100M Body + 50M Fist)
							if bd and okReq and not impossible(n) and not nextN then can[#can + 1] = n
							elseif bd and not nextN then nextN = n end
						end
						if #can == 0 and not canHunt() then   -- can't even hunt the Bully
							local t = tooWeakText()
							if allInfo._desc.Text ~= t then allInfo._desc.Text = t end
							return
						end
						local t = ("You: %s TP (Fist + Body)  ·  Can fight: %s"):format(tp and SPTS.fmt(tp) or "?", #can > 0 and table.concat(can, ", ") or "none yet")
						-- Too Tough marks (Strongest's damage test)
						local tt = {}
						for _, n in ipairs(hierarchy()) do
							if tooTough(n) and tough[n] then tt[#tt + 1] = ("%s (at %s Fist)"):format(n, SPTS.fmt(tough[n].needFS)) end
						end
						if tooTough("Rogue + Slayer") then tt[#tt + 1] = ("Rogue + Slayer (at %s Fist)"):format(SPTS.fmt(tough["Rogue + Slayer"].needFS)) end
						if #tt > 0 then t = t .. "  ·  Too Tough: " .. table.concat(tt, ", ") end
						if nextN and TARGET_BY[nextN] and TARGET_BY[nextN].needBT then
							local o = TARGET_BY[nextN]
							t = t .. ("  ·  Next: %s at %s Body + %s Fist"):format(nextN, SPTS.fmt(o.needBT), SPTS.fmt(o.needFS or 0))
						elseif nextN then
							local bd = b[nextN]
							local need = bd.req and bd.req * FIGHT_MARGIN
							t = t .. ("  ·  Next: %s (Tier %s) at %s%s"):format(nextN, tostring(bd.tier or "?"), need and SPTS.fmt(need) or "?",
								(need and tp and need > tp) and (", " .. SPTS.fmt(need - tp) .. " to go") or "")
						end
						if allInfo._desc.Text ~= t then allInfo._desc.Text = t end
						return
					end
					local yes, blocked, untested = {}, nil, 0
					for _, n in ipairs(ALL_ORDER) do
						local r = results[n]
						if blocked then
							-- stronger than the one that beat you: not tried
						elseif r and r.status == "no" then
							blocked = n
						elseif r and r.status == "yes" then
							yes[#yes + 1] = n
						else
							untested = untested + 1
						end
					end
					local t = "Possible: " .. (#yes > 0 and table.concat(yes, ", ") or "none yet")
					if blocked then
						local r = results[blocked]
						t = t .. ("   |   Stops at %s - re-test at %s %s (Fist + Body)"):format(blocked,
							retestTP(r) and SPTS.fmt(retestTP(r)) or "?", "TP")
					elseif untested > 0 then
						t = t .. ("   |   %d not tested yet"):format(untested)
					end
					if allInfo._desc.Text ~= t then allInfo._desc.Text = t end
				end
			end)
			task.wait(1)
		end
	end)

	-------------------------------------------------- TRADE page details
	-- your shards right away (before the game sends a change): the shard counter in the game's Inventory screen
	task.spawn(function()
		for _ = 1, 20 do
			if shards ~= nil then return end
			pcall(function()
				local l = player.PlayerGui.ScreenGui.MenuFrame.InventoryFrame.ShardFrame.Amount_txt
				local n = SPTS.parse(l.Text)
				if n and shards == nil then shards = n end
			end)
			task.wait(1)
		end
	end)
	local hideRow = {
		-- TOGGLE "Hide Pack Screens": closes the Mystery Merchant + roll result the game opens after each Auto Open
		type = "toggle", name = "Hide Pack Screens", icon = "🙈", default = true,
		desc = "Closes the Mystery Merchant and the roll result the game opens after each Auto Open (results still go to Logs).",
		callback = function(v) hideScreens = v == true end,
	}
	local tradeInfo = { type = "info", name = "Trade Details", icon = GAME_ICONS.shard, noSave = true, desc = "" }
	task.spawn(function()
		while alive do
			if tradeInfo._desc then
				local t = ("Shards: %s  ·  packs opened this session: %d"):format(shards and SPTS.fmt(shards) or "unknown yet", SPTS.packsOpened or 0)
				if tradeInfo._desc.Text ~= t then tradeInfo._desc.Text = t end
			end
			task.wait(1)
		end
	end)

	local collClaimRow   -- (the Collectibles code below sits in its own do-block, like the packs)
	do
	-------------------------------------------------- COLLECTIBLES page: owned / total, read from the game's Collection + Hunt Index screens
	-- PlayerGui.ScreenGui.MenuFrame.CollectionFrame.Container_SF.<Wing|Aura|Armor>_Frame.Container.<n>: owned = its "?" (Hide_Img) is hidden
	-- PlayerGui.ScreenGui.MenuFrame.IndexFrame.Container_SF.<NPC>: Header_Txt like "Crusher (0/5)"
	local COLL = { { "Wing_Frame", "Wings", "🦇" }, { "Aura_Frame", "Presence", "✨" }, { "Armor_Frame", "Armor", "🛡" } }
	local collRows = {}
	for i, c in ipairs(COLL) do
		collRows[i] = { type = "info", name = c[2], icon = c[3], noSave = true, desc = "Reading the Collection screen..." }
	end
	local indexRow = { type = "info", name = "Hunt Index (armor sets)", icon = "📖", noSave = true, desc = "Reading the Hunt Index..." }
	local function countColl(frameName)
		local menu = player.PlayerGui.ScreenGui.MenuFrame
		local cont = menu.CollectionFrame.Container_SF:FindFirstChild(frameName)
		cont = cont and cont:FindFirstChild("Container")
		if not cont then return nil end
		local owned, total, missing = 0, 0, {}
		for _, tile in ipairs(cont:GetChildren()) do
			if tile:IsA("Frame") then
				total = total + 1
				local hide = tile:FindFirstChild("Hide_Img")
				if hide and not hide.Visible then owned = owned + 1 end
			end
		end
		return owned, total
	end
	task.spawn(function()
		while alive do
			pcall(function()
				for i, c in ipairs(COLL) do
					local owned, total = countColl(c[1])
					local t = owned and ("%d / %d owned (%d%%)"):format(owned, total, total > 0 and math.floor(owned / total * 100) or 0)
						or "Open the game's MENU > Collection once so it loads."
					if collRows[i]._desc and collRows[i]._desc.Text ~= t then collRows[i]._desc.Text = t end
				end
			end)
			-- (its own check, so a problem here never stops the rows above)
			pcall(function()
				local sg = player.PlayerGui:FindFirstChild("ScreenGui")
				local idx = sg and sg:FindFirstChild("IndexFrame", true)
				local sf = idx and (idx:FindFirstChild("Container_SF") or idx)
				local t
				if not sf then
					t = "Open the game's MENU > Hunt Index once so it loads."
				else
					local parts, found = {}, 0
					for _, n in ipairs(ALL_ORDER) do
						local f = sf:FindFirstChild(n) or sf:FindFirstChild(n, true)
						local h = f and f:FindFirstChild("Header_Txt", true)
						local txt = h and (h:IsA("TextLabel") or h:IsA("TextButton")) and h.Text or ""
						local a, b = txt:match("%((%d+)%s*/%s*(%d+)%)")
						if f then found = found + 1 end
						parts[#parts + 1] = n .. " " .. (a and (a .. "/" .. b) or (txt == "Unknown" and "locked" or "?"))
					end
					t = (found == 0) and "Open the game's MENU > Hunt Index once so it loads." or table.concat(parts, "  ·  ")
				end
				if indexRow._desc and indexRow._desc.Text ~= t then indexRow._desc.Text = t end
			end)
			task.wait(5)
		end
	end)

	-------------------------------------------------- AUTO CLAIM COLLECTION + HUNT INDEX (Collectibles page)
	--   Collection item : RemoteEvent:FireServer({ "Claim_Collection_Reward", "<itemID>" })  e.g. "Body2"
	--   Hunt Index set  : RemoteEvent:FireServer({ "Claim_SetItem_Reward", <set number> })    e.g. 2 = Gangster
	-- A Collection tile can be claimed when its ClaimBtn shows. The tiles are only numbered, so the item ID is found by the
	-- tile's name in the game's ReplicatedStorage.Modules.ItemConfig (Items[itemID].Name).
	-- A Hunt Index set can be claimed when it is complete (5/5), its Claim button shows and it isn't "Activated" yet.
	local SET_ID = { Bully = 1, Gangster = 2, Crusher = 3, Scarface = 4, ["The Bolt"] = 5, Primal = 6, Rogue = 7, Slayer = 8, Champion = 9, Overlord = 10 }
	local collClaimOn = true
	local collTried = {}
	-- the game's own unlock data: { ItemIndex = { Head6 = true ... }, SetItemLog = { ["6"] = true ... } } (nil if it can't be read)
	function SPTS.unlocks()
		local d
		pcall(function()
			local g = getrenv and getrenv()._G
			d = g and g.ClientPlrData
		end)
		if not d then pcall(function() d = _G.ClientPlrData end) end
		local ul = type(d) == "table" and d.UnlocksLog
		if type(ul) == "table" then return ul end
		return SPTS.lastUnlocks   -- (from the game's last claim answer)
	end
	local SET_SLOTS = { "Head", "Body", "Shoulder", "Hand", "Leg" }   -- Hunt Index set n = Head<n>, Body<n>, Shoulder<n>, Hand<n>, Leg<n>
	local nameToId = nil
	local function itemIds()
		if nameToId then return nameToId end
		local map = {}
		pcall(function()
			local mod = game:GetService("ReplicatedStorage"):FindFirstChild("ItemConfig", true)
			local cfg = mod and require(mod)
			for id, it in pairs((cfg and cfg.Items) or {}) do
				if type(it) == "table" and type(it.Name) == "string" then
					map[(it.Name:gsub("^%s+", ""):gsub("%s+$", "")):lower()] = id
				end
			end
		end)
		if next(map) then nameToId = map end
		return map
	end
	local function claimCollections()
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:FindFirstChild("RemoteEvent")
		local sg = player.PlayerGui:FindFirstChild("ScreenGui")
		if not (remote and sg) then return end
		-- Collection tiles
		local coll = sg:FindFirstChild("CollectionFrame", true)
		local sf = coll and coll:FindFirstChild("Container_SF")
		if sf then
			local ids = itemIds()
			for _, catF in ipairs(sf:GetChildren()) do
				local cont = catF:FindFirstChild("Container")
				for _, tile in ipairs(cont and cont:GetChildren() or {}) do
					local btn = tile:FindFirstChild("ClaimBtn")
					local nameL = tile:FindFirstChild("Name_Txt")
					if btn and btn:IsA("GuiObject") and btn.Visible and nameL then
						local nm = (nameL.Text:gsub("^%s+", ""):gsub("%s+$", ""))
						local id = ids[nm:lower()]
						if id and os.clock() - (collTried[id] or -999) > 30 then
							local firstTry = collTried[id] == nil
							collTried[id] = os.clock()
							pcall(function() remote:FireServer({ "Claim_Collection_Reward", id }) end)
							if firstTry then SPTS.log("quest", "Claimed collection reward: " .. nm) end   -- (retries every 30 s stay quiet)
							task.wait(0.4)
						end
					end
				end
			end
		end
		-- Hunt Index sets: from the game's data when it can be read (5/5 items + not claimed yet), else from the screen
		local ul = SPTS.unlocks()
		if ul and type(ul.ItemIndex) == "table" then
			local done = type(ul.SetItemLog) == "table" and ul.SetItemLog or {}
			for name, setId in pairs(SET_ID) do
				if not (done[tostring(setId)] or done[setId]) then
					local complete = true
					for _, slot in ipairs(SET_SLOTS) do
						if ul.ItemIndex[slot .. setId] ~= true then complete = false break end
					end
					if complete and os.clock() - (collTried["set" .. setId] or -999) > 30 then
						local firstTry = collTried["set" .. setId] == nil
						collTried["set" .. setId] = os.clock()
						pcall(function() remote:FireServer({ "Claim_SetItem_Reward", setId }) end)
						if firstTry then SPTS.log("quest", "Claimed Hunt Index set reward: " .. name) end
						task.wait(0.4)
					end
				end
			end
			return
		end
		local idx = sg:FindFirstChild("IndexFrame", true)
		local isf = idx and (idx:FindFirstChild("Container_SF") or idx)
		if isf then
			for name, setId in pairs(SET_ID) do
				local f = isf:FindFirstChild(name)
				local header = f and f:FindFirstChild("Header_Txt", true)
				local rewardF = f and f:FindFirstChild("Reward_Frame", true)
				local btn = rewardF and rewardF:FindFirstChild("ClaimBtn")
				local rewardT = rewardF and rewardF:FindFirstChild("Reward_Txt")
				local a, b = header and header.Text:match("%((%d+)%s*/%s*(%d+)%)")
				local complete = a and tonumber(a) >= tonumber(b)
				local activated = rewardT and rewardT.Text:lower():find("activated", 1, true)
				if complete and not activated and btn and btn.Visible and os.clock() - (collTried["set" .. setId] or -999) > 30 then
					local firstTry = collTried["set" .. setId] == nil
					collTried["set" .. setId] = os.clock()
					pcall(function() remote:FireServer({ "Claim_SetItem_Reward", setId }) end)
					if firstTry then SPTS.log("quest", "Claimed Hunt Index set reward: " .. name) end   -- (retries stay quiet)
					task.wait(0.4)
				end
			end
		end
	end
	collClaimRow = {
		-- TOGGLE "Auto Claim Collection": claims Collection + Hunt Index rewards as soon as they can be claimed
		type = "toggle", name = "Auto Claim Collection", icon = "🎁", default = true,
		desc = "Claims every Collection reward and completed Hunt Index set as soon as it can be claimed (checked every 5 s).",
		callback = function(v) collClaimOn = v == true end,
	}
	task.spawn(function()
		while alive do
			if collClaimOn then pcall(claimCollections) end
			task.wait(5)
		end
	end)

	end   -- (collectibles)
	SPTS.ui = SPTS.ui or {}
	SPTS.ui.bully = entry
	-- lets Auto Quest point Auto Kill at a target ("Bully" for Defeat City Bully)
	SPTS.ui.setHuntTarget = function(name)
		local t = TARGET_BY[name]
		if not t or (t == target and mode == "single") then return end
		mode, target = "single", t
		if targetRow._refresh then targetRow._refresh(name) end
		showPrio(false, true)
	end
	TAB_SCRIPTS.Hunt = { pages = {
		{ name = "Kill", entries = { targetRow, prioRows[1], prioRows[2], prioRows[3], prioRows[4], prioRows[5], entry, pullRow, respawnRow, killInfo, allInfo } },
	} }
	-- Trade + Collectibles live in the Shop tab now (built below)
	SPTS._shopTrade = { packRow, amountRow, packToggle, hideRow, tradeInfo }
	SPTS._shopColl = { collClaimRow }   -- (the old text rows are replaced by the picture cards in the Shop tab)
end
-- SHOP tab: Exclusive (the game's gem shop, paid with Shards), Trade (Auto Open Packs) and Collectibles (moved here from Hunt).
--   Shop items : ReplicatedStorage.Modules.ItemConfig.Items with ShopExclusive = true (price = ShardPrice), order from ItemShopConfig
--   Open shop  : RemoteEvent:FireServer({ "ShopRequest", "Full" })  -> answer "Shop_Handler", { Owned = { id = true }, Shards = n }
--   Buy        : RemoteEvent:FireServer({ "ShopRequest", "BuyShard", { ItemID = "<item id>" } })
--   Collection / Hunt Index pictures come from the same ItemConfig; what you own from the game's UnlocksLog (SPTS.unlocks).
do
	local RS = game:GetService("ReplicatedStorage")
	local RARITY = {
		Common = Color3.fromRGB(151, 151, 151), Uncommon = Color3.fromRGB(0, 255, 0), Rare = Color3.fromRGB(25, 144, 255),
		Epic = Color3.fromRGB(196, 2, 255), Legendary = Color3.fromRGB(254, 132, 36), Mythic = Color3.fromRGB(254, 44, 102),
		Cosmic = Color3.fromRGB(195, 140, 255), Secret = Color3.fromRGB(150, 150, 150), Eternal = Color3.fromRGB(255, 30, 240),
		Divine = Color3.fromRGB(251, 255, 0), Titan = Color3.fromRGB(255, 64, 64),
	}
	local STAT_SHORT = { MaxHealth = "HP", BodyToughness = "BT", FistStrength = "FS", PsychicPower = "PP",
		JumpForce = "JF", MovementSpeed = "MS", Damage = "DMG" }
	local GREEN, RED, GREY = Color3.fromRGB(73, 211, 31), Color3.fromRGB(255, 90, 90), Color3.fromRGB(150, 150, 150)
	local PILL, PILL_ON, CARD_BG = Color3.fromRGB(28, 28, 28), Color3.fromRGB(53, 53, 53), Color3.fromRGB(20, 20, 24)
	local TYPE_LABEL = { Wing = "Wing", Armor = "Armor", Aura = "Presence" }
	local LABEL_TYPE = { Wing = "Wing", Armor = "Armor", Presence = "Aura" }

	local itemCfg, shopCfg
	local function cfgs()
		if not itemCfg then pcall(function() itemCfg = require(RS:FindFirstChild("ItemConfig", true)) end) end
		if not shopCfg then pcall(function() shopCfg = require(RS:FindFirstChild("ItemShopConfig", true)) end) end
		return itemCfg, shopCfg
	end
	local function items() local ic = cfgs() return (type(ic) == "table" and type(ic.Items) == "table") and ic.Items or {} end
	-- { MaxHealth = 30 } -> "+30% HP"   (the game shows its stats as %)
	local function statText(t)
		local keys, parts = {}, {}
		for k in pairs(t or {}) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do parts[#parts + 1] = ("+%s%% %s"):format(tostring(t[k]), STAT_SHORT[k] or k) end
		return table.concat(parts, "  ")
	end
	local function statTotal(t) local n = 0 for _, v in pairs(t or {}) do n = n + (tonumber(v) or 0) end return n end

	-- text box helper (x, y = top-left)
	local function txt(parent, text, x, y, w, h, size, color, font, alignX)
		return new("TextLabel", {
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundTransparency = 1,
			Text = text, TextColor3 = color or C.text, TextSize = size, Font = font or Enum.Font.Gotham, RichText = false,
			TextWrapped = true, TextXAlignment = alignX or Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
		}, parent)
	end
	local squish   -- (buttons squish when pressed - see ANIMATIONS below)
	-- a game picture followed by text (x, y = top-left of the box; align = where the pair sits in the box). Returns the text label.
	local function picText(parent, pic, text, x, y, w, h, size, color, font, align)
		local box = new("Frame", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundTransparency = 1 }, parent)
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = align or Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, box)
		new("ImageLabel", { LayoutOrder = 1, Size = UDim2.fromOffset(size + 6, size + 6), BackgroundTransparency = 1, Image = pic,
			ScaleType = Enum.ScaleType.Fit }, box)
		return new("TextLabel", { LayoutOrder = 2, Size = UDim2.fromOffset(0, h), AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1, Text = text, TextColor3 = color or C.text, TextSize = size, Font = font or Enum.Font.Gotham, RichText = false }, box)
	end
	-- a row of filter buttons; onPick(name) when one is clicked
	local function pills(parent, names, x, y, default, onPick)
		local btns, cur = {}, default
		local function look(pick)
			for n, v in pairs(btns) do
				local on = n == pick
				v.b.BackgroundColor3 = on and PILL_ON or PILL
				v.b.TextColor3 = on and Color3.new(1, 1, 1) or C.sub
				v.s.Color = on and Color3.fromRGB(205, 205, 205) or C.stroke
			end
		end
		for i, n in ipairs(names) do
			local b = new("TextButton", {
				Position = UDim2.fromOffset(x + (i - 1) * 118, y), Size = UDim2.fromOffset(110, 34), BackgroundColor3 = PILL,
				AutoButtonColor = false, Text = n, TextColor3 = C.sub, TextSize = 15, Font = Enum.Font.GothamMedium,
			}, parent)
			corner(b, UDim.new(0, 12))
			btns[n] = { b = b, s = stroke(b, C.stroke, 1) }
			squish(b)
			b.MouseButton1Click:Connect(function()
				local from = table.find(names, cur) or 1
				if n == cur then return end
				cur = n
				look(n)
				onPick(n, (i > from) and 1 or -1)   -- (1 = the new one is to the right: slides in from the right)
			end)
		end
		look(default)
	end
	-- a grid for cards; returns the frame
	local function grid(parent, y, cw, ch, gap)
		local g = new("Frame", { Position = UDim2.fromOffset(16, y), Size = UDim2.fromOffset(1034, 10), BackgroundTransparency = 1 }, parent)
		new("UIGridLayout", { CellSize = UDim2.fromOffset(cw, ch), CellPadding = UDim2.fromOffset(gap, gap),
			SortOrder = Enum.SortOrder.LayoutOrder }, g)
		return g
	end
	local function clearGrid(g)
		for _, c in ipairs(g:GetChildren()) do if not c:IsA("UIGridLayout") then c:Destroy() end end
	end
	-- the row grows to fit its cards
	local function fit(row, top, count, perRow, ch, gap)
		local rows = math.max(math.ceil(count / perRow), 1)
		row.Size = UDim2.fromOffset(1066, top + rows * (ch + gap) + 12)
	end
	local function cardFrame(g, order, rarity)
		local f = new("Frame", { LayoutOrder = order, BackgroundColor3 = CARD_BG, BackgroundTransparency = 0.15, BorderSizePixel = 0 }, g)
		corner(f, UDim.new(0, 14))
		stroke(f, RARITY[rarity] or C.stroke, 2)
		return f
	end

	-------------------------------------------------- ANIMATIONS (cards feel alive)
	--   * cards pop in one after another when a page / filter is shown
	--   * mouse over a card: it grows a little, its border gets thicker and the picture floats up
	--   * Legendary and better: a light shine runs around the border all the time
	--   * buttons squish when pressed, the Shards number counts up / down
	local function tw(o, props, t, style, dir)
		TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
	end
	local SHINE = { Legendary = true, Mythic = true, Cosmic = true, Secret = true, Eternal = true, Divine = true, Titan = true }
	local shines = {}   -- UIGradient -> true (turned slowly by one loop)
	task.spawn(function()
		local rot = 0
		while alive do
			rot = (rot + 3) % 360
			for gr in pairs(shines) do
				if gr.Parent then gr.Rotation = rot else shines[gr] = nil end
			end
			task.wait(1 / 30)
		end
	end)
	local function lively(f, img, order, rarity, noPop)
		local sc = new("UIScale", { Scale = noPop and 1 or 0.6 }, f)
		if not noPop then
			task.delay(math.min(order * 0.03, 0.6), function()
				if sc.Parent then tw(sc, { Scale = 1 }, 0.4, Enum.EasingStyle.Back) end
			end)
		end
		local st = f:FindFirstChildOfClass("UIStroke")
		if st and SHINE[rarity] then
			local base = RARITY[rarity] or Color3.new(1, 1, 1)
			local gr = new("UIGradient", { Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, base), ColorSequenceKeypoint.new(0.45, base),
				ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(0.55, base), ColorSequenceKeypoint.new(1, base) }) }, st)
			shines[gr] = true
		end
		local imgPos = img and img.Position
		f.MouseEnter:Connect(function()
			tw(sc, { Scale = 1.05 }, 0.15)
			if st then tw(st, { Thickness = 3.5 }, 0.15) end
			if img then tw(img, { Position = imgPos - UDim2.fromOffset(0, 6) }, 0.25, Enum.EasingStyle.Sine) end
		end)
		f.MouseLeave:Connect(function()
			tw(sc, { Scale = 1 }, 0.2)
			if st then tw(st, { Thickness = 2 }, 0.2) end
			if img then tw(img, { Position = imgPos }, 0.3, Enum.EasingStyle.Sine) end
		end)
	end
	-- SLIDE (switching All / Wing / Armor / Presence): the cards slide out to one side, the new ones slide in from the other
	local function slideSwap(row, g, dir, rebuild)
		row.ClipsDescendants = true
		local y = g.Position.Y.Offset
		g:SetAttribute("slide", (g:GetAttribute("slide") or 0) + 1)
		local my = g:GetAttribute("slide")
		TweenService:Create(g, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = UDim2.fromOffset(16 - dir * 1100, y) }):Play()
		task.delay(0.18, function()
			if g:GetAttribute("slide") ~= my or not g.Parent then return end
			rebuild()
			g.Position = UDim2.fromOffset(16 + dir * 1100, y)
			TweenService:Create(g, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
				{ Position = UDim2.fromOffset(16, y) }):Play()
		end)
	end
	squish = function(btn)
		local sc = new("UIScale", {}, btn)
		btn.MouseButton1Down:Connect(function() tw(sc, { Scale = 0.9 }, 0.08) end)
		btn.MouseButton1Up:Connect(function() tw(sc, { Scale = 1 }, 0.25, Enum.EasingStyle.Back) end)
		btn.MouseLeave:Connect(function() tw(sc, { Scale = 1 }, 0.2) end)
	end

	-------------------------------------------------- shop state (live from the game)
	local shards, owned = nil, {}
	local onChange = {}
	local function changed() for _, f in ipairs(onChange) do pcall(f) end end
	local function remote() return RS:FindFirstChild("RemoteEvent") end
	local function askShop() local r = remote() if r then pcall(function() r:FireServer({ "ShopRequest", "Full" }) end) end end
	task.spawn(function()
		local rem = RS:WaitForChild("RemoteEvent", 30)
		if not rem then return end
		connect(rem.OnClientEvent, function(d)
			if type(d) ~= "table" then return end
			if d[1] == "Shop_Handler" and type(d[2]) == "table" then
				if type(d[2].Owned) == "table" then owned = d[2].Owned end
				if tonumber(d[2].Shards) then shards = tonumber(d[2].Shards) end
				if type(d[3]) == "string" and d[3] ~= "" then SPTS.log("buy", d[3]) end   -- ("You bought Undead Lanterns! ...")
				changed()
			elseif d[1] == "Inv_Handler" and d[2] == "ItemUpdated" and type(d[3]) == "table" and d[3].itemID == "Shard" then
				shards = tonumber(d[3].amount) or shards
				changed()
			elseif (d[1] == "SetCompletion_Claimed_Handler" or d[1] == "Collection_Claimed_Handler") and type(d[2]) == "table"
				and type(d[2].UnlocksLog) == "table" then
				SPTS.lastUnlocks = d[2].UnlocksLog
				changed()
			end
		end)
		task.wait(2)
		askShop()   -- (what you own + your Shards)
	end)

	-------------------------------------------------- EXCLUSIVE page: the shop
	local function shopList()
		local _, sc = cfgs()
		local rank = { Wing = 1, Armor = 2, Aura = 3 }
		if type(sc) == "table" and type(sc.TypeOrder) == "table" then
			for i, t in ipairs(sc.TypeOrder) do rank[t] = i end
		end
		local out = {}
		for id, it in pairs(items()) do
			if type(it) == "table" and it.ShopExclusive and tonumber(it.ShardPrice) then out[#out + 1] = { id = id, it = it } end
		end
		table.sort(out, function(a, b)
			local ra, rb = rank[a.it.Type] or 9, rank[b.it.Type] or 9
			if ra ~= rb then return ra < rb end
			if (a.it.ShopOrder or 0) ~= (b.it.ShopOrder or 0) then return (a.it.ShopOrder or 0) < (b.it.ShopOrder or 0) end
			return tostring(a.id) < tostring(b.id)
		end)
		return out
	end
	-------------------------------------------------- AUTO BUY (Exclusive page)
	-- Click a shop card -> it pops up big with [Auto buy when enough] and [Priority]. Items with Auto buy ON are bought in
	-- priority order (#1 first): the hub saves up for #1 before buying #2, and never goes under Keep Shards.
	-- Saved in WORST - SPTS/shop_autobuy.json:  { [itemID] = { on = true / false, prio = n } }
	local autoBuy = {}
	pcall(function()
		local raw = Store.read("shop_autobuy.json")
		local d = raw and HttpService:JSONDecode(raw)
		if type(d) == "table" then autoBuy = d end
	end)
	local function saveAB() pcall(Store.write, "shop_autobuy.json", HttpService:JSONEncode(autoBuy)) end
	local keepShards = 0
	local abChanged = {}   -- functions to call when an Auto buy / priority changes (card badges)
	local function abRefresh() for _, f in ipairs(abChanged) do pcall(f) end end
	-- every item gets a priority number the first time it is opened (the next free one)
	local function abOf(id)
		local a = autoBuy[id]
		if not a then
			local top = 0
			for _, v in pairs(autoBuy) do top = math.max(top, tonumber(v.prio) or 0) end
			a = { on = false, prio = top + 1 }
			autoBuy[id] = a
		end
		return a
	end
	-- sets a priority; the item that had that number takes the old number (they swap)
	local function setPrio(id, n)
		local a = abOf(id)
		local count = 0
		for _ in pairs(autoBuy) do count = count + 1 end
		n = math.clamp(n, 1, math.max(count, 1))
		if n == a.prio then return end
		for oid, v in pairs(autoBuy) do
			if oid ~= id and v.prio == n then v.prio = a.prio end
		end
		a.prio = n
		saveAB()
		abRefresh()
	end
	task.spawn(function()
		while alive do
			task.wait(3)
			pcall(function()
				if not shards then return end
				local byId = {}
				for _, e in ipairs(shopList()) do byId[e.id] = e end
				local want = {}
				for id, a in pairs(autoBuy) do
					if a.on and byId[id] and not owned[id] then want[#want + 1] = { id = id, prio = tonumber(a.prio) or 999, e = byId[id] } end
				end
				if #want == 0 then return end
				table.sort(want, function(x, y) return x.prio < y.prio end)
				local top = want[1]   -- (only #1: the hub saves up for it before anything below)
				local price = tonumber(top.e.it.ShardPrice) or math.huge
				if shards - price < keepShards then return end
				local r = remote()
				if not r then return end
				pcall(function() r:FireServer({ "ShopRequest", "BuyShard", { ItemID = top.id } }) end)
				SPTS.log("buy", ("Auto Buy: %s for %s Shards (priority #%d)"):format(tostring(top.e.it.DisplayName or top.e.it.Name or top.id),
					SPTS.fmt(price), top.prio))
				task.wait(1.5)
				askShop()
				task.wait(3)
			end)
		end
	end)
	local keepEntry = {
		-- INPUT "Keep Shards": Auto Buy never spends below this
		type = "input", name = "Keep Shards", icon = GAME_ICONS.shard, placeholder = "e.g. 50K or 1.5M", default = "0",
		desc = "Auto Buy never spends your Shards below this. Click a shop item to turn on its Auto buy.",
		callback = function(text)
			local n = SPTS.parse(text)
			if n then keepShards = math.max(n, 0) end
		end,
	}

	-- the big pop-up for one shop item
	local function toggleSwitch(parent, x, y, on, onChange)
		local track = new("TextButton", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(64, 32), AutoButtonColor = false,
			Text = "", BackgroundColor3 = on and Color3.fromRGB(40, 150, 90) or Color3.fromRGB(60, 60, 60) }, parent)
		corner(track, UDim.new(1, 0))
		local knob = new("Frame", { Position = UDim2.fromOffset(on and 35 or 3, 3), Size = UDim2.fromOffset(26, 26),
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, track)
		corner(knob, UDim.new(1, 0))
		track.MouseButton1Click:Connect(function()
			on = not on
			tw(track, { BackgroundColor3 = on and Color3.fromRGB(40, 150, 90) or Color3.fromRGB(60, 60, 60) }, 0.15)
			tw(knob, { Position = UDim2.fromOffset(on and 35 or 3, 3) }, 0.2, Enum.EasingStyle.Back)
			onChange(on)
		end)
	end
	local openPopup
	openPopup = function(e, wear)
		local page = pages["Shop"]
		if not page or page:FindFirstChild("WORST_ItemPopup") then return end
		local it, id = e.it, e.id
		local a = abOf(id)
		saveAB()
		local dim = new("TextButton", { Name = "WORST_ItemPopup", Position = UDim2.fromOffset(295, 77), Size = UDim2.fromOffset(1122, 774),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 40 }, page)
		corner(dim, UDim.new(0, 22))
		tw(dim, { BackgroundTransparency = 0.45 }, 0.25)
		local panel = new("TextButton", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(700, 430),
			BackgroundColor3 = CARD_BG, Text = "", AutoButtonColor = false, ZIndex = 41 }, dim)
		corner(panel, UDim.new(0, 22))
		local st = stroke(panel, RARITY[it.Rarity] or C.stroke, 3)
		if SHINE[it.Rarity] then
			local base = RARITY[it.Rarity]
			local gr = new("UIGradient", { Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, base), ColorSequenceKeypoint.new(0.45, base), ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(0.55, base), ColorSequenceKeypoint.new(1, base) }) }, st)
			shines[gr] = true
		end
		local sc = new("UIScale", { Scale = 0.3 }, panel)
		tw(sc, { Scale = 1 }, 0.35, Enum.EasingStyle.Back)
		local function close()
			tw(sc, { Scale = 0.3 }, 0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In)
			tw(dim, { BackgroundTransparency = 1 }, 0.2)
			task.delay(0.2, function() dim:Destroy() end)
		end
		dim.MouseButton1Click:Connect(close)   -- (clicking outside closes it; clicks on the panel stay on the panel)
		-- left: big picture (floats slowly)
		local pic = new("ImageLabel", { Position = UDim2.fromOffset(30, 70), Size = UDim2.fromOffset(240, 240), BackgroundTransparency = 1,
			Image = tostring(it.Image or ""), ScaleType = Enum.ScaleType.Fit, ZIndex = 42 }, panel)
		task.spawn(function()
			local up = true
			while pic.Parent do
				tw(pic, { Position = UDim2.fromOffset(30, up and 60 or 72) }, 1.6, Enum.EasingStyle.Sine)
				up = not up
				task.wait(1.6)
			end
		end)
		-- right: details
		local X, W = 300, 370
		local name = it.DisplayName or it.Name or tostring(id)
		txt(panel, name, X, 30, W, 34, 26, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Left).ZIndex = 42
		txt(panel, tostring(it.Rarity or "?") .. " · " .. (TYPE_LABEL[it.Type] or tostring(it.Type)) .. (it.Category and it.Category ~= it.Type and (" · " .. it.Category) or ""),
			X, 66, W, 20, 15, RARITY[it.Rarity] or C.sub, Enum.Font.GothamMedium, Enum.TextXAlignment.Left).ZIndex = 42
		txt(panel, statText(it.Stat), X, 92, W, 28, 20, GREEN, Enum.Font.GothamBold, Enum.TextXAlignment.Left).ZIndex = 42
		txt(panel, "Collection: " .. statText(it.CollectionBonus), X, 122, W, 18, 13, C.sub, nil, Enum.TextXAlignment.Left).ZIndex = 42
		txt(panel, tostring(wear or ""), X, 142, W, 18, 13, GREY, nil, Enum.TextXAlignment.Left).ZIndex = 42
		picText(panel, GAME_ICONS.shard, SPTS.fmt(tonumber(it.ShardPrice) or 0) .. " Shards" .. (owned[id] and "   ·   Owned ✓" or ""),
			X, 166, W, 26, 18, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.HorizontalAlignment.Left)
		-- Auto buy when enough
		txt(panel, "Auto buy when enough", X, 224, 260, 32, 17, Color3.new(1, 1, 1), Enum.Font.GothamMedium, Enum.TextXAlignment.Left).ZIndex = 42
		toggleSwitch(panel, X + 300, 224, a.on == true, function(on) a.on = on saveAB() abRefresh() end)
		-- Priority  [-]  #n  [+]
		txt(panel, "Priority", X, 280, 160, 32, 17, Color3.new(1, 1, 1), Enum.Font.GothamMedium, Enum.TextXAlignment.Left).ZIndex = 42
		local num = txt(panel, "#" .. tostring(a.prio), X + 236, 280, 60, 32, 20, Color3.fromRGB(255, 210, 90), Enum.Font.GothamBold)
		num.ZIndex = 42
		local function stepBtn(text, bx, d)
			local b = new("TextButton", { Position = UDim2.fromOffset(bx, 280), Size = UDim2.fromOffset(40, 32), BackgroundColor3 = PILL,
				Text = text, TextColor3 = Color3.new(1, 1, 1), TextSize = 20, Font = Enum.Font.GothamBold, ZIndex = 42 }, panel)
			corner(b, UDim.new(0, 10))
			stroke(b, C.stroke, 1)
			squish(b)
			b.MouseButton1Click:Connect(function()
				setPrio(id, a.prio + d)
				num.Text = "#" .. tostring(a.prio)
			end)
		end
		stepBtn("-", X + 190, -1)
		stepBtn("+", X + 300, 1)
		txt(panel, "#1 is bought first. Picking a number another item has swaps the two.", X, 318, W, 34, 12, GREY, nil, Enum.TextXAlignment.Left).ZIndex = 42
		-- close
		local x = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 16), Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = Color3.fromRGB(200, 60, 60), Text = "X", TextColor3 = Color3.new(1, 1, 1), TextSize = 18,
			Font = Enum.Font.GothamBold, ZIndex = 43 }, panel)
		corner(x, UDim.new(0, 10))
		squish(x)
		x.MouseButton1Click:Connect(close)
		txt(panel, "Click outside to close", 0, 392, 700, 24, 12, GREY).ZIndex = 42
	end

	local shopEntry = {
		type = "gallery", name = "Exclusive Shop", noSave = true, height = 420,
		build = function(row)
			local _, sc = cfgs()
			local wear = (type(sc) == "table" and type(sc.WearRequirement) == "table") and sc.WearRequirement or {}
			local shardLbl = picText(row, GAME_ICONS.shard, "Shards: reading...", 22, 14, 420, 34, 22, Color3.fromRGB(120, 200, 255), Enum.Font.GothamBold, Enum.HorizontalAlignment.Left)
			local CW, CH, GAP, TOP = 196, 296, 13, 64
			local g = grid(row, TOP, CW, CH, GAP)
			local cards, filter = {}, "All"
			-- the Shards number counts to its new value
			local shownShards = Instance.new("NumberValue")
			shownShards.Changed:Connect(function(v) if shards then shardLbl.Text = "Shards: " .. SPTS.fmt(math.floor(v + 0.5)) end end)
			local function refreshCards()
				if not shards then
					shardLbl.Text = "Shards: reading..."
				elseif shownShards.Value == 0 then
					shownShards.Value = shards
				elseif math.floor(shownShards.Value + 0.5) ~= shards then
					tw(shownShards, { Value = shards }, 0.8)
				end
				for _, c in ipairs(cards) do
					local have, price = owned[c.id] == true, c.price
					local poor = shards and shards < price
					c.price_.TextColor3 = poor and RED or Color3.new(1, 1, 1)
					c.btn.Text = have and "Owned ✓" or (poor and ("Need " .. SPTS.fmt(price - shards) .. " more") or "Buy")
					c.btn.BackgroundColor3 = have and Color3.fromRGB(40, 40, 40) or (poor and Color3.fromRGB(60, 30, 30) or Color3.fromRGB(40, 150, 90))
					c.btn.AutoButtonColor = not have and not poor
					local a = autoBuy[c.id]
					c.ab.Text = (a and a.on and not have) and ("⚡ AUTO #" .. tostring(a.prio)) or ""
				end
			end
			local function render(noPop)
				clearGrid(g)
				cards = {}
				local list = shopList()
				local n = 0
				for _, e in ipairs(list) do
					local it = e.it
					if filter == "All" or LABEL_TYPE[filter] == it.Type then
						n = n + 1
						local f = cardFrame(g, n, it.Rarity)
						-- click the card (not the Buy button) -> the big pop-up with Auto buy + Priority
						local click = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 1 }, f)
						click.MouseButton1Click:Connect(function() openPopup(e, wear[it.Type]) end)
						local abBadge = txt(f, "", 10, 8, 90, 18, 12, Color3.fromRGB(255, 210, 90), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
						local pic = new("ImageLabel", { Position = UDim2.fromOffset((CW - 110) / 2, 8), Size = UDim2.fromOffset(110, 110),
							BackgroundTransparency = 1, Image = tostring(it.Image or ""), ScaleType = Enum.ScaleType.Fit }, f)
						lively(f, pic, n, it.Rarity, noPop)
						local name = it.DisplayName or it.Name or tostring(e.id)
						txt(f, name, 6, 120, CW - 12, 22, 15, Color3.new(1, 1, 1), Enum.Font.GothamBold)
						txt(f, tostring(it.Rarity or "?") .. " · " .. (TYPE_LABEL[it.Type] or tostring(it.Type)) .. (it.Category and it.Category ~= it.Type and (" · " .. it.Category) or ""),
							6, 142, CW - 12, 18, 12, RARITY[it.Rarity] or C.sub, Enum.Font.GothamMedium)
						txt(f, statText(it.Stat), 6, 160, CW - 12, 34, 14, GREEN, Enum.Font.GothamBold)
						txt(f, "Collection: " .. statText(it.CollectionBonus), 6, 194, CW - 12, 18, 11, C.sub)
						txt(f, tostring(wear[it.Type] or ""), 6, 212, CW - 12, 16, 11, GREY)
						local price = tonumber(it.ShardPrice) or 0
						local priceL = picText(f, GAME_ICONS.shard, SPTS.fmt(price), 6, 228, CW - 12, 22, 16, Color3.new(1, 1, 1), Enum.Font.GothamBold)
						local btn = new("TextButton", { Position = UDim2.fromOffset(12, 254), Size = UDim2.fromOffset(CW - 24, 32),
							BackgroundColor3 = Color3.fromRGB(40, 150, 90), Text = "Buy", TextColor3 = Color3.new(1, 1, 1),
							TextSize = 15, Font = Enum.Font.GothamBold, AutoButtonColor = true, ZIndex = 2 }, f)
						corner(btn, UDim.new(0, 10))
						squish(btn)
						local id = e.id
						btn.MouseButton1Click:Connect(function()
							if owned[id] then return end
							if shards and shards < price then return end
							Config.confirm(("Buy %s?"):format(name),
								("Costs %s Shards (you have %s)."):format(SPTS.fmt(price), shards and SPTS.fmt(shards) or "?"),
								function()
									local r = remote()
									if r then pcall(function() r:FireServer({ "ShopRequest", "BuyShard", { ItemID = id } }) end) end
									task.delay(1.5, askShop)
								end)
						end)
						cards[#cards + 1] = { id = id, price = price, price_ = priceL, btn = btn, ab = abBadge }
					end
				end
				if n == 0 then
					local empty = new("Frame", { LayoutOrder = 1, BackgroundTransparency = 1 }, g)
					txt(empty, (#list == 0) and "Can't read the shop yet." or ("No " .. filter .. " items in the shop right now."), 0, 0, CW, CH, 15, C.sub)
				end
				fit(row, TOP, math.max(n, 1), 5, CH, GAP)
				refreshCards()
			end
			pills(row, { "All", "Wing", "Armor", "Presence" }, 1066 - 22 - 4 * 118 + 8, 14, "All", function(n, dir)
				filter = n
				slideSwap(row, g, dir, function() render(true) end)
			end)
			onChange[#onChange + 1] = refreshCards
			abChanged[#abChanged + 1] = refreshCards
			render()
			askShop()
		end,
	}

	-------------------------------------------------- COLLECTIBLES: Hunt Index sets + Collection, with pictures
	local SLOTS = { "Head", "Body", "Shoulder", "Hand", "Leg" }
	local SET_NAMES = { "Bully", "Gangster", "Crusher", "Scarface", "The Bolt", "Primal", "Rogue", "Slayer", "Champion", "Overlord" }
	local indexEntry = {
		type = "gallery", name = "Hunt Index Sets", noSave = true, height = 300,
		build = function(row)
			local head = picText(row, GAME_ICONS.sword, "Hunt Index", 22, 14, 700, 34, 20, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.HorizontalAlignment.Left)
			local CW, CH, GAP, TOP = 510, 150, 14, 60
			local g = grid(row, TOP, CW, CH, GAP)
			local cards = {}
			for n, setName in ipairs(SET_NAMES) do
				local f = cardFrame(g, n, nil)
				lively(f, nil, n, nil)
				local title = txt(f, setName, 14, 8, 300, 26, 18, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
				local status = txt(f, "", 230, 8, 266, 26, 15, C.sub, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
				local pics = {}
				for i, slot in ipairs(SLOTS) do
					local it = items()[slot .. n]
					local box = new("Frame", { Position = UDim2.fromOffset(14 + (i - 1) * 98, 42), Size = UDim2.fromOffset(90, 96),
						BackgroundColor3 = Color3.fromRGB(32, 32, 38), BorderSizePixel = 0 }, f)
					corner(box, UDim.new(0, 10))
					local img = new("ImageLabel", { Position = UDim2.fromOffset(13, 4), Size = UDim2.fromOffset(64, 64), BackgroundTransparency = 1,
						Image = it and tostring(it.Image or "") or "", ScaleType = Enum.ScaleType.Fit }, box)
					txt(box, it and (it.DisplayName or it.Name) or slot, 2, 68, 86, 26, 11, C.sub)
					pics[i] = { img = img, box = box, id = slot .. n }
				end
				cards[n] = { title = title, status = status, pics = pics, frame = f }
			end
			fit(row, TOP, #SET_NAMES, 2, CH, GAP)
			local function refresh()
				local ul = SPTS.unlocks and SPTS.unlocks()
				local idx = ul and ul.ItemIndex
				local done = ul and ul.SetItemLog or {}
				if type(idx) ~= "table" then
					head.Text = "Hunt Index  -  can't read it yet (open the game's MENU once)"
					return
				end
				local claimedN = 0
				for n, c in ipairs(cards) do
					local have = 0
					for _, p in ipairs(c.pics) do
						local got = idx[p.id] == true
						if got then have = have + 1 end
						p.img.ImageTransparency = got and 0 or 0.75
						p.box.BackgroundColor3 = got and Color3.fromRGB(40, 70, 45) or Color3.fromRGB(32, 32, 38)
					end
					local claimed = done[tostring(n)] or done[n]
					if claimed then claimedN = claimedN + 1 end
					c.status.Text = claimed and ("%d/5  ·  Claimed ✓"):format(have) or (have >= 5 and "5/5  ·  Ready to claim" or ("%d/5"):format(have))
					c.status.TextColor3 = claimed and GREEN or (have >= 5 and Color3.fromRGB(255, 200, 60) or C.sub)
				end
				head.Text = ("Hunt Index  -  %d / %d sets claimed"):format(claimedN, #cards)
			end
			onChange[#onChange + 1] = refresh
			refresh()
			task.spawn(function() while alive and row.Parent do task.wait(5) pcall(refresh) end end)
		end,
	}
	local collEntry = {
		type = "gallery", name = "Collection Items", noSave = true, height = 300,
		build = function(row)
			local head = txt(row, "🗂  Collection", 22, 14, 520, 34, 20, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
			local CW, CH, GAP, TOP = 120, 176, 10, 60
			local g = grid(row, TOP, CW, CH, GAP)
			local filter, cards = "Wing", {}
			local function refresh()
				local ul = SPTS.unlocks and SPTS.unlocks()
				local idx = ul and ul.ItemIndex
				local have = 0
				for _, c in ipairs(cards) do
					local got = type(idx) == "table" and idx[c.id] == true
					if got then have = have + 1 end
					c.img.ImageTransparency = got and 0 or 0.75
					c.tag.Text = (type(idx) ~= "table") and "?" or (got and "Owned ✓" or "Not owned")
					c.tag.TextColor3 = got and GREEN or GREY
				end
				head.Text = (type(idx) == "table") and ("🗂  Collection - %s: %d / %d owned"):format(filter, have, #cards)
					or "🗂  Collection - can't read what you own yet (open the game's MENU once)"
			end
			local function render(noPop)
				clearGrid(g)
				cards = {}
				local list = {}
				for id, it in pairs(items()) do
					if type(it) == "table" and it.Type == LABEL_TYPE[filter] and not it.NotCollectable then list[#list + 1] = { id = id, it = it } end
				end
				table.sort(list, function(a, b)
					local ta, tb = statTotal(a.it.Stat), statTotal(b.it.Stat)
					if ta ~= tb then return ta > tb end
					return tostring(a.it.Name) < tostring(b.it.Name)
				end)
				for i, e in ipairs(list) do
					local it = e.it
					local f = cardFrame(g, i, it.Rarity)
					local img = new("ImageLabel", { Position = UDim2.fromOffset((CW - 76) / 2, 6), Size = UDim2.fromOffset(76, 76),
						BackgroundTransparency = 1, Image = tostring(it.Image or ""), ScaleType = Enum.ScaleType.Fit }, f)
					lively(f, img, i, it.Rarity, noPop)
					txt(f, it.DisplayName or it.Name or tostring(e.id), 4, 84, CW - 8, 30, 12, Color3.new(1, 1, 1), Enum.Font.GothamBold)
					txt(f, tostring(it.Rarity or "?"), 4, 114, CW - 8, 14, 11, RARITY[it.Rarity] or C.sub, Enum.Font.GothamMedium)
					txt(f, statText(it.Stat), 4, 128, CW - 8, 26, 11, GREEN, Enum.Font.GothamBold)
					local tag = txt(f, "", 4, 154, CW - 8, 16, 11, GREY, Enum.Font.GothamMedium)
					cards[i] = { id = e.id, img = img, tag = tag }
				end
				fit(row, TOP, #list, 8, CH, GAP)
				refresh()
			end
			pills(row, { "Wing", "Armor", "Presence" }, 1066 - 22 - 3 * 118 + 8, 14, "Wing", function(n, dir)
				filter = n
				slideSwap(row, g, dir, function() render(true) end)
			end)
			onChange[#onChange + 1] = refresh
			render()
			task.spawn(function() while alive and row.Parent do task.wait(5) pcall(refresh) end end)
		end,
	}

	-------------------------------------------------- TRADE: what the picked pack can give (pictures + chances)
	-- From the game's ClientDataStorage_Module.Lootbox_INFO[pack] = { { itemName = "Wing9_1", chance = 6100 }, ... }
	-- (chance out of the pack's total = %). Picking a pack slides this card down; another pack: old pictures pop out, new pop in.
	local storage
	local function lootOf(packId)
		if not storage then pcall(function() storage = require(RS:FindFirstChild("ClientDataStorage_Module", true)) end) end
		local info = type(storage) == "table" and storage.Lootbox_INFO
		return type(info) == "table" and (info[tonumber(packId)] or info[tostring(packId)]) or nil
	end
	local packEntry = {
		type = "gallery", name = "Pack Contents", noSave = true, height = 0,
		build = function(row)
			row.Visible, row.ClipsDescendants = false, true
			local head = picText(row, GAME_ICONS.money, "", 22, 10, 1020, 30, 18, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.HorizontalAlignment.Left)
			local CW, CH, GAP, TOP = 160, 206, 12, 48
			local g = grid(row, TOP, CW, CH, GAP)
			local shown, busy = nil, 0
			local function show(packId)
				if packId == shown then return end
				shown = packId
				busy = busy + 1
				local my = busy
				local loot = lootOf(packId)
				local list = {}
				local total = 0
				for _, e in pairs(loot or {}) do
					if type(e) == "table" and e.itemName then list[#list + 1] = e total = total + (tonumber(e.chance) or 0) end
				end
				table.sort(list, function(a, b) return (tonumber(a.chance) or 0) > (tonumber(b.chance) or 0) end)
				local function fill()
					if my ~= busy then return end
					clearGrid(g)
					local name = "Pack " .. tostring(packId)
					head.Text = (#list == 0) and (name .. " - can't read what it gives") or (name .. " - what it can give")
					for i, e in ipairs(list) do
						local it = items()[e.itemName] or {}
						local f = cardFrame(g, i, it.Rarity)
						local img = new("ImageLabel", { Position = UDim2.fromOffset((CW - 80) / 2, 6), Size = UDim2.fromOffset(80, 80),
							BackgroundTransparency = 1, Image = tostring(it.Image or ""), ScaleType = Enum.ScaleType.Fit }, f)
						lively(f, img, i, it.Rarity)
						txt(f, it.DisplayName or it.Name or e.itemName, 4, 88, CW - 8, 30, 13, Color3.new(1, 1, 1), Enum.Font.GothamBold)
						txt(f, tostring(it.Rarity or "?"), 4, 118, CW - 8, 14, 11, RARITY[it.Rarity] or C.sub, Enum.Font.GothamMedium)
						txt(f, statText(it.Stat), 4, 132, CW - 8, 28, 12, GREEN, Enum.Font.GothamBold)
						local pct = total > 0 and (tonumber(e.chance) or 0) / total * 100 or 0
						txt(f, (pct >= 10 and "%.0f%%" or (pct >= 1 and "%.1f%%" or "%.2f%%")):format(pct), 4, 160, CW - 8, 22, 18,
							Color3.fromRGB(255, 210, 90), Enum.Font.GothamBold)
						txt(f, pct > 0 and ("1 in " .. math.max(math.floor(100 / pct + 0.5), 1)) or "", 4, 182, CW - 8, 16, 11, C.sub)
					end
					local perRow = 6
					local h = TOP + math.max(math.ceil(#list / perRow), 1) * (CH + GAP) + 8
					if not row.Visible then   -- first pick: slides down
						row.Size = UDim2.fromOffset(1066, 0)
						row.Visible = true
					end
					tw(row, { Size = UDim2.fromOffset(1066, h) }, 0.4, Enum.EasingStyle.Quint)
				end
				-- the old pictures pop out first
				local old = {}
				for _, c in ipairs(g:GetChildren()) do
					local sc = c:FindFirstChildOfClass("UIScale")
					if sc then old[#old + 1] = sc end
				end
				if #old > 0 then
					for _, sc in ipairs(old) do tw(sc, { Scale = 0 }, 0.15, Enum.EasingStyle.Back, Enum.EasingDirection.In) end
					task.delay(0.16, fill)
				else
					fill()
				end
			end
			SPTS.onPackPicked = show
			if SPTS.packPicked then task.defer(show, SPTS.packPicked) end
		end,
	}

	local trade, coll = table.clone(SPTS._shopTrade or {}), table.clone(SPTS._shopColl or {})
	table.insert(trade, math.min(2, #trade + 1), packEntry)   -- (right under the Pack dropdown)
	coll[#coll + 1] = indexEntry
	coll[#coll + 1] = collEntry
	TAB_SCRIPTS.Shop = { pages = {
		{ name = "Exclusive", entries = { keepEntry, shopEntry } },
		{ name = "Trade", entries = trade },
		{ name = "Collectibles", entries = coll },
	} }
end
-- PLAYERS tab: pick anyone in the server, spectate them, see their stats, teleport to them.
do
	local options, plrOf = {}, {}   -- dropdown texts, text -> Player (the options table is edited in place when people join / leave)
	local chosen = nil
	local NONE = "No other players"
	local function nameOf(p)
		return (p.DisplayName ~= p.Name) and (p.DisplayName .. " (@" .. p.Name .. ")") or p.Name
	end
	local playerRow
	local function rebuild()
		table.clear(options)
		table.clear(plrOf)
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= player then
				local t = nameOf(p)
				options[#options + 1] = t
				plrOf[t] = p
			end
		end
		table.sort(options, function(a, b) return a:lower() < b:lower() end)
		if #options == 0 then options[1] = NONE end
		-- the picked player left (or nobody was picked / "No other players"): the first name in the list is picked and shown
		if not (chosen and plrOf[chosen]) then chosen = options[1] end
		if playerRow and playerRow._refresh then playerRow._refresh(chosen) end
	end
	rebuild()
	connect(Players.PlayerAdded, function() task.defer(rebuild) end)
	connect(Players.PlayerRemoving, function() task.defer(rebuild) end)

	local function target()
		local p = chosen and plrOf[chosen]
		return (p and p.Parent) and p or nil
	end
	local function humOf(p)
		local c = p and p.Character
		return c and c:FindFirstChildOfClass("Humanoid")
	end


	playerRow = {
		-- DROPDOWN "Player": everyone in the server (updates when people join or leave)
		type = "dropdown", name = "Player", icon = "👤", options = options, default = options[1], width = 300, noSave = true,
		desc = "Pick a player (type in the search box to find one fast).",
		onOpen = rebuild,
		callback = function(opt) chosen = opt end,
	}
	chosen = options[1]

	local spec, specRun = false, 0
	local function camTo(hum)
		local cam = workspace.CurrentCamera
		if cam and hum then cam.CameraSubject = hum end
	end

	TAB_SCRIPTS.Players = {
		playerRow,
		{
			-- TOGGLE "Spectate Player": your camera follows the picked player (follows them after they respawn too)
			type = "toggle", name = "Spectate Player", icon = "👁", noSave = true,
			desc = "Your camera follows the picked player. Turn it off to come back to yourself.",
			callback = function(v)
				spec = v == true
				specRun = specRun + 1
				if not spec then camTo(humOf(player)) return end
				local my = specRun
				task.spawn(function()
					while spec and alive and my == specRun do
						local h = humOf(target())
						local cam = workspace.CurrentCamera
						if h and cam and cam.CameraSubject ~= h then camTo(h) end
						task.wait(0.5)
					end
				end)
			end,
		},
		{
			-- BUTTON "Teleport to Player": puts you right behind the picked player
			type = "button", name = "Teleport to Player", icon = "🚀", btnText = "Teleport", noSave = true,
			desc = "Takes you to the picked player.",
			run = function()
				local t = target()
				local their = t and t.Character and t.Character:FindFirstChild("HumanoidRootPart")
				local mine = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if not (their and mine) then error("player not found (left, or still loading)") end   -- (shows "Failed")
				mine.AssemblyLinearVelocity = Vector3.zero
				mine.CFrame = their.CFrame * CFrame.new(0, 0, 4)
				return true
			end,
		},
	}

end

-- Settings > Reset Script: back to the state right after the script was first executed
local resetEntry = {
	type = "button", name = "Reset Script", icon = "🔃", noSave = true,
}
-- Resets every setting to its default (Reset Script).
local function doReset()
	-- Calls fn for every entry of every tab.
	local function each(fn)
		for _, e in pairs(TAB_SCRIPTS) do
			if e.pages then
				for _, pg in ipairs(e.pages) do
					for _, en in ipairs(pg.entries or {}) do if type(en) == "table" and en ~= resetEntry then pcall(fn, en) end end
				end
			else
				for _, en in ipairs(e) do if type(en) == "table" and en ~= resetEntry then pcall(fn, en) end end
			end
		end
	end
	-- 0) stop Auto Save first so it cannot save a half-reset state
	each(function(en)
		if en.type == "toggle" and en.name == "Auto Save Configuration" and en._setUI and en._get and en._get() then en._setUI(false) end
	end)
	-- 1) every toggle off (stops every running feature)
	each(function(en)
		if en.type == "toggle" and en._setUI and en._get and en._get() then en._setUI(false) end
	end)
	task.wait(0.4)
	if not alive then return true end
	-- 2) sliders, dropdowns, inputs and the minimize key back to their defaults
	each(function(en)
		local c = en._id and controls[en._id]
		if en.type == "slider" then
			local v = en.default or en.min or 0
			if en._setUI then en._setUI(v) elseif c then c.set(v) end
		elseif en.type == "dropdown" then
			local v = en.multi and "" or en.default or (type(en.options) == "table" and en.options[1]) or nil
			if c and v ~= nil then c.set(v) end
		elseif en.type == "input" then
			if c then c.set(en.default or "") end
		elseif en.type == "keybind" then
			if c then c.set("LeftControl") end
		end
	end)
	-- 3) toggles whose default is ON go back on (Animated Background, Auto Save ... - Auto Save then saves the reset state)
	each(function(en)
		if en.type == "toggle" and en.default == true and en._setUI then en._setUI(true) end
	end)
	-- 4) interface: every page scrolled to the top, back on the first tab
	for _, d in ipairs(window:GetDescendants()) do
		if d:IsA("ScrollingFrame") then d.CanvasPosition = Vector2.zero end
	end
	pcall(function() setTab(navItems[1][1]) end)
	Config.lastSig = nil
	print("[WORST Hub] Script reset to its original state.")
	return true
end
-- the button only asks first; the reset runs when the player presses Yes
resetEntry.run = function()
	Config.confirm("Reset the Script?", "Every feature is turned off and every setting goes back to default.", doReset)
	return true
end
-- shown as a button at the top right of the Settings tab (built in buildScriptPage), not as a row
Config.resetEntry = resetEntry

-- Runs a button entry (its run function or its url).
local function runEntry(entry)
	if entry.run then
		return pcall(entry.run)
	end
	return false, "Entry needs a 'run' function"
end

local RUN_IDLE  = Color3.fromRGB(30, 30, 30)      -- action buttons: dark fill + thin outline (same look as the dropdown fields)
local RUN_HOVER = Color3.fromRGB(48, 48, 48)
local RUN_OK    = C.green
local RUN_FAIL  = Color3.fromRGB(87, 87, 87)
local FIELD     = Color3.fromRGB(28, 28, 28)
local OFF_COLOR = Color3.fromRGB(50, 50, 50)
local RIGHT_X   = 1042 -- right edge of every control inside a row

-- Plays a quick tween on an object.
local function tween(obj, props, t)
	TweenService:Create(obj, TweenInfo.new(t or 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

-- tween with a custom style / direction
local function tweenX(obj, props, t, style, dir)
	local tw_ = TweenService:Create(obj,
		TweenInfo.new(t or 0.2, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw_:Play()
	return tw_
end

-- outline + hover / press feedback for the action buttons (Run, Save, Reset Script ...)
function Config.polish(btn)
	local st = btn:FindFirstChildOfClass("UIStroke") or stroke(btn, C.stroke, 1)
	local sc = new("UIScale", { Scale = 1 }, btn)
	btn.MouseEnter:Connect(function() tween(st, { Color = Color3.fromRGB(175, 175, 175) }, 0.15) end)
	btn.MouseLeave:Connect(function()
		tween(st, { Color = C.stroke }, 0.2)
		tweenX(sc, { Scale = 1 }, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end)
	btn.MouseButton1Down:Connect(function() tweenX(sc, { Scale = 0.96 }, 0.08) end)
	btn.MouseButton1Up:Connect(function() tweenX(sc, { Scale = 1 }, 0.12) end)
	return st
end

---------------------------------------------------------------- minimize keybind state
local minimizeKey = Enum.KeyCode.LeftControl -- changed from the Settings tab
local keybindCapture = nil                    -- while set, the next key press goes to it instead of minimizing

local PRETTY_KEYS = {
	LeftControl = "Left Ctrl", RightControl = "Right Ctrl", LeftShift = "Left Shift", RightShift = "Right Shift",
	LeftAlt = "Left Alt", RightAlt = "Right Alt", Return = "Enter", Backquote = "`",
}
-- Turns a key code into readable text.
local function prettyKey(kc) return PRETTY_KEYS[kc.Name] or kc.Name end

---------------------------------------------------------------- config registry
local function register(entry, ctrl)
	if entry.noSave or not entry._id then return end
	controls[entry._id] = ctrl
end

---------------------------------------------------------------- button
local function buildButton(row, entry)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RIGHT_X, 42),
		Size = UDim2.fromOffset(120, 42), BackgroundColor3 = RUN_IDLE, AutoButtonColor = false,
		Text = entry.btnText or "Run", TextColor3 = Color3.new(1, 1, 1), TextSize = 17, Font = Enum.Font.GothamMedium,
	}, row)
	corner(btn, UDim.new(0, 14))
	Config.polish(btn)

	-- whole row glows for half a second after a press, then slowly loses the glow (no spinning light)
	local rowGlow = new("UIStroke", {
		Color = Color3.fromRGB(235, 235, 235), Thickness = 3, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, row)
	local rowFill = new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(235, 235, 235), BackgroundTransparency = 1,
		BorderSizePixel = 0, ZIndex = 0,
	}, row)
	corner(rowFill, UDim.new(0, 20))
	local glowToken = 0
	-- Makes the row glow briefly after a button press.
	local function pulseRow()
		glowToken = glowToken + 1
		local my = glowToken
		rowGlow.Transparency = 0.05
		rowFill.BackgroundTransparency = 0.86
		task.delay(0.5, function()
			if my ~= glowToken or not alive then return end
			tween(rowGlow, { Transparency = 1 }, 1.4)
			tween(rowFill, { BackgroundTransparency = 1 }, 1.4)
		end)
	end

	local busy = false
	local pressed = false
	btn.MouseEnter:Connect(function() if not busy then tween(btn, { BackgroundColor3 = RUN_HOVER }) end end)
	btn.MouseLeave:Connect(function() if not busy then tween(btn, { BackgroundColor3 = RUN_IDLE }) end end)

	-- Runs the button when pressed.
	local function trigger()
		if busy then return end
		busy = true
		pressed = true
		pulseRow()
		flame(btn, 1.3)
		btn.Text = "Running..."
		task.spawn(function()
			local ok, err = runEntry(entry)
			if not ok then warn(("[WORST Hub] '%s' failed: %s"):format(entry.name or "?", tostring(err))) end
			if not alive then return end
			btn.Text = ok and "Done ✓" or "Failed ✕"
			tween(btn, { BackgroundColor3 = ok and RUN_OK or RUN_FAIL })
			task.wait(1.5)
			if not alive then return end
			btn.Text = entry.btnText or "Run"
			tween(btn, { BackgroundColor3 = RUN_IDLE })
			busy = false
		end)
	end
	btn.MouseButton1Click:Connect(trigger)

	register(entry, {
		type = "button",
		get = function() return pressed end,
		set = function(v) if v then trigger() end end,
	})
end

---------------------------------------------------------------- toggle
local function buildToggle(row, entry)
	local value = entry.default == true
	local sw = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RIGHT_X, 42),
		Size = UDim2.fromOffset(66, 34), BackgroundColor3 = value and C.accent or OFF_COLOR,
		Text = "", AutoButtonColor = false,
	}, row)
	corner(sw, UDim.new(1, 0))
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(26, 26),
		Position = UDim2.new(0, value and 36 or 4, 0.5, 0), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, sw)
	corner(knob, UDim.new(1, 0))

	-- the whole row shines while this toggle is on; when it is switched off the light does one last lap, then fades
	local glow, glowE = ashStroke(new("UIStroke", {
		Color = Color3.new(1, 1, 1), Thickness = 3, Transparency = value and 0.05 or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, row), { speed = 150, paused = not value })

	-- Sets the toggle value.
	local function set(v)
		value = v
		if v then
			glowE.stopAt, glowE.onDone, glowE.paused = nil, nil, false
			tween(glow, { Transparency = 0.05 }, 0.25)
		else
			glowE.stopAt = glowE.rot + 360
			glowE.onDone = function()
				tween(glow, { Transparency = 1 }, 0.45)
				task.delay(0.5, function() if not value then glowE.paused = true end end)
			end
		end
		flame(sw, v and 1.4 or 0.6, v)
		tween(sw, { BackgroundColor3 = v and C.accent or OFF_COLOR })
		tween(knob, { Position = UDim2.new(0, v and 36 or 4, 0.5, 0) })
		safe(entry.callback, v)
	end
	sw.MouseButton1Click:Connect(function()
		if entry._locked then flame(sw, 0.4, false) return end   -- greyed out: can't be switched on right now
		record.userToggled = true
		set(not value)
	end)

	-- lets scripts flip this toggle from code (updates the switch AND runs the callback)
	entry._setUI = function(v)
		if (v == true) ~= value then set(v == true) end
	end
	entry._get = function() return value end

	if value then safe(entry.callback, true) end
	table.insert(cleanupHooks, function()
		if value then value = false; safe(entry.callback, false) end
	end)

	register(entry, {
		type = "toggle",
		get = function() return value end,
		set = function(v) if (v == true) ~= value then set(v == true) end end,
	})

	-- LOCKED toggles: entry.isLocked() -> locked, known. Locked = the switch is grey and can't be clicked, the row explains why
	-- (entry.lockedDesc()), and a toggle that is on gets switched off (only when the lock is KNOWN, not while stats still load).
	if entry.isLocked then
		task.spawn(function()
			local was = nil
			while alive and sw.Parent do
				local okL, locked, known = pcall(entry.isLocked)
				locked = okL and locked == true
				entry._locked = locked
				if locked ~= was then
					was = locked
					sw.BackgroundTransparency = locked and 0.7 or 0
					knob.BackgroundTransparency = locked and 0.6 or 0
				end
				if entry._desc then
					local t = (locked and entry.lockedDesc) and entry.lockedDesc() or entry.desc
					if t and entry._desc.Text ~= t then entry._desc.Text = t end
				end
				if locked and known and value then set(false) end
				task.wait(1)
			end
		end)
	end
end

---------------------------------------------------------------- shared look (used by the dropdown)
local closeOpenDropdown   -- set by an open dropdown, called to close it
local MENU_BG  = Color3.fromRGB(20, 20, 20)
local SEL_BG   = Color3.fromRGB(53, 53, 53)
local HOVER_BG = Color3.fromRGB(35, 35, 35)
local FIELD_HOVER = Color3.fromRGB(37, 37, 37)

-- Trims spaces from both ends of a text.
local function trim(str) return (str:gsub("^%s+", ""):gsub("%s+$", "")) end


---------------------------------------------------------------- keybind (click it, press a key)
local function buildKeybind(row, entry)
	local W, H = 220, 42
	local listening = false

	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RIGHT_X, 42), Size = UDim2.fromOffset(W, H),
		BackgroundColor3 = FIELD, AutoButtonColor = false, Text = prettyKey(minimizeKey),
		TextColor3 = C.text, TextSize = 16, Font = Enum.Font.GothamMedium,
	}, row)
	corner(btn, UDim.new(0, 14))
	local st = stroke(btn, C.stroke, 1)
	local sc = new("UIScale", { Scale = 1 }, btn)

	-- Redraws the keybind button.
	local function render()
		if listening then
			btn.Text = "Press a key...  (Esc)"
			btn.TextColor3 = C.iconFg
			btn.TextSize = 15
		else
			btn.Text = prettyKey(minimizeKey)
			btn.TextColor3 = C.text
			btn.TextSize = 16
		end
	end

	-- Stops listening for a key.
	local function stop()
		listening = false
		keybindCapture = nil
		tweenX(st, { Color = C.stroke }, 0.25)
		render()
	end

	-- Captures the next key press as the new key.
	local function capture(input)
		if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
		if input.KeyCode == Enum.KeyCode.Escape then stop() return end
		if input.KeyCode == Enum.KeyCode.Unknown then return end
		minimizeKey = input.KeyCode
		stop()
		-- confirmation: green flash + a little pop
		st.Color = C.greenText
		tweenX(st, { Color = C.stroke }, 0.8, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		sc.Scale = 1.07
		tweenX(sc, { Scale = 1 }, 0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end

	-- Starts listening for a key press.
	local function start()
		listening = true
		keybindCapture = capture
		render()
		task.spawn(function() -- breathing outline while it waits for a key
			local on = false
			while listening and alive do
				on = not on
				tweenX(st, { Color = on and C.accent or C.iconFg }, 0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
				task.wait(0.5)
			end
		end)
	end

	btn.MouseButton1Click:Connect(function()
		if listening then stop() else start() end
	end)
	btn.MouseEnter:Connect(function()
		if not listening then
			tween(btn, { BackgroundColor3 = FIELD_HOVER }, 0.15)
			tween(st, { Color = Color3.fromRGB(75, 75, 75) }, 0.15)
		end
	end)
	btn.MouseLeave:Connect(function()
		tweenX(sc, { Scale = 1 }, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		if not listening then
			tween(btn, { BackgroundColor3 = FIELD }, 0.2)
			tween(st, { Color = C.stroke }, 0.2)
		end
	end)
	btn.MouseButton1Down:Connect(function() tweenX(sc, { Scale = 0.96 }, 0.08) end)
	btn.MouseButton1Up:Connect(function()
		tweenX(sc, { Scale = 1 }, 0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end)

	table.insert(cleanupHooks, function() keybindCapture = nil listening = false end)

	-- saved as a text input in the configuration (stores the key name, e.g. "LeftControl")
	register(entry, {
		type = "input",
		get = function() return minimizeKey.Name end,
		set = function(v)
			local ok, kc = pcall(function() return Enum.KeyCode[tostring(v)] end)
			if ok and kc then
				minimizeKey = kc
				render()
			end
		end,
	})
end

---------------------------------------------------------------- configuration: name box + Save
local function buildConfigSave(row, entry)
	local box = new("TextBox", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(RIGHT_X - 150 - 12 - 250, 42),
		Size = UDim2.fromOffset(250, 42), BackgroundColor3 = FIELD, BorderSizePixel = 0, ClearTextOnFocus = false,
		Text = "", PlaceholderText = "Configuration name", PlaceholderColor3 = Color3.fromRGB(109, 109, 109),
		TextColor3 = C.text, TextSize = 15, Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	corner(box, UDim.new(0, 14))
	new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, box)
	local st = stroke(box, C.stroke, 1)
	box.Focused:Connect(function() tween(st, { Color = C.accent }) end)
	box.FocusLost:Connect(function() tween(st, { Color = C.stroke }) end)

	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(RIGHT_X - 150, 42), Size = UDim2.fromOffset(150, 42),
		BackgroundColor3 = RUN_IDLE, Text = "Save", TextColor3 = Color3.new(1, 1, 1), TextSize = 16,
		Font = Enum.Font.GothamMedium, AutoButtonColor = false,
	}, row)
	corner(btn, UDim.new(0, 14))
	Config.polish(btn)
	local busy = false
	btn.MouseEnter:Connect(function() if not busy then tween(btn, { BackgroundColor3 = RUN_HOVER }) end end)
	btn.MouseLeave:Connect(function() if not busy then tween(btn, { BackgroundColor3 = RUN_IDLE }) end end)
	btn.MouseButton1Click:Connect(function()
		if busy then return end
		busy = true
		local ok, err = pcall(Config.saveNamed, box.Text)
		if not ok then warn("[WORST Hub] Couldn't save configuration: " .. tostring(err)) end
		btn.Text = ok and "Saved ✓" or "Failed ✕"
		tween(btn, { BackgroundColor3 = ok and RUN_OK or RUN_FAIL })
		if ok then box.Text = "" end
		task.delay(1.5, function()
			if not alive then return end
			btn.Text = "Save"
			tween(btn, { BackgroundColor3 = RUN_IDLE })
			busy = false
		end)
	end)
end

---------------------------------------------------------------- configuration list (header row + one row per saved configuration)
local function buildConfigList(row, entry)
	-- the whole card is the box: header on top, one entry per saved configuration below it
	Config.loadIndex()
	row.AutomaticSize = Enum.AutomaticSize.Y   -- Size.Y (84) stays the minimum, the box grows with its entries
	local RW = 1042                            -- width of an entry inside the box

	local countLbl = label(row, "", RIGHT_X, 42, 16, C.sub, Enum.Font.GothamMedium, Enum.TextXAlignment.Right)
	countLbl.Size = UDim2.fromOffset(240, 24)
	frame(row, 20, 84, 1026, 1, C.stroke, 0.6)

	local body = new("Frame", {
		Position = UDim2.fromOffset(12, 98), Size = UDim2.fromOffset(RW, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, BorderSizePixel = 0,
	}, row)
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, body)
	new("UIPadding", { PaddingBottom = UDim.new(0, 16) }, body)

	-- Reads the saved data of a Home card item.
	local function readData(item)
		local raw = Store.read(item.file)
		if not raw then return nil end
		local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
		if ok and type(data) == "table" then return data end
	end

	-- names of the toggles that were on / off in a saved configuration (a name shared by two toggles gets its page in front)
	local function toggleNames(data)
		local on, off, seen = {}, {}, {}
		local toggles = type(data.toggles) == "table" and data.toggles or {}
		for id in pairs(toggles) do
			local nm = tostring(id):match("[^/]+$") or tostring(id)
			seen[nm] = (seen[nm] or 0) + 1
		end
		for id, v in pairs(toggles) do
			local parts = string.split(tostring(id), "/")
			local nm = parts[#parts]
			if seen[nm] > 1 and #parts > 1 then nm = parts[#parts - 1] .. ": " .. nm end
			table.insert(v == true and on or off, nm)
		end
		table.sort(on)
		return on, #off
	end

	-- Formats "time ago" text.
	local function ago(t)
		if type(t) ~= "number" then return nil end
		local d = os.time() - t
		if d < 60 then return "just now" end
		if d < 3600 then return math.floor(d / 60) .. "m ago" end
		if d < 86400 then return math.floor(d / 3600) .. "h ago" end
		return math.floor(d / 86400) .. "d ago"
	end

	-- the panel that opens under an entry: the toggles that were on
	local function mkDetail(parent, data)
		local clip = new("Frame", {   -- the panel grows out of the entry inside this frame (height is tweened)
			LayoutOrder = 2, Size = UDim2.fromOffset(RW, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
			ClipsDescendants = true, Visible = false,
		}, parent)
		local d = new("Frame", {
			Position = UDim2.fromOffset(1, 1), Size = UDim2.fromOffset(RW - 2, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Color3.fromRGB(10, 10, 10), BackgroundTransparency = 0.2, BorderSizePixel = 0,
		}, clip)
		local flowRef
		corner(d, UDim.new(0, 14))
		stroke(d, C.stroke, 1, 0.5)
		new("UIPadding", {
			PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14), PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16),
		}, d)
		new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, d)

		-- Adds a note label to the Home page.
		local function note(text, order, color)
			local l = new("TextLabel", {
				LayoutOrder = order, Size = UDim2.fromOffset(RW - 36, 20), BackgroundTransparency = 1, Text = text,
				TextColor3 = color or C.sub, TextSize = 14, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
			}, d)
			return l
		end

		if not data then
			note("Couldn't read this configuration.", 1)
			return clip, d, nil
		end
		local on, offCount = toggleNames(data)
		note(#on == 0 and "No toggles were on in this configuration." or ("Toggles that were on  (" .. #on .. ")"), 1, #on == 0 and C.sub or C.text)
		if #on > 0 then
			local flow = new("Frame", {
				LayoutOrder = 2, Size = UDim2.fromOffset(RW - 36, 0), AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1, BorderSizePixel = 0,
			}, d)
			flowRef = flow
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
			}, flow)
			for i, nm in ipairs(on) do
				local holder = new("Frame", {   -- the extra height is the gap between two rows of chips
					LayoutOrder = i, Size = UDim2.fromOffset(0, 36), AutomaticSize = Enum.AutomaticSize.X,
					BackgroundTransparency = 1, BorderSizePixel = 0,
				}, flow)
				local chip = new("Frame", {
					Size = UDim2.fromOffset(0, 28), AutomaticSize = Enum.AutomaticSize.X,
					BackgroundColor3 = Color3.fromRGB(34, 34, 34), BorderSizePixel = 0,
				}, holder)
				corner(chip, UDim.new(1, 0))
				stroke(chip, Color3.fromRGB(150, 150, 150), 1, 0.2)
				new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 14) }, chip)
				new("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
				}, chip)
				local dot = new("Frame", {
					LayoutOrder = 1, Size = UDim2.fromOffset(7, 7), BackgroundColor3 = Color3.fromRGB(235, 235, 235), BorderSizePixel = 0,
				}, chip)
				corner(dot, UDim.new(1, 0))
				new("TextLabel", {
					LayoutOrder = 2, Size = UDim2.fromOffset(0, 28), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
					Text = nm, RichText = false, TextColor3 = C.text, TextSize = 14, Font = Enum.Font.GothamMedium,
				}, chip)
			end
		end
		if offCount > 0 then
			note(offCount .. (offCount == 1 and " other toggle was off." or " other toggles were off."), 3, Color3.fromRGB(110, 110, 110))
		end
		return clip, d, flowRef
	end

	-- fade helpers (same idea as the dropdown menu: items fade in one after the other, everything fades out together)
	local function fadeProp(o)
		if o:IsA("UIStroke") then return "Transparency" end
		if o:IsA("TextLabel") then return "TextTransparency" end
		if o:IsA("GuiObject") then return "BackgroundTransparency" end
	end
	-- Calls fn for an object and all of its children.
	local function eachObj(root, fn)
		fn(root)
		for _, o in ipairs(root:GetDescendants()) do fn(o) end
	end
	-- Records the original transparency of an object tree.
	local function recordFade(root)   -- remember the normal transparency of everything in the panel
		eachObj(root, function(o)
			local prop = fadeProp(o)
			if prop then o:SetAttribute("t", o[prop]) end
		end)
	end
	-- Hides a tree (fully transparent).
	local function hideAll(root)
		eachObj(root, function(o)
			local prop = fadeProp(o)
			if prop and o:GetAttribute("t") ~= nil then o[prop] = 1 end
		end)
	end
	-- Fades a tree in or out.
	local function fadeAll(root, flow, show, dur, step)
		eachObj(root, function(o)
			local prop, t = fadeProp(o), o:GetAttribute("t")
			if not prop or t == nil then return end
			local delay = 0
			if show and flow and o:IsDescendantOf(flow) then   -- chips come in one after the other
				local a = o
				while a.Parent and a.Parent ~= flow do a = a.Parent end
				delay = math.min(math.max(a.LayoutOrder - 1, 0), 20) * step
			end
			-- Runs the fade (after a delay if one is set).
			local function run() if o.Parent then tweenX(o, { [prop] = show and t or 1 }, dur) end end
			if delay > 0 then task.delay(delay, run) else run() end
		end)
	end

	local closeOpen   -- closes the entry that is currently opened (only one is open at a time)

	-- Builds one Home card item.
	local function mkItem(i, item)
		local data = readData(item)
		local on = data and toggleNames(data) or {}
		local holder = new("Frame", {
			LayoutOrder = i, Size = UDim2.fromOffset(RW, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, BorderSizePixel = 0,
		}, body)
		new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, holder)

		local top = new("TextButton", {
			LayoutOrder = 1, Size = UDim2.fromOffset(RW, 58), BackgroundColor3 = FIELD, Text = "", AutoButtonColor = false,
		}, holder)
		corner(top, UDim.new(0, 14))
		local topStroke = stroke(top, C.stroke, 1, 0.35)

		badge(top, nil, tostring(i), 34, 29, 34)
		local nm = label(top, item.name, 62, 20, 18, C.text, Enum.Font.GothamMedium)
		nm.RichText = false
		nm.Size = UDim2.fromOffset(500, 26)
		local meta = {}
		if data then
			meta[#meta + 1] = #on .. (#on == 1 and " toggle on" or " toggles on")
			local when = ago(data.saved)
			if when then meta[#meta + 1] = "saved " .. when end
		else
			meta[1] = "can't read this file"
		end
		local sub = label(top, table.concat(meta, "  ·  "), 62, 41, 13, C.sub, Enum.Font.Gotham)
		sub.Size = UDim2.fromOffset(500, 18)

		-- Load button: the only place that loads the configuration
		local loadBtn = new("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RW - 14, 29), Size = UDim2.fromOffset(104, 36),
			BackgroundColor3 = RUN_IDLE, Text = "Load", TextColor3 = Color3.new(1, 1, 1), TextSize = 16,
			Font = Enum.Font.GothamMedium, AutoButtonColor = false,
		}, top)
		corner(loadBtn, UDim.new(0, 12))
		Config.polish(loadBtn)

		local del = new("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RW - 14 - 104 - 8, 29), Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = FIELD, Text = "x", TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.GothamMedium, AutoButtonColor = false,
		}, top)
		corner(del, UDim.new(0, 12))
		stroke(del, C.stroke, 1, 0.3)

		local chev = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(RW - 14 - 104 - 8 - 36 - 22, 29),
			Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1,
		}, top)
		for _, side in ipairs({ -1, 1 }) do
			new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, side * 3.5, 0.5, 0),
				Size = UDim2.fromOffset(9, 2), Rotation = side * -45, BackgroundColor3 = C.sub, BorderSizePixel = 0,
			}, chev)
		end

		local clip, detail, flow = mkDetail(holder, data)
		recordFade(detail)
		local isOpen, animId = false, 0
		-- Opens or closes the Home card.
		local function setOpen(v)
			isOpen = v
			animId = animId + 1
			local my = animId
			if v then
				tweenX(chev, { Rotation = 180 }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				tweenX(top, { BackgroundColor3 = FIELD_HOVER }, 0.15)
				tweenX(topStroke, { Color = C.accent, Transparency = 0.1 }, 0.2)
				-- the panel grows out of the entry: height grows, it slides down a little, then the chips fade in one by one
				clip.Size = UDim2.fromOffset(RW, 0)
				detail.Position = UDim2.fromOffset(1, -7)
				hideAll(detail)
				clip.Visible = true
				task.spawn(function()
					task.wait()   -- one frame so the panel has its real height
					if my ~= animId or not clip.Parent then return end
					local h = detail.AbsoluteSize.Y / math.max(uiScale.Scale, 0.01) + 2
					tweenX(clip, { Size = UDim2.fromOffset(RW, h) }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					tweenX(detail, { Position = UDim2.fromOffset(1, 1) }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					fadeAll(detail, flow, true, 0.25, 0.03)
				end)
			else
				tweenX(chev, { Rotation = 0 }, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				tweenX(top, { BackgroundColor3 = FIELD }, 0.2)
				tweenX(topStroke, { Color = C.stroke, Transparency = 0.35 }, 0.25)
				-- fade the content, then fold the panel back into the entry
				fadeAll(detail, flow, false, 0.12, 0)
				tweenX(clip, { Size = UDim2.fromOffset(RW, 0) }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				tweenX(detail, { Position = UDim2.fromOffset(1, -7) }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				task.delay(0.22, function()
					if my == animId and clip.Parent then clip.Visible = false end
				end)
			end
		end

		-- press anywhere on the entry (except Load / x) = show its toggles
		top.MouseEnter:Connect(function() if not isOpen then tween(top, { BackgroundColor3 = FIELD_HOVER }, 0.12) end end)
		top.MouseLeave:Connect(function() if not isOpen then tween(top, { BackgroundColor3 = FIELD }, 0.12) end end)
		top.MouseButton1Click:Connect(function()
			if isOpen then
				setOpen(false)
				closeOpen = nil
			else
				if closeOpen then closeOpen() end
				setOpen(true)
				closeOpen = function() if holder.Parent then setOpen(false) end end
			end
		end)

		local busy = false
		loadBtn.MouseButton1Click:Connect(function()
			if busy then return end
			busy = true
			local ok = Config.loadNamed(item.name)
			loadBtn.Text = ok and "Loaded ✓" or "Failed ✕"
			tween(loadBtn, { BackgroundColor3 = ok and RUN_OK or RUN_FAIL })
			task.delay(1.5, function()
				if alive and loadBtn.Parent then
					loadBtn.Text = "Load"
					tween(loadBtn, { BackgroundColor3 = RUN_IDLE })
				end
				busy = false
			end)
		end)
		del.MouseEnter:Connect(function() tween(del, { BackgroundColor3 = RUN_FAIL }) del.TextColor3 = Color3.new(1, 1, 1) end)
		del.MouseLeave:Connect(function() tween(del, { BackgroundColor3 = FIELD }) del.TextColor3 = C.sub end)
		del.MouseButton1Click:Connect(function() Config.delete(item.name) end)
	end

	-- Refreshes the Home page content.
	local function refresh()
		if not alive or not body.Parent then return end
		closeOpen = nil
		for _, ch in ipairs(body:GetChildren()) do
			if ch:IsA("GuiObject") then ch:Destroy() end
		end
		local n = #Config.index
		countLbl.Text = n == 1 and "1 saved" or (n .. " saved")
		if n == 0 then
			local empty = new("TextLabel", {
				Size = UDim2.fromOffset(RW, 52), BackgroundTransparency = 1, TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.Gotham,
				Text = "No saved configurations yet. Type a name above and press Save.",
			}, body)
			return
		end
		for i, item in ipairs(Config.index) do mkItem(i, item) end
	end

	Config.refreshList = refresh
	refresh()
end
---------------------------------------------------------------- slider
local function buildSlider(row, entry)
	local min, max = entry.min or 0, entry.max or 100
	local step = entry.step or 1
	local suffix = entry.suffix or ""
	local TRACK_W = 260
	local value

	local valueLbl = label(row, "", RIGHT_X, 42, 17, C.text, Enum.Font.GothamMedium, Enum.TextXAlignment.Right)
	valueLbl.Size = UDim2.fromOffset(70, 26)

	local trackX = RIGHT_X - 70 - 18 - TRACK_W
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(trackX, 42),
		Size = UDim2.fromOffset(TRACK_W, 8), BackgroundColor3 = OFF_COLOR, BorderSizePixel = 0,
	}, row)
	corner(track, UDim.new(1, 0))
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0 }, track)
	corner(fill, UDim.new(1, 0))
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(22, 22), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, track)
	corner(knob, UDim.new(1, 0))
	stroke(knob, C.accent, 2)

	-- Redraws the slider to its value.
	local function render()
		local a = (max > min) and (value - min) / (max - min) or 0
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		valueLbl.Text = entry.format and entry.format(value) or (tostring(value) .. suffix)
	end

	-- Sets the slider value (rounded to the step) and fires its callback.
	local function setValue(v, fire)
		v = min + math.floor((v - min) / step + 0.5) * step
		v = math.clamp(math.round(v * 10000) / 10000, min, max)
		if v == value then return end
		value = v
		render()
		if fire then safe(entry.callback, value) end
	end

	value = math.clamp(entry.default or min, min, max)
	render()
	entry._setUI = function(v) if tonumber(v) then setValue(tonumber(v), true) end end

	local hit = new("TextButton", {
		Position = UDim2.fromOffset(trackX - 12, 22), Size = UDim2.fromOffset(TRACK_W + 24, 40),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
	}, row)

	local dragging = false
	local lastFlame = 0
	-- Converts a mouse x position into a slider value.
	local function fromX(x)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		setValue(min + a * (max - min), true)
		if os.clock() - lastFlame > 0.12 then lastFlame = os.clock(); flame(knob, 0.45) end
	end
	hit.InputBegan:Connect(function(input)
		if isPress(input) then dragging = true; flame(knob, 1); fromX(input.Position.X) end
	end)
	connect(UserInputService.InputChanged, function(input)
		if dragging and isMove(input) then fromX(input.Position.X) end
	end)
	connect(UserInputService.InputEnded, function(input)
		if isPress(input) then dragging = false end
	end)

	register(entry, {
		type = "slider",
		get = function() return value end,
		set = function(v) if tonumber(v) then setValue(tonumber(v), true) end end,
	})
end

---------------------------------------------------------------- dropdown (animated + live refresh)
-- Builds a dropdown control for a row.
local function buildDropdown(row, entry)
	local options = entry.options or {}           -- the same table is edited by scripts to refresh the list live
	local current = entry.default or options[1] or "—"
	local W, H = entry.width or 220, 42
	local itemH = 38
	local SEARCH_H = 36        -- height of the search strip at the top of every open menu
	local searchText = ""     -- what is typed in the search box ("" = show every option)
	local isOpen = false
	local ui = nil                                -- { menu = ScrollingFrame } while open
	local lastSig = table.concat(options, "\n")

	-- multi = true: several options can be ticked at once and the menu stays open. The ticked ones live in entry.picked
	-- (option -> true, the same table is read by scripts). entry.clearOption = the option that un-ticks everything.
	local counter = entry.counter == true      -- counter = true: every option has a number (left click +1, right click -1)
	local multi = entry.multi == true or counter
	local picked = entry.picked or {}
	entry.picked = picked
	local counts = entry.counts or {}          -- counter mode: option -> how many (scripts read this table)
	entry.counts = counts
	local clearOpt = entry.clearOption
	-- True if an option is selected (or has a count).
	local function isOn(o)
		if counter then return (counts[o] or 0) > 0 end
		return picked[o] and true or false
	end
	-- True if anything is selected.
	local function anyOn()
		if counter then return next(counts) ~= nil end
		return next(picked) ~= nil
	end
	-- Returns the max count of an option.
	local function limitOf(o)                  -- the most one option can reach (1 for plain ticks)
		if not counter then return 1 end
		local v = entry.limitOf and entry.limitOf(o)
		return tonumber(v) or math.huge
	end
	-- Returns the total count of all options.
	local function totalCount()
		local n = 0
		for _, c in pairs(counts) do n = n + c end
		return n
	end
	-- Returns the list of selected options.
	local function pickedList()
		local l = {}
		for _, o in ipairs(options) do
			if o ~= clearOpt and isOn(o) then l[#l + 1] = o end
		end
		return l
	end
	-- Builds the dropdown's summary text.
	local function summary()
		local l = pickedList()
		if #l == 0 then return tostring(entry.emptyText or clearOpt or options[1] or "—") end
		if counter then
			for i, o in ipairs(l) do l[i] = counts[o] .. "x " .. o end
		end
		return table.concat(l, ", ")
	end
	if multi then current = summary() end
	local refreshMulti -- defined below, once the menu helpers exist

	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RIGHT_X, 42),
		Size = UDim2.fromOffset(W, H), BackgroundColor3 = FIELD, Text = "", AutoButtonColor = false,
	}, row)
	corner(btn, UDim.new(0, 14))
	local st = stroke(btn, C.stroke, 1)
	local btnScale = new("UIScale", { Scale = 1 }, btn)

	local txt = new("TextLabel", {
		Position = UDim2.fromOffset(14, 0), Size = UDim2.fromOffset(W - 44, H), BackgroundTransparency = 1,
		Text = tostring(current), TextColor3 = C.text, TextSize = 16, Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, btn)

	local CHEV_REST = UDim2.new(1, -22, 0.5, 0)
	local chev = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = CHEV_REST,
		Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1,
	}, btn)
	for _, side in ipairs({ -1, 1 }) do
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, side * 3.5, 0.5, 0),
			Size = UDim2.fromOffset(9, 2), Rotation = side * -45, BackgroundColor3 = C.sub, BorderSizePixel = 0,
		}, chev)
	end

	-- hover / press feedback
	btn.MouseEnter:Connect(function()
		if isOpen then return end
		tween(btn, { BackgroundColor3 = FIELD_HOVER }, 0.15)
		tween(st, { Color = Color3.fromRGB(75, 75, 75) }, 0.15)
		tween(chev, { Position = UDim2.new(1, -22, 0.5, 2) }, 0.15)
	end)
	btn.MouseLeave:Connect(function()
		tweenX(btnScale, { Scale = 1 }, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		if isOpen then return end
		tween(btn, { BackgroundColor3 = FIELD }, 0.2)
		tween(st, { Color = C.stroke }, 0.2)
		tween(chev, { Position = CHEV_REST }, 0.2)
	end)
	btn.MouseButton1Down:Connect(function() tweenX(btnScale, { Scale = 0.96 }, 0.08) end)
	btn.MouseButton1Up:Connect(function()
		tweenX(btnScale, { Scale = 1 }, 0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end)

	-- the selected text slides + fades in whenever it changes
	local function setText(text)
		txt.Text = tostring(text)
		txt.TextTransparency = 1
		txt.Position = UDim2.fromOffset(14, 10)
		tweenX(txt, { TextTransparency = 0, Position = UDim2.fromOffset(14, 0) }, 0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	-- a quick glow on the field (used when the list refreshes by itself or an option is picked)
	local function pulse()
		st.Thickness = 2.5
		st.Color = C.cyan
		tweenX(st, { Thickness = 1, Color = isOpen and C.accent or C.stroke }, 0.8, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	-- Chooses an option.
	local function choose(opt, fire)
		current = opt
		setText(opt)
		pulse()
		if fire then safe(entry.callback, opt) end
	end

	-- where the menu goes (below the field, or above it when there is no room)
	local function menuLayout()
		local scale = uiScale.Scale
		local rel = (btn.AbsolutePosition - window.AbsolutePosition) / scale
		local h = math.min(#options * itemH + 8, 300) + SEARCH_H
		if rel.Y + H + 4 + h <= window.Size.Y.Offset - 10 then
			return Vector2.new(rel.X, rel.Y + H + 4), 0, h
		end
		return Vector2.new(rel.X, rel.Y - 4), 1, h
	end

	-- one "+  name  -" row of a multi / counter dropdown.
	-- left click = +1, right click = -1; the + and - buttons (left / right edge) do the same, for touch screens.
	local function getN(opt)
		if counter then return counts[opt] or 0 end
		return picked[opt] and 1 or 0
	end
	-- True if one more of an option can be added.
	local function canAdd(opt)
		if getN(opt) >= limitOf(opt) then return false end
		if counter and entry.maxTotal and totalCount() >= entry.maxTotal then return false end
		return true
	end
	-- Adds or removes one of an option (left / right click).
	local function adjust(opt, delta)
		local cur = getN(opt)
		if delta > 0 then
			if not canAdd(opt) then return end
		elseif cur <= 0 then
			return
		end
		local nv = cur + delta
		if counter then
			counts[opt] = nv > 0 and nv or nil
		else
			picked[opt] = nv > 0 or nil
		end
		safe(entry.callback, opt, delta, nv)
		refreshMulti(false)
	end

	-- Builds one "+ name -" row of a counter dropdown.
	local function stepRow(menu, opt, i, animate, step, di)
		local n, lim = getN(opt), limitOf(opt)
		local on = n > 0
		local o = new("TextButton", {
			Name = "Option", LayoutOrder = i, Size = UDim2.new(1, 0, 0, itemH - 2), ZIndex = 51,
			AutoButtonColor = false, Text = "", BorderSizePixel = 0, ClipsDescendants = true,
			BackgroundColor3 = MENU_BG, BackgroundTransparency = animate and 1 or 0,
		}, menu)
		corner(o, UDim.new(0, 10))
		-- the row fills up (left to right) the closer the number gets to its limit
		local frac = on and 1 or 0
		if lim ~= math.huge and lim > 0 then frac = math.min(n / lim, 1) end
		local fill = new("Frame", {
			Size = UDim2.new(frac, 0, 1, 0), BackgroundColor3 = SEL_BG, BorderSizePixel = 0, ZIndex = 51,
			BackgroundTransparency = animate and 1 or 0,
		}, o)
		corner(fill, UDim.new(0, 10))

		local plusT = canAdd(opt) and 0 or 0.65
		local minusT = on and 0 or 0.65
		-- Builds the + or - button of a row.
		local function stepBtn(sym, side)
			local b = new("TextButton", {
				AnchorPoint = Vector2.new(side, 0.5), Position = UDim2.new(side, side == 0 and 5 or -5, 0.5, 0),
				Size = UDim2.fromOffset(28, itemH - 12), BackgroundColor3 = C.iconBg, Text = sym,
				TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamBold, AutoButtonColor = true, ZIndex = 54,
				BackgroundTransparency = animate and 1 or 0, TextTransparency = animate and 1 or (side == 0 and plusT or minusT),
			}, o)
			corner(b, UDim.new(0, 7))
			return b
		end
		local plus, minus = stepBtn("+", 0), stepBtn("-", 1)

		local cntW = counter and 58 or 22
		local lbl = new("TextLabel", {
			Position = UDim2.fromOffset(animate and 52 or 40, 0), Size = UDim2.new(1, -(40 + 38 + cntW), 1, 0), ZIndex = 52,
			BackgroundTransparency = 1, Text = tostring(opt), TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = on and Color3.new(1, 1, 1) or C.sub,
			Font = on and Enum.Font.GothamMedium or Enum.Font.Gotham,
			TextTransparency = animate and 1 or 0,
		}, o)
		local cText = ""
		if counter then
			cText = (lim == math.huge) and tostring(n) or (n .. "/" .. lim)
		elseif on then
			cText = "✓"
		end
		local cnt = new("TextLabel", {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -38, 0.5, 0), Size = UDim2.fromOffset(cntW, itemH - 12),
			BackgroundTransparency = 1, Text = cText, TextSize = 14, Font = Enum.Font.GothamMedium, ZIndex = 52,
			TextXAlignment = Enum.TextXAlignment.Right, TextTransparency = animate and 1 or 0,
			TextColor3 = (n > lim) and Color3.fromRGB(255, 130, 130) or (on and C.iconFg or C.sub),
		}, o)

		if animate then
			task.delay(math.min(((di or i) - 1) * (step or 0.03), 0.45), function()
				if not o.Parent then return end
				tweenX(o, { BackgroundTransparency = 0 }, 0.2)
				tweenX(fill, { BackgroundTransparency = 0 }, 0.2)
				tweenX(lbl, { TextTransparency = 0, Position = UDim2.fromOffset(40, 0) }, 0.3,
					Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				tweenX(cnt, { TextTransparency = 0 }, 0.2)
				tweenX(plus, { BackgroundTransparency = 0, TextTransparency = plusT }, 0.2)
				tweenX(minus, { BackgroundTransparency = 0, TextTransparency = minusT }, 0.2)
			end)
		end
		o.MouseEnter:Connect(function()
			if not on then tweenX(o, { BackgroundColor3 = HOVER_BG }, 0.1) end
		end)
		o.MouseLeave:Connect(function()
			if not on then tweenX(o, { BackgroundColor3 = MENU_BG }, 0.15) end
		end)
		o.MouseButton1Click:Connect(function() adjust(opt, 1) end)    -- left click  = add
		o.MouseButton2Click:Connect(function() adjust(opt, -1) end)   -- right click = reduce
		plus.MouseButton1Click:Connect(function() adjust(opt, 1) end)
		minus.MouseButton1Click:Connect(function() adjust(opt, -1) end)
	end

	-- (re)builds the option buttons inside the menu; animate = fade + slide in one after the other
	local function addItems(menu, animate, step)
		for _, c in ipairs(menu:GetChildren()) do
			if c:IsA("GuiButton") or c.Name == "NoResults" then c:Destroy() end
		end
		local needle = searchText:lower()
		local shown = 0
		for i, opt in ipairs(options) do
			local visible = needle == "" or tostring(opt):lower():find(needle, 1, true) ~= nil   -- plain, case-insensitive "contains"
			if visible then shown = shown + 1 end
			local selected
			if multi then
				if opt == clearOpt then
					if entry.isClearActive then selected = entry.isClearActive() == true else selected = not anyOn() end
				else
					selected = isOn(opt)
				end
			else
				selected = (opt == current)
			end
			if not visible then
				-- hidden by the search
			elseif multi and opt ~= clearOpt then
				stepRow(menu, opt, i, animate, step, shown)
			else
			-- entry.isDisabled(option) = true -> the option is grey and can't be picked
			local disabled = (not multi) and (not selected) and entry.isDisabled ~= nil and entry.isDisabled(opt) == true
			local o = new("TextButton", {
				Name = "Option", LayoutOrder = i, Size = UDim2.new(1, 0, 0, itemH - 2), ZIndex = 51,
				AutoButtonColor = false, Text = "", BorderSizePixel = 0,
				BackgroundColor3 = selected and SEL_BG or MENU_BG,
				BackgroundTransparency = animate and 1 or 0,
			}, menu)
			corner(o, UDim.new(0, 8))
			local lbl = new("TextLabel", {
				Position = UDim2.fromOffset(animate and 32 or 14, 0), Size = UDim2.new(1, -44, 1, 0), ZIndex = 52,
				BackgroundTransparency = 1, Text = tostring(opt), TextSize = 16,
				TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = selected and Color3.new(1, 1, 1) or (disabled and Color3.fromRGB(80, 80, 80) or C.sub),
				Font = selected and Enum.Font.GothamMedium or Enum.Font.Gotham,
				TextTransparency = animate and 1 or 0,
			}, o)
			local bar, chk
			if selected then
				bar = new("Frame", {
					AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 4, 0.5, 0), Size = UDim2.new(0, 3, 0.55, 0),
					BackgroundColor3 = C.accent, BorderSizePixel = 0, ZIndex = 52,
					BackgroundTransparency = animate and 1 or 0,
				}, o)
				corner(bar, UDim.new(1, 0))
				chk = new("TextLabel", {
					AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(20, 20),
					BackgroundTransparency = 1, Text = "✓", TextSize = 16, Font = Enum.Font.GothamBold,
					TextColor3 = C.iconFg, ZIndex = 52, TextTransparency = animate and 1 or 0,
				}, o)
			end
			if animate then
				task.delay(math.min((shown - 1) * (step or 0.03), 0.45), function()
					if not o.Parent then return end
					tweenX(o, { BackgroundTransparency = 0 }, 0.2)
					tweenX(lbl, { TextTransparency = 0, Position = UDim2.fromOffset(14, 0) }, 0.3,
						Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
					if bar then tweenX(bar, { BackgroundTransparency = 0 }, 0.2) end
					if chk then tweenX(chk, { TextTransparency = 0 }, 0.2) end
				end)
			end
			o.MouseEnter:Connect(function()
				if disabled then return end
				if not selected then tweenX(o, { BackgroundColor3 = HOVER_BG }, 0.1) end
				tweenX(lbl, { Position = UDim2.fromOffset(19, 0) }, 0.15)
			end)
			o.MouseLeave:Connect(function()
				if disabled then return end
				if not selected then tweenX(o, { BackgroundColor3 = MENU_BG }, 0.15) end
				tweenX(lbl, { Position = UDim2.fromOffset(14, 0) }, 0.15)
			end)
			o.MouseButton1Click:Connect(function()
				if disabled then return end
				if multi then -- tick / un-tick, keep the menu open
					if opt == clearOpt then
						for k in pairs(picked) do picked[k] = nil end
						for k in pairs(counts) do counts[k] = nil end
					else
						picked[opt] = (not picked[opt]) or nil
					end
					safe(entry.callback, opt)
					refreshMulti()
					return
				end
				if closeOpenDropdown then closeOpenDropdown() end
				choose(opt, true)
			end)
			end
		end
		if shown == 0 and needle ~= "" then
			new("TextLabel", {
				Name = "NoResults", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, itemH - 2), ZIndex = 52, BackgroundTransparency = 1,
				Text = "No results", TextSize = 15, Font = Enum.Font.Gotham, TextColor3 = C.sub,
			}, menu)
		end
	end

	refreshMulti = function(quiet)
		local sum = summary()
		current = sum
		if txt.Text ~= sum then setText(sum) end
		if not quiet then pulse() end
		if ui and ui.menu and ui.menu.Parent then -- rebuild the ticks, keep the scroll position
			local menu, keep = ui.menu, ui.menu.CanvasPosition
			addItems(menu, false)
			task.spawn(function()
				task.wait()
				if menu.Parent then menu.CanvasPosition = keep end
			end)
		end
	end

	-- Opens the dropdown menu (closes any other open one first).
	local function openDropdown()
		if closeOpenDropdown then closeOpenDropdown() end
		isOpen = true
		if entry.onOpen then safe(entry.onOpen) end   -- lets the script refresh the options right before the menu shows

		local pos, anchorY, h = menuLayout()
		local catcher = new("TextButton", {
			Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundTransparency = 1, Text = "",
			AutoButtonColor = false, ZIndex = 49, Active = true,
		}, window)
		local menu = new("ScrollingFrame", {
			AnchorPoint = Vector2.new(0, anchorY),
			Position = UDim2.fromOffset(pos.X, pos.Y + (anchorY == 0 and -8 or 8)),
			Size = UDim2.fromOffset(W, 0), ZIndex = 50,
			BackgroundColor3 = MENU_BG, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
			ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, window)
		corner(menu, UDim.new(0, 10))
		local mStroke = stroke(menu, C.stroke, 1, 1)
		new("UIPadding", { PaddingTop = UDim.new(0, 4 + SEARCH_H), PaddingBottom = UDim.new(0, 4),
			PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, menu)
		new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, menu)
		ui = { menu = menu }

		-- search box: stays at the top of the menu (the menu grows / scrolls underneath it). Type to show only the options whose name contains the letters.
		searchText = ""
		local box = new("TextBox", {
			Name = "Search", Size = UDim2.fromOffset(W - 8, SEARCH_H - 6), BackgroundColor3 = FIELD, BorderSizePixel = 0, ZIndex = 60,
			Text = "", PlaceholderText = "Search...", PlaceholderColor3 = C.sub, TextColor3 = C.text, ClearTextOnFocus = false,
			TextSize = 15, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, Visible = false,
		}, window)
		corner(box, UDim.new(0, 8))
		new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
		local follow
		follow = game:GetService("RunService").RenderStepped:Connect(function()   -- keeps the box on the top edge while the menu animates
			if not menu.Parent or not box.Parent then follow:Disconnect() return end
			local sc = uiScale.Scale
			local rel = (menu.AbsolutePosition - window.AbsolutePosition) / sc
			box.Position = UDim2.fromOffset(rel.X + 4, rel.Y + 4)
			box.Visible = menu.AbsoluteSize.Y / sc > SEARCH_H + 6 and menu.BackgroundTransparency < 0.9
		end)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if box.Text == searchText then return end
			searchText = box.Text
			if menu.Parent then
				addItems(menu, false)
				menu.CanvasPosition = Vector2.zero
			end
		end)
		task.delay(0.15, function()   -- on a PC you can just start typing; on touch the keyboard only opens when you tap the box
			if box.Parent and UserInputService.KeyboardEnabled then pcall(function() box:CaptureFocus() end) end
		end)

		addItems(menu, true, 0.03)

		-- the menu grows out of the field
		tweenX(menu, {
			Size = UDim2.fromOffset(W, h), Position = UDim2.fromOffset(pos.X, pos.Y), BackgroundTransparency = 0,
		}, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		tweenX(mStroke, { Transparency = 0 }, 0.25)
		tweenX(chev, { Rotation = 180, Position = CHEV_REST }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		tweenX(btn, { BackgroundColor3 = FIELD_HOVER }, 0.15)
		tweenX(st, { Color = C.accent }, 0.2)

		closeOpenDropdown = function()
			closeOpenDropdown = nil
			isOpen = false
			ui = nil
			catcher:Destroy()
			if follow then follow:Disconnect() end
			pcall(function() box:ReleaseFocus() end)
			box:Destroy()
			searchText = ""

			tweenX(chev, { Rotation = 0 }, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			tweenX(btn, { BackgroundColor3 = FIELD }, 0.2)
			tweenX(st, { Color = C.stroke }, 0.25)

			-- fade the items, then fold the menu back into the field
			for _, d in ipairs(menu:GetDescendants()) do
				if d:IsA("TextLabel") then
					tweenX(d, { TextTransparency = 1 }, 0.12)
				elseif d:IsA("GuiObject") then
					tweenX(d, { BackgroundTransparency = 1 }, 0.12)
				end
			end
			tweenX(mStroke, { Transparency = 1 }, 0.16)
			tweenX(menu, {
				Size = UDim2.fromOffset(W, 0), BackgroundTransparency = 1,
				Position = UDim2.fromOffset(pos.X, pos.Y + (anchorY == 0 and -8 or 8)),
			}, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.delay(0.22, function() menu:Destroy() end)
		end
		catcher.MouseButton1Click:Connect(function() if closeOpenDropdown then closeOpenDropdown() end end)
	end
	btn.MouseButton1Click:Connect(openDropdown)

	-- called by scripts after they edit the options table: updates the shown text, the open menu and plays a glow
	entry._refreshMulti = function(quiet) if refreshMulti then refreshMulti(quiet) end end
	entry._refresh = function(selectOpt)
		local sig = table.concat(options, "\n")
		local changed = sig ~= lastSig
		lastSig = sig
		if selectOpt ~= nil and selectOpt ~= current then
			current = selectOpt
			setText(selectOpt)
		end
		if changed then
			pulse()
			if ui and ui.menu and ui.menu.Parent then
				-- the menu is open right now: rebuild the items and resize it smoothly
				local pos, anchorY, h = menuLayout()
				ui.menu.AnchorPoint = Vector2.new(0, anchorY)
				addItems(ui.menu, true, 0.015)
				tweenX(ui.menu, { Size = UDim2.fromOffset(W, h), Position = UDim2.fromOffset(pos.X, pos.Y) },
					0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			end
		end
	end

	register(entry, {
		type = "dropdown",
		get = function()
			if counter then
				local l = {}
				for _, o in ipairs(pickedList()) do l[#l + 1] = o .. "=" .. counts[o] end
				return table.concat(l, "|")
			end
			if multi then return table.concat(pickedList(), "|") end -- "" = nothing ticked
			return current
		end,
		set = function(v)
			if counter then
				for k in pairs(counts) do counts[k] = nil end
				for part in tostring(v):gmatch("[^|]+") do
					local name, n = part:match("^(.*)=(%d+)$")
					if name and table.find(options, name) and name ~= clearOpt then counts[name] = tonumber(n) end
				end
				refreshMulti()
				safe(entry.callback, nil)
				return
			end
			if multi then
				for k in pairs(picked) do picked[k] = nil end
				for name in tostring(v):gmatch("[^|]+") do
					if name ~= clearOpt and table.find(options, name) then picked[name] = true end
				end
				refreshMulti()
				safe(entry.callback, nil)
				return
			end
			if table.find(options, v) and v ~= current then choose(v, true) end
		end,
	})
end

---------------------------------------------------------------- input
local function buildInput(row, entry)
	local W, H = 220, 42
	local IDLE_STROKE = C.stroke
	local lastSubmitted = entry.default ~= nil and tostring(entry.default) or ""

	local box = new("TextBox", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(RIGHT_X, 42), Size = UDim2.fromOffset(W, H),
		BackgroundColor3 = FIELD, BorderSizePixel = 0, ClearTextOnFocus = false,
		Text = lastSubmitted,
		PlaceholderText = entry.placeholder or "Type here...", PlaceholderColor3 = Color3.fromRGB(109, 109, 109),
		TextColor3 = C.text, TextSize = 16, Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	corner(box, UDim.new(0, 14))
	new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, box)
	local st = stroke(box, IDLE_STROKE, 1)

	if entry.numeric then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			local cleaned = (box.Text:gsub("[^%d%.%-]", ""))
			if cleaned ~= box.Text then box.Text = cleaned end
		end)
	end

	-- Flashes the outline of the box (green = ok, grey = failed).
	local function flash(color)
		st.Color = color
		task.delay(0.6, function()
			if alive and not box:IsFocused() then tween(st, { Color = IDLE_STROKE }, 0.25) end
		end)
	end

	-- Reads the box text and sends it to the entry's callback.
	local function submit()
		local value = box.Text
		if entry.numeric then
			value = tonumber(value)
			if not value then flash(RUN_FAIL); return false end
		end
		lastSubmitted = box.Text
		if entry.clearOnSubmit then box.Text = "" end
		flash(RUN_OK)
		safe(entry.callback, value)
		return true
	end

	box.Focused:Connect(function() tween(st, { Color = C.accent }) end)
	box.FocusLost:Connect(function() submit() end)

	entry._setText = function(v) box.Text = tostring(v) lastSubmitted = box.Text end   -- scripts can show a value without running the callback
	register(entry, {
		type = "input",
		get = function() return entry.clearOnSubmit and lastSubmitted or box.Text end,
		set = function(v) box.Text = tostring(v); submit() end,
	})
end

---------------------------------------------------------------- page builder
local builders = {
	button = buildButton, toggle = buildToggle, slider = buildSlider, dropdown = buildDropdown,
	input = buildInput, keybind = buildKeybind,
	info = function() end,   -- text-only row (Miscellaneous tab): icon + title + description, no control
	configsave = buildConfigSave, configlist = buildConfigList,
	-- a big custom card (Shop / Collectibles pictures): entry.build(row) draws everything, the row grows by itself
	gallery = function(row, entry)
		for _, c in ipairs(row:GetChildren()) do
			if not (c:IsA("UICorner") or c:IsA("UIStroke")) then c:Destroy() end
		end
		entry._desc = nil
		row.Size = UDim2.fromOffset(1066, entry.height or 300)
		if entry.build then
			local ok, err = pcall(entry.build, row)
			if not ok then warn("[WORST Hub] " .. tostring(entry.name) .. ": " .. tostring(err)) end
		end
	end,
}

-- Builds a tab page from its entries (rows or sub-pages).
local function buildScriptPage(tabName, entries)
	local page = pages[tabName]

	-- builds the rows (one card per entry) inside a scrolling list
	local function buildRows(list, rowEntries, idPrefix)
		for i, entry in ipairs(rowEntries) do
			local row = new("Frame", {
				LayoutOrder = i, Size = UDim2.fromOffset(1066, 84), BackgroundColor3 = C.card, BackgroundTransparency = CARD_T, BorderSizePixel = 0,
			}, list)
			corner(row, UDim.new(0, 20))
			stroke(row, C.stroke, 1.5)

			badge(row, nil, entry.icon or "▶", 48, 42, 48)
			label(row, entry.name or "Unnamed", 92, 30, 19, C.text, Enum.Font.GothamMedium)
			-- kept on the entry so scripts can show live status text here
			local descLabel = label(row, entry.desc or "", 92, 57, 16, C.sub, Enum.Font.Gotham)
			local narrow = entry.type == "dropdown" or entry.type == "keybind" or entry.type == "slider"
			descLabel.Size = UDim2.fromOffset(entry.type == "configsave" and 500 or (entry.type == "info" and 940 or (narrow and 590 or 720)), 24)
			descLabel.TextTruncate = Enum.TextTruncate.AtEnd
			entry._desc = descLabel

			entry._id = idPrefix .. "/" .. tostring(entry.name or i)
			entry._row, entry._list, entry._order = row, list, i
			local build = builders[entry.type or "button"]
			if build then
				build(row, entry)
			else
				warn("[WORST Hub] unknown control type: " .. tostring(entry.type))
			end
		end
	end

	-- Creates a scrolling list for a page.
	local function newList(x, y, w, h, visible)
		local list = new("ScrollingFrame", {
			Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
			ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(),
			ScrollingDirection = Enum.ScrollingDirection.Y, Visible = visible,
		}, page)
		local layout = new("UIListLayout", { Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, list)
		-- the scroll length is set by hand from the rows' real height (the automatic one didn't grow with the big
		-- picture rows of Shop / Collectibles). AbsoluteContentSize is in screen pixels, so the window's scale is taken out.
		local function fitCanvas()
			local scale = (list.AbsoluteSize.Y > 0) and (list.AbsoluteSize.Y / h) or 1
			list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y / scale + 16)
		end
		layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitCanvas)
		list:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCanvas)
		task.defer(fitCanvas)
		return list
	end

	label(page, (tabName == "Main" and SPTS.SPECIAL) and "Special" or tabName, 322, 119, 30, C.text, Enum.Font.GothamBold).RichText = false

	-- Settings: "Reset Script" sits outside the pages, at the far right of the title line
	if tabName == "Settings" and Config.resetEntry then
		local rb = new("TextButton", {
			Name = "ResetScriptButton", AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromOffset(322 + 1084, 133), Size = UDim2.fromOffset(160, 40),
			BackgroundColor3 = RUN_IDLE, AutoButtonColor = false, Text = "Reset Script",
			TextColor3 = Color3.new(1, 1, 1), TextSize = 17, Font = Enum.Font.GothamMedium,
		}, page)
		corner(rb, UDim.new(0, 14))
		Config.polish(rb)
		rb.MouseEnter:Connect(function() tween(rb, { BackgroundColor3 = RUN_HOVER }, 0.12) end)
		rb.MouseLeave:Connect(function() tween(rb, { BackgroundColor3 = RUN_IDLE }, 0.12) end)
		rb.MouseButton1Click:Connect(function()
			flame(rb, 1)
			pcall(Config.resetEntry.run)   -- asks "Reset the Script?" first
		end)
	end

	if entries.pages then
		-- tab with several pages: a row of page buttons, one list per page
		label(page, "Pick a page below.", 322, 149, 19, C.sub, Enum.Font.Gotham)
		frame(page, 322, 179, 1084, 1, C.stroke)

		local PILL_W, PILL_H = 176, 38
		local subLists, subButtons, subStrokes = {}, {}, {}
		local curIdx, slideId = 1, 0
		local SLIDE_W = 1084
		-- Shows one sub-page of a tab.
		local function showPage(idx)
			slideId = slideId + 1
			local my = slideId
			local old = curIdx and subLists[curIdx]
			local dir = (curIdx and idx > curIdx) and 1 or -1   -- going to a later page: new one comes from the right
			for i, list in ipairs(subLists) do
				local on = (i == idx)
				tween(subButtons[i], { BackgroundColor3 = on and SEL_BG or FIELD }, 0.15)
				tween(subStrokes[i], { Color = on and Color3.fromRGB(205, 205, 205) or C.stroke }, 0.15)
				subButtons[i].TextColor3 = on and Color3.new(1, 1, 1) or C.sub
				if not on and list ~= old then list.Visible = false end
			end
			local new_ = subLists[idx]
			if old and old ~= new_ then
				local info = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
				new_.Position = UDim2.fromOffset(322 + dir * SLIDE_W, 250)
				new_.Visible = true
				TweenService:Create(new_, info, { Position = UDim2.fromOffset(322, 250) }):Play()
				TweenService:Create(old, info, { Position = UDim2.fromOffset(322 - dir * SLIDE_W, 250) }):Play()
				task.delay(0.36, function()
					if slideId == my and old.Parent then old.Visible = false end
				end)
			else
				new_.Position = UDim2.fromOffset(322, 250)
				new_.Visible = true
			end
			curIdx = idx
		end

		-- the row of page buttons scrolls sideways: mouse wheel DOWN = to the right, wheel UP = to the left (drag works too).
		-- It only moves when the buttons are wider than the row (many pages).
		local BAR_PAD, BAR_W = 3, 1090
		local bar = new("ScrollingFrame", {
			Name = "PageBar", Position = UDim2.fromOffset(322 - BAR_PAD, 193), Size = UDim2.fromOffset(BAR_W, PILL_H + 12),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = Color3.fromRGB(110, 110, 110),
			ScrollingDirection = Enum.ScrollingDirection.X, ElasticBehavior = Enum.ElasticBehavior.Never,
			CanvasSize = UDim2.fromOffset(BAR_PAD * 2 + #entries.pages * (PILL_W + 10) - 10, 0),
		}, page)
		local barMax = math.max(bar.CanvasSize.X.Offset - BAR_W, 0)
		local barGoal, barWheelAt = 0, 0
		-- Moves the sub-page highlight bar to x.
		local function barTo(x)
			TweenService:Create(bar, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CanvasPosition = Vector2.new(math.clamp(x, 0, barMax), 0) }):Play()
		end
		if barMax > 0 then
			connect(UserInputService.InputChanged, function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseWheel then return end
				local c = bar
				while c and c ~= gui do   -- the page / tab / window must be showing
					if c:IsA("GuiObject") and not c.Visible then return end
					c = c.Parent
				end
				local m = UserInputService:GetMouseLocation()
				local ap, as = bar.AbsolutePosition, bar.AbsoluteSize
				if m.X < ap.X or m.X > ap.X + as.X or m.Y < ap.Y or m.Y > ap.Y + as.Y then return end
				if os.clock() - barWheelAt > 0.3 then barGoal = bar.CanvasPosition.X end   -- (a fresh scroll starts from where the row is)
				barWheelAt = os.clock()
				barGoal = math.clamp(barGoal - input.Position.Z * 150, 0, barMax)   -- wheel down gives Z < 0 -> goes right
				barTo(barGoal)
			end)
		end
		for i, sp in ipairs(entries.pages) do
			local btn = new("TextButton", {
				Name = (sp.name or "Page") .. "PageButton",
				Position = UDim2.fromOffset(BAR_PAD + (i - 1) * (PILL_W + 10), 3), Size = UDim2.fromOffset(PILL_W, PILL_H),
				BackgroundColor3 = (i == 1) and SEL_BG or FIELD, AutoButtonColor = false,
				Text = sp.name or ("Page " .. i), TextColor3 = (i == 1) and Color3.new(1, 1, 1) or C.sub,
				TextSize = 16, Font = Enum.Font.GothamMedium,
			}, bar)
			corner(btn, UDim.new(0, 14))
			subStrokes[i] = stroke(btn, (i == 1) and Color3.fromRGB(205, 205, 205) or C.stroke, 1)
			btn.MouseEnter:Connect(function() if curIdx ~= i then tween(btn, { BackgroundColor3 = FIELD_HOVER }, 0.12) end end)
			btn.MouseLeave:Connect(function() if curIdx ~= i then tween(btn, { BackgroundColor3 = FIELD }, 0.12) end end)
			btn.MouseButton1Click:Connect(function()
				showPage(i)
				-- a button that is half outside the row slides fully into view
				local bx, cur = BAR_PAD + (i - 1) * (PILL_W + 10), bar.CanvasPosition.X
				if bx < cur + BAR_PAD then barTo(bx - BAR_PAD)
				elseif bx + PILL_W > cur + BAR_W - BAR_PAD then barTo(bx + PILL_W + BAR_PAD - BAR_W) end
			end)
			subButtons[i] = btn

			local list = newList(322, 250, 1084, 590, i == 1)
			subLists[i] = list
			buildRows(list, sp.entries or {}, tabName .. "/" .. tostring(sp.name or i))
		end
	else
		local SUBTITLES = { Main = "Pick what you train most - Auto Train follows it.", Stats = "Buy stat multipliers in your own priority order.", Hunt = "Auto Kill NPCs for shards or their items, and Auto Trade.", Players = "Spectate or teleport to anyone in the server." }   -- tabName -> subtitle text
		label(page, SUBTITLES[tabName] or "Press a button to run its script.", 322, 149, 19, C.sub, Enum.Font.Gotham)
		frame(page, 322, 179, 1084, 1, C.stroke)
		local plist = newList(322, 201, 1084, 640, true)
		Config.pageLists[tabName] = plist
		buildRows(plist, entries, tabName)
	end
end

---------------------------------------------------------------- save configuration (auto-loaded on execute)
-- the value that gets SAVED for a control: normally what it shows now, but
function Config.val(id, c)
	local o = Config.override[id]
	if o ~= nil then return o end
	return c.get()
end

-- Collects every saved control value into a table.
function Config.collect()
	local data = {
		version = 1, saved = os.time(),
		toggles = {}, sliders = {}, dropdowns = {}, inputs = {}, buttons = {},
	}
	for id, c in pairs(controls) do
		local v = Config.val(id, c)
		if c.type == "toggle" then data.toggles[id] = v
		elseif c.type == "slider" then data.sliders[id] = v
		elseif c.type == "dropdown" then data.dropdowns[id] = v
		elseif c.type == "input" then data.inputs[id] = v
		end
	end
	return data
end

-- Saves the configuration (config.json).
function Config.save(silent)
	Store.write("config.json", HttpService:JSONEncode(Config.collect()))
	if not silent then print("[WORST Hub] Configuration saved.") end
end

-- a text fingerprint of every saved control, used by Auto Save to notice changes
function Config.signature()
	local keys = {}
	for id, c in pairs(controls) do keys[#keys + 1] = id .. "=" .. tostring(Config.val(id, c)) end
	table.sort(keys)
	return table.concat(keys, "|")
end

---- named configurations (the Configuration List on the Settings tab)
Config.index = {}      -- { { name = "...", file = "cfg_....json" }, ... }
Config.auto = false    -- Auto Save Configuration toggle
Config.ready = false   -- true once the saved configuration has been loaded (Auto Save never writes before that)
local INDEX_FILE = "configs_index.json"

-- Loads the list of named configurations.
function Config.loadIndex()
	Config.index = {}
	local raw = Store.read(INDEX_FILE)
	if not raw then return end
	local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if ok and type(data) == "table" then
		for _, it in ipairs(data) do
			if type(it) == "table" and type(it.name) == "string" and type(it.file) == "string" then
				table.insert(Config.index, { name = it.name, file = it.file })
			end
		end
	end
end

-- Saves the list of named configurations.
function Config.saveIndex()
	Store.write(INDEX_FILE, HttpService:JSONEncode(Config.index))
end

-- Finds a named configuration.
function Config.find(name)
	for _, it in ipairs(Config.index) do
		if it.name:lower() == tostring(name):lower() then return it end
	end
end

-- Saves the current settings under a name.
function Config.saveNamed(name)
	name = trim(tostring(name or "")):sub(1, 40)
	if name == "" then
		local n = #Config.index + 1
		while Config.find("Config " .. n) do n = n + 1 end
		name = "Config " .. n
	end
	local item = Config.find(name)
	if not item then
		item = { name = name, file = "cfg_" .. os.time() .. math.random(100, 999) .. ".json" }
		table.insert(Config.index, item)
	end
	Store.write(item.file, HttpService:JSONEncode(Config.collect()))
	Config.saveIndex()
	if Config.refreshList then Config.refreshList() end
	print("[WORST Hub] Configuration '" .. name .. "' saved.")
	return name
end

-- Loads a named configuration.
function Config.loadNamed(name)
	local item = Config.find(name)
	if not item then return false end
	local raw = Store.read(item.file)
	if not raw then return false end
	local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok or type(data) ~= "table" then return false end
	Config.apply(data)
	print("[WORST Hub] Configuration '" .. item.name .. "' loaded.")
	return true
end

-- Deletes a named configuration.
function Config.delete(name)
	for i, it in ipairs(Config.index) do
		if it.name == name then
			table.remove(Config.index, i)
			if hasFiles and typeof(delfile) == "function" then pcall(delfile, STORE_DIR .. "/" .. it.file) end
			break
		end
	end
	Config.saveIndex()
	if Config.refreshList then Config.refreshList() end
end

-- Auto Save Configuration toggle
function Config.setAuto(on)
	Config.auto = on == true
	if not alive then return end        -- the hub is closing: don't touch the saved state
	Store.write("autosave.txt", on and "1" or "0")
	Config.lastSig = nil                -- save the current state on the next tick
end

-- Starts the auto-save loop (saves when something changed).
function Config.startAutoSave()
	task.spawn(function()
		while alive do
			if Config.auto and Config.ready then
				local ok, sig = pcall(Config.signature)
				if ok and sig ~= Config.lastSig then
					Config.lastSig = sig
					pcall(Config.save, true)
				end
			end
			task.wait(1)
		end
	end)
end

-- Applies a saved configuration to the controls.
function Config.apply(data)
	Config.applying = true   -- (controls can tell a config load apart from a click)
	-- Settings are saved under their full path ("Main/Train/Auto Train"). When a tab or page gets renamed the path changes,
	-- so a saved value whose path isn't found is matched by the setting's own name ("Auto Train") instead,
	-- as long as only one setting has that name.
	local byName, dup = {}, {}
	for id in pairs(controls) do
		local nm = tostring(id):match("[^/]+$") or tostring(id)
		if byName[nm] then dup[nm] = true else byName[nm] = id end
	end
	local function find(id)
		if controls[id] then return controls[id] end
		local nm = tostring(id):match("[^/]+$")
		if nm and byName[nm] and not dup[nm] then return controls[byName[nm]] end
	end
	-- Applies one group (toggles, sliders ...) of a saved configuration.
	local function apply(group, kind)
		-- "Main Train" first: the Sub Train list depends on it (loaded before it, a saved Sub Train could be skipped)
		local ids = {}
		for id in pairs(data[group] or {}) do ids[#ids + 1] = id end
		local function first(id) return (tostring(id):match("[^/]+$") == "Main Train") and 0 or 1 end
		table.sort(ids, function(a, b)
			if first(a) ~= first(b) then return first(a) < first(b) end
			return tostring(a) < tostring(b)
		end)
		for _, id in ipairs(ids) do
			local v = data[group][id]
			local c = find(id)
			if c and c.type == kind then safe(c.set, v) end
		end
	end
	apply("dropdowns", "dropdown")
	apply("sliders", "slider")
	apply("inputs", "input")
	apply("toggles", "toggle")
	Config.applying = false
	-- buttons are never re-fired from a saved configuration (old files may still list some: ignored)
end

-- Loads the saved configuration at start.
function Config.autoLoad()
	local autoOn = true   -- Auto Save is always on at execute
	local raw = autoOn and Store.read("config.json")
	if raw then
		local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
		if ok and type(data) == "table" then
			Config.apply(data)
			print("[WORST Hub] Saved configuration loaded automatically.")
		else
			warn("[WORST Hub] Saved configuration is unreadable, skipping auto-load.")
		end
	end
	Config.ready = true
	pcall(function() Config.lastSig = Config.signature() end)
end

Config.startAutoSave()

for tabName, entries in pairs(TAB_SCRIPTS) do
	if pages[tabName] and tabName ~= "Home" then   -- empty tabs still get their title and subtitle
		buildScriptPage(tabName, entries)
	end
end
-- Home tab: welcome card, Discord button, 4 cards on the right
do
	local page = pages["Home"]
	local DISCORD_LINK = "https://discord.gg/uron"   -- put your Discord invite here

	-- HOME IMAGES: put an image in the big center card (hero) and the four right cards (box1 - box4).
	-- Each value can be:  a Roblox image id ("rbxassetid://123456789" or just 123456789)
	--                 or  a direct image link ("https://.../picture.png" - downloaded once, needs writefile + getcustomasset)
	-- Leave "" to keep the normal card.
	local HOME_IMAGES = {
		hero = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",
		box1 = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",
		box2 = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",
		box3 = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",
		box4 = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",
		discord = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcRzjD6OIEIALJ0Q0TgFK3aDYZZhwlio0q1mK_NWQcUDgGoq5W1d6BerxHg&s=10",   -- the Discord button (bottom left)
	}
	local HOME_IMAGE_KEEP_TEXT = { discord = true }   -- cards that keep their text / JOIN button on top of the image even when HOME_IMAGE_HIDE_TEXT is true
	local HOME_IMAGE_HIDE_TEXT = true  -- true = image only (text hidden) | false = keep the text on top of the image
	local HOME_IMAGE_DIM = 0.6         -- only used when text is kept: 0 = very dark layer, 1 = no dark layer
	if page then
		label(page, "Home", 322, 119, 30, C.text, Enum.Font.GothamBold)
		local welcomeLbl = label(page, "Welcome back, " .. player.DisplayName, 322, 149, 19, C.sub, Enum.Font.Gotham)
		welcomeLbl.RichText = false
		if FX.names then FX.names.add(welcomeLbl, "Welcome back, " .. player.DisplayName, "Welcome back") end
		frame(page, 322, 179, 1084, 1, C.stroke)

		-- a card with a soft gradient and an accent strip on the left
		local function panel(x, y, w, h, className)
			local f = new(className or "Frame", {
				Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
				BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = CARD_T, BorderSizePixel = 0,
			}, page)
			if className == "TextButton" then f.Text = "" f.AutoButtonColor = false end
			corner(f, UDim.new(0, 16))
			ashStroke(stroke(f, Color3.new(1, 1, 1), 3, 0.05))
			new("UIGradient", {
				Color = ColorSequence.new(Color3.fromRGB(34, 34, 34), Color3.fromRGB(10, 10, 10)), Rotation = 125,
			}, f)
			local strip = frame(f, 0, 18, 4, h - 36, C.accent)
			corner(strip, UDim.new(1, 0))
			return f
		end

		-- turns whatever the person typed into something an ImageLabel can show (downloads links once)
		local function resolveImage(src)
			src = tostring(src or ""):gsub("^%s+", ""):gsub("%s+$", "")
			if src == "" then return nil end
			if tonumber(src) then return "rbxassetid://" .. src end
			if src:find("^rbxassetid://") or src:find("^rbxasset://") or src:find("^rbxthumb://") then return src end
			local id = src:match("roblox%.com/asset/?%?id=(%d+)")
			if id then return "rbxassetid://" .. id end
			if src:find("^https?://") then
				local getAsset = getcustomasset or getsynasset
				if not (hasFiles and getAsset) then
					warn("[WORST Hub] Home image links need writefile + getcustomasset - use a Roblox image id instead.")
					return nil
				end
				local hash = 5381
				for i = 1, #src do hash = (hash * 33 + src:byte(i)) % 4294967296 end
				local path = STORE_DIR .. "/home_" .. hash .. ".png"
				if not isfile(path) then
					local ok, data = pcall(function() return game:HttpGet(src) end)
					if ok and type(data) == "string" and #data > 100 then
						pcall(function()
							if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder(STORE_DIR) then makefolder(STORE_DIR) end
							writefile(path, data)
						end)
					else
						warn("[WORST Hub] Couldn't download the home image: " .. src)
						return nil
					end
				end
				local okA, asset = pcall(getAsset, path)
				if okA then return asset end
				return nil
			end
			warn("[WORST Hub] Unknown home image value: " .. src)
			return nil
		end

		-- puts the picture inside a card (rounded, behind the text)
		local function applyImage(card, key)
			local src = HOME_IMAGES[key]
			if not src or src == "" then return end
			task.spawn(function()
				local asset = resolveImage(src)
				if not (asset and alive and card.Parent) then return end
				local img = new("ImageLabel", {
					Name = "HomeImage", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = asset,
					ScaleType = Enum.ScaleType.Crop, ZIndex = 0, BorderSizePixel = 0,
				}, card)
				corner(img, UDim.new(0, 16))
				if HOME_IMAGE_HIDE_TEXT and not HOME_IMAGE_KEEP_TEXT[key] then
					for _, ch in ipairs(card:GetChildren()) do
						if ch:IsA("GuiObject") and ch ~= img then ch.Visible = false end
					end
				else
					corner(new("Frame", {
						Name = "HomeImageDim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
						BackgroundTransparency = HOME_IMAGE_DIM, BorderSizePixel = 0, ZIndex = 0,
					}, card), UDim.new(0, 16))
				end
			end)
		end

		-- cards that slide in: left side from the left, right column from the right
		local slideLeft, slideRight = {}, {}

		-- welcome card (left)
		local hero = panel(322, 201, 520, 420)
		slideLeft[#slideLeft + 1] = hero
		-- ---------------------------------------------------------------- PLAYER STATUS card: your SPTS stats
		-- Same tiles as before, now filled with your 5 stats (read from the game's own labels by SPTS.read, nothing is changed).
		-- LIVE STATUS shows how much each stat went up per minute (measured over the last minute).
		do
			local TILE_W, TILE_H, GAP, X0, Y0 = 226, 56, 12, 28, 52
			local valueLbl = {}
			local capLbl = {}
			local function tile(key, caption, col, row)
				local x = X0 + col * (TILE_W + GAP)
				local y = Y0 + row * (TILE_H + 8)
				local f = frame(hero, x, y, TILE_W, TILE_H, Color3.fromRGB(26, 26, 26), 0.35)
				corner(f, UDim.new(0, 12))
				stroke(f, Color3.fromRGB(95, 95, 95), 1, 0.2)
				local cap = label(f, caption, 14, 14, 12, C.sub, Enum.Font.GothamMedium)
				cap.Size = UDim2.fromOffset(TILE_W - 24, 18)
				cap.RichText = false
				capLbl[key] = cap
				local v = label(f, "--", 14, 37, 22, Color3.new(1, 1, 1), Enum.Font.GothamBold)
				v.Size = UDim2.fromOffset(TILE_W - 24, 28)
				v.RichText = false
				v.TextTruncate = Enum.TextTruncate.AtEnd
				valueLbl[key] = v
			end
			local title = label(hero, "PLAYER STATUS", X0, 30, 15, Color3.new(1, 1, 1), Enum.Font.GothamBold)
			title.RichText = false
			local live = label(hero, "", 520 - X0, 30, 13, C.sub, Enum.Font.Gotham, Enum.TextXAlignment.Right)
			live.RichText = false
			live.Size = UDim2.fromOffset(260, 20)

			-- 5 stats, then 3 extra tiles (4 rows x 2 columns, like before)
			for i, st in ipairs(SPTS.STATS) do
				tile(st.key, st.caption, (i - 1) % 2, math.floor((i - 1) / 2))
			end
			tile("total", "ALL STATS ADDED", 1, 2)
			tile("rep", "REPUTATION", 0, 3)
			tile("aura", "CLOSEST NEXT AURA", 1, 3)

			frame(hero, X0, 312, 520 - 2 * X0, 1, C.stroke)
			local recCap = label(hero, "LIVE STATUS", X0, 328, 12, C.sub, Enum.Font.GothamBold)
			recCap.RichText = false
			local recTxt = label(hero, "Reading your stats...", X0, 330, 16, C.text, Enum.Font.Gotham)
			recTxt.Size = UDim2.fromOffset(520 - 2 * X0, 72)
			recTxt.RichText = false
			recTxt.TextWrapped = true
			recTxt.TextYAlignment = Enum.TextYAlignment.Top
			recTxt.AnchorPoint = Vector2.new(0, 0)
			recTxt.Position = UDim2.fromOffset(X0, 342)

			local WINDOW = 60      -- seconds used for "per minute"
			local hist = {}        -- stat key -> { { time, value }, ... }
			task.spawn(function()
				while alive and hero.Parent do
					local now = os.clock()
					local total, readAny, measuring = 0, false, false
					local gains, bestAura = {}, nil
					for _, st in ipairs(SPTS.STATS) do
						local okR, cur, goal, pct = pcall(SPTS.read, st)
						if not okR then cur, goal, pct = nil, nil, nil end
						if cur then
							readAny = true
							total = total + cur
							local h = hist[st.key] or {}
							hist[st.key] = h
							h[#h + 1] = { now, cur }
							while #h > 2 and now - h[1][1] > WINDOW do table.remove(h, 1) end
							local span = now - h[1][1]
							if span >= 5 then
								local perMin = math.max((cur - h[1][2]) / span * 60, 0)
								gains[#gains + 1] = st.short .. " +" .. SPTS.fmt(perMin)
							else
								measuring = true
							end
						end
						if pct and (not bestAura or pct > bestAura.pct) then
							bestAura = { pct = pct, name = st.short, goal = goal }
						end
						if page.Visible then
							local okM, mult = pcall(SPTS.mult, st)
							capLbl[st.key].Text = st.caption .. ((okM and mult) and ("  " .. mult) or "")
							valueLbl[st.key].Text = cur and SPTS.fmt(cur) or "--"
						end
					end
					if page.Visible then
						valueLbl.total.Text = readAny and SPTS.fmt(total) or "--"
						local okRep, rep = pcall(SPTS.rep)
						valueLbl.rep.Text = (okRep and rep) or "--"
						valueLbl.aura.Text = bestAura and ("%s %s%% (%s)"):format(bestAura.name, tostring(bestAura.pct), SPTS.fmt(bestAura.goal)) or "--"
						-- the leg weight advice (only when Main Train is Movement Speed or Jump Power)
						local legLine
						if SPTS.mainTrain == "Movement Speed" or SPTS.mainTrain == "Jump Power" then
							local okA, a = pcall(SPTS.legAdvice)
							if okA and a then legLine = a.short end
						end
						local txt
						if not readAny then
							txt = "Can't read your stats yet. If this stays, open the game's menu once."
						elseif #gains == 0 or measuring then
							txt = "Measuring your gain per minute... (train for a bit)"
						else
							txt = "Gain per minute:  " .. table.concat(gains, "   ")
						end
						if readAny and legLine then txt = txt .. "\n" .. legLine end
						recTxt.Text = txt
						live.Text = "Updates every second"
					end
					task.wait(1)
				end
			end)
		end

		-- Discord button (bottom left)
		local dc = panel(322, 641, 520, 150, "TextButton")
		dc.Name = "DiscordButton"
		slideLeft[#slideLeft + 1] = dc
		applyImage(dc, "discord")
		badge(dc, nil, "D", 60, 75, 58)
		local dcTitle = label(dc, "Join our Discord", 108, 58, 22, C.text, Enum.Font.GothamBold)
		local dcSub = label(dc, "Press to join our discord server", 108, 92, 16, C.sub, Enum.Font.Gotham)
		dcSub.Size = UDim2.fromOffset(300, 24)
		local pillBtn = frame(dc, 400, 52, 96, 44, SEL_BG)
		corner(pillBtn, UDim.new(0, 12))
		stroke(pillBtn, Color3.fromRGB(150, 150, 150), 1)
		local pillTxt = label(pillBtn, "JOIN", 48, 22, 17, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
		pillTxt.Size = UDim2.fromOffset(96, 28)
		dc.MouseEnter:Connect(function()
			tween(dc, { BackgroundTransparency = CARD_T - 0.15 })
			tween(pillBtn, { BackgroundColor3 = Color3.fromRGB(75, 75, 75) })
		end)
		dc.MouseLeave:Connect(function()
			tween(dc, { BackgroundTransparency = CARD_T })
			tween(pillBtn, { BackgroundColor3 = SEL_BG })
		end)
		-- Home intro: Hero + Discord slide in from the left, the 3(4) boxes slide in from the right, one after another.
		-- Runs every time the Home tab is opened (and once at start). Page clipping hides the cards while they are outside.
		local SLIDE_DIST   = 700    -- how far outside they start (px)
		local SLIDE_TIME   = 0.65   -- seconds per card
		local SLIDE_STAGGER = 0.09  -- delay between cards
		-- the opening animation draws the cards in this order: welcome card, the 4 boxes, Discord button
		record.homeCards = { slideLeft[1], slideRight[1], slideRight[2], slideRight[3], slideRight[4], slideLeft[2] }
		local home = {}
		for _, c in ipairs(slideLeft) do home[c] = c.Position end
		for _, c in ipairs(slideRight) do home[c] = c.Position end
		local introRun = 0
		-- Plays the intro animation of the Home page.
		local function playIntro()
			if not (alive and page.Parent) then return end
			introRun = introRun + 1
			local my = introRun
			for c, pos in pairs(home) do   -- park everything outside first
				local dir = table.find(slideLeft, c) and -1 or 1
				c.Position = pos + UDim2.fromOffset(dir * SLIDE_DIST, 0)
			end
			local info = TweenInfo.new(SLIDE_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			-- Animates a list of Home cards one after another.
			local function go(list, delay0)
				for i, c in ipairs(list) do
					task.delay(delay0 + (i - 1) * SLIDE_STAGGER, function()
						if my ~= introRun or not c.Parent then return end
						TweenService:Create(c, info, { Position = home[c] }):Play()
					end)
				end
			end
			go(slideLeft, 0)      -- Hero first, then Discord
			go(slideRight, 0.05)  -- boxes from the right
			task.delay(SLIDE_TIME + 0.6, function()   -- safety: make sure everything ends exactly at home
				if my ~= introRun then return end
				for c, pos in pairs(home) do if c.Parent then c.Position = pos end end
			end)
		end
		-- ---------------------------------------------------------------- Discord card: [Ping] [FPS] [Executor] + "Press to join"
		task.spawn(function()
			local RunService = game:GetService("RunService")
			dcTitle.Position = UDim2.fromOffset(108, 30)
			dcSub.Position = UDim2.fromOffset(108, 124)
			dcSub.Size = UDim2.fromOffset(380, 24)
			pillBtn.Visible = false   -- the whole card is the button now
			-- Draws a small label chip.
			local function chip(x, w, txt)
				local f = frame(dc, x, 62, w, 34, SEL_BG)
				corner(f, UDim.new(0, 10))
				stroke(f, Color3.fromRGB(110, 110, 110), 1)
				local l = label(f, txt, w / 2, 17, 15, Color3.new(1, 1, 1), Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
				l.Size = UDim2.fromOffset(w - 8, 24)
				l.RichText = false
				l.TextTruncate = Enum.TextTruncate.AtEnd
				return l
			end
			local pingLbl = chip(108, 104, "Ping ...")
			local fpsLbl = chip(220, 104, "FPS ...")
			local exec = "Unknown"
			if typeof(identifyexecutor) == "function" then
				local ok, n = pcall(identifyexecutor)
				if ok and n then exec = tostring(n) end
			end
			chip(332, 172, "Executor: " .. exec)

			local frames, acc, fps = 0, 0, 0
			connect(RunService.Heartbeat, function(dt)
				frames = frames + 1
				acc = acc + dt
				if acc >= 0.5 then
					fps = math.floor(frames / acc + 0.5)
					frames, acc = 0, 0
				end
			end)
			-- Reads your ping.
			local function getPing()
				local ok, v = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
				if ok and tonumber(v) then return math.floor(v + 0.5) end
				local ok2, p = pcall(function() return player:GetNetworkPing() * 2000 end)
				if ok2 and tonumber(p) then return math.floor(p + 0.5) end
				return nil
			end
			while alive and dc.Parent do
				if page.Visible then
					local p = getPing()
					pingLbl.Text = p and ("Ping " .. p .. " ms") or "Ping --"
					fpsLbl.Text = "FPS " .. fps
				end
				task.wait(0.5)
			end
		end)

		-- ---------------------------------------------------------------- 4 boxes: what the script is doing, in order
		-- Fed by FX.Status. Features that are working right now come first (DOING NOW), then the ones that are waiting
		-- (soonest timer first). Cards slide up / fade out / fade in when the queue changes.
		task.spawn(function()
			local PAD, STEP, CARD_H = 10, 148, 128
			local FADE_T, SLIDE_T = 0.5, 0.4
			local ROLE = { "DOING NOW", "UP NEXT", "THEN", "AFTER THAT", "LATER" }
			local ST = FX.Status
			-- status key -> { card title, glyph }
			local META = {
				lift = { "Auto Lift", "💪" }, sell = { "Auto Sell", "💰" }, sellfull = { "Auto Sell", "💰" },
				rejoin = { "Auto Rejoin", "🔄" }, reborn = { "Auto Reborn", "♻" }, sellon = { "Auto Enable Sell", "🔛" }, weight = { "Auto Buy Weight", "🏋" }, equip = { "Auto Train", "🏋" }, quest = { "Auto Quest", "📜" }, hunt = { "Auto Kill", "👊" }, packs = { "Auto Open Packs", "🛍" }, buy = { "Auto Buy Multipliers", "🛒" }, hop = { "Auto Server Hop", "🔀" },
				dna = { "Auto Buy DNA", "🧬" }, alter = { "Auto Body Alter", "🔁" }, sweight = { "Smart Weight", "🧠" }, sdna = { "Smart DNA", "🧬" },
				kill = { "Auto Kill", "☠" }, tp = { "Teleport", "🚀" }, webhook = { "Webhook Logger", "📡" },
			}

			-- Formats seconds as a time text.
			local function fmt(sec)
				sec = math.max(0, math.ceil(sec))
				if sec >= 3600 then return string.format("%d:%02d:%02d", sec // 3600, (sec % 3600) // 60, sec % 60) end
				return string.format("%02d:%02d", sec // 60, sec % 60)
			end

			local stack = new("Frame", {
				Name = "HomeQueue", Position = UDim2.fromOffset(870, 201), Size = UDim2.fromOffset(536, 572),
				BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 3,
			}, page)
			-- Returns the slot position of a Home item.
			local function slotPos(i) return UDim2.fromOffset(-PAD, (i - 1) * STEP - PAD) end
			-- Plays a tween with its own style and direction.
			local function tw(obj, props, t, style, dir)
				TweenService:Create(obj, TweenInfo.new(t, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props):Play()
			end

			-- Builds one Home card.
			local function makeCard(key)
				local meta = META[key] or { key, "•" }
				local wrap = new("CanvasGroup", {   -- wrapper fades (GroupTransparency); PAD keeps the card border from being clipped
					Size = UDim2.fromOffset(536 + PAD * 2, CARD_H + PAD * 2), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 2,
				}, stack)
				local c = panel(PAD, PAD, 536, CARD_H)
				c.BackgroundTransparency = 0.04
				c.Parent = wrap
				badge(c, nil, meta[2], 56, 64, 52)
				local role = label(c, "", 100, 28, 13, C.sub, Enum.Font.GothamBold)
				role.Size = UDim2.fromOffset(240, 20)
				role.RichText = false
				local title = label(c, meta[1], 100, 58, 24, C.text, Enum.Font.GothamBold)
				title.Size = UDim2.fromOffset(300, 30)
				title.RichText = false
				local sub = label(c, "", 100, 92, 15, C.sub, Enum.Font.Gotham)
				sub.Size = UDim2.fromOffset(400, 22)
				sub.RichText = false
				sub.TextTruncate = Enum.TextTruncate.AtEnd
				local timer = label(c, "", 512, 40, 28, C.text, Enum.Font.GothamBlack, Enum.TextXAlignment.Right)
				timer.Size = UDim2.fromOffset(170, 36)
				timer.RichText = false
				return { wrap = wrap, role = role, sub = sub, timer = timer, slot = nil }
			end

			local cards = {}
			-- EMPTY SLOTS: a grey line sits behind every card slot. A card covers it; an empty slot shows it
			-- ("Idle - nothing is running" in the first slot when nothing runs at all, "Nothing queued" in the others).
			record.homeIdle = {}
			for i = 1, 4 do
				local idle = new("TextLabel", {
					Name = "IdleText", Position = UDim2.fromOffset(0, (i - 1) * STEP), Size = UDim2.fromOffset(536, CARD_H),
					BackgroundTransparency = 1, Text = "", TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.GothamMedium,
					TextTransparency = 1, ZIndex = 1,
				}, stack)
				idle.RichText = false
				record.homeIdle[i] = idle
			end
			-- background features that always run: they never get a card on the Home page
			local HIDE_FROM_HOME = { afk = true, rejoin = true }
			-- Builds the ordered list: working now first, then waiting (soonest timer first).
			local function build(now)
				local act, wt = {}, {}
				for i, key in ipairs(ST.order) do
					local txt = ST.text[key]
					if txt and not HIDE_FROM_HOME[key] then
						local at = ST.untilAt[key]
						local left = at and math.max(at - now, 0) or nil
						local it = { key = key, text = txt, left = left, i = i }
						if left ~= nil or txt:find("^Waiting") then wt[#wt + 1] = it else act[#act + 1] = it end
					end
				end
				table.sort(wt, function(a, b)
					local la, lb = a.left or math.huge, b.left or math.huge
					if la ~= lb and math.floor(la) ~= math.floor(lb) then return la < lb end
					return a.i < b.i
				end)
				local list, info = {}, {}
				for _, it in ipairs(act) do list[#list + 1] = it.key info[it.key] = it end
				for _, it in ipairs(wt) do list[#list + 1] = it.key info[it.key] = it end
				return list, info, #act > 0
			end

			-- Draws the Home page list.
			local function render(now)
				local list, info, hasNow = build(now)
				local want, inSet = {}, {}
				for i = 1, math.min(#list, 4) do want[i] = list[i] inSet[list[i]] = true end

				-- 1) a task that left the queue fades out where it is while the others slide up over it
				for k, cd in pairs(cards) do
					if not inSet[k] then
						cards[k] = nil
						cd.wrap.ZIndex = 1
						tw(cd.wrap, { GroupTransparency = 1 }, FADE_T, Enum.EasingStyle.Quad)
						task.delay(FADE_T + 0.05, function() if cd.wrap.Parent then cd.wrap:Destroy() end end)
					end
				end
				-- 2) the others move to their new slot; a new task fades in at its slot
				for i, k in ipairs(want) do
					local cd = cards[k]
					if not cd then
						cd = makeCard(k)
						cards[k] = cd
						cd.slot = i
						cd.wrap.Position = slotPos(i) + UDim2.fromOffset(0, 18)
						cd.wrap.GroupTransparency = 1
						tw(cd.wrap, { GroupTransparency = 0, Position = slotPos(i) }, FADE_T)
					elseif cd.slot ~= i then
						cd.slot = i
						tw(cd.wrap, { Position = slotPos(i) }, SLIDE_T)
					end
					cd.wrap.ZIndex = 2
				end
				-- 3) texts + empty-slot hints
				if page.Visible then
					for k, cd in pairs(cards) do
						local inf = info[k]
						if inf and cd.slot then
							local idx = cd.slot + (hasNow and 0 or 1)
							cd.role.Text = ROLE[math.min(idx, #ROLE)]
							cd.role.TextColor3 = (hasNow and cd.slot == 1) and Color3.new(1, 1, 1) or C.sub
							cd.sub.Text = inf.text
							cd.timer.Text = (inf.left and inf.left > 0.05) and fmt(inf.left) or ""
						end
					end
				end
				for i, idle in ipairs(FX.introA == nil and record.homeIdle or {}) do   -- (not while the opening animation runs)
					if idle.Parent then
						idle.Text = (#want == 0 and i == 1) and "Idle - nothing is running" or "Nothing queued"
						local goal = (i <= #want) and 1 or 0.35
						if math.abs(idle.TextTransparency - goal) > 0.01 then tw(idle, { TextTransparency = goal }, 0.3, Enum.EasingStyle.Quad) end
					end
				end
			end

			-- Home intro: keep the cards hidden while the 4 slots fly in, then fade them in
			local introRun = 0
			record.homeStackHide = function()
				introRun = introRun + 1
				local my = introRun
				stack.Visible = false
				task.delay(0.85, function()
					if my ~= introRun or not stack.Parent then return end
					for _, cd in pairs(cards) do cd.wrap.GroupTransparency = 1 end
					stack.Visible = true
					for _, cd in pairs(cards) do tw(cd.wrap, { GroupTransparency = 0 }, 0.35, Enum.EasingStyle.Quad) end
				end)
			end

			local warnedOnce = false
			while alive and page.Parent do
				local ok, err = pcall(render, os.clock())
				if not ok and not warnedOnce then
					warnedOnce = true
					warn("[WORST Hub] Home queue boxes: " .. tostring(err))
				end
				task.wait(0.25)
			end
		end)		record.homeIntro = function()
			if record.homeStackHide then record.homeStackHide() end
			playIntro()
		end
		task.defer(record.homeIntro)
		local token = 0
		dc.MouseButton1Click:Connect(function()
			token = token + 1
			local my = token
			dcSub.Text = "Opening Discord..."
			pillTxt.Text = "..."
			task.spawn(function()
				local opened = false
				local copied = false
				if typeof(setclipboard) == "function" then copied = pcall(setclipboard, DISCORD_LINK) end
				if token ~= my or not dcSub.Parent then return end
				if opened then
					dcSub.Text = "Opening Discord - accept the invite there!"
					pillTxt.Text = "OPENED"
				else
					dcSub.Text = copied and "Invite copied - paste it in your browser!" or DISCORD_LINK
					pillTxt.Text = copied and "COPIED" or "LINK"
				end
				task.delay(3, function()
					if token == my and dcSub.Parent then
						dcSub.Text = "Press to join our discord server"
						pillTxt.Text = "JOIN"
					end
				end)
			end)
		end)
	end
end
------------------------------------------------------------------ LOGS tab: everything the hub did, newest first
-- Lines come from SPTS.log(kind, text). Also saved to <workspace>/WORST - SPTS/logs.txt (last 200 lines).
do
	local page = pages["Logs"]
	if page then
		label(page, "Logs", 322, 119, 30, C.text, Enum.Font.GothamBold).RichText = false
		label(page, "Everything the hub did, newest first.", 322, 149, 19, C.sub, Enum.Font.Gotham).RichText = false
		frame(page, 322, 179, 1084, 1, C.stroke)

		local clr = new("TextButton", {
			Name = "ClearLogsButton", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(322 + 1084, 133),
			Size = UDim2.fromOffset(140, 40), BackgroundColor3 = RUN_IDLE, AutoButtonColor = false, Text = "Clear",
			TextColor3 = Color3.new(1, 1, 1), TextSize = 17, Font = Enum.Font.GothamMedium,
		}, page)
		corner(clr, UDim.new(0, 14))
		Config.polish(clr)
		clr.MouseEnter:Connect(function() tween(clr, { BackgroundColor3 = RUN_HOVER }, 0.12) end)
		clr.MouseLeave:Connect(function() tween(clr, { BackgroundColor3 = RUN_IDLE }, 0.12) end)

		local list = new("ScrollingFrame", {
			Position = UDim2.fromOffset(322, 201), Size = UDim2.fromOffset(1084, 640), BackgroundTransparency = 1, BorderSizePixel = 0,
			ScrollBarThickness = 4, ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, page)
		new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 8) }, list)
		local empty = new("TextLabel", {
			LayoutOrder = 1e9, Size = UDim2.fromOffset(1066, 52), BackgroundTransparency = 1, Text = "Nothing yet. Things show up here as they happen.",
			TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.Gotham,
		}, list)

		local ICON = { stage = "⬆", weight = "🏋", death = "💀", quest = "✅", talk = "💬", buy = "🛒", retreat = "↩", hunt = "👊", info = "•" }
		local function clockText(t)
			local d = os.date("*t", t)
			return string.format("%02d:%02d:%02d", d.hour, d.min, d.sec)
		end
		local rows, order = {}, 0
		local function addRow(e)
			order = order - 1   -- smaller LayoutOrder = higher up: the newest line is on top
			local r = new("Frame", {
				LayoutOrder = order, Size = UDim2.fromOffset(1066, 52), BackgroundColor3 = C.card, BackgroundTransparency = CARD_T, BorderSizePixel = 0,
			}, list)
			corner(r, UDim.new(0, 14))
			stroke(r, C.stroke, 1, 0.3)
			badge(r, nil, ICON[e.kind] or "•", 30, 26, 34)
			local tl = label(r, clockText(e.t), 62, 26, 14, C.sub, Enum.Font.GothamMedium)
			tl.Size, tl.RichText = UDim2.fromOffset(80, 20), false
			local tx = label(r, e.text, 140, 26, 16, C.text, Enum.Font.Gotham)
			tx.Size, tx.RichText, tx.TextTruncate = UDim2.fromOffset(910, 24), false, Enum.TextTruncate.AtEnd
			rows[#rows + 1] = r
			if #rows > SPTS.LOG_MAX then rows[1]:Destroy(); table.remove(rows, 1) end
			empty.Visible = false
		end
		for _, e in ipairs(SPTS.logs) do addRow(e) end

		local dirty = false
		table.insert(SPTS.logListeners, function(e)
			if not alive then return end
			addRow(e)
			dirty = true
		end)
		clr.MouseButton1Click:Connect(function()
			flame(clr, 1)
			for _, r in ipairs(rows) do r:Destroy() end
			rows = {}
			table.clear(SPTS.logs)
			empty.Visible = true
			dirty = true
		end)
		task.spawn(function()   -- logs.txt, written at most every 5 seconds
			while alive do
				task.wait(5)
				if dirty then
					dirty = false
					local lines = {}
					for _, e in ipairs(SPTS.logs) do
						local d = os.date("*t", e.t)
						lines[#lines + 1] = string.format("[%d-%02d-%02d %02d:%02d:%02d] %s", d.year, d.month, d.day, d.hour, d.min, d.sec, e.text)
					end
					pcall(Store.write, "logs.txt", table.concat(lines, "\n"))
				end
			end
		end)
	end

	-- DEATHS: who / what killed you
	local function watchChar(char)
		local hum = char:WaitForChild("Humanoid", 10)
		if not hum then return end
		connect(hum.Died, function()
			local cause
			local tag = hum:FindFirstChild("creator")   -- most games put the attacker here
			local v = tag and tag:IsA("ObjectValue") and tag.Value
			if v then
				cause = "killed by " .. v.Name
			elseif SPTS.currentSpot and SPTS.currentSpot.mode == "Body Toughness" then
				cause = "the " .. SPTS.currentSpot.name .. " (BT training damage)"
			else
				cause = "unknown (a fall, the map, or another player)"
			end
			SPTS.log("death", "You died - " .. cause)
		end)
	end
	if player.Character then task.spawn(watchChar, player.Character) end
	connect(player.CharacterAdded, function(c) task.spawn(watchChar, c) end)

	-- NEW STAGES: a better training area opened (1M -> 10M BT ...) and new leg weights
	task.spawn(function()
		local lastIdx, lastLeg = {}, nil
		local lastRule = {}   -- mode -> which numbers were used last time (chain on/off, which chain, Death Grind)
		while alive do
			pcall(function()
				for _, mode in ipairs({ "Body Toughness", "Fist", "Psychic" }) do
					local spots, key = SPTS.SPOTS[mode], SPTS.MODE_KEY[mode]
					local have = sptsStat(key)
					if have then
						-- the same numbers Auto Train uses (a BT chain or Death Grind changes them)
						local chainOn = mode == "Body Toughness" and SPTS.chainActive(mode)
						local rule = tostring(chainOn and SPTS.chain or 0) .. "|" .. tostring(mode == "Body Toughness" and SPTS.deathGrind)
						if lastRule[mode] ~= rule then lastIdx[mode] = nil end   -- the numbers changed: no "opened" line for that jump
						lastRule[mode] = rule
						local idx = 0
						for i, sp in ipairs(spots) do if have >= SPTS.spotNeed(mode, sp) then idx = i end end
						if lastIdx[mode] and idx > lastIdx[mode] then
							local from = spots[lastIdx[mode]]
							SPTS.log("stage", ("%s%s: %s -> %s opened (you have %s)"):format(mode, chainOn and (" (Chain " .. SPTS.chain .. ")") or "",
								from and from.name or "start", spots[idx].name, SPTS.fmt(have)))
						end
						lastIdx[mode] = idx
					end
				end
				local ms, jf = sptsStat("MS"), sptsStat("JF")
				if ms and jf then
					local idx = 0
					for i, w in ipairs(SPTS.LEGS) do
						if (w.jf and jf < w.jf) or (w.ms and ms < w.ms) then break end
						idx = i
					end
					if lastLeg and idx > lastLeg then SPTS.log("weight", "Leg weight " .. SPTS.LEGS[idx].name .. " unlocked") end
					lastLeg = idx
				end
			end)
			task.wait(3)
		end
	end)
end
------------------------------------------------------------------ Drag + Resize (+ Mini Ui bubble)
-- (all of this sits inside one do-block so its ~40 locals don't count towards Luau's 200-local limit of the main script;
--  only these 5 are shared with the code below it)
local tw, minimize, restore, minimized, mode
do
local MIN_SCALE, MAX_SCALE = 0.3, 1.6

-- Returns the screen size.
local function viewport()
	local cam = workspace.CurrentCamera
	return cam and cam.ViewportSize or Vector2.new(1920, 1080)
end

-- Keeps the window inside the screen.
local function clampPosition(x, y)
	local vp, s = viewport(), uiScale.Scale
	local w, h = WINDOW_W * s, WINDOW_H * s
	x = math.clamp(x, -w + 120, vp.X - 120)
	y = math.clamp(y, 0, vp.Y - 40)
	return x, y
end

local dragBar = new("Frame", {
	Name = "DragBar", Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(1290, 77),
	BackgroundTransparency = 1, Active = true,
}, window)
-- DRAG AREAS: the outer parts of the window - the top bar + the thin border on the left, right and bottom
-- (never the inside, where the tabs, sections and pages are)
local EDGE = 18
local function dragEdge(name, x, y, w, h)
	return new("Frame", { Name = name, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		BackgroundTransparency = 1, Active = true }, window)
end
local dragAreas = {
	dragBar,
	dragEdge("DragLeft", 0, 77, EDGE, WINDOW_H - 77),
	dragEdge("DragRight", WINDOW_W - EDGE, 77, EDGE, WINDOW_H - 77),
	dragEdge("DragBottom", 0, WINDOW_H - EDGE, WINDOW_W, EDGE),
}
-- GHOST DRAG (like the Key System): while you drag, only an outline with the spinning ash border follows you.
-- The window slides there when you let go (moving the whole hub every frame is heavy, the ghost is light).
local ghost = new("Frame", {
	Name = "DragGhost", Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundColor3 = Color3.fromRGB(235, 235, 235),
	BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 400, Active = false,
}, gui)
corner(ghost, UDim.new(0, 28))
local ghostScale = new("UIScale", {}, ghost)
local ghostStroke = ashStroke(stroke(ghost, Color3.new(1, 1, 1), 3, 1), { speed = 160 })
pcall(function() ghost.Interactable = false end)   -- the ghost never blocks a click
local function dragTween(o, props, t, style, dir)
	TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
end
local DRAG_START = 6   -- pixels you have to move before the drag starts (a tap never drags)
local armed, dragging = false, false

local grip = new("TextLabel", {
	Name = "ResizeGrip", AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.fromOffset(WINDOW_W - 6, WINDOW_H - 6), Size = UDim2.fromOffset(34, 34),
	BackgroundTransparency = 1, Active = true, Text = "◢", TextSize = 22,
	TextColor3 = Color3.fromRGB(84, 84, 84), TextXAlignment = Enum.TextXAlignment.Right,
	TextYAlignment = Enum.TextYAlignment.Bottom, Font = Enum.Font.GothamBold,
}, window)

local startMouse, startPos, startScale   -- (mode is declared above the do-block)

for _, area in ipairs(dragAreas) do
	area.InputBegan:Connect(function(input)
		if isPress(input) and not mode then
			mode, armed, dragging = "drag", true, false
			startMouse = Vector2.new(input.Position.X, input.Position.Y)
			startPos = Vector2.new(window.Position.X.Offset, window.Position.Y.Offset)
		end
	end)
end

grip.InputBegan:Connect(function(input)
	if isPress(input) then
		mode = "resize"
		startMouse = Vector2.new(input.Position.X, input.Position.Y)
		startPos = Vector2.new(window.Position.X.Offset, window.Position.Y.Offset)
		startScale = uiScale.Scale
		grip.TextColor3 = C.iconFg
	end
end)

connect(UserInputService.InputChanged, function(input)
	if not mode or not isMove(input) then return end
	local delta = Vector2.new(input.Position.X, input.Position.Y) - startMouse

	if mode == "drag" then
		if armed and not dragging and delta.Magnitude >= DRAG_START then
			-- the drag starts: the hub disappears completely, only an empty box with the spinning ash border is left
			dragging = true
			ghostShowing = true
			ghostScale.Scale = uiScale.Scale
			ghost.Position = window.Position
			ghost.BackgroundTransparency, ghostStroke.Transparency, ghost.Visible = 0.96, 0.1, true
			window.Visible = false
		end
		if dragging then
			local x, y = clampPosition(startPos.X + delta.X, startPos.Y + delta.Y)
			ghost.Position = UDim2.fromOffset(x, y)
		end
	elseif mode == "resize" then
		local ds = (delta.X / WINDOW_W + delta.Y / WINDOW_H) / 2
		local vp = viewport()
		local maxFit = math.min((vp.X - startPos.X) / WINDOW_W, (vp.Y - startPos.Y) / WINDOW_H)
		uiScale.Scale = math.clamp(startScale + ds, MIN_SCALE, math.max(MIN_SCALE, math.min(MAX_SCALE, maxFit)))
	end
end)

connect(UserInputService.InputEnded, function(input)
	if mode and isPress(input) then
		if mode == "drag" and dragging then
			-- let go: the hub appears again where the box is (a small pop), the box goes away
			local s0 = uiScale.Scale
			window.Position = ghost.Position
			uiScale.Scale = s0 * 0.96
			window.Visible = true
			dragTween(uiScale, { Scale = s0 }, 0.25, Enum.EasingStyle.Back)
			ghost.Visible, ghostShowing = false, false
		end
		mode, armed, dragging = nil, false, false
		grip.TextColor3 = Color3.fromRGB(84, 84, 84)
	end
end)

------------------------------------------------------------------ MINIMIZE (— button / keybind -> small "A" circle)
tw = function(obj, props, time, style, dir)
	local t = TweenService:Create(obj, TweenInfo.new(time or 0.3, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local BUBBLE = 64
local MIN_SHRINK = 0.04

local bubble = new("TextButton", {
	Name = "MinimizedBubble", Size = UDim2.fromOffset(BUBBLE, BUBBLE), BackgroundColor3 = C.window,
	Text = "", AutoButtonColor = false, Visible = false, ZIndex = 60, Active = true,
}, gui)
corner(bubble, UDim.new(1, 0))
local bubbleStroke = new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bubble)
local bubbleRing = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 235, 235)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(40, 40, 40)),
		ColorSequenceKeypoint.new(0.6, Color3.fromRGB(210, 210, 210)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 30, 30)),
	}),
}, bubbleStroke)
local bubbleScale = new("UIScale", { Scale = 1 }, bubble)
local bubbleA = new("TextLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "W", TextColor3 = Color3.new(1, 1, 1),
	TextSize = 44, Font = Enum.Font.GothamBlack, ZIndex = 61,
}, bubble)
local bubbleShimmer = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(70, 70, 70)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 215)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(70, 70, 70)),
	}),
	Rotation = 90,
}, bubbleA)

-- burning look: two glowing rings around the ball, a turning edge, a shimmer through the W and ash rising off it
do
	local rings = {}
	for i, size in ipairs({ BUBBLE + 12, BUBBLE + 26 }) do
		local r = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(size, size),
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 59,
		}, bubble)
		corner(r, UDim.new(1, 0))
		rings[i] = new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 3 - i, Transparency = 0.85 }, r)
	end

	local step = newEmitter({
		count = 14, parent = bubble, z = 62, maxAlpha = 0.9, warm = 0.3, drift = 7, topFade = nil,
		speed = { 16, 34 }, life = { 1.4, 2.6 }, size = { 1.5, 3.6 }, sway = { 2, 6 },
		spawn = function() return math.random(14, BUBBLE - 14), math.random(BUBBLE - 26, BUBBLE - 6) end,
	})

	local clock = 0
	connect(game:GetService("RunService").Heartbeat, function(dt)
		if not bubble.Visible then return end
		dt = math.min(dt, 0.1)
		clock = clock + dt
		step(dt)
		bubbleRing.Rotation = (clock * 90) % 360
		bubbleShimmer.Offset = Vector2.new(0, math.sin(clock * 2.2) * 0.35)
		-- the glow flickers like embers: mostly white, drifting to a faint warm orange now and then
		local warm = (math.sin(clock * 0.9) * 0.5 + 0.5) * 0.35
		local tint = Color3.fromRGB(255, 255, 255):Lerp(Color3.fromRGB(255, 160, 90), warm)
		for i, st in ipairs(rings) do
			local flick = math.sin(clock * (2.4 + i) + i * 1.7) * 0.5 + 0.5
			st.Color = tint
			st.Transparency = 0.9 - flick * 0.16
		end
	end)
end

minimized = false
local animating = false
local savedPos, savedScale
local scrollKeep = {}   -- scroll positions of every page, kept while minimized
local bubblePos

-- Keeps the minimized bubble inside the screen.
local function clampBubble(x, y)
	local vp = viewport()
	return math.clamp(x, 0, vp.X - BUBBLE), math.clamp(y, 0, vp.Y - BUBBLE)
end

-- Minimizes the hub into the small bubble.
minimize = function()
	if minimized or animating or not alive then return end
	animating = true
	mode = nil
	if closeOpenDropdown then closeOpenDropdown() end
	scrollKeep = {}   -- saved BEFORE the shrink animation: shrinking the window clamps the scroll back to the top
	for _, d in ipairs(window:GetDescendants()) do
		if d:IsA("ScrollingFrame") then scrollKeep[d] = d.CanvasPosition end
	end

	savedPos = Vector2.new(window.Position.X.Offset, window.Position.Y.Offset)
	savedScale = uiScale.Scale
	if not bubblePos then
		local bx, by = clampBubble(savedPos.X + 14, savedPos.Y + 14)
		bubblePos = Vector2.new(bx, by)
	end

	tw(window, { Position = UDim2.fromOffset(bubblePos.X, bubblePos.Y) }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	local t = tw(uiScale, { Scale = MIN_SHRINK }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
	t.Completed:Wait()
	if not alive then return end

	window.Visible = false
	bubble.Position = UDim2.fromOffset(bubblePos.X, bubblePos.Y)
	bubbleScale.Scale = 0
	bubble.Visible = true
	tw(bubbleScale, { Scale = 1 }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	minimized = true
	animating = false
end

-- Restores the hub from the small bubble.
restore = function()
	if not minimized or animating or not alive then return end
	animating = true

	local vp = viewport()
	local tx = math.clamp(savedPos.X, -WINDOW_W * savedScale + 120, vp.X - 120)
	local ty = math.clamp(savedPos.Y, 0, vp.Y - 40)

	tw(bubbleScale, { Scale = 0 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	window.Position = UDim2.fromOffset(bubblePos.X, bubblePos.Y)
	uiScale.Scale = MIN_SHRINK
	window.Visible = true
	task.spawn(function()   -- the lists re-measure themselves while the window grows back, so keep putting the scroll back for a moment
		local t0 = os.clock()
		while os.clock() - t0 < 0.8 and alive do
			for d, pos in pairs(scrollKeep) do
				if d.Parent and d.CanvasPosition ~= pos then d.CanvasPosition = pos end
			end
			game:GetService("RunService").RenderStepped:Wait()
		end
	end)
	tw(window, { Position = UDim2.fromOffset(tx, ty) }, 0.42)
	local t = tw(uiScale, { Scale = savedScale }, 0.42)
	t.Completed:Wait()
	if not alive then return end
	bubble.Visible = false
	minimized = false
	animating = false
end

-- Settings > Ui > Mini Ui: shrinks the hub into the bubble
record.miniUi = function() task.spawn(minimize) return true end


local minBtn = new("TextButton", {
	Name = "MinimizeButton", Position = UDim2.fromOffset(1327, 22), Size = UDim2.fromOffset(40, 30),
	BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
}, window)
minBtn.MouseEnter:Connect(function() minLabel.TextColor3 = C.iconFg end)
minBtn.MouseLeave:Connect(function() minLabel.TextColor3 = C.text end)
minBtn.MouseButton1Click:Connect(function() task.spawn(minimize) end)

local bDragging, bMoved, bStartM, bStartP = false, false, nil, nil
bubble.InputBegan:Connect(function(input)
	if isPress(input) then
		bDragging, bMoved = true, false
		bStartM = Vector2.new(input.Position.X, input.Position.Y)
		bStartP = Vector2.new(bubble.Position.X.Offset, bubble.Position.Y.Offset)
	end
end)
connect(UserInputService.InputChanged, function(input)
	if bDragging and isMove(input) then
		local d = Vector2.new(input.Position.X, input.Position.Y) - bStartM
		if d.Magnitude > 6 then bMoved = true end
		if bMoved then
			local x, y = clampBubble(bStartP.X + d.X, bStartP.Y + d.Y)
			bubblePos = Vector2.new(x, y)
			bubble.Position = UDim2.fromOffset(x, y)
		end
	end
end)
connect(UserInputService.InputEnded, function(input)
	if bDragging and isPress(input) then
		bDragging = false
		if not bMoved then task.spawn(restore) end
	end
end)
end   -- (Drag + Resize + Mini Ui bubble)
------------------------------------------------------------------ OPENING ANIMATION (drawn border -> background fades in -> drawn tabs and pages)
-- Nothing is visible when the script runs. Then:
--   1. a small arc appears in each of the 4 corners, and lines grow out of every corner along the edges until they meet in the middle of each edge (the box)
--   2. only once the box is complete, the real window slowly fades in inside it (border, animated background, ash, title bar); the drawn lines melt into the real border
--   3. when the background is fully there, the tabs and pages are DRAWN in, one piece after another:
--      tabs (pen stroke + text written in) -> selector + footer -> main panel border -> Home title -> each Home card
-- All the timing numbers are the constants right below.
do
	-- phase 1 timeline, in seconds after the script starts
	local ARC_START                = 0.15   -- the 4 corner arcs fade in
	local LINE_START, LINE_DUR     = 0.35, 1.25   -- lines grow from the corners until they meet in the middle of every edge (the box is done at 1.6 s)
	local BG_START, BG_DUR         = 1.75, 2.80   -- the background slowly fades in, starting only after the box is complete
	local TAB_DELAY                = 0.10         -- the tabs / pages start drawing this long after the background has fully faded in

	-- phase 2 timeline, in seconds after the background is done (start, duration)
	local TAB_START, TAB_STAGGER, TAB_DUR = 0.00, 0.15, 0.60   -- tab number i starts at TAB_START + (i-1) * TAB_STAGGER
	local SEL_START, SEL_DUR               = 0.35, 0.45        -- the highlighted selector behind the current tab
	local FOOT_START, FOOT_DUR             = 1.20, 0.60        -- avatar / name footer
	local PANEL_START, PANEL_DUR           = 1.60, 0.80        -- the big panel (border drawn)
	local CONTENT_START, CONTENT_DUR       = 2.10, 0.50        -- page title, welcome line, divider
	local CARD_START, CARD_STAGGER, CARD_DUR = 2.20, 0.16, 0.70 -- Home cards, one after another
	local PEN_COLOR = Color3.fromRGB(235, 235, 235)             -- colour of the drawing stroke

	local RunService = game:GetService("RunService")

	-- keeps clicks away from the hub while it fades in
	local blocker = new("Frame", {
		Name = "IntroBlocker", Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundTransparency = 1, ZIndex = 99, Active = true,
	}, window)

	-- Smooth easing function (0 to 1).
	local function smooth(x) return x * x * (3 - 2 * x) end   -- starts slowly, ends slowly

	-- an element belongs to a "group" = its own little timeline. Everything that is not in a group belongs to the background.
	local groups, allGroups = {}, {}
	-- Creates an animation group (start, duration, fill).
	local function mkGroup(start, dur, fillFrom)
		local g = { start = start, dur = dur, fill = fillFrom or 0, p = 0, a = 0 }
		allGroups[#allGroups + 1] = g
		return g
	end
	-- Assigns an object to an animation group.
	local function assign(root, g) if typeof(root) == "Instance" then groups[root] = g end end
	-- Returns the group of an object.
	local function groupOf(o)
		local c = o
		while c and c ~= window do
			local g = groups[c]
			if g then return g end
			c = c.Parent
		end
		return nil
	end
	-- the pen strokes / wipes created below are never part of the fade
	local function isFx(o)
		local c = o
		while c and c ~= window do
			if c.Name == "DrawFX" then return true end
			c = c.Parent
		end
		return false
	end

	-- 1) the tabs: one group each (icon + name share it)
	for i, item in ipairs(navItems) do
		local name, y = item[1], item[4]
		local g = mkGroup(TAB_START + (i - 1) * TAB_STAGGER, TAB_DUR, 0.2)
		g.wipeRoots = { { obj = navIcons[name], text = false }, { obj = navLabels[name], text = true } }
		g.spec = function() return NAV.scroll, UDim2.fromOffset(18, y - 30 - NAV.top), UDim2.fromOffset(258, 54), 16, 2 end
		assign(navIcons[name], g)
		assign(navLabels[name], g)
	end
	-- 2) selector + footer
	assign(sel, mkGroup(SEL_START, SEL_DUR, 0))
	assign(foot, mkGroup(FOOT_START, FOOT_DUR, 0.2))
	assign(NAV.scroll, mkGroup(FOOT_START, FOOT_DUR, 0.2))   -- (its scrollbar, only shows when there are many tabs)
	-- 3) main panel (its border is drawn)
	do
		local g = mkGroup(PANEL_START, PANEL_DUR, 0.25)
		g.spec = function() return window, UDim2.fromOffset(295, 77), UDim2.fromOffset(1122, 774), 22, 3 end
		assign(panel, g)
	end
	-- 4) the page: title + divider first, then every Home card gets its own group
	assign(content, mkGroup(CONTENT_START, CONTENT_DUR, 0))
	for i, card in ipairs(record.homeCards or {}) do
		local g = mkGroup(CARD_START + (i - 1) * CARD_STAGGER, CARD_DUR, 0.3)
		g.spec = function() return card.Parent, card.Position, card.Size, 16, 3 end
		assign(card, g)
	end

	-- every transparency that is showing inside the window: { obj, prop, final value, grp }. Hidden pages / frames are skipped (they stay as they are).
	local rec, recSet = {}, {}
	-- True if an object is shown.
	local function shown(o)
		local c = o
		while c and c ~= window do
			if c:IsA("GuiObject") and not c.Visible then return false end
			c = c.Parent
		end
		return true
	end
	local alphaNow = 0   -- background opacity
	-- Records an object for the opening animation.
	local function put(e, a) e.obj[e.prop] = 1 - (1 - e.val) * a end   -- (only called for objects that still have a parent)
	-- Adds an object (and its children) to the animation.
	local function add(o)
		if recSet[o] or o == blocker or o:IsDescendantOf(blocker) or isFx(o) then return end
		local list = {}
		if o:IsA("GuiObject") then
			if o.BackgroundTransparency < 1 then list[#list + 1] = "BackgroundTransparency" end
			if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
				if o.TextTransparency < 1 then list[#list + 1] = "TextTransparency" end
				if o.TextStrokeTransparency < 1 then list[#list + 1] = "TextStrokeTransparency" end
			elseif o:IsA("ImageLabel") or o:IsA("ImageButton") then
				if o.ImageTransparency < 1 then list[#list + 1] = "ImageTransparency" end
			elseif o:IsA("ScrollingFrame") then
				if o.ScrollBarImageTransparency < 1 then list[#list + 1] = "ScrollBarImageTransparency" end
			end
		elseif o:IsA("UIStroke") then
			if o.Transparency < 1 then list[#list + 1] = "Transparency" end
		end
		-- the GIF background flips between 10 image sheets and only one is visible at a time: all of them must fade, otherwise the next
		-- sheet pops in at full opacity (that was the "suddenly clear" jump)
		local inBg = o.Parent and o.Parent.Name == "AnimatedBackground" and shown(o.Parent)
		if #list == 0 or not (inBg or shown(o)) then return end
		recSet[o] = true
		local grp = groupOf(o)
		for _, prop in ipairs(list) do
			local e = { obj = o, prop = prop, val = o[prop], grp = grp }
			rec[#rec + 1] = e
			put(e, grp and grp.a or alphaNow)   -- new things that show up while fading start at the current opacity
		end
	end

	for _, d in ipairs(window:GetDescendants()) do Config.readable(d) end
	window.DescendantAdded:Connect(function(d) if alive then Config.readable(d) end end)

	FX.introA = 0   -- the ash particles / bottom glow multiply their own transparency with this (they rewrite it every frame)
	add(window)
	for _, d in ipairs(window:GetDescendants()) do add(d) end
	local addConn = window.DescendantAdded:Connect(function(d) if alive then add(d) end end)
	for _, e in ipairs(rec) do put(e, 0) end   -- completely invisible
	record.introPending = false
	window.Visible = true   -- now it is safe to show the (fully transparent) window: the animation fades it in from nothing

	------------------------------------------------ the pen: a wipe mask (left -> right) used for strokes and for writing text
	-- p = 0 nothing shows, p = 1 everything shows; the edge in between is where the "pen" is
	local function setWipe(grad, p)
		if p <= 0 then
			grad.Transparency = NumberSequence.new(1)
		elseif p >= 1 then
			grad.Transparency = NumberSequence.new(0)
		else
			local x = math.clamp(p, 0.002, 0.995)
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(x, 0),
				NumberSequenceKeypoint.new(x + 0.004, 1), NumberSequenceKeypoint.new(1, 1),
			})
		end
	end

	local fxObjects = {}   -- everything created for the drawing, removed at the end
	-- Draws one outline box of the opening animation.
	local function makeOutline(parent, pos, size, radius, thick)
		local f = Instance.new("Frame")
		f.Name = "DrawFX"
		f.Position, f.Size = pos, size
		f.BackgroundTransparency = 1
		f.BorderSizePixel = 0
		f.ZIndex = 60
		f.Visible = false
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, radius)
		c.Parent = f
		local st = Instance.new("UIStroke")
		st.Color = PEN_COLOR
		st.Thickness = thick
		st.Transparency = 0.05
		st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		st.Parent = f
		local gr = Instance.new("UIGradient")
		gr.Transparency = NumberSequence.new(1)
		gr.Parent = st
		f.Parent = parent
		fxObjects[#fxObjects + 1] = f
		return { frame = f, stroke = st, grad = gr }
	end
	-- Creates a wipe gradient on an object.
	local function makeWipe(obj)
		local gr = Instance.new("UIGradient")
		gr.Name = "DrawFX"
		gr.Transparency = NumberSequence.new(1)
		gr.Parent = obj
		fxObjects[#fxObjects + 1] = gr
		return gr
	end

	------------------------------------------------ the opening: corner arcs + lines that draw the box
	local function buildIntroFX()
		local W, H, R, LT = WINDOW_W, WINDOW_H, 28, 2
		-- Creates an Instance with properties.
		local function mk(class, parent, props)
			local o = Instance.new(class)
			for k, v in pairs(props) do o[k] = v end
			o.Parent = parent
			return o
		end
		-- Easing function of the opening animation.
		local function ease(x) return smooth(math.clamp(x, 0, 1)) end

		local root = mk("Frame", nil, {
			Name = "DrawFX", Size = UDim2.fromOffset(W, H), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 72, Active = false,
		})

		-- the 8 growing lines (two per edge, one from each corner)
		local function seg()
			return mk("Frame", root, { BackgroundColor3 = PEN_COLOR, BorderSizePixel = 0, ZIndex = 72, Visible = false })
		end
		local tl, tr, bl, br = seg(), seg(), seg(), seg()   -- horizontal: top-left, top-right, bottom-left, bottom-right
		local lt, lb, rt, rb = seg(), seg(), seg(), seg()   -- vertical: left-top, left-bottom, right-top, right-bottom

		-- the 4 corner arcs (a quarter of a rounded outline, so the lines follow the window's round corners)
		local arcs = {}
		-- Draws an arc of the opening animation.
		local function arc(cx, cy, ox, oy)
			local clip = mk("Frame", root, {
				Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(R, R), BackgroundTransparency = 1,
				BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 72, Visible = false,
			})
			local ch = mk("Frame", clip, {
				Position = UDim2.fromOffset(ox, oy), Size = UDim2.fromOffset(R * 2 - LT, R * 2 - LT), BackgroundTransparency = 1,
				BorderSizePixel = 0, ZIndex = 72,
			})
			mk("UICorner", ch, { CornerRadius = UDim.new(0, R - LT) })
			local st = mk("UIStroke", ch, { Color = PEN_COLOR, Thickness = LT, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
			arcs[#arcs + 1] = { clip = clip, stroke = st }
		end
		arc(0, 0, LT, LT)
		arc(W - R, 0, -R, LT)
		arc(0, H - R, LT, -R)
		arc(W - R, H - R, -R, -R)

		root.Parent = window
		fxObjects[#fxObjects + 1] = root

		-- Updates the opening animation.
		local function r(x) return math.floor(x + 0.5) end
		-- Updates one element of the opening animation.
		local function update(el)
			-- the drawn box melts into the real border while the background fades in
			local fade = ease((el - BG_START) / (BG_DUR * 0.7))

			local aq = ease((el - ARC_START) / 0.35)
			for _, a in ipairs(arcs) do
				a.clip.Visible = aq > 0 and fade < 1
				a.stroke.Transparency = 1 - aq * (1 - fade) * 0.95
			end

			local q = ease((el - LINE_START) / LINE_DUR)
			local showLines = q > 0 and fade < 1
			for _, f in ipairs({ tl, tr, bl, br, lt, lb, rt, rb }) do
				f.Visible = showLines
				f.BackgroundTransparency = fade
			end
			if showLines then
				local lh, lv = r((W / 2 - R) * q), r((H / 2 - R) * q)
				tl.Position, tl.Size = UDim2.fromOffset(R, 0), UDim2.fromOffset(lh, LT)
				tr.Position, tr.Size = UDim2.fromOffset(W - R - lh, 0), UDim2.fromOffset(lh, LT)
				bl.Position, bl.Size = UDim2.fromOffset(R, H - LT), UDim2.fromOffset(lh, LT)
				br.Position, br.Size = UDim2.fromOffset(W - R - lh, H - LT), UDim2.fromOffset(lh, LT)
				lt.Position, lt.Size = UDim2.fromOffset(0, R), UDim2.fromOffset(LT, lv)
				lb.Position, lb.Size = UDim2.fromOffset(0, H - R - lv), UDim2.fromOffset(LT, lv)
				rt.Position, rt.Size = UDim2.fromOffset(W - LT, R), UDim2.fromOffset(LT, lv)
				rb.Position, rb.Size = UDim2.fromOffset(W - LT, H - R - lv), UDim2.fromOffset(LT, lv)
			end
		end
		return { update = update }
	end

	-- phase 2 begins: build the pen strokes (done now so the Home cards are sitting at their final spots)
	local function startDrawing()
		for _, g in ipairs(allGroups) do
			if g.spec then
				local ok, parent, pos, size, radius, thick = pcall(g.spec)
				if ok and parent and parent.Parent then g.ol = makeOutline(parent, pos, size, radius, thick) end
			end
			if g.wipeRoots then
				g.wipes = {}
				for _, w in ipairs(g.wipeRoots) do
					if w.obj and w.obj.Parent then g.wipes[#g.wipes + 1] = { obj = w.obj, text = w.text, grad = makeWipe(w.obj) } end
				end
			end
		end
	end

	-- one frame of drawing for one group
	local function drawGroup(g)
		local p = g.p
		-- the stroke: sweeps across during the first 70 %, then fades away while the content finishes inking in
		local ol = g.ol
		if ol then
			if p <= 0 or p >= 1 then
				ol.frame.Visible = false
			else
				ol.frame.Visible = true
				setWipe(ol.grad, math.clamp(p / 0.7, 0, 1))
				ol.stroke.Transparency = 0.05 + 0.95 * smooth(math.clamp((p - 0.7) / 0.3, 0, 1))
			end
		end
		-- text / icons of a tab: written from left to right right behind the stroke
		if g.wipes then
			local wp = math.clamp((p - 0.12) / 0.66, 0, 1)
			for _, w in ipairs(g.wipes) do
				local x = wp
				if w.text and wp > 0 and wp < 1 then
					-- a text label is much wider than its text: sweep over the text only
					local o = w.obj
					local aw = math.max(o.AbsoluteSize.X, 1)
					local frac = math.clamp(o.TextBounds.X / aw * 1.08 + 0.01, 0.05, 1)
					x = wp * frac
				end
				if p >= 1 then x = 1 end
				setWipe(w.grad, x)
			end
		end
	end

	task.spawn(function()
		local t0 = os.clock()
		local t2                      -- when phase 2 (the tabs / pages being drawn) started
		local panelRec
		local okFx, fx = pcall(buildIntroFX)
		if not okFx then warn("[WORST Hub] Opening animation: " .. tostring(fx)) fx = { update = function() end } end
		-- one frame of the animation; returns true when everything is drawn
		local function frameStep()
			local now = os.clock()
			local el = now - t0
			-- the real window (border, animated background, ash, title bar) slowly fades in, but only after the box has been drawn
			alphaNow = smooth(math.clamp((el - BG_START) / BG_DUR, 0, 1))
			if not t2 and el >= BG_START + BG_DUR + TAB_DELAY then   -- the background is fully there: now the tabs and pages get drawn
				t2 = now
				startDrawing()
			end
			local allDone = el >= BG_START + BG_DUR
			for _, g in ipairs(allGroups) do
				g.p = t2 and math.clamp((now - t2 - g.start) / g.dur, 0, 1) or 0
				g.a = smooth(math.clamp((g.p - g.fill) / (1 - g.fill), 0, 1))   -- the fill comes in a little after the stroke starts
				if g.p < 1 then allDone = false end
				if t2 then drawGroup(g) end
			end
			pcall(fx.update, el)
			FX.introA = alphaNow
			if FX.panel and FX.panelTrans and not panelRec then   -- the GIF finished loading: the panel's real value is now panelTrans
				for _, e in ipairs(rec) do if e.obj == FX.panel and e.prop == "BackgroundTransparency" then panelRec = e break end end
			end
			if panelRec then panelRec.val = FX.bg and FX.panelTrans or 0 end
			for _, e in ipairs(rec) do if e.obj.Parent then put(e, e.grp and e.grp.a or alphaNow) end end
			return allDone
		end
		-- SAFETY NET: if the animation ever breaks, it stops right there and the hub is shown normally anyway
		-- (everything visible, the click blocker removed, and your saved configuration still loaded).
		while alive do
			local okStep, done = pcall(frameStep)
			if not okStep then
				warn("[WORST Hub] Opening animation stopped (the hub is shown normally): " .. tostring(done))
				break
			end
			if done then break end
			RunService.RenderStepped:Wait()
		end
		pcall(function() addConn:Disconnect() end)
		FX.introA = nil
		for _, o in ipairs(fxObjects) do pcall(function() o:Destroy() end) end   -- the pen strokes / wipe masks are gone
		if not alive then return end
		pcall(function() if panelRec then panelRec.val = FX.bg and FX.panelTrans or 0 end end)
		for _, e in ipairs(rec) do if e.obj.Parent then pcall(put, e, 1) end end   -- exactly the original look
		pcall(function() blocker:Destroy() end)
		local okLoad, errLoad = pcall(Config.autoLoad)
		if not okLoad then
			warn("[WORST Hub] Couldn't load the saved configuration: " .. tostring(errLoad))
			Config.ready = true   -- Auto Save still works
		end
	end)
end
------------------------------------------------------------------ UNLOAD CONFIRMATION (X button)
local closeBtn = new("TextButton", {
	Name = "CloseButton", Position = UDim2.fromOffset(1383, 22), Size = UDim2.fromOffset(40, 30),
	BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
}, window)
closeBtn.MouseEnter:Connect(function() closeLabel.TextColor3 = Color3.fromRGB(144, 144, 144) end)
closeBtn.MouseLeave:Connect(function() closeLabel.TextColor3 = C.text end)

local dialogOpen = false
-- Opens a Yes / No dialog.
local function openConfirmDialog(titleText, subText, onYes, unloading)
	if dialogOpen or not alive then return end
	dialogOpen = true
	mode = nil
	if closeOpenDropdown then closeOpenDropdown() end

	local backdrop = new("TextButton", {
		Name = "UnloadDialog", Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 80, Active = true,
	}, window)
	corner(backdrop, UDim.new(0, 28))

	local dlg = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(WINDOW_W / 2, WINDOW_H / 2),
		Size = UDim2.fromOffset(520, 220), BackgroundColor3 = C.card, BorderSizePixel = 0,
	}, backdrop)
	corner(dlg, UDim.new(0, 16))
	stroke(dlg, Color3.fromRGB(57, 57, 57), 1)
	local dlgScale = new("UIScale", { Scale = 0.88 }, dlg)

	label(dlg, titleText, 260, 62, 25, C.text, Enum.Font.GothamBold,
		Enum.TextXAlignment.Center).Size = UDim2.fromOffset(500, 36)
	label(dlg, subText, 260, 100, 16, C.sub, Enum.Font.Gotham,
		Enum.TextXAlignment.Center).Size = UDim2.fromOffset(500, 24)

	-- Builds one button of the dialog.
	local function dialogButton(text, x, color, hover)
		local b = new("TextButton", {
			Position = UDim2.fromOffset(x, 140), Size = UDim2.fromOffset(180, 48), BackgroundColor3 = color,
			Text = text, TextColor3 = Color3.new(1, 1, 1), TextSize = 19, Font = Enum.Font.GothamMedium,
			AutoButtonColor = false,
		}, dlg)
		corner(b, UDim.new(0, 10))
		b.MouseEnter:Connect(function() tween(b, { BackgroundColor3 = hover }) end)
		b.MouseLeave:Connect(function() tween(b, { BackgroundColor3 = color }) end)
		return b
	end
	local yes = dialogButton("Yes", 62, Color3.fromRGB(91, 91, 91), Color3.fromRGB(112, 112, 112))
	local no  = dialogButton("No", 278, Color3.fromRGB(44, 44, 44), Color3.fromRGB(59, 59, 59))

	tw(backdrop, { BackgroundTransparency = 0.45 }, 0.2, Enum.EasingStyle.Quad)
	tw(dlgScale, { Scale = 1 }, 0.3, Enum.EasingStyle.Back)

	no.MouseButton1Click:Connect(function()
		if not dialogOpen then return end
		dialogOpen = false
		tw(backdrop, { BackgroundTransparency = 1 }, 0.12, Enum.EasingStyle.Quad)
		tw(dlgScale, { Scale = 0.88 }, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.13, function() backdrop:Destroy() end)
	end)

	yes.MouseButton1Click:Connect(function()
		if not dialogOpen then return end
		if unloading then
			onYes()
			return
		end
		dialogOpen = false
		tw(backdrop, { BackgroundTransparency = 1 }, 0.12, Enum.EasingStyle.Quad)
		tw(dlgScale, { Scale = 0.88 }, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.13, function() backdrop:Destroy() end)
		task.spawn(onYes)
	end)
end
Config.confirm = function(titleText, subText, onYes) openConfirmDialog(titleText, subText, onYes, false) end

-- Opens the "Do you want to Unload the Script?" dialog.
local function openUnloadDialog()
	openConfirmDialog("Do you want to Unload the Script?", "This stops everything it was doing and closes the UI.", function()
		cleanup()
		if env.WORSTHubRecord == record then record.unloaded = true end
		print("[WORST Hub] Unloaded.")
	end, true)
end
closeBtn.MouseButton1Click:Connect(openUnloadDialog)

------------------------------------------------------------------ KEYBOARD: minimize key + keybind capture
-- One handler for both, so the key you are assigning never also minimizes the hub.
connect(UserInputService.InputBegan, function(input, gameProcessed)
	if keybindCapture then
		keybindCapture(input)
		return
	end
	if gameProcessed or not alive or dialogOpen then return end
	if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
	if input.KeyCode ~= minimizeKey then return end
	if minimized then
		task.spawn(restore)
	else
		task.spawn(minimize)
	end
end)



print("[WORST Hub] UI loaded.")
