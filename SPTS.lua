--// (1.43 TEST - Psychic calculator fix; NOT on main yet) =====================================================================================================
--// WORST Hub (Super Power Training Simulator)
--//   * Home     : welcome line, PLAYER STATUS card (your 5 SPTS stats), 4 right-hand status cards, Discord card (Ping / FPS / Executor)
--//   * Main     : Train (Main / Sub Train, BT Chain, Death Grind, Auto Train ...), Quest (Auto Quest, Auto Claim), Teleport
--//   * Stats    : Buy (Auto Buy Multipliers), Estimate (time to reach a stat goal)
--//   * Hunt     : Kill (Auto Kill)
--//   * Shop     : Exclusive (the Shard shop, with pictures), Trade (Auto Open Packs), Collectibles (pictures + auto claim)
--//   * SPTS Wiki: everything in the game from its own data (Training Spots, Items, Quests, Skills, Packs, Hunt, Ranks) + search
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
SPTS.BUILD = "nocache 24"   -- (shown in the Estimate check lines in Logs: tells which file you are running)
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
	-- the dumbbell works anywhere, so with Fist Weight the Fist spot is used (no teleport) - one tool at a time, never two
	["Fist Weight"] = { "Body Toughness", "Movement/Jump", "None" },   -- (Body Toughness = you go to the BT area WITH the dumbbell in hand; no Body Chains / Psychic)
	["Body Toughness"] = { "Fist Strength", "Fist Weight", "Movement/Jump", "Psychic" },
	["Body Chains"] = { "None" },   -- (the chain is held on its own)
	-- Body Toughness: only under 1M Psychic Power (no Psychic area yet) -> the BT area (Death Grind / Rest Time too), meditating there
	Psychic = { "None", "Body Toughness" },   -- ("None" first: picking Psychic never lands on the BT one by itself)
}
-- EVERYONE ELSE uses the same Main Train list: the chain is only a Main Train (Body Chains has no Sub Train), Psychic has no Sub Train.
SPTS.NORMAL_SUB = {
	["Fist Strength"] = { "Fist Strength", "Movement/Jump", "None" },
	["Fist Weight"] = { "Body Toughness", "Movement/Jump", "None" },
	["Body Toughness"] = { "Fist Strength", "Fist Weight", "Movement/Jump", "Psychic" },
}
SPTS.SUB_FOR.Psychic = true   -- (training works the same for Normal and Special: only the extras differ)
-- the Sub Train list of the Main Train shown now (nil = no Sub Train)
function SPTS.subList() return SPTS.SPECIAL_SUB[SPTS.mainShown] end   -- (same lists for Normal and Special)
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
-- true when your Psychic Power is under 1M (no Psychic area yet)
function SPTS.psyUnder1M()
	for _, st in ipairs(SPTS.STATS or {}) do
		if st.key == "PP" then local ok, v = pcall(SPTS.read, st) if ok and tonumber(v) then return v < 1e6 end end
	end
	return false
end
function SPTS.usable(list, keep)
	local out = {}
	for _, o in ipairs(list) do
		local gate = (o == "Fist Weight" and "Fist Weight") or (o == "Body Chains" and "Body Chains") or nil
		-- (Psychic's "Body Toughness" Sub Train: only under 1M Psychic Power)
		local psyBT = list == SPTS.SPECIAL_SUB.Psychic and o == "Body Toughness"
		if psyBT then
			if o == keep or SPTS.psyUnder1M() then out[#out + 1] = o end
		elseif not gate or o == keep or SPTS.canUse(gate) ~= false then out[#out + 1] = o end
	end
	return out
end
SPTS.mainShown = "Movement Speed"   -- what the Main Train dropdown shows ([Special] names; the same as mainTrain for everyone else)
SPTS.fistWeight = false   -- [Special] Main Train "Fist Weight": the dumbbell instead of the Fist tool
SPTS.bodyChains = false   -- [Special] Main Train "Body Chains": always the best chain you can equip
-- FIST WEIGHT (the dumbbell, tool "Fist Training2", slot 6): FS needed for Weight I..VII. The hub lifts the highest one you can.
SPTS.FIST_WEIGHTS = { 250e12, 30e15, 3e18, 300e18, 35e21, 3.5e24, 400e24 }   -- (VII = 400Sp: the game's FS_Weight data)
SPTS.ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII" }
-- [Special]: works out the real training from the Main + Sub Train (Psychic's Sub Train "Body Toughness" meditates in the BT area)
function SPTS.applySpecial()
	local shown, sub = SPTS.mainShown, SPTS.subTrain
	SPTS.fistWeight = shown == "Fist Weight"
	SPTS.bodyChains = shown == "Body Chains"
	if shown == "Psychic" and sub == "Body Toughness" then
		-- Psychic + Body Toughness (under 1M PP): you meditate IN the BT area - so it trains like Body Toughness
		-- (the BT spots, Death Grind, Rest Time), with the Meditate tool in your hand
		SPTS.mainTrain = "Body Toughness"
	else
		SPTS.mainTrain = SPTS.SPECIAL_MAIN[shown] or "Movement Speed"
	end
	-- Fist Weight + Sub Train Body Toughness: the hub moves you to the BT area (Death Grind / Rest Time too) with the dumbbell in hand
	if shown == "Fist Weight" and sub == "Body Toughness" then SPTS.mainTrain = "Body Toughness" end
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
-- TELEPORT LOG: every time the hub moves you more than TP_LOG_MIN studs it writes a line in Logs (who moved you + how far)
SPTS.TP_LOG_MIN = 5
function SPTS.logTp(who, hrp, to)
	SPTS.lastHubTp = os.clock()   -- (the "moved by something else" watcher in the Logs part ignores the moments right after this)
	pcall(function()
		local pos = typeof(to) == "CFrame" and to.Position or to
		local d = (hrp.Position - pos).Magnitude
		if d > SPTS.TP_LOG_MIN then
			local spot = SPTS.currentSpot and SPTS.currentSpot.name
			SPTS.log("info", ("Teleport (%s): moved %d studs%s"):format(who, math.floor(d + 0.5), spot and (" - spot: " .. spot) or ""))
		end
	end)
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
		{ name = "100K BT area (Igloo)", real = 100e3, at = 5e3,   afk = 360e3,  cf = CFrame.new(1635.043701171875, 261.3131103515625, 2248.6640625, 0.32291916012763977, 0.08155931532382965, 0.9429057836532593, -1.3773545637363327e-09, 0.9962798953056335, -0.0861760601401329, -0.9464265704154968, 0.027827901765704155, 0.32171788811683655) },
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
-- RANDOM SPOTS: some areas have several places to stand. Each time the hub goes to the area it picks one (see SPTS.rollSpot):
--   alts   = a list of exact CFrames, one of them is picked
--   around = a centre CFrame: a random point within AROUND_RADIUS studs of it (flat, same height)
--   neither = always the exact CFrame (cf)
-- (the facing direction is the old one of that area; the spot's cf stays the base for the leash, the Wiki and the teleport list)
SPTS.AROUND_RADIUS = 8   -- (was 15: some random places were a bit outside the training area)
do
	local function find(mode, name)
		for _, sp in ipairs(SPTS.SPOTS[mode] or {}) do if sp.name == name then return sp end end
	end
	local function around(mode, name, x, y, z)
		local sp = find(mode, name)
		if sp then sp.cf = CFrame.new(x, y, z) * sp.cf.Rotation sp.around = sp.cf end
	end
	local function exact(mode, name, x, y, z)
		local sp = find(mode, name)
		if sp then sp.cf = CFrame.new(x, y, z) * sp.cf.Rotation end
	end
	local function alts(mode, name, list)
		local sp = find(mode, name)
		if not sp then return end
		local rot = sp.cf.Rotation
		sp.alts = {}
		for i, v in ipairs(list) do sp.alts[i] = CFrame.new(v[1], v[2], v[3]) * rot end
		sp.cf = sp.alts[1]
	end
	local PSY = "Psychic"
	around(PSY, "1M Psychic area", -2531.41, 5486.55, -533.80)
	around(PSY, "1B Psychic area", -2562.38, 5501.04, -439.66)
	alts(PSY, "1T Psychic area", { { -2584.24, 5516.65, -492.34 }, { -2581.01, 5516.46, -501.45 }, { -2578.61, 5516.32, -508.25 },
		{ -2576.60, 5516.20, -513.90 }, { -2572.74, 5519.72, -507.80 } })
	around(PSY, "1Qa Psychic area", -2551.37, 5412.75, -494.24)
	around(PSY, "100Qa Psychic area", -2565.96, 5517.82, -541.50)
	around(PSY, "10Qi Psychic area", -2599.63, 5517.62, -450.03)
	around(PSY, "1Sx Psychic area", -2609.23, 5554.21, -557.76)
	around(PSY, "250Sx Psychic area", -2642.34, 5570.75, -430.98)
	around(PSY, "60Sp Psychic area", -2633.80, 5550.75, -505.14)
	exact(PSY, "150Oc Psychic area", -2737.07, 5632.80, -541.52)
	local BT = "Body Toughness"
	alts(BT, "10T BT area", { { -289.71, 281.52, 1007.11 }, { -283.22, 281.52, 1006.77 }, { -276.30, 281.52, 1007.35 }, { -269.64, 281.52, 1007.35 } })
	alts(BT, "100B BT area", { { -269.36, 281.51, 991.44 }, { -277.06, 281.52, 991.31 }, { -283.06, 281.51, 991.20 }, { -290.23, 281.52, 991.08 } })
	alts(BT, "1B BT area", { { -255.83, 286.89, 979.22 }, { -249.30, 286.89, 979.56 }, { -243.97, 286.89, 979.84 } })
end
-- Picks the place to stand for a spot. reroll = true when the hub just came to the area (new area, respawn, turned on): a new random
-- place. Otherwise the same one as before. A place where a player stands within the Avoid Radius is skipped when Hop If Player Near Spot
-- is on (it tries 8 times; if every try is near a player the last one is used and the hop check does its job).
function SPTS.rollSpot(sp, reroll)
	if not (sp.alts or sp.around) then return sp.cf end
	if sp._pick and not reroll then return sp._pick end
	local function cand()
		if sp.alts then return sp.alts[math.random(1, #sp.alts)] end
		local a, r = math.random() * 2 * math.pi, SPTS.AROUND_RADIUS * math.sqrt(math.random())
		return sp.around + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
	end
	local pick = cand()
	if SPTS.antiNear then
		for _ = 1, 8 do
			if not SPTS.antiNear(pick) then break end
			pick = cand()
		end
	end
	sp._pick = pick
	return pick
end

-- AFTER A RESPAWN the game puts you on the ground by itself: for RESPAWN_HOLD seconds the hub teleports you nowhere
-- (Auto Train, Death Grind, Hunt ... all wait), then takes you where you should be.
SPTS.RESPAWN_HOLD = 2
SPTS.respawnHoldUntil = 0
player.CharacterAdded:Connect(function() SPTS.respawnHoldUntil, SPTS.afterRespawn = os.clock() + SPTS.RESPAWN_HOLD, true end)
-- IDLE (Anti Report > Wait After Player Death): while SPTS.idleUntil is in the future the hub does nothing - no teleports, no W / S taps,
-- no Auto Kill - everything that waits for tpHeld() waits. SPTS.idleLeft() = seconds left.
SPTS.idleUntil = 0
function SPTS.idleLeft() return math.max(0, (SPTS.idleUntil or 0) - os.clock()) end
function SPTS.tpHeld() return os.clock() < SPTS.respawnHoldUntil or os.clock() < (SPTS.idleUntil or 0) end
-- NO TELEPORT (Anti Staff): after a staff teleport the hub keeps equipping / training as before, but it does NOT teleport you anywhere
-- (not back to the spot, not to a target) until this runs out. tpBlocked() = every place that would move you checks this.
SPTS.noTpUntil = 0
function SPTS.noTpLeft() return math.max(0, (SPTS.noTpUntil or 0) - os.clock()) end
function SPTS.tpBlocked() return SPTS.tpHeld() or SPTS.noTpLeft() > 0 end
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
	-- the FASTEST chain, not just the highest: a new chain starts in its first area (100 BT area), which can be slower than the
	-- chain before it in a high area. Same rule as the Calculator (EG.bestChainAt: the chain's strength from the game's data x
	-- 2 per area). Falls back to the highest chain when the game's chain data can't be read.
	local est = SPTS.est
	if est and est.bestChainAt then
		local ok, n = pcall(est.bestChainAt, bt)
		if ok and type(n) == "number" and n > 0 then return n end
	end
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
-- SPEED TEST: SPTS.speedTest("what", seconds) records every frame for a moment after an action (open / close / tab click) and writes ONE
-- Logs line: the FPS during it next to the normal FPS from just before, the worst frame and how many frames were slow (over 33 ms).
-- The window / tab lines are only written when the action was slow (worst frame over 40 ms); open / close always write one.
do
	local RS = game:GetService("RunService")
	local ring, ri, rsum = {}, 0, 0   -- the last 60 frames: the "normal" FPS
	RS.Heartbeat:Connect(function(dt)
		ri = ri % 60 + 1
		rsum = rsum - (ring[ri] or 0) + dt
		ring[ri] = dt
	end)
	local busy = false
	function SPTS.speedTest(label, secs, always)
		if busy then return end
		busy = true
		local n0 = #ring
		local normal = (n0 > 5 and rsum > 0) and (n0 / rsum) or nil
		local frames, sum, worst, slow = 0, 0, 0, 0
		local t0 = os.clock()
		local conn
		conn = RS.Heartbeat:Connect(function(dt)
			frames, sum = frames + 1, sum + dt
			if dt > worst then worst = dt end
			if dt > 0.033 then slow = slow + 1 end
			if os.clock() - t0 >= (secs or 0.8) then
				conn:Disconnect()
				busy = false
				if frames > 0 and sum > 0 and (always or worst > 0.04) and SPTS.log then
					SPTS.log("info", ("Speed test - %s: %d FPS during it (normal %s)  |  worst frame %d ms  |  %d slow frame%s"):format(
						label, math.floor(frames / sum + 0.5), normal and tostring(math.floor(normal + 0.5)) or "?", math.floor(worst * 1000 + 0.5),
						slow, slow == 1 and "" or "s"))
				end
			end
		end)
	end
end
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

local titleLabel = label(window, 'WORST •<font color="rgb(170,170,170)">Super Power Training Sim</font>  <font size="22" color="rgb(255,150,40)">Sinstick v1.43 TEST</font>', 108, 39, 33, C.text, Enum.Font.GothamBold)
titleLabel.Size = UDim2.fromOffset(1150, 41)   -- wider so the version tag fits
SPTS.subtitle = label(window, SPECIAL_IDS[player.UserId] and "Special" or "Ultimate", 108, 72, 19, C.sub, Enum.Font.Gotham)   -- (Special users see "Special"; Hunt key users see the time left)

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
		if (not window.Visible and not ghostShowing) or SPTS.uiBusy then return end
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
		if not (FX.bg and window.Visible) or SPTS.uiBusy then return end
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
		if not (grad and window.Visible) or SPTS.uiBusy then return end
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
		if not window.Visible or SPTS.uiBusy then return end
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
	{ "Wiki",       "wiki",       GAME_ICONS.rank, 451 },
	{ "Players",    "players",    "👥", 514 },
	{ "Logs",       "logs",       "📝", 577 },
	{ "Webhook",    "webhook",    "🔔", 640 },
	{ "Settings",   "settings",   "⚙", 703 },   -- next tab = previous y + 63
}
-- the SHOP tab is for Special users (= everyone now).
-- The HUNT tab is there for everyone, but normal users need a Hunt key to open it (see HUNT KEY below).
-- The PLAYERS tab is gone for everyone: for Special users it's the "Players" page inside the Hunt tab.
do
	local gone = SPTS.SPECIAL and { "Players" } or { "Shop", "Players" }
	for _, name in ipairs(gone) do
		for i, item in ipairs(navItems) do
			if item[1] == name then
				table.remove(navItems, i)
				for j = i, #navItems do navItems[j][4] = navItems[j][4] - 63 end
				break
			end
		end
	end
end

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
	navLabels[name] = label(NAV.scroll, (name == "Main" and SPTS.SPECIAL) and "Special" or (name == "Wiki" and "SPTS Wiki") or name, 87, y - NAV.top, 22, IDLE_TEXT, Enum.Font.Gotham)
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
	-- HUNT without access (normal user, no valid key): ask for a key instead of opening the tab
	if name == "Hunt" and not (SPTS.huntAccess and SPTS.huntAccess()) then
		if SPTS.askHuntKey then SPTS.askHuntKey() end
		return
	end
	currentTab = name
	if not instant and SPTS.speedTest then pcall(SPTS.speedTest, "Tab " .. tostring(name), 0.8, false) end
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

-- HUNT KEY (normal users): the Hunt tab opens with a key. Each key works once per account (Roblox account = UserId).
--   W_Uron  -> 1 day      W_Altex -> 1 week      (using a key while one is still running adds the time on top)
-- Saved in hunt_key.json in the hub's folder: { ["<UserId>"] = { used = { W_Uron = true }, expires = <os.time()> } }
-- Special users don't need a key. When the time runs out: the Hunt tab locks again and Auto Kill turns off.
SPTS.HUNT_KEYS = { W_Uron = 86400, W_Altex = 604800 }
do
	local KEY_FILE = "hunt_key.json"
	local uid = tostring(player.UserId)
	local function readAll()
		local ok, d = pcall(function() return HttpService:JSONDecode(Store.read(KEY_FILE) or "{}") end)
		return (ok and type(d) == "table") and d or {}
	end
	local function myRec()
		local rec = readAll()[uid]
		if type(rec) ~= "table" then rec = {} end
		if type(rec.used) ~= "table" then rec.used = {} end
		return rec
	end
	function SPTS.huntExpires()
		local e = tonumber(myRec().expires)
		return (e and e > os.time()) and e or nil
	end
	function SPTS.huntAccess()
		return SPTS.SPECIAL or SPTS.huntExpires() ~= nil
	end
	-- returns true, or false + the reason
	function SPTS.redeemHuntKey(key)
		key = tostring(key or ""):gsub("^%s+", ""):gsub("%s+$", "")
		local dur = SPTS.HUNT_KEYS[key]
		if not dur then return false, "Wrong key" end
		local all = readAll()
		local rec = type(all[uid]) == "table" and all[uid] or {}
		rec.used = type(rec.used) == "table" and rec.used or {}
		if rec.used[key] then return false, "This key was already used on this account" end
		rec.used[key] = true
		rec.expires = math.max(os.time(), tonumber(rec.expires) or 0) + dur
		all[uid] = rec
		local ok = pcall(Store.write, KEY_FILE, HttpService:JSONEncode(all))
		if not ok then return false, "Couldn't save the key" end
		SPTS.log("info", ("Hunt key %s used - Hunt unlocked until %s."):format(key, os.date("%Y-%m-%d %H:%M", rec.expires)))
		return true
	end

	-- SUBTITLE: "ULTIMATE" is typed out, then it turns into the time left (counts down every second)
	local sub = SPTS.subtitle
	local animating = false
	local function left(sec)
		local d = math.floor(sec / 86400)
		local h, m, s2 = math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60), sec % 60
		return (d > 0 and (d .. "d ") or "") .. ("%02d:%02d:%02d left"):format(h, m, s2)
	end
	function SPTS.huntKeyAnim()
		if not sub or animating then return end
		animating = true
		task.spawn(function()
			for i = #sub.Text, 0, -1 do sub.Text = sub.Text:sub(1, i) task.wait(0.03) end
			local word = "ULTIMATE"
			for i = 1, #word do sub.Text = word:sub(1, i) task.wait(0.12) end
			task.wait(1.4)
			for i = #word, 0, -1 do sub.Text = word:sub(1, i) task.wait(0.05) end
			animating = false
		end)
	end
	if not SPTS.SPECIAL then
		task.spawn(function()
			local had = SPTS.huntExpires() ~= nil
			while alive do
				local e = SPTS.huntExpires()
				if not animating and sub then
					local t = e and left(e - os.time()) or "Ultimate"
					if sub.Text ~= t then sub.Text = t end
				end
				if had and not e then
					-- time's up: Auto Kill off, Hunt tab closed
					SPTS.log("info", "Your Hunt key ran out - the Hunt tab is locked again.")
					local en = SPTS.huntEntry
					if en and en._setUI then pcall(en._setUI, false) end
					if currentTab == "Hunt" then setTab("Home") end
				end
				had = e ~= nil
				task.wait(1)
			end
		end)
	end

	-- KEY POP-UP (opens when a normal user without a key presses the Hunt tab)
	function SPTS.askHuntKey()
		if window:FindFirstChild("WORST_HuntKey") then return end
		local function tw(o, props, t) TweenService:Create(o, TweenInfo.new(t or 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play() end
		local dim = new("TextButton", { Name = "WORST_HuntKey", Size = UDim2.fromOffset(WINDOW_W, WINDOW_H),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 60 }, window)
		corner(dim, UDim.new(0, 28))
		tw(dim, { BackgroundTransparency = 0.45 }, 0.25)
		local W, H = 520, 250
		local panel = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 20),
			Size = UDim2.fromOffset(W, H), BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 61 }, dim)
		corner(panel, UDim.new(0, 18))
		stroke(panel, C.stroke, 1, 0.4)
		tw(panel, { Position = UDim2.new(0.5, 0, 0.5, 0) }, 0.25)
		local function z(o) o.ZIndex = 62 return o end
		z(label(panel, "Hunt Key", 24, 34, 24, C.text, Enum.Font.GothamBold))
		z(label(panel, "Enter a key to unlock the Hunt tab", 24, 64, 16, C.sub, Enum.Font.Gotham))
		local x = z(new("TextButton", { Position = UDim2.fromOffset(W - 56, 16), Size = UDim2.fromOffset(38, 38),
			BackgroundColor3 = C.iconBg, Text = "X", TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamBold, AutoButtonColor = false }, panel))
		corner(x, UDim.new(1, 0))
		local box = z(new("TextBox", { Position = UDim2.fromOffset(24, 98), Size = UDim2.fromOffset(W - 48, 46),
			BackgroundColor3 = C.card, Text = "", PlaceholderText = "Key", PlaceholderColor3 = Color3.fromRGB(120, 120, 120),
			TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamMedium, ClearTextOnFocus = false,
			TextXAlignment = Enum.TextXAlignment.Left }, panel))
		corner(box, UDim.new(0, 12))
		stroke(box, C.stroke, 1, 0.5)
		new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, box)
		local msg = z(label(panel, "", 24, 168, 15, Color3.fromRGB(255, 110, 110), Enum.Font.GothamMedium))
		local go = z(new("TextButton", { Position = UDim2.fromOffset(W - 24 - 150, 188), Size = UDim2.fromOffset(150, 44),
			BackgroundColor3 = Color3.fromRGB(70, 70, 70), Text = "Unlock", TextColor3 = C.text, TextSize = 18,
			Font = Enum.Font.GothamBold, AutoButtonColor = false }, panel))
		corner(go, UDim.new(0, 14))
		local closed = false
		local function close()
			if closed then return end
			closed = true
			tw(dim, { BackgroundTransparency = 1 }, 0.2)
			tw(panel, { Position = UDim2.new(0.5, 0, 0.5, 20) }, 0.2)
			task.delay(0.2, function() dim:Destroy() end)
		end
		local function try()
			if closed then return end
			local ok, why = SPTS.redeemHuntKey(box.Text)
			if not ok then msg.Text = why return end
			close()
			SPTS.huntKeyAnim()
			setTab("Hunt")
		end
		x.MouseButton1Click:Connect(close)
		go.MouseButton1Click:Connect(try)
		box.FocusLost:Connect(function(enter) if enter then try() end end)
	end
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
		-- true once a sheet's picture has arrived (if the executor can't tell, it counts as loaded)
		local function ready(img) local ok, v = pcall(function() return img.IsLoaded end) return (not ok) or v == true end
		holder.Visible = FX.bg
		-- the main panel stays solid until the first sheet is there (max 6 s), so it doesn't turn see-through over an empty background
		local w0 = os.clock()
		while alive and not ready(imgs[1]) and os.clock() - w0 < 6 do task.wait(0.05) end
		if not alive then return end
		FX.holder, FX.panel = holder, panel
		FX.panelTrans = 0.5   -- (was 0.8) main panel (higher = more of the animated background shows through)
		if FX.introA == nil then   -- (the opening animation is over: fade it instead of jumping; while it runs, the animation sets it)
			TweenService:Create(panel, TweenInfo.new(0.4), { BackgroundTransparency = FX.bg and FX.panelTrans or 0 }):Play()
		else
			panel.BackgroundTransparency = FX.bg and FX.panelTrans or 0 -- lets the animation show through the main panel
		end

		local PER = COLS * ROWS
		local t0, cur, lastF = os.clock(), 1, -1
		while alive and holder.Parent do
			if window.Visible and FX.bg then
				local f = math.floor((os.clock() - t0) * FPS) % TOTAL
				local sheet, k = math.floor(f / PER) + 1, f % PER
				-- (a sheet that hasn't loaded yet is skipped - the current frame stays - so the background never blinks empty)
				if f ~= lastF and imgs[sheet] and (sheet == cur or ready(imgs[sheet])) then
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
	local hopIfWant = hopIf   -- the "Hop if" YOU picked (the real one is never under Server Count)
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
	-- one Logs line at start: which version this is and why (the loader's flag), so "why am I Normal?" is easy to answer
	task.spawn(function()
		task.wait(2)
		local why = SPTS.SPECIAL and "your UserId is in SPECIAL_IDS" or "your UserId is not in SPECIAL_IDS (top of the script)"
		SPTS.log("info", ("Version: %s  |  account: %s  |  %s"):format(SPTS.SPECIAL and "Special" or "Normal", player.Name, why))
	end)
	local recent = loadRecent()
	recent[game.JobId] = os.time()
	pcall(Store.write, RECENT_FILE, HttpService:JSONEncode(recent))

	-- AUTO EXECUTE: the hub is queued to run again after a teleport (server hop, auto rejoin...), loaded from SCRIPT_URL
	-- (so it is always the newest version). Turning the toggle off writes autoexec.txt = 0 and the queued code then does nothing.
	local SCRIPT_URL = "https://raw.githubusercontent.com/sinstick/SinstickSPTS/refs/heads/test-1.43/SPTS.lua"   -- (TEST branch: back to main when merged)
	SPTS.SCRIPT_URL = SCRIPT_URL   -- (also used by Settings > Ui > Refresh/Reload Script)
	local autoExec = true
	local function queueSelf()
		local q = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
		if typeof(q) ~= "function" then return false end
		-- (queued once per server, even if you execute again) - but only for THIS version: if another version of the hub
		-- (main / test) was queued in this server first, that one would load after the hop instead (or both would)
		if env.WORSTQueuedFor == game.JobId then
			if env.WORSTQueuedURL == SCRIPT_URL then return true end
			local clear = clear_teleport_queue or clearteleportqueue or (syn and syn.clear_teleport_queue)
			if typeof(clear) == "function" and pcall(clear) then
				warn("[WORST Hub] Another hub version was queued in this server - replaced with this one")
			else
				warn("[WORST Hub] Another hub version is already queued in this server - after a hop THAT one loads. Rejoin to switch versions.")
				return true
			end
		end
		env.WORSTQueuedFor, env.WORSTQueuedURL = game.JobId, SCRIPT_URL
		pcall(q, ([[
if game.PlaceId ~= %d then return end
if not game:IsLoaded() then game.Loaded:Wait() end
local f = %q
if isfile and readfile and isfile(f) and readfile(f) == "0" then return end
task.wait(3)
loadstring(game:HttpGet(%q .. "?t=" .. os.time()))()   -- (the number makes the executor fetch a fresh copy, not a cached old one)
]]):format(game.PlaceId, STORE_DIR .. "/autoexec.txt", SCRIPT_URL))
		return true
	end

	-- the public servers of this game: { { id, playing, maxPlayers }, ... }
	-- Roblox's server list blocks you for a while after many requests (lots of hops in a row), so:
	--   * only 2 pages (200 servers) are read, not 5
	--   * the list is kept in WORST - SPTS/server_cache.json for 3 minutes and reused by the next hops
	--   * game:HttpGet first, then the executor's request() (some executors only let one of them reach roblox.com)
	local lastListError = nil
	local function getUrl(url)
		local ok, body = pcall(function() return game:HttpGet(url) end)
		if ok and type(body) == "string" and body ~= "" then return body end
		lastListError = tostring(body)
		local req = (syn and syn.request) or http_request or request or (http and http.request) or (fluxus and fluxus.request)
		if req then
			local ok2, res = pcall(req, { Url = url, Method = "GET" })
			if ok2 and type(res) == "table" then
				if tonumber(res.StatusCode) == 200 and res.Body then return res.Body end
				lastListError = "HTTP " .. tostring(res.StatusCode) .. (tonumber(res.StatusCode) == 429 and " (too many requests - Roblox blocks it for a few minutes)" or "")
			end
		end
		return nil
	end
	local CACHE_FILE, CACHE_KEEP = "server_cache.json", 180
	local function serverList(fresh)
		-- a fresh saved list (from this or the last server) first - unless fresh: player counts in a saved list
		-- can be up to 3 minutes old, too old when the count has to be right (Auto Server Hop)
		local okC, cached = false, nil
		if not fresh then okC, cached = pcall(function()
			local raw = Store.read(CACHE_FILE)
			local d = raw and HttpService:JSONDecode(raw)
			if type(d) == "table" and type(d.list) == "table" and os.time() - (tonumber(d.at) or 0) < CACHE_KEEP then return d.list end
		end) end
		if okC and cached and #cached > 0 then return cached end
		local out, cursor = {}, ""
		for _ = 1, 2 do
			local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s"):format(
				game.PlaceId, cursor ~= "" and ("&cursor=" .. cursor) or "")
			local data
			for try = 1, 3 do
				local body = getUrl(url)
				if body then
					local okJ, d = pcall(function() return HttpService:JSONDecode(body) end)
					if okJ and type(d) == "table" and type(d.data) == "table" then data = d break end
					lastListError = "Roblox answered without a list"
				end
				if try < 3 then task.wait(try * 2) end
			end
			if not data then break end
			for _, sv in ipairs(data.data) do
				if type(sv) == "table" and sv.id and tonumber(sv.playing) then
					out[#out + 1] = { id = sv.id, playing = tonumber(sv.playing), maxPlayers = tonumber(sv.maxPlayers) or 99 }
				end
			end
			cursor = data.nextPageCursor
			if not cursor or cursor == "" then break end
		end
		if #out > 0 then pcall(Store.write, CACHE_FILE, HttpService:JSONEncode({ at = os.time(), list = out })) end
		return out
	end

	-- joins the server whose player count is closest to Server Count (never this one, never a full one)
	SPTS.isHopping = function() return hopping end   -- (Auto Rejoin ignores error messages while a hop is teleporting)
	-- strict = Auto Server Hop: only servers with AT MOST Server Count players (fullest of those first), and never a
	-- server Roblox picks for you. Nothing like that right now = no hop (Auto Server Hop tries again later).
	local function hop(reason, strict)
		if hopping then return false, "already hopping" end
		hopping = true
		local list = serverList(strict)
		local good, skippedRecent, fits = {}, {}, 0
		for _, sv in ipairs(list) do
			if sv.id ~= game.JobId and sv.playing < sv.maxPlayers and (not strict or sv.playing <= serverCount) then
				fits = fits + 1
				if not recent[sv.id] then good[#good + 1] = sv else skippedRecent[#skippedRecent + 1] = sv end
			end
		end
		-- strict: the counts are fresh, so a server you were in earlier is fine again if it has few enough players now
		if strict and #good == 0 and #skippedRecent > 0 then good = skippedRecent end
		if strict then
			SPTS.log("info", ("Auto Server Hop: %d servers in the list, %d with %d player%s or fewer (%d of them you were in this hour)")
				:format(#list, fits, serverCount, serverCount == 1 and "" or "s", #skippedRecent))
		end
		table.sort(good, function(a, b)
			local da, db = math.abs(a.playing - serverCount), math.abs(b.playing - serverCount)
			if da ~= db then return da < db end
			return a.playing < b.playing
		end)
		if #good == 0 and strict then
			hopping = false
			if #list == 0 then return false, "couldn't get the server list" end
			return false, ("no server with %d player%s or fewer right now"):format(serverCount, serverCount == 1 and "" or "s")
		end
		if #good == 0 then
			if #list == 0 then
				-- no server list (Roblox blocks it for a while after many hops): Roblox picks a server itself
				SPTS.log("info", ("Server list unavailable (%s) - letting Roblox pick a server"):format(tostring(lastListError or "?")))
				if autoExec then queueSelf() end
				pcall(function() TeleportService:Teleport(game.PlaceId, player) end)
				task.wait(10)
				hopping = false
				return false, "couldn't get the server list, and Roblox's own pick didn't go through"
			end
			hopping = false
			return false, "no other server found (recent ones are skipped)"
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

	SPTS.hopServer = function(reason) return hop(reason) end   -- (Anti Report uses it)
	countEntry = {
		-- DROPDOWN "Server Count": players in the server you join
		type = "dropdown", name = "Server Count", icon = "👥", options = NUMS, default = tostring(serverCount), width = 120,
		desc = "How many players the server you join should have.",
		callback = function(opt)
			serverCount = tonumber(opt) or serverCount
			-- the real Hop if = what you picked, but at least Server Count + 2: joining a server with Server Count players
			-- makes it Server Count + 1 WITH you - a lower Hop if would hop straight out again, forever
			hopIf = math.max(hopIfWant, serverCount + 2)
			-- show the real value (also after a config load; _refresh only changes the text, it calls nothing)
			if hopIf > hopIfWant then task.defer(function() if hopIfEntry._refresh then hopIfEntry._refresh(tostring(hopIf)) end end) end
		end,
	}
	hopIfEntry = {
		-- DROPDOWN "Hop if": hop when the current server has this many players (numbers under Server Count are grey)
		type = "dropdown", name = "Hop if", icon = "🚪", options = NUMS, default = tostring(hopIf), width = 120,
		desc = "Hop away when the current server reaches this many players, you included (at least Server Count + 2, or it would hop right after joining).",
		isDisabled = function(opt) return (tonumber(opt) or 0) < serverCount + 2 end,
		callback = function(opt)
			hopIfWant = tonumber(opt) or hopIfWant
			hopIf = math.max(hopIfWant, serverCount + 2)
			if hopIf > hopIfWant then task.defer(function() if hopIfEntry._refresh then hopIfEntry._refresh(tostring(hopIf)) end end) end
		end,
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
						local _, why = hop(("%d players here"):format(n), true)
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
			if not ok then
				SPTS.log("info", "Hop Now didn't work: " .. tostring(why))
				error(why)   -- (shows "Failed" on the button)
			end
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

	-- SERVER VERSION: the game shows it in the bottom-left corner (PlayerGui.ScreenGui.VersionTxt, "1.17").
	-- Server age: PlayerGui.ScreenGui.ServerAgeTxt ("Server Age 1d 2h 07m").
	local function guiText(name)
		local pg = player:FindFirstChildOfClass("PlayerGui")
		local sg = pg and pg:FindFirstChild("ScreenGui")
		local l = sg and sg:FindFirstChild(name)
		return l and l:IsA("TextLabel") and l.Text or nil
	end
	SPTS.serverVersion = function()
		local t = guiText("VersionTxt")
		return t and t:match("(%d+%.%d+)") or nil
	end

	-- INFO "Server Details": version, build, server age, players, ping (updates every 2 s)
	local detailsEntry = { type = "info", name = "Server Details", icon = "🖥", noSave = true, desc = "Reading the server..." }
	task.spawn(function()
		while alive do
			pcall(function()
				local age = guiText("ServerAgeTxt")
				age = age and age:gsub("^%s*[Ss]erver [Aa]ge%s*", "") or "?"
				local ping
				pcall(function() ping = math.floor(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() + 0.5) end)
				local t = ("Version %s  ·  build %s  ·  up for %s  ·  %d/%d players  ·  ping %s  ·  server %s"):format(
					SPTS.serverVersion() or "?", tostring(game.PlaceVersion), age, #Players:GetPlayers(), Players.MaxPlayers,
					ping and (ping .. " ms") or "?", tostring(game.JobId):sub(1, 8))
				if detailsEntry._desc and detailsEntry._desc.Text ~= t then detailsEntry._desc.Text = t end
			end)
			task.wait(2)
		end
	end)

	-- BUTTON "Copy Server ID": the ID of the server you're in (game.JobId) goes to your clipboard
	local copyEntry = {
		type = "button", name = "Copy Server ID", icon = "📋", btnText = "Copy", noSave = true,
		desc = "Copies the ID of this server, so you (or a friend) can join it again with Join Server ID.",
		run = function()
			if typeof(setclipboard) ~= "function" then error("your executor can't copy") end
			setclipboard(tostring(game.JobId))
			SPTS.log("info", "Copied this server's ID: " .. tostring(game.JobId))
			return true
		end,
	}
	-- INPUT "Join Server ID": paste a server ID, press Enter -> joins that server (Auto Execute brings the hub with you)
	local joinEntry = {
		type = "input", name = "Join Server ID", icon = "🔗", placeholder = "Paste a server ID, then Enter", default = "", noSave = true,
		desc = "Joins that exact server of this game (the ID from Copy Server ID).",
		callback = function(text)
			local id = tostring(text or ""):gsub("%s", "")
			-- a server ID looks like 568125cf-995c-45a8-85ce-11c0dde68439
			if not id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then
				SPTS.log("info", "Join Server ID: that isn't a server ID (" .. id .. ")")
				return false
			end
			if id == game.JobId then
				SPTS.log("info", "Join Server ID: you're already in that server")
				return false
			end
			if autoExec then queueSelf() end
			SPTS.log("info", "Joining server " .. id)
			hopping = true   -- (Auto Rejoin ignores the teleport's own messages)
			local ok = pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, id, player) end)
			task.delay(10, function() hopping = false end)   -- (still here after 10 s = it didn't work: full / closed server)
			return ok
		end,
	}
	-- TOGGLE "Hop until an older server": while this server's version is HOP_NEW_FROM or NEWER (1.17, 1.18, 1.19 ...)
	-- it hops again and again (Auto Execute brings the hub back in each new server) until it lands on an older one (1.16 ...).
	-- Older servers are rare, so it can take many hops: max VER_MAX hops an hour (counted in hop_version.json), then it stops.
	local HOP_NEW_FROM = "1.17"
	local VER_FILE, VER_MAX = "hop_version.json", 40
	local function isNewVersion(ver)
		local a, b = tostring(ver or ""):match("^(%d+)%.(%d+)$")
		local x, y = HOP_NEW_FROM:match("^(%d+)%.(%d+)$")
		a, b, x, y = tonumber(a), tonumber(b), tonumber(x), tonumber(y)
		return a ~= nil and (a > x or (a == x and b >= y))
	end
	local verOn, verRun = false, 0
	local verEntry = {
		type = "toggle", name = "Hop until below v" .. HOP_NEW_FROM, icon = "🔎",
		desc = "Keeps hopping while the server is version " .. HOP_NEW_FROM .. " or newer (1.18 ...), until it finds an older one. Needs Auto Execute on.",
		callback = function(v)
			verOn = v == true
			verRun = verRun + 1
			if not verOn then FX.Status.set("hopver", nil) return end
			local my = verRun
			task.spawn(function()
				-- wait for the game's version text (max 30 s)
				local t0, ver = os.clock(), nil
				repeat ver = SPTS.serverVersion() task.wait(0.5) until ver or os.clock() - t0 > 30 or not (verOn and alive and my == verRun)
				if not (verOn and alive and my == verRun) then return end
				-- hops in the last hour
				local tries = {}
				pcall(function()
					local raw = Store.read(VER_FILE)
					local d = raw and HttpService:JSONDecode(raw)
					for _, at in ipairs(type(d) == "table" and d or {}) do if os.time() - at < 3600 then tries[#tries + 1] = at end end
				end)
				if not isNewVersion(ver) then
					SPTS.log("info", ("This server is version %s - staying here (Hop until below v%s)."):format(ver or "unknown", HOP_NEW_FROM))
					FX.Status.set("hopver", ("Server version %s - older than %s, staying"):format(ver or "?", HOP_NEW_FROM), 15)
					pcall(Store.write, VER_FILE, "[]")
					return
				end
				while verOn and alive and my == verRun do
					if #tries >= VER_MAX then
						SPTS.log("info", ("Hop until below v%s: %d hops in the last hour and only new servers - stopped. Try again later."):format(HOP_NEW_FROM, #tries))
						FX.Status.set("hopver", "Only new servers found - stopped hopping for now", 30)
						return
					end
					if not autoExec then
						FX.Status.set("hopver", "Hop until below v" .. HOP_NEW_FROM .. " needs Auto Execute after Hop / Rejoin on", 15)
						return
					end
					-- 5 s countdown before every hop (turn the toggle off during it to stay)
					for left = 5, 1, -1 do
						FX.Status.set("hopver", ("Server is v%s - hopping in %d s (turn off to stay)"):format(ver, left), 2)
						task.wait(1)
						if not (verOn and alive and my == verRun) then FX.Status.set("hopver", nil) return end
					end
					tries[#tries + 1] = os.time()
					pcall(Store.write, VER_FILE, HttpService:JSONEncode(tries))
					SPTS.log("info", ("Server is v%s - hopping to find an older one (%d this hour)"):format(ver, #tries))
					FX.Status.set("hopver", ("Server is v%s - hopping (%d this hour)"):format(ver, #tries))
					hop("looking for a server older than " .. HOP_NEW_FROM)
					if not (verOn and alive and my == verRun) then return end
					table.remove(tries)   -- (that hop didn't happen: don't count it)
					pcall(Store.write, VER_FILE, HttpService:JSONEncode(tries))
					FX.Status.set("hopver", "Couldn't hop - trying again in 30 s", 30)
					task.wait(30)
				end
			end)
		end,
	}

	return { countEntry, hopIfEntry, autoEntry, nowEntry, execEntry, detailsEntry, copyEntry, joinEntry, verEntry }
end)()

local TAB_SCRIPTS = {
	Home = {},
	Settings = { pages = { { name = "Ui", entries = {
		{
			-- BUTTON "Refresh/Reload Script": loads the newest copy of this same version (main or test) from GitHub right now.
			-- It asks GitHub for the branch's newest commit first and loads THAT exact commit, so it never gets an old copy
			-- (the normal branch link can keep serving the previous copy for a few minutes after an update).
			-- Your settings are saved first; the new copy closes this one by itself and loads them back.
			-- If the download or the code fails, this copy keeps running (the button shows Failed, the reason is in Logs / F9).
			type = "button", name = "Refresh/Reload Script", icon = "🔄", btnText = "Reload", noSave = true,
			desc = "Loads the newest version of this script from GitHub right now. Your settings stay.",
			run = function()
				local function fail(why)
					SPTS.log("info", "Reload failed: " .. why)
					warn("[WORST Hub] Reload failed: " .. why)
					error(why)
				end
				local url = SPTS.SCRIPT_URL
				if not url then fail("no script link") end
				local get = function(u) return game:HttpGet(u) end
				-- the newest commit of the branch -> its exact file (falls back to the branch link)
				local owner, repo, branch, path = url:match("^https://raw%.githubusercontent%.com/([^/]+)/([^/]+)/refs/heads/([^/]+)/(.+)$")
				local sha, src
				if owner then
					local ok, body = pcall(get, ("https://api.github.com/repos/%s/%s/commits/%s?t=%d"):format(owner, repo, branch, os.time()))
					local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
					sha = ok and ok2 and type(data) == "table" and type(data.sha) == "string" and data.sha or nil
					if sha then
						local okS, body2 = pcall(get, ("https://raw.githubusercontent.com/%s/%s/%s/%s"):format(owner, repo, sha, path))
						if okS then src = body2 end
					end
				end
				if not src then
					local ok, body = pcall(get, url .. "?t=" .. os.time())
					if not ok then fail("couldn't download the script: " .. tostring(body)) end
					src = body
				end
				if not (type(src) == "string" and #src > 1000) then fail("the download was empty") end
				local fn, err = loadstring(src)
				if not fn then fail("the downloaded script has an error: " .. tostring(err)) end
				local tag = sha and ("commit " .. sha:sub(1, 7)) or "branch link (couldn't read the newest commit)"
				print(("[WORST Hub] Reloading: %s (%d bytes)%s"):format(tag, #src,
					(env.WORSTHubSHA and sha and env.WORSTHubSHA == sha) and " - same commit as the last reload, nothing new on GitHub" or ""))
				env.WORSTHubSHA = sha or env.WORSTHubSHA
				pcall(Config.save, true)
				task.delay(0.3, function()   -- (lets the button show Done first; the new copy then replaces this one)
					local ran, why = pcall(fn)
					if not ran then warn("[WORST Hub] Reload failed: " .. tostring(why)) end
				end)
				return true
			end,
		},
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
			-- TOGGLE "Anti Afk": every PULSE_EVERY seconds it sends a quick right-click in the middle of the screen, the same kind
			-- of input a real mouse makes (through VirtualInputManager). In SPTS a right-click only starts / stops turning the camera,
			-- so it does nothing in the game. Nothing else is sent (no fake clicks on Roblox's idle signal any more).
			local PULSE_EVERY = 240   -- 4 minutes
			local run = 0
			local function pulse()
				pcall(function()
					if SPTS.onPhone and SPTS.onPhone() then   -- (phone: a touch; a mouse would hide the joystick + jump button)
						SPTS.restoreTouch()
						return
					end
					local VIM = game:GetService("VirtualInputManager")
					local cam = workspace.CurrentCamera
					local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
					local x, y = math.floor(vp.X / 2), math.floor(vp.Y / 2)
					VIM:SendMouseButtonEvent(x, y, 1, true, game, 0)    -- (1 = right mouse button)
					task.wait(0.05)
					VIM:SendMouseButtonEvent(x, y, 1, false, game, 0)
				end)
			end
			return {
				type = "toggle", name = "Anti Afk", icon = "⏰", default = true,
				desc = "Every 4 minutes: a quick right-click in the middle of the screen, like a real mouse. It does nothing in SPTS (only turns the camera).",
				callback = function(on)
					run = run + 1
					if not on then return end
					local my = run
					task.spawn(function()
						while alive and run == my do
							task.wait(PULSE_EVERY)
							if not (alive and run == my) then break end
							pulse()
						end
					end)
				end,
			}
		end)(),
		{
			-- BUTTON "Mini Ui": shrinks the hub into the small bubble (click the bubble or press the minimize key to come back).
			type = "button", name = "Mini Ui", icon = "📱", noSave = true,
			desc = "Hides the hub. A small box stays at the top (toggles that are on + time left on the Main Quest). Press Show on it, or the minimize key, to come back.",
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
	-- SERVERS: everything about servers in one place
	{ name = "Servers", entries = {
		HOP[6],   -- Server Details
		HOP[7],   -- Copy Server ID
		HOP[8],   -- Join Server ID
		HOP[5],   -- Auto Execute after Hop / Rejoin
		HOP[9],   -- Hop until below v1.17 (older server)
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
		HOP[1], HOP[2], HOP[3], HOP[4],   -- Server Count, Hop if, Auto Server Hop, Hop Now
	} },
	-- ANTI REPORT: everything about staying safe from other players
	{ name = "Anti Report", entries = (function()
		local deathOn, avoidOn, ignoreFriends = false, false, true
		local radius, resetMin, maxHops, idleMin = 20, 10, 6, 5
		-- true while the hub is grinding (Auto Train / Auto Kill / Auto Quest training). The two idles (after a player kill, after a staff
		-- teleport) only happen then: when you are doing something by hand there is nothing to pause.
		local function grinding()
			return (SPTS.trainOn or SPTS.killOn or SPTS.huntActive or SPTS.currentSpot ~= nil) and true or false
		end
		local HOPS_FILE = "antireport_hops.txt"
		local hopTimes, deaths, friendCache = {}, {}, {}
		local readyAt = os.clock() + 6   -- after a hop the new server gets a few seconds to load before any check
		pcall(function()
			local ok, raw = pcall(Store.read, HOPS_FILE)
			if ok and raw then for n in tostring(raw):gmatch("%d+") do hopTimes[#hopTimes + 1] = tonumber(n) end end
		end)
		local function saveHops()
			pcall(Store.write, HOPS_FILE, table.concat(hopTimes, ","))
		end
		-- hops left this hour (the list survives the re-execute after a hop)
		local function pruneHops()
			local keep, now = {}, os.time()
			for _, t in ipairs(hopTimes) do if now - t < 3600 then keep[#keep + 1] = t end end
			hopTimes = keep
		end
		-- the one place that hops for safety. Returns true when a hop was started.
		local function safeHop(why)
			if SPTS.isHopping and SPTS.isHopping() then return true end
			pruneHops()
			if #hopTimes >= maxHops then
				SPTS.log("info", ("Anti Report: wanted to hop (%s) but the limit of %d hops per hour is used up"):format(why, maxHops))
				readyAt = os.clock() + 30
				return false
			end
			hopTimes[#hopTimes + 1] = os.time()
			saveHops()
			SPTS.log("info", "Anti Report: hopping - " .. why)
			table.clear(deaths)
			local ok, err = SPTS.hopServer and SPTS.hopServer("Anti Report")
			if not ok and err then
				SPTS.log("info", "Anti Report: the hop didn't work: " .. tostring(err))
				readyAt = os.clock() + 15
				return false
			end
			return true
		end
		local function isFriend(pl)
			if not ignoreFriends then return false end
			local c = friendCache[pl.UserId]
			if c == nil then
				friendCache[pl.UserId] = false
				task.spawn(function()
					local ok, r = pcall(function() return player:IsFriendsWith(pl.UserId) end)
					friendCache[pl.UserId] = ok and r == true
				end)
				return false
			end
			return c
		end
		-- the closest other player to a position: name, studs
		local function nearestTo(pos)
			local best, bestD
			for _, pl in ipairs(Players:GetPlayers()) do
				if pl ~= player and not isFriend(pl) then
					local hrp = pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
					if hrp then
						local d = (hrp.Position - pos).Magnitude
						if not bestD or d < bestD then best, bestD = pl, d end
					end
				end
			end
			return best, bestD
		end
		local function myPos()
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			return hrp and hrp.Position
		end
		-- ROUND RADIUS: ON = a ball (3D distance: a player above or below you counts too). OFF = flat: sideways distance only,
		-- and only players at about your height (within FLAT_HEIGHT studs up or down).
		local roundOn = true
		local FLAT_HEIGHT = 10
		local function nearestIn(pos)   -- like nearestTo, but measured the way the Round Radius toggle says
			local best, bestD
			for _, pl in ipairs(Players:GetPlayers()) do
				if pl ~= player and not isFriend(pl) then
					local hrp = pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
					if hrp then
						local off = hrp.Position - pos
						local d
						if roundOn then d = off.Magnitude
						elseif math.abs(off.Y) <= FLAT_HEIGHT then d = Vector3.new(off.X, 0, off.Z).Magnitude end
						if d and (not bestD or d < bestD) then best, bestD = pl, d end
					end
				end
			end
			return best, bestD
		end

		-- Hop If Player Near Spot only works while the training is Body Toughness (this includes Body Chains and Death Grind)
		SPTS.nearHopOk = function()   -- only while the hub is really working (Auto Train / Auto Kill / Hunt / at a spot), not just because the Main Train dropdown says so
			if not grinding() then return false end
			return SPTS.mainTrain == "Body Toughness" or (SPTS.UM_OK == true and SPTS.dontDie == true)   -- (Hidden / Under the Map ON counts too)
		end

		-- called before the hub sends you to a spot: a player near it = hop instead of going
		SPTS.antiNear = function(cf)   -- true when a player is within the Avoid Radius of this place (used to skip it when picking a random spot)
			if not avoidOn or not SPTS.nearHopOk() or os.clock() < readyAt then return false end
			local pl, d = nearestIn(cf.Position)
			return pl ~= nil and d <= radius
		end
		SPTS.antiCheckSpot = function(cf)
			if not avoidOn or not SPTS.nearHopOk() or os.clock() < readyAt then return false end
			local pl, d = nearestIn(cf.Position)
			if pl and d <= radius then
				return safeHop(("%s is %d studs from the spot"):format(pl.Name, math.floor(d + 0.5)))
			end
			return false
		end
		-- while you train: the same check every second on the spot you are at
		task.spawn(function()
			while alive do
				task.wait(1)
				pcall(function()
					if not avoidOn or not SPTS.nearHopOk() or os.clock() < readyAt then return end
					local pos = (SPTS.lastSpotCF and os.clock() - (SPTS.lastSpotAt or -999) < 20) and SPTS.lastSpotCF.Position or myPos()
					if not pos then return end
					local pl, d = nearestIn(pos)
					if pl and d <= radius then
						safeHop(("%s is %d studs away"):format(pl.Name, math.floor(d + 0.5)))
					end
				end)
			end
		end)

		-- HOP FOR ALL (test): a player inside the Avoid Radius AROUND YOU, whatever you are doing -> a pop-up says the hub would hop. It does NOT hop.
		local hopAllOn = false
		local hopAllGui, hopAllText
		local function hopAllPopup(text)
			if not hopAllGui then
				hopAllGui = Instance.new("ScreenGui")
				hopAllGui.Name = "WORSTHopAllPopup"
				hopAllGui.ResetOnSpawn = false
				hopAllGui.IgnoreGuiInset = true
				hopAllGui.DisplayOrder = 2147483646
				hopAllGui.Parent = record.guiHome or gui.Parent
				local f = Instance.new("Frame")
				f.AnchorPoint = Vector2.new(0.5, 0)
				f.Position = UDim2.new(0.5, 0, 0, 70)
				f.Size = UDim2.fromOffset(420, 64)
				f.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
				f.BackgroundTransparency = 0.1
				f.Parent = hopAllGui
				local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, 14) c.Parent = f
				local st = Instance.new("UIStroke") st.Color = Color3.fromRGB(230, 230, 230) st.Thickness = 2 st.Parent = f
				hopAllText = Instance.new("TextLabel")
				hopAllText.BackgroundTransparency = 1
				hopAllText.Size = UDim2.new(1, -20, 1, 0)
				hopAllText.Position = UDim2.fromOffset(10, 0)
				hopAllText.Font = Enum.Font.GothamBold
				hopAllText.TextSize = 15
				hopAllText.TextWrapped = true
				hopAllText.TextColor3 = Color3.new(1, 1, 1)
				hopAllText.Parent = f
			end
			hopAllText.Text = text
			hopAllGui.Enabled = true
		end
		task.spawn(function()
			local wasNear = false
			while alive do
				task.wait(0.5)
				pcall(function()
					local pos = hopAllOn and os.clock() >= readyAt and myPos() or nil
					local pl, d
					if pos then pl, d = nearestIn(pos) end
					if pl and d <= radius then
						hopAllPopup(("%s is %d studs from you.\nThe hub WOULD hop now (test: it is not hopping)"):format(pl.Name, math.floor(d + 0.5)))
						if not wasNear then SPTS.log("info", ("Hop for all (test): %s entered the radius (%d studs) - would hop"):format(pl.Name, math.floor(d + 0.5))) end
						wasNear = true
					else
						if hopAllGui then hopAllGui.Enabled = false end
						wasNear = false
					end
				end)
			end
			pcall(function() if hopAllGui then hopAllGui:Destroy() end end)
		end)

		-- deaths to players: the first one goes back to training, the second one (inside the reset time) hops
		local function watch(char)
			local hum = char:WaitForChild("Humanoid", 10)
			local hrp = char:WaitForChild("HumanoidRootPart", 10)
			if not hum or not hrp then return end
			local lastPos = hrp.Position
			local conn = hrp:GetPropertyChangedSignal("Position"):Connect(function() lastPos = hrp.Position end)
			connect(hum.Died, function()
				conn:Disconnect()
				if not deathOn then return end
				local tag = hum:FindFirstChild("creator")
				local v = tag and tag:IsA("ObjectValue") and tag.Value
				local byPlayer = v and v:IsA("Player") and v ~= player
				local who = byPlayer and v.Name
				if not byPlayer then   -- no tag: a player within 80 studs when you died counts
					local pl, d = nearestTo(lastPos)
					if pl and d <= 80 then byPlayer, who = true, pl.Name end
				end
				if not byPlayer then return end
				local now = os.clock()
				local keep = {}
				for _, t in ipairs(deaths) do if now - t < resetMin * 60 then keep[#keep + 1] = t end end
				deaths = keep
				deaths[#deaths + 1] = now
				if #deaths >= 2 then
					SPTS.idleUntil = 0
					safeHop("died to " .. who .. " twice")
				elseif idleMin > 0 and grinding() then
					-- stay where you respawn and do nothing for a while, then go on with what you were doing
					SPTS.idleUntil = os.clock() + idleMin * 60
					SPTS.log("info", ("Anti Report: died to %s (1 of 2) - idle where you respawn for %d min, then back to work"):format(who, idleMin))
				else
					SPTS.log("info", ("Anti Report: died to %s (1 of 2) - %s"):format(who, (idleMin > 0 and not grinding()) and "not grinding, so no idle" or "going back once"))
				end
			end)
		end
		if player.Character then task.spawn(watch, player.Character) end
		connect(player.CharacterAdded, function(c) task.spawn(watch, c) end)

		local nearEntry = { type = "info", name = "Nearest Player", icon = "👁", noSave = true, desc = "Looking..." }
		task.spawn(function()
			while alive do
				pcall(function()
					local pos = myPos()
					local t = "No other player found."
					if pos then
						local pl, d = nearestTo(pos)
						if pl then t = ("%s - %d studs from you"):format(pl.Name, math.floor(d + 0.5)) end
						local cf = SPTS.lastSpotCF
						if cf and os.clock() - (SPTS.lastSpotAt or -999) < 20 then
							local p2, d2 = nearestTo(cf.Position)
							if p2 then t = t .. ("  |  %s - %d studs from your spot"):format(p2.Name, math.floor(d2 + 0.5)) end
						end
					end
					if nearEntry._desc and nearEntry._desc.Text ~= t then nearEntry._desc.Text = t end
				end)
				task.wait(1)
			end
		end)

		-- ANTI STAFF: you got moved a long way, the hub didn't do it and you didn't die = a staff member teleported you.
		-- The hub stays completely still (idle) for the chosen time, then goes on with what it was doing.
		local staffOn, staffMin, staffDist = false, 30, 0
		do
			local lastP, spawnedAt = nil, os.clock()
			connect(player.CharacterAdded, function() lastP, spawnedAt = nil, os.clock() end)
			connect(game:GetService("RunService").Heartbeat, function(dt)
				local c = player.Character
				local hrp = c and c:FindFirstChild("HumanoidRootPart")
				local hm = c and c:FindFirstChildOfClass("Humanoid")
				if not (hrp and hm) or hm.Health <= 0 then lastP = nil return end
				local pos = hrp.Position
				local prev = lastP
				lastP = pos
				if not staffOn or not prev or os.clock() - spawnedAt < 12 then return end
				local d = (pos - prev).Magnitude
				local expected = hrp.AssemblyLinearVelocity.Magnitude * math.min(dt, 0.2) * 1.5
				if d > math.max(staffDist, SPTS.TP_LOG_MIN) and d > expected + 3 and os.clock() - (SPTS.lastHubTp or -999) > 2 and not SPTS.tpHeld() and grinding() and os.clock() - (SPTS.lastVPress or -999) > (SPTS.VTP_WINDOW or 15) then
					SPTS.noTpUntil = os.clock() + staffMin * 60
					SPTS.log("info", ("Anti Staff: moved %d studs by something else (not the hub, not a death) - not teleporting back for %d min, keeps training where you are"):format(math.floor(d), staffMin))
				end
			end)
		end

		-- SHOW AURA (under "Hop If Player Near Spot"): a grey, see-through circle with the Avoid Radius around you, only while Auto Train
		-- or Auto Kill is working. Only you see it (the parts are made on your side). It follows the Avoid Radius slider.
		local auraOn = false
		local auraEntry
		do
			local RunService = game:GetService("RunService")
			local GREY, LIGHT = Color3.fromRGB(120, 120, 120), Color3.fromRGB(190, 190, 190)
			local N = 96
			local folder = Instance.new("Folder")
			folder.Name = "WORST_AvoidAura"
			local disc = Instance.new("Part")
			disc.Name = "Disc"
			disc.Anchored, disc.CanCollide, disc.CanQuery, disc.CanTouch, disc.CastShadow = true, false, false, false, false
			disc.Material = Enum.Material.SmoothPlastic
			disc.Color = Color3.fromRGB(110, 110, 110)
			disc.Shape = Enum.PartType.Cylinder
			disc.Parent = folder
			-- ROUND RADIUS ON: a see-through grey ball around you (the real shape of the check). OFF: only the flat circle.
			local ball = Instance.new("Part")
			ball.Name = "Ball"
			ball.Anchored, ball.CanCollide, ball.CanQuery, ball.CanTouch, ball.CastShadow = true, false, false, false, false
			ball.Material = Enum.Material.SmoothPlastic
			ball.Color = Color3.fromRGB(130, 130, 130)
			ball.Shape = Enum.PartType.Ball
			ball.Transparency = 0.88
			ball.Parent = folder
			local embers = Instance.new("ParticleEmitter")
			embers.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			embers.LightEmission = 0.7
			embers.Lifetime = NumberRange.new(2, 4)
			embers.Speed = NumberRange.new(2, 5)
			embers.Acceleration = Vector3.new(0, 1.5, 0)
			embers.Drag = 0.5
			embers.SpreadAngle = Vector2.new(25, 25)
			embers.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
			embers.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.2), NumberSequenceKeypoint.new(1, 1) })
			embers.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(200, 200, 200)), ColorSequenceKeypoint.new(1, Color3.fromRGB(110, 110, 110)) })
			embers.Shape = Enum.ParticleEmitterShape.Cylinder
			embers.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
			embers.EmissionDirection = Enum.NormalId.Right   -- (the disc lies on its side: its Right face points up)
			embers.Rate = 0
			embers.Parent = disc
			local segs, segCF, builtFor = {}, {}, nil
			local function rebuild()
				builtFor = radius
				for _, sg in ipairs(segs) do sg:Destroy() end
				table.clear(segs) table.clear(segCF)
				local len = 2 * math.pi * radius / N * 1.08
				local width = math.clamp(0.4 + radius * 0.01, 0.5, 3)
				for k = 1, N do
					local a = (k - 1) / N * 2 * math.pi
					local sg = Instance.new("Part")
					sg.Anchored, sg.CanCollide, sg.CanQuery, sg.CanTouch, sg.CastShadow = true, false, false, false, false
					sg.Material = Enum.Material.Neon
					sg.Size = Vector3.new(len, 0.35, width)
					sg.Color = GREY
					sg.Transparency = 0.25
					sg.Parent = folder
					segs[k] = sg
					segCF[k] = CFrame.new(math.cos(a) * radius, 0, math.sin(a) * radius) * CFrame.Angles(0, -(a + math.pi / 2), 0)
				end
				disc.Size = Vector3.new(0.2, radius * 2, radius * 2)
				embers.Rate = math.clamp(radius * 0.5, 8, 160)
			end
			table.insert(cleanupHooks, function() folder:Destroy() end)
			local lastWhy = false
			connect(RunService.RenderStepped, function()
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				-- the ring follows the Show Aura toggle only (no other conditions)
				local why
				if not auraOn then why = "Show Aura is off"
				elseif not (hrp and hum and hum.Health > 0) then why = "you have no character right now" end
				if why ~= lastWhy then
					lastWhy = why
					if auraOn then SPTS.log("info", why and ("Show Aura: hidden - " .. why) or ("Show Aura: showing (" .. radius .. " studs)")) end
				end
				if why then
					if folder.Parent then folder.Parent = nil end
					return
				end
				if builtFor ~= radius then rebuild() end
				local down = hum.HipHeight + hrp.Size.Y / 2
				local center = CFrame.new(hrp.Position - Vector3.new(0, down - 0.15, 0))
				disc.CFrame = center * CFrame.Angles(0, 0, math.pi / 2)
				ball.Size = Vector3.new(radius * 2, radius * 2, radius * 2)
				ball.CFrame = CFrame.new(hrp.Position)
				ball.Transparency = roundOn and (0.88 + math.sin(os.clock() * 1.6) * 0.02) or 1
				disc.Transparency = 0.25 + math.sin(os.clock() * 1.6) * 0.03
				local head = (os.clock() * 0.35) % 1   -- two lights spin around the ring
				for k = 1, N do
					local t = (k - 1) / N
					local d1, d2 = (head - t) % 1, (head + 0.5 - t) % 1
					local lit = math.max((1 - math.min(d1, d2) * 2.2) ^ 3, 0)
					local sg = segs[k]
					sg.CFrame = center * segCF[k]
					sg.Transparency = 0.25 - 0.2 * lit
					sg.Color = GREY:Lerp(LIGHT, lit * lit)
				end
				if folder.Parent ~= workspace then folder.Parent = workspace end
			end)
		end
		auraEntry = {
			type = "toggle", name = "Show Aura", icon = "🔵", default = false,
			desc = "Shows a grey circle around you with the Avoid Radius, whenever this is on. Only you can see it.",
			callback = function(v) auraOn = v == true end,
		}
		-- the row slides open under "Hop If Player Near Spot" while that toggle is on
		task.spawn(function()
			local shown, n = nil, 0
			while alive do
				pcall(function()
					local row = auraEntry._row
					if not row or shown == avoidOn then return end
					local animate = shown ~= nil
					shown = avoidOn
					n += 1
					local my = n
					row.ClipsDescendants = true
					local stk = row:FindFirstChildOfClass("UIStroke")
					local TS = game:GetService("TweenService")
					local function tw(o, props, t, style, dir)
						TS:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
					end
					if not animate then
						row.Visible = avoidOn
						row.Size = UDim2.fromOffset(1066, 84)
						if stk then stk.Transparency = 0 end
					elseif avoidOn then
						row.Size = UDim2.fromOffset(1066, 0)
						if stk then stk.Transparency = 1 end
						row.Visible = true
						tw(row, { Size = UDim2.fromOffset(1066, 84) }, 0.35, Enum.EasingStyle.Quint)
						if stk then tw(stk, { Transparency = 0 }, 0.35) end
					else
						tw(row, { Size = UDim2.fromOffset(1066, 0) }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
						if stk then tw(stk, { Transparency = 1 }, 0.18) end
						task.delay(0.24, function() if my == n and row.Parent then row.Visible = false end end)
					end
				end)
				task.wait(0.3)
			end
		end)

		return {
			{
				type = "toggle", name = "Anti Staff", icon = "🕵", default = false,
				desc = "If something moves you far away and it wasn't the hub and you didn't die, a staff member probably did it: the hub keeps equipping and training as before but does NOT teleport you back for the Staff Idle Time (so it looks natural).",
				callback = function(v) staffOn = v == true end,
			},
			{
				type = "slider", name = "Staff Idle Time", icon = "⏳", min = 5, max = 120, default = 30, step = 5, suffix = " min",
				desc = "How long the hub does not teleport you back after a staff teleport (it keeps training where you are).",
				callback = function(v) staffMin = tonumber(v) or staffMin end,
			},
			{
				type = "slider", name = "Staff Teleport Distance", icon = "📏", min = 0, max = 10000, default = 0, step = 5, suffix = " studs",
				desc = "How far you must be moved in one moment to count as a staff teleport. 0 = any teleport that wasn't the hub or the V key (moves under 5 studs are always ignored).",
				callback = function(v) staffDist = tonumber(v) or staffDist end,
			},
			{
				type = "button", name = "Cancel Idle", icon = "⏹", btnText = "Cancel", noSave = true,
				desc = "Ends the waiting from Anti Report / Anti Staff right now: the hub goes back to work and teleports again.",
				run = function()
					local was = SPTS.idleLeft() > 0 or SPTS.noTpLeft() > 0
					SPTS.idleUntil, SPTS.noTpUntil = 0, 0
					SPTS.log("info", was and "Anti Report: waiting cancelled - back to work" or "Anti Report: nothing was waiting")
					return true
				end,
			},
			{
				type = "toggle", name = "Hop After 2 Player Deaths", icon = "💀", default = false,
				desc = "Die to a player once: you idle where you respawn (see Idle After Player Death), then go on. Die to a player again within the reset time: the hub hops servers (same Server Count).",
				callback = function(v) deathOn = v == true; table.clear(deaths) end,
			},
			{
				type = "slider", name = "Idle After Player Death", icon = "🧘", min = 0, max = 15, default = 5, step = 1, suffix = " min",
				desc = "After a player kills you: stay where you respawn and do nothing for this long (no moving, no training, no Auto Kill), then go on. 0 = go back right away.",
				callback = function(v) idleMin = tonumber(v) or idleMin end,
			},
			{
				type = "slider", name = "Death Reset Time", icon = "⏱", min = 1, max = 60, default = 10, step = 1, suffix = " min",
				desc = "After this many minutes without dying to a player, the death count starts again.",
				callback = function(v) resetMin = tonumber(v) or resetMin end,
			},
			{
				type = "toggle", name = "Hop If Player Near Spot", icon = "🏃", default = false,
				desc = "If a player is near the training spot you are going to (or at), the hub hops servers instead. Only while training Body Toughness (Body Chains / Death Grind too) or while Hidden (Under the Map) is ON.",
				callback = function(v) avoidOn = v == true end,
			},
			auraEntry,
			{
				type = "slider", name = "Avoid Radius", icon = "📏", min = 20, max = 1000, default = 20, step = 5, suffix = " studs",
				desc = "How close a player has to be to the spot. Watch Nearest Player below to pick a good number.",
				callback = function(v) radius = tonumber(v) or radius end,
			},
			{
				type = "toggle", name = "Round Radius", icon = "🔵", default = true,
				desc = "ON: a round ball - a player above or below you counts too. OFF: flat - only players at about your height (10 studs up or down) inside the radius count. Used by Hop If Player Near Spot and Hop for all.",
				callback = function(v) roundOn = v == true end,
			},
			{
				type = "toggle", name = "Hop for all (Test)", icon = "🚪", default = false,
				desc = "TEST ONLY. Whatever you are doing, if a player comes inside the Avoid Radius around you, a pop-up says the hub would hop. It does NOT hop. The pop-up goes away when they leave the radius.",
				callback = function(v) hopAllOn = v == true end,
			},
			{
				type = "toggle", name = "Ignore Friends", icon = "🤝", default = true,
				desc = "Friends don't count as players to avoid.",
				callback = function(v) ignoreFriends = v == true end,
			},
			{
				type = "slider", name = "Max Hops Per Hour", icon = "🔀", min = 1, max = 30, default = 6, step = 1,
				desc = "Safety hops stop after this many in one hour, so a bad run can't hop forever.",
				callback = function(v) maxHops = tonumber(v) or maxHops end,
			},
			nearEntry,
		}
	end)() },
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
					SPTS.moveTo("Limitless Teleport (V)", hrp, CFrame.new(mouse.Hit.Position + Vector3.new(0, 5, 0)), true)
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


-- Settings page order: Ui, General, Anti Report, Servers (General and Servers swapped)
do
	local pgs, iG, iS = TAB_SCRIPTS.Settings.pages, nil, nil
	for i, pg in ipairs(pgs) do
		if pg.name == "General" then iG = i elseif pg.name == "Servers" then iS = i end
	end
	if iG and iS then pgs[iG], pgs[iS] = pgs[iS], pgs[iG] end
end

-- the SERVERS page (Settings) is for everyone now (Normal and Special)

------------------------------------------------------------------ WEBHOOK (Webhook tab > Discord)
-- (Sinstick: the author's "Website" / phone dashboard page is left out - nothing is sent to spts.worst.homes)
do
	---------------------------------------------------------------- WEBHOOK > Discord
	-- Sends SHORT digests to the Discord webhook link YOU paste (nowhere else). Events are counted and sent together,
	-- like "died at training area - 10x". The link stays on this computer (webhook_<UserId>.json), never goes to the phone dashboard.
	local DISCORD_PAGE
	do
		local WH = { url = nil, on = {}, every = 5, sumEvery = 30, counts = {}, order = {}, lastSend = os.clock(), lastSum = os.clock(), busy = false,
			one = true, editEvery = 30, logsOn = false, msgs = {}, total = {}, since = os.time(), sig = {}, alert = nil, lastEdit = 0 }   -- one = edit ONE message instead of sending new ones
		local WFILE = "webhook_" .. tostring(player.UserId) .. ".json"
		local statusEntry, urlEntry
		local WH_AVATAR = "https://branition.com/assets/img/users/logos/20729-FT3DVof.webp"   -- the W picture of the webhook. Empty = Discord uses the picture set on the webhook itself.
		local NO_URL = "No webhook link yet. Paste your Discord webhook link in the box below."

		local function setStatus(text)
			if statusEntry and statusEntry._desc then statusEntry._desc.Text = text end
		end
		-- only real Discord webhook links are accepted (the query part is cut off)
		local function cleanUrl(u)
			u = tostring(u or ""):gsub("%s", ""):gsub("%?.*$", "")
			for _, host in ipairs({ "discord%.com", "discordapp%.com" }) do
				local rest = u:match("^https://" .. host .. "/api/webhooks/(.+)$") or u:match("^https://[%w]+%." .. host .. "/api/webhooks/(.+)$")
				if rest and rest:match("^%d+/[%w_%-]+$") then return u end
			end
			return nil
		end
		local function saveUrl()
			pcall(Store.write, WFILE, HttpService:JSONEncode({ url = WH.url, msgs = WH.msgs }))
		end
		do
			local raw = Store.read(WFILE)
			local ok, d = pcall(function() return raw and HttpService:JSONDecode(raw) end)
			if ok and type(d) == "table" and cleanUrl(d.url) then
				WH.url = cleanUrl(d.url)
				if type(d.msgs) == "table" then WH.msgs = { main = tostring(d.msgs.main or "") ~= "" and tostring(d.msgs.main) or nil, logs = tostring(d.msgs.logs or "") ~= "" and tostring(d.msgs.logs) or nil } end   -- (the messages this hub edits)
			end
		end

		-- one POST to the user's webhook. returns ok, message, retryLater
		local function sendRaw(embed)   -- embed = { desc, color, footer }
			if not WH.url then return false, NO_URL end
			local req = (syn and syn.request) or http_request or request or (http and http.request) or (fluxus and fluxus.request)
			if not req then return false, "This executor can't send web requests." end
			local ok, res = pcall(req, {
				Url = WH.url, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
				Body = HttpService:JSONEncode({
					username = "WORST - SPTS", avatar_url = (WH_AVATAR ~= "" and WH_AVATAR or nil), allowed_mentions = { parse = {} },
					embeds = { {
						author = { name = player.Name },
						description = tostring(embed.desc or ""):sub(1, 1900),
						color = embed.color or 0x8A8D93,
						footer = { text = "WORST - SPTS  |  " .. tostring(embed.footer or "") },
						timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
					} },
				}),
			})
			if not ok then return false, "No connection to Discord.", true end
			local code = type(res) == "table" and tonumber(res.StatusCode) or 0
			if code == 200 or code == 204 then return true end
			if code == 429 then return false, "Discord says slow down - will try again.", true end
			if code == 404 or code == 401 then return false, "Discord doesn't know this webhook (deleted?). Paste a new link." end
			return false, "Discord said " .. tostring(code) .. ".", true
		end

		-- EDIT MODE: one web call. returns status code, body text, error text
		local function httpReq(method, url, tbl)
			local req = (syn and syn.request) or http_request or request or (http and http.request) or (fluxus and fluxus.request)
			if not req then return 0, nil, "This executor can't send web requests." end
			local ok, res = pcall(req, { Url = url, Method = method, Headers = { ["Content-Type"] = "application/json" }, Body = HttpService:JSONEncode(tbl) })
			if not ok then return 0, nil, "No connection to Discord." end
			return (type(res) == "table" and tonumber(res.StatusCode) or 0), (type(res) == "table" and res.Body or nil), nil
		end
		-- edits the message saved under `key` ("main" / "logs"); posts a new one first when there is none (or it was deleted)
		local function putEmbed(key, embed)
			if not WH.url then return false, NO_URL end
			local id = WH.msgs[key]
			if id then
				local code, _, err = httpReq("PATCH", WH.url .. "/messages/" .. id, { embeds = { embed }, allowed_mentions = { parse = {} } })
				if err then return false, err, true end
				if code == 200 then return true end
				if code == 429 then return false, "Discord says slow down - will try again.", true end
				if code == 404 then WH.msgs[key] = nil saveUrl()   -- the message was deleted: a new one is posted below
				else return false, "Discord said " .. tostring(code) .. ".", true end
			end
			local code, body, err = httpReq("POST", WH.url .. "?wait=true", {
				username = "WORST - SPTS", avatar_url = (WH_AVATAR ~= "" and WH_AVATAR or nil), allowed_mentions = { parse = {} }, embeds = { embed } })
			if err then return false, err, true end
			if code == 200 then
				local ok, d = pcall(function() return HttpService:JSONDecode(body) end)
				if ok and type(d) == "table" and d.id then WH.msgs[key] = tostring(d.id) saveUrl() end
				return true
			end
			if code == 429 then return false, "Discord says slow down - will try again.", true end
			if code == 404 or code == 401 then return false, "Discord doesn't know this webhook (deleted?). Paste a new link." end
			return false, "Discord said " .. tostring(code) .. ".", true
		end

		local function add(label)
			WH.total[label] = (WH.total[label] or 0) + 1   -- (running totals for the edited message)
			if label == "killed by a player" or label == "safety hop" then WH.alert = { 0xED4245, "Anti Report", os.clock() }
			elseif label == "staff teleport" then WH.alert = { 0xFAA61A, "Anti Staff", os.clock() }
			elseif label == "main quest finished" then WH.alert = { 0x57F287, "Main Quest", os.clock() } end
			if WH.one then return end
			if WH.counts[label] == nil then WH.counts[label] = 0 table.insert(WH.order, label) end
			WH.counts[label] += 1
		end
		local function summaryLine()
			local out = {}
			if SPTS.getTokens then
				local ok, v = pcall(SPTS.getTokens)
				if ok and type(v) == "number" then out[#out + 1] = "Tokens **" .. SPTS.fmt(v) .. "**" end
			end
			local S, doing = FX.Status, {}
			for i = 1, math.min(2, #S.order) do
				local tx = S.text[S.order[i]]
				if tx then doing[#doing + 1] = tostring(tx):sub(1, 60) end
			end
			if #doing > 0 then out[#out + 1] = "Doing **" .. table.concat(doing, " | ") .. "**" end
			return #out > 0 and table.concat(out, "\n") or nil
		end
		-- the ONE status message (edited again and again): what you train, tokens, what the hub does, and the running totals
		local function groupLine(labels)
			local out = {}
			for _, l in ipairs(labels) do
				local n = WH.total[l]
				if n and n > 0 then out[#out + 1] = ("%s **x%d**"):format(l:sub(1, 1):upper() .. l:sub(2), n) end
			end
			return #out > 0 and table.concat(out, "\n") or nil
		end
		local function buildMain()
			local top = {}
			local train = SPTS.mainShown or SPTS.mainTrain
			if train then top[#top + 1] = "Training **" .. tostring(train) .. "**" end
			local sl = summaryLine()
			if sl then top[#top + 1] = sl end
			local fields = {}
			local function fld(name, labels)
				local v = groupLine(labels)
				if v then fields[#fields + 1] = { name = name, value = v, inline = true } end
			end
			fld("Deaths", { "died at training area", "died while hunting", "killed by a player" })
			fld("Hunt", { "hunt kills" })
			fld("Quests", { "quest finished", "main quest finished" })
			fld("Anti / hops", { "safety hop", "staff teleport", "server hop" })
			fld("Problems", { "problems" })
			if #fields == 0 then fields[1] = { name = "Events", value = "Nothing yet this session.", inline = false } end
			local color, label = 0x8A8D93, "live status"
			if WH.alert and os.clock() - WH.alert[3] < 600 then color, label = WH.alert[1], WH.alert[2] end
			local desc = table.concat(top, "\n")
			return {
				author = { name = player.Name }, title = "WORST Hub - live status", description = desc:sub(1, 1900), color = color, fields = fields,
				footer = { text = "WORST - SPTS  |  " .. label .. "  |  since " .. os.date("%H:%M", WH.since) },
				timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
			}, desc .. HttpService:JSONEncode(fields)
		end
		local function editNow()
			if WH.busy or not WH.url then return end
			WH.busy = true
			local gap = os.clock() - WH.lastEdit
			if gap < 2 then task.wait(2 - gap) end   -- (Discord allows about 5 edits per 2 seconds)
			local embed, sig = buildMain()
			if WH.sig.main ~= sig or not WH.msgs.main then
				local ok, msg = putEmbed("main", embed)
				if ok then WH.sig.main = sig setStatus("Status message updated at " .. os.date("%H:%M") .. ".")
				else setStatus(msg or "Couldn't send.") end
			end
			WH.lastEdit = os.clock()
			WH.busy = false
		end
		-- the LOGS message: the newest log lines that fit (older ones drop off)
		local logsBusy = false
		local function editLogs()
			if logsBusy or not WH.url then return end
			local L = SPTS.logs or {}
			local last = L[#L]
			local sig = tostring(#L) .. "|" .. tostring(last and last.t) .. "|" .. tostring(last and last.text)
			if WH.sig.logs == sig and WH.msgs.logs then return end
			logsBusy = true
			local lines, size = {}, 0
			for i = #L, 1, -1 do
				local e = L[i]
				local line = (os.date("%H:%M:%S", e.t) .. " " .. (tostring(e.text):gsub("```", "'"))):sub(1, 140)
				if size + #line + 1 > 3800 then break end
				lines[#lines + 1] = line
				size += #line + 1
			end
			local ok = putEmbed("logs", {
				author = { name = player.Name }, title = "Latest logs", description = "```\n" .. table.concat(lines, "\n") .. "\n```", color = 0x8A8D93,
				footer = { text = "WORST - SPTS  |  newest first, older lines drop off" }, timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
			})
			if ok then WH.sig.logs = sig end
			logsBusy = false
		end

		local function flush(force)
			if WH.one then   -- edit mode: events (hop, staff teleport) update the one message right away
				if force then task.spawn(editNow) end
				return
			end
			if WH.busy or not WH.url then return end
			local sumDue = WH.on.summary and (os.clock() - WH.lastSum >= WH.sumEvery * 60)
			if #WH.order == 0 and not sumDue then return end
			WH.busy = true
			local counts, order = WH.counts, WH.order
			WH.counts, WH.order = {}, {}
			local lines, has = {}, {}
			for _, label in ipairs(order) do
				has[label] = true
				lines[#lines + 1] = ("%s **x%d**"):format(label:sub(1, 1):upper() .. label:sub(2), counts[label])
			end
			local color, footer = 0x8A8D93, ("last %d min"):format(WH.every)   -- grey = a normal digest
			if has["main quest finished"] then color = 0x57F287 end            -- green
			if sumDue then
				local sl = summaryLine()
				if sl then
					lines[#lines + 1] = ""
					lines[#lines + 1] = sl
					color, footer = 0x57F287, "summary"
				end
			end
			if has["killed by a player"] or has["safety hop"] then color, footer = 0xED4245, "Anti Report" end   -- red
			if has["staff teleport"] then color, footer = 0xFAA61A, "Anti Staff" end                              -- amber
			local ok, msg, retry = sendRaw({ desc = table.concat(lines, "\n"), color = color, footer = footer })
			if ok then
				WH.lastSend = os.clock()
				if sumDue then WH.lastSum = os.clock() end
				setStatus("Last message sent at " .. os.date("%H:%M") .. ".")
			else
				if retry then   -- keep the counts and try again at the next round
					for _, label in ipairs(order) do
						if WH.counts[label] == nil then WH.counts[label] = 0 table.insert(WH.order, label) end
						WH.counts[label] += counts[label]
					end
				end
				WH.lastSend = os.clock()
				setStatus(msg or "Couldn't send.")
			end
			WH.busy = false
		end

		table.insert(SPTS.logListeners, function(e)
			if not WH.url then return end
			local t, on = tostring(e.text), WH.on
			if e.kind == "death" and t:sub(1, 8) == "You died" then
				local killer = t:match("^You died %- killed by (.+)$")
				if killer and Players:FindFirstChild(killer) and on.pk then add("killed by a player")
				elseif on.died then add(SPTS.huntActive and "died while hunting" or "died at training area") end
			elseif t:sub(1, 20) == "Anti Report: hopping" then
				if on.safety then add("safety hop") task.spawn(flush, true) end   -- sent now: the hop ends this server
			elseif t:sub(1, 11) == "Anti Staff:" then
				if on.staff then add("staff teleport") task.spawn(flush, true) end
			elseif t:sub(1, 10) == "Server hop" then
				if on.hop and not t:find("(Anti Report)", 1, true) then add("server hop") task.spawn(flush, true) end
			elseif t:sub(1, 9) == "Finished " and t:find(" Quest: ", 1, true) then
				if t:sub(1, 14) == "Finished Main " then if on.mainq then add("main quest finished") end
				elseif on.quest then add("quest finished") end
			elseif t:sub(1, 9) == "Killed a " then
				if on.hunt then add("hunt kills") end
			elseif e.kind == "info" and on.err and (t:find("didn't work", 1, true) or t:find("Couldn't", 1, true) or t:find("can't", 1, true)) then
				add("problems")
			end
		end)

		task.spawn(function()
			task.wait(4)
			pcall(function() if urlEntry._setText and WH.url then urlEntry._setText(WH.url) end end)
			setStatus(WH.url and "Ready. Pick what to send with the switches below." or NO_URL)
			local lastLogs = 0
			while alive do
				task.wait(5)
				if WH.url then
					if WH.one then
						if os.clock() - WH.lastEdit >= WH.editEvery then pcall(editNow) end
					elseif os.clock() - WH.lastSend >= WH.every * 60 then pcall(flush, false) end
					if WH.logsOn and os.clock() - lastLogs >= 60 then lastLogs = os.clock() pcall(editLogs) end
				end
			end
		end)

		local function tog(key, name, icon, desc)
			return { type = "toggle", name = name, icon = icon, default = false, desc = desc, callback = function(on) WH.on[key] = on == true end }
		end
		statusEntry = { type = "info", name = "Status", icon = "📨", desc = WH.url and "Ready. Pick what to send with the switches below." or NO_URL }
		urlEntry = {
			type = "input", name = "Webhook Link", icon = "🔗", noSave = true, placeholder = "https://discord.com/api/webhooks/...",
			desc = "Discord: Server Settings > Integrations > Webhooks > Copy URL. Paste it here, then press Enter. Kept on this computer only.",
			callback = function(text)
				text = tostring(text or ""):gsub("%s", "")
				if text == "" then WH.url = nil saveUrl() setStatus(NO_URL) return end
				local u = cleanUrl(text)
				if not u then setStatus("That isn't a Discord webhook link. It starts with https://discord.com/api/webhooks/") return end
				WH.url = u WH.msgs, WH.sig = {}, {} saveUrl()   -- (a new link: the old messages are not its own)
				WH.lastSend = os.clock()
				setStatus("Link saved. Press Send Test to check it.")
			end,
		}
		DISCORD_PAGE = { name = "Discord", entries = {
			statusEntry,
			urlEntry,
			{
				type = "button", name = "Send Test", icon = "✉", btnText = "Send", noSave = true,
				desc = "Sends one short test message to your webhook.",
				run = function()
					local ok, msg = sendRaw({ desc = "Test message - it works", color = 0x5865F2, footer = "test" })
					setStatus(ok and ("Test sent at " .. os.date("%H:%M") .. ".") or (msg or "Couldn't send."))
					return ok
				end,
			},
			{
				type = "toggle", name = "Edit One Message", icon = "📝", default = true,
				desc = "Instead of sending a new message each time, ONE status message edits itself (training, tokens, running totals). The switches below pick what is counted. Off = the old way: new digest messages.",
				callback = function(on) WH.one = on == true end,
			},
			{
				type = "slider", name = "Edit Every", icon = "🔄", min = 10, max = 120, default = 30, step = 5,
				desc = "How often the one message is edited (only if something changed). Hops and staff teleports edit it right away.",
				format = function(v) return tostring(math.floor(v)) .. " sec" end,
				callback = function(v) WH.editEvery = tonumber(v) or 30 end,
			},
			{
				type = "toggle", name = "Logs Message", icon = "📜", default = false,
				desc = "A second message that edits itself every minute with the newest log lines. It is too long for the status message, so it has its own.",
				callback = function(on) WH.logsOn = on == true end,
			},
			tog("died", "Died", "💀", "Counts your deaths: \"died at training area - 3x\" or \"died while hunting - 2x\"."),
			tog("pk", "Killed By A Player", "⚔", "Counts the deaths where another player killed you."),
			tog("safety", "Safety Hop", "🛡", "Anti Report hopped servers. Sent right away."),
			tog("staff", "Staff Teleport", "🕵", "Anti Staff saw a teleport that wasn't yours. Sent right away."),
			tog("hop", "Server Hop", "🔀", "Normal server hops (Auto Server Hop / Hop Now). Sent right away."),
			tog("quest", "Quest Finished", "📜", "Counts finished quests (Daily / Weekly / ...)."),
			tog("mainq", "Main Quest Finished", "⭐", "Counts finished Main Quests."),
			tog("hunt", "Hunt Kills", "👊", "Counts the NPCs Auto Kill killed."),
			tog("err", "Problems", "⚠", "Counts the \"didn't work / can't\" lines from the Logs. Details stay in Logs."),
			tog("summary", "Status Summary", "📊", "Adds one line with your tokens and what the hub is doing (how often: Summary Every)."),
			{
				type = "slider", name = "Send Every", icon = "⏱", min = 1, max = 60, default = 5, step = 1,
				desc = "How often the counted lines are sent together. Nothing happened = nothing is sent.",
				format = function(v) return tostring(math.floor(v)) .. " min" end,
				callback = function(v) WH.every = tonumber(v) or 5 end,
			},
			{
				type = "slider", name = "Summary Every", icon = "⏳", min = 5, max = 180, default = 30, step = 5,
				desc = "How often the Status Summary line is added (needs Status Summary on).",
				format = function(v) return tostring(math.floor(v)) .. " min" end,
				callback = function(v) WH.sumEvery = tonumber(v) or 30 end,
			},
		} }
	end
	TAB_SCRIPTS.Webhook = { pages = { DISCORD_PAGE } }
end

-- MOVE METHOD (Settings > General): how the hub moves you when IT sends you somewhere (Auto Train spots, Hunt, Reputation,
-- Teleport page, Wiki "Teleport There", Teleport to Player, Limitless Teleport). Hunt's "hold under the map" stays a teleport.
--   Teleport [RISKY!!] = instant, exactly as before.
--   Tween              = no teleport: you slide there in a straight line.
--       Tween Mode "How much time" = it always takes that many seconds.   "How fast" = that many studs per second.
-- SPTS.moveTo(who, hrp, cf, manual) does the move and WAITS until a tween is over (so the code that called it waits too).
--   manual = true  (a button / key you pressed): a tween that is running is cancelled and the new one starts
--   manual = false (the hub's own loops)       : skipped while a tween is running (it checks again later)
do
	local RunService = game:GetService("RunService")
	local TELEPORT_OPT, TWEEN_OPT, PLAYER_OPT = "Teleport [RISKY!!]", "Tween", "Player Mode"
	SPTS.move = { method = "Teleport", basis = "How much time", time = 3, speed = 150 }
	local cur = nil   -- the tween running now: { tw, conn }
	local function stop()
		local c = cur
		cur = nil
		if c then
			if c.conn then c.conn:Disconnect() end
			pcall(function() c.tw:Cancel() end)
		end
	end
	table.insert(cleanupHooks, stop)
	function SPTS.moveTo(who, hrp, cf, manual)
		if not (hrp and hrp.Parent) then return false end
		local to = (typeof(cf) == "CFrame") and cf or CFrame.new(cf)
		if SPTS.move.method == "Player" and SPTS.pm and SPTS.pm.go then
			local okP, resP = pcall(SPTS.pm.go, who, hrp, to, manual)
			if okP then return resP end
			SPTS.log("info", "Player Mode failed (" .. tostring(resP) .. ") - teleporting instead.")
		end
		if SPTS.move.method ~= "Tween" then
			SPTS.logTp(who, hrp, to)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = to
			return true
		end
		if cur then
			if not manual then return false end
			stop()
		end
		local dist = (hrp.Position - to.Position).Magnitude
		if dist < 0.5 then
			hrp.CFrame = to
			return true
		end
		local secs = (SPTS.move.basis == "How fast") and (dist / math.max(SPTS.move.speed, 1)) or SPTS.move.time
		secs = math.max(secs, 0.05)
		local tw = TweenService:Create(hrp, TweenInfo.new(secs, Enum.EasingStyle.Linear, Enum.EasingDirection.Out), { CFrame = to })
		local me = { tw = tw }
		cur = me
		SPTS.lastHubTp = os.clock()
		if dist > SPTS.TP_LOG_MIN then
			SPTS.log("info", ("Tween (%s): %d studs in %.1f s"):format(who, math.floor(dist + 0.5), secs))
		end
		-- gravity / old speed would fight the tween: the speed is kept at zero while it moves
		me.conn = RunService.Heartbeat:Connect(function()
			SPTS.lastHubTp = os.clock()   -- (the "moved by something else" watcher stays quiet while the hub moves you)
			if hrp.Parent then hrp.AssemblyLinearVelocity = Vector3.zero end
		end)
		local finished = false
		tw.Completed:Connect(function() finished = true end)
		tw:Play()
		local t0 = os.clock()
		while alive and not finished and cur == me and hrp.Parent and os.clock() - t0 < secs + 1.5 do task.wait() end
		local arrived = finished and cur == me
		if cur == me then stop() end
		if hrp.Parent then hrp.AssemblyLinearVelocity = Vector3.zero end
		return arrived
	end

	-- the rows in Settings > General (the Tween rows slide down when Tween is picked)
	local methodEntry = {
		type = "dropdown", name = "Move Method", icon = "🧭", options = { TELEPORT_OPT, TWEEN_OPT, PLAYER_OPT }, default = TELEPORT_OPT, width = 240,
		desc = "Teleport: instant, risky. Tween: no teleport, you slide to the place (set how below). Player Mode: you FLY there like a player (fixed points, no long teleports; can't fly = jump, then teleport).",
		callback = function(opt) SPTS.move.method = (opt == TWEEN_OPT) and "Tween" or (opt == PLAYER_OPT) and "Player" or "Teleport" end,
	}
	local basisEntry = {
		type = "dropdown", name = "Tween Mode", icon = "⚙", options = { "How fast", "How much time" }, default = "How much time", width = 240,
		desc = "How fast: the slider is the speed (studs a second). How much time: the slider is the seconds it takes.",
		callback = function(opt) SPTS.move.basis = (opt == "How fast") and "How fast" or "How much time" end,
	}
	local timeEntry = {
		type = "slider", name = "Tween Time", icon = "⏱", min = 0.1, max = 30, default = 3, step = 0.1,
		desc = "Every move takes this many seconds, short or long.",
		format = function(v) return string.format("%.1f s", v) end,
		callback = function(v) SPTS.move.time = tonumber(v) or 3 end,
	}
	local speedEntry = {
		type = "slider", name = "Tween Speed", icon = "💨", min = 10, max = 2000, default = 150, step = 10,
		desc = "You move this many studs every second (a longer way takes longer).",
		format = function(v) return tostring(math.floor(v)) .. "/s" end,
		callback = function(v) SPTS.move.speed = tonumber(v) or 150 end,
	}
	for i, pg in ipairs(TAB_SCRIPTS.Settings.pages) do
		if pg.name == "General" then
			table.insert(pg.entries, 1, methodEntry)
			table.insert(pg.entries, 2, basisEntry)
			table.insert(pg.entries, 3, timeEntry)
			table.insert(pg.entries, 4, speedEntry)
			-- TOGGLE "Always Fly": ON by itself at every execute (not saved). Off = the hub lands you and stops flying by itself.
			table.insert(pg.entries, 5, {
				type = "toggle", name = "Always Fly (RECOMMENDED FOR AUTO FARM!!)", icon = "🕊", default = true, noSave = true,
				desc = "Auto Train flies up before each move to a spot and lands after it (Death Grind: after the death spot). Off = no flying.",
				callback = function(v) SPTS.flyAlways = v == true end,
			})
			-- TOGGLE "Always Walk": ON by itself at every execute (not saved). Before a take-off the hub switches you to Walk.
			table.insert(pg.entries, 6, {
				type = "toggle", name = "Always Walk (before flying)", icon = "🚶", default = true, noSave = true,
				desc = "Before each take-off, switches you to Walk (slower, lower jump) so you don't bump ceilings. Sets the Walk/Run key to Keypad 1.",
				callback = function(v) SPTS.walkAlways = v == true end,
			})
			break
		end
	end

	-- slides a row open (show) or closed, like the Sub Train row in Main
	local state = {}
	local function slideRow(entry, show)
		local row = entry._row
		local st = state[entry] or { shown = nil, n = 0 }
		state[entry] = st
		if not row or st.shown == show then return end
		local animate = st.shown ~= nil
		st.shown = show
		st.n = st.n + 1
		local my = st.n
		row.ClipsDescendants = true
		local stk = row:FindFirstChildOfClass("UIStroke")
		local function tw(o, props, t, style, dir)
			TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
		end
		if not animate then
			row.Visible = show
			row.Size = UDim2.fromOffset(1066, 84)
			if stk then stk.Transparency = 0 end
		elseif show then
			row.Size = UDim2.fromOffset(1066, 0)
			if stk then stk.Transparency = 1 end
			row.Visible = true
			tw(row, { Size = UDim2.fromOffset(1066, 84) }, 0.35, Enum.EasingStyle.Quint)
			if stk then tw(stk, { Transparency = 0 }, 0.35) end
		else
			tw(row, { Size = UDim2.fromOffset(1066, 0) }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			if stk then tw(stk, { Transparency = 1 }, 0.18) end
			task.delay(0.24, function() if my == st.n and row.Parent then row.Visible = false end end)
		end
	end
	task.spawn(function()
		while alive do
			pcall(function()
				local tween = SPTS.move.method == "Tween"
				slideRow(basisEntry, tween)
				slideRow(timeEntry, tween and SPTS.move.basis == "How much time")
				slideRow(speedEntry, tween and SPTS.move.basis == "How fast")
			end)
			task.wait(0.3)
		end
	end)
end

-- PLAYER MODE (Settings > General > Move Method > "Player Mode"): the hub moves you like a player instead of teleporting.
-- It FLIES you to the place along fixed points (A first, the gates, the way in), turning slowly like the < / > arrow keys, never
-- sliding through a straight teleport. Where you are is worked out from your position (no Reset needed):
--   the area you are in has an EXIT (points to fly out through), then the way to the new place goes on from there.
--   Just died / spawn / somewhere else = via A.  Same area = straight there.  Already at the spot = nothing to do.
-- It flies by setting the game's own flight parts (FlyBodyVel / FlyBodyGyro in HumanoidRootPart): Humanoid:Move and setting your
-- speed do nothing while flying. Flying needs Main Quest #10 + 10K Jump Force + 10K Psychic Power: if you can't fly, it jumps and teleports.
-- STUCK: still within 10 studs of the same place for 3 s while flying -> teleport to the point.
-- LANDING: after the trip it lands (the Sub Train / training happens on the ground), but NOT while Hunt runs, not under the map (Hidden),
-- and not while the chain / Meditate training stays in the air. The next trip takes off again.
-- These Player Mode points are NOT the Teleport spots of the hub (SPTS.SPOTS / Teleport page): those are never touched.
do
	local RunService = game:GetService("RunService")
	local PD = (function()
		local function getChar()
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 then return hrp, hum end
		end
		
		-- the points
		local A = CFrame.new(-66.58258056640625, 729.4841918945312, 937.2007446289062, 0.9881224036216736, 0.05831769108772278, -0.14217305183410645, -2.585150760125998e-09, 0.925190806388855, 0.37950223684310913, 0.15366889536380768, -0.3749946653842926, 0.9142017364501953)
		local B = CFrame.new(412.64727783203125, 269.6921081542969, -433.6401062011719, -0.08124971389770508, -0.3034377992153168, 0.9493808150291443, 8.566470866000486e-10, 0.9525301456451416, 0.3044443726539612, -0.9966937899589539, 0.02473601885139942, -0.07739280164241791)
		local C = CFrame.new(412.8260192871094, 249.34376525878906, -433.6546936035156, -0.08124973624944687, 3.500960943370046e-08, 0.9966937899589539, 3.4902115919610566e-13, 1, -3.512571566943734e-08, -0.9966937899589539, -2.8536071283724596e-09, -0.08124973624944687)   -- where you stand after landing at B
		local D = CFrame.new(369.2559814453125, 249.54376220703125, -434.74407958984375, 0.9998926520347595, -4.850961587976599e-08, -0.0146511010825634, 4.86644786690249e-08, 1, 1.0213534906711175e-08, 0.0146511010825634, -1.09254267854908e-08, 0.9998926520347595)
		local E = CFrame.new(368.82354736328125, 249.82762145996094, -444.5569152832031, 0.9977393746376038, 6.16127664443411e-08, -0.06720254570245743, -6.75436098163118e-08, 1, -8.598114931146483e-08, 0.06720254570245743, 9.032588366153504e-08, 0.9977393746376038)
		-- the 10K BT area (the hub's own training spot for it)
		local K10 = CFrame.new(358.66314697265625, 263.7174987792969, -492.30523681640625, 0.9736571907997131, -1.785441838819679e-08, 0.22801673412322998, 7.923990352765031e-10, 1, 7.49194697391431e-08, -0.22801673412322998, -7.276519653487412e-08, 0.9736571907997131)
		local HIGHER = 15   -- "a little higher": studs above D
		local DUP = CFrame.new(D.Position + Vector3.new(0, HIGHER, 0))
		-- the 100K BT area (the Igloo): P1 .. P4 in order, P3 is the high one, P4 is the 100K spot
		local P1 = CFrame.new(1536.8358154296875, 261.4442138671875, 2216.40380859375, -0.3316330313682556, 0.07381422072649002, -0.9405163526535034, 1.7568670962475608e-09, 0.9969344139099121, 0.07824206352233887, 0.9434084892272949, 0.025947650894522667, -0.33061638474464417)
		local P2 = CFrame.new(1601.325927734375, 255.22605895996094, 2239.372314453125, -0.22270439565181732, -0.09793426096439362, -0.9699544310569763, 8.411263907603939e-10, 0.9949414134025574, -0.10045713931322098, 0.9748860001564026, -0.022372247651219368, -0.22157782316207886)
		local P3 = CFrame.new(1613.2747802734375, 274.3204345703125, 2241.79248046875, -0.17137762904167175, 0.2612398564815521, -0.9499386548995972, 1.4001133585850312e-10, 0.9642036557197571, 0.265162855386734, 0.9852054119110107, 0.04544297978281975, -0.16524292528629303)
		local P4 = CFrame.new(1635.7066650390625, 259.185791015625, 2247.618408203125, -0.3480474352836609, 0.029011541977524757, -0.9370279312133789, 1.2593228682078461e-09, 0.999521017074585, 0.030946405604481697, 0.9374769330024719, 0.01077081635594368, -0.3478807508945465)
		local IN_AREA_RADIUS = 60   -- studs from the 100 BT spot (E): closer than this = "already in the 100 BT area"
		-- the routes: fly = fly there (land = land when there), walk = walk there (jump = jump on the way: the pool)
		--   steps     = from anywhere (after a Reset)
		--   fromArea  = when you are already in the 100 BT area (no Reset, no A / B)
		local ROUTES = {
			-- 100 BT: no walking and no landing any more. A, B, over the spot before the jump (D), a little higher (HIGHER studs above D),
			-- then down into the 100 BT spot (E). The flight stays on at the end.
			["100 BT"] = {
				areaCF = E,
				steps = {
					{ kind = "fly", cf = A, name = "A (high up)" },
					{ kind = "fly", cf = B, name = "B (100 BT gate)" },
					{ kind = "fly", cf = D, name = "D (before the pool)" },
					{ kind = "fly", cf = DUP, name = "a little higher (above D)" },
					{ kind = "fly", cf = E, name = "100 BT spot (E)" },
				},
				fromArea = {
					{ kind = "fly", cf = DUP, name = "a little higher (above D)" },
					{ kind = "fly", cf = E, name = "100 BT spot (E)" },
				},
				noFlyTeleport = true,   -- already in the area and can't fly: jump, then teleport
			},
			-- 10K: the same way, but it never lands: it flies over the 100 BT spot (D, the place before the jump) and on to the 10K area
			["10K BT"] = {
				areaCF = E,   -- (you start from the 100 BT area)
				steps = {
					{ kind = "fly", cf = A, name = "A (high up)" },
					{ kind = "fly", cf = B, name = "B (100 BT gate)" },
					{ kind = "fly", cf = D, name = "D (before the pool)" },
					{ kind = "fly", cf = K10, name = "10K BT area" },
				},
				fromArea = {
					{ kind = "fly", cf = K10, name = "10K BT area" },
				},
				noFlyTeleport = true,   -- already in the area and can't fly: jump, then teleport
			},
		}
		-- 100K (Igloo): A first, then the four points in order, no landing. Already in the Igloo (within 60 studs of P4): flies to P4 only.
		ROUTES["100K BT (Igloo)"] = {
			areaCF = P4,
			steps = {
				{ kind = "fly", cf = A,  name = "A (high up)" },
				{ kind = "fly", cf = P1, name = "Igloo 1" },
				{ kind = "fly", cf = P2, name = "Igloo 2" },
				{ kind = "fly", cf = P3, name = "Igloo 3 (higher)" },
				{ kind = "fly", cf = P4, name = "100K BT spot (Igloo 4)" },
			},
			fromArea = { { kind = "fly", cf = P4, name = "100K BT spot (Igloo 4)" } },
			noFlyTeleport = true,
		}
		
		-- 1M (out in the open): A, then the spot
		local M1 = CFrame.new(-2310.97705078125, 1026.8115234375, 1080.840087890625, -0.01609872654080391, 0.2405116856098175, -0.9705127477645874, 1.2328267573469276e-10, 0.9706385135650635, 0.24054285883903503, 0.9998704195022583, 0.003872433677315712, -0.01562604494392872)
		ROUTES["1M BT"] = {
			steps = { { kind = "fly", cf = A, name = "A (high up)" }, { kind = "fly", cf = M1, name = "1M BT spot" } },
			fromArea = { { kind = "fly", cf = M1, name = "1M BT spot" } },
		}
		-- 10M: A, the point above the volcano, then the point at the volcano
		local V10 = CFrame.new(-2078.294921875, 857.7333374023438, -1914.0107421875, -0.5796006917953491, 0.3071271479129791, -0.7548085451126099, 1.5941896691629154e-08, 0.926258385181427, 0.37688907980918884, 0.8149006366729736, 0.21844513714313507, -0.5368599891662598)
		local W10 = CFrame.new(-2041.78662109375, 712.5962524414062, -1883.8658447265625, -0.4819190204143524, -0.020299091935157776, -0.8759806156158447, -1.1782383957381626e-09, 0.9997316002845764, -0.023166771978139877, 0.8762157559394836, -0.011164506897330284, -0.4817896783351898)
		ROUTES["10M BT"] = {
			steps = { { kind = "fly", cf = A, name = "A (high up)" }, { kind = "fly", cf = V10, name = "10M BT point 1 (above the volcano)" }, { kind = "fly", cf = W10, name = "10M BT point 2 (volcano)" } },
			fromArea = { { kind = "fly", cf = W10, name = "10M BT point 2 (volcano)" } },
		}
		-- 1B / 100B / 10T are in the same place, each one goes on from the one before:
		--   1B   = A, Y1 (the entrance, high up), Q1, Q2        100B = 1B + R1, R2        10T = 100B + S1, S2
		local Q1 = CFrame.new(-245.4058380126953, 291.4093933105469, 934.4683227539062, -0.9991062879562378, -0.0032871540170162916, 0.042139939963817596, 2.614327643257752e-10, 0.9969713687896729, 0.07776942104101181, -0.04226795583963394, 0.0776999220252037, -0.9960803985595703)
		local Q2 = CFrame.new(-247.61328125, 288.04107666015625, 980.0582275390625, 0.28966817259788513, -0.24466386437416077, 0.9253280162811279, 1.4233743073077676e-09, 0.9667764902114868, 0.2556231617927551, -0.9571271538734436, -0.07404588907957077, 0.2800443768501282)
		local R1 = CFrame.new(-263.5006103515625, 286.7410888671875, 979.5551147460938, -0.3019956648349762, -0.2766302824020386, 0.9122906923294067, 4.122952201868202e-09, 0.9569724202156067, 0.29017895460128784, -0.9533092975616455, 0.08763278275728226, -0.2890014946460724)
		local R2 = CFrame.new(-273.100830078125, 280.83721923828125, 993.2472534179688, -0.20923490822315216, 0.0319366380572319, 0.977343738079071, -4.596420744018559e-10, 0.9994665384292603, -0.03265954554080963, -0.9778653979301453, -0.006833517458289862, -0.20912329852581024)
		local S1 = CFrame.new(-281.1734924316406, 291.95068359375, 999.4805297851562, -0.18356569111347198, -0.26020491123199463, 0.9479435682296753, -6.110526307168129e-09, 0.9643300175666809, 0.2647028863430023, -0.9830074310302734, 0.048590365797281265, -0.1770179122686386)
		local S2 = CFrame.new(-268.4427795410156, 279.486083984375, 1007.0280151367188, 0.19784139096736908, 0.09874062240123749, 0.9752482175827026, 1.0108968523381279e-10, 0.994913637638092, -0.10073167830705643, -0.9802340269088745, 0.01992889679968357, 0.19683510065078735)
		local Y1 = CFrame.new(-247.0240020751953, 443.75732421875, 926.5540771484375, -0.9992389678955078, -0.027975738048553467, 0.027182569727301598, 2.2548263256538803e-09, 0.6968666315078735, 0.717200756072998, -0.03900684416294098, 0.716654896736145, -0.6963362693786621)
		local function pt(cf, name) return { kind = "fly", cf = cf, name = name } end
		-- NOT a fixed point: where you are right now, at A's height (straight up). Used to get out of the 1B / 100B / 10T place.
		local stUp = { kind = "fly", cf = A, name = "straight up (same place, A's height)", dyn = function()
			local h = getChar()
			if h then return CFrame.new(h.Position.X, A.Position.Y, h.Position.Z) end
		end }
		local stA, stQ1, stQ2 = pt(A, "A (high up)"), pt(Q1, "1B point 1"), pt(Q2, "1B spot")
		local stY1 = pt(Y1, "1B entrance (high up)")
		local stR1, stR2 = pt(R1, "100B point 1"), pt(R2, "100B spot")
		local stS1, stS2 = pt(S1, "10T point 1"), pt(S2, "10T spot")
		-- already in that place (within 80 studs of the 1B spot): no Reset, only the last points of the route
		ROUTES["1B BT"]   = { areaCF = Q2, areaRadius = 80, noFlyTeleport = true, steps = { stA, stY1, stQ1, stQ2 }, fromArea = { stQ2 } }
		ROUTES["100B BT"] = { areaCF = Q2, areaRadius = 80, noFlyTeleport = true, steps = { stA, stY1, stQ1, stQ2, stR1, stR2 }, fromArea = { stR1, stR2 } }
		ROUTES["10T BT"]  = { areaCF = Q2, areaRadius = 80, noFlyTeleport = true, steps = { stA, stY1, stQ1, stQ2, stR1, stR2, stS1, stS2 }, fromArea = { stS1, stS2 } }
		-- FIST areas (up in the sky). No A needed: they are flown to straight from wherever you are.
		local F1a = CFrame.new(441.1802978515625, 454.0648498535156, 1000.1088256835938, 0.6109075546264648, -0.4295131266117096, 0.6650642156600952, 2.1608537181805332e-08, 0.8400437235832214, 0.5425187349319458, -0.7917019724845886, -0.33142876625061035, 0.5131890773773193)
		local F1b = CFrame.new(433.20166015625, 249.28517150878906, 990.84423828125, 0.049246590584516525, -8.860681965927597e-09, 0.9987866282463074, -1.4276447579675278e-08, 1, 9.575366277658759e-09, -0.9987866282463074, -1.4730679787078316e-08, 0.049246590584516525)
		local F2a = CFrame.new(-1371.928466796875, 2080.10400390625, 881.3495483398438, -0.17098066210746765, -0.16932789981365204, 0.9706150889396667, -1.4216811061729118e-09, 0.9851216077804565, 0.17185862362384796, -0.9852743744850159, 0.02938450127840042, -0.16843675076961517)
		local F2b = CFrame.new(-2271.837646484375, 1943.468505859375, 1048.54736328125, -0.1709808111190796, 1.184550484367719e-07, 0.9852743744850159, 3.975133481930182e-13, 1, -1.202253798737729e-07, -0.9852743744850159, -2.0555839697067313e-08, -0.1709808111190796)
		local F3 = CFrame.new(1173.183837890625, 4783.90576171875, -2284.217041015625, 0.3690177798271179, -0.052755001932382584, 0.9279239177703857, 4.296067501741163e-09, 0.9983878135681152, 0.05676106736063957, -0.9294223189353943, -0.02094583958387375, 0.36842286586761475)
		local F4 = CFrame.new(1389.88818359375, 9269.8466796875, 1646.501953125, -0.9502166509628296, -0.06485752016305923, 0.30476516485214233, -4.381841556266863e-09, 0.9780969023704529, 0.2081502079963684, -0.31158995628356934, 0.1977877914905548, -0.9294039607048035)
		local F5 = CFrame.new(-349.7770080566406, 15724.0595703125, 14.609753608703613, 0.5023421049118042, -0.13059328496456146, 0.8547501564025879, -7.3278263457154935e-09, 0.9885287880897522, 0.1510327011346817, -0.8646689653396606, -0.0758700892329216, 0.4965796172618866)
		ROUTES["100 FS"]  = { group = "fist1", steps = { pt(F1a, "100 FS point 1 (high up)"), pt(F1b, "100 FS spot") }, fromArea = { pt(F1b, "100 FS spot") } }
		ROUTES["100K FS"] = { group = "fist2", steps = { pt(F2a, "100K FS point 1"), pt(F2b, "100K FS spot") }, fromArea = { pt(F2b, "100K FS spot") } }
		ROUTES["1B FS"]   = { group = "fist3", steps = { pt(F3, "1B FS spot") }, fromArea = { pt(F3, "1B FS spot") } }
		ROUTES["100B FS"] = { group = "fist4", steps = { pt(F4, "100B FS spot") }, fromArea = { pt(F4, "100B FS spot") } }
		ROUTES["10T FS"]  = { group = "fist5", steps = { pt(F5, "10T FS spot") }, fromArea = { pt(F5, "10T FS spot") } }
		-- PSYCHIC areas (up in the sky). Every Psychic route goes through G1 first; 1Sx .. 150Oc go through G2 as well.
		-- (These are the Player Mode points. They are NOT the Teleport points of the hub and must never replace them.)
		local G1 = CFrame.new(-2494.690673828125, 5516.04296875, -475.0577392578125, 0.2936384975910187, -0.3094337284564972, 0.9044485688209534, 9.168655168423356e-09, 0.9461584687232971, 0.32370370626449585, -0.9559165239334106, -0.09505186229944229, 0.27782854437828064)
		local G2 = CFrame.new(-2592.282958984375, 5591.3681640625, -495.24053955078125, 0.21773257851600647, -0.312842458486557, 0.9245118498802185, -4.625236638133856e-09, 0.947237491607666, 0.32053253054618835, -0.9760084748268127, -0.06979037821292877, 0.20624446868896484)
		local PS = {
			["1M"]    = CFrame.new(-2534.70703125, 5486.28076171875, -539.576171875, 0.26009878516197205, -0.08522600680589676, 0.9618134498596191, 1.1519061260401031e-09, 0.9960971474647522, 0.0882638692855835, -0.965582013130188, -0.022957324981689453, 0.25908365845680237),
			["1B"]    = CFrame.new(-2561.160888671875, 5501.2138671875, -439.70050048828125, 0.4859677255153656, -0.008241443894803524, 0.8739379048347473, -2.359222817105433e-10, 0.9999555349349976, 0.00942982081323862, -0.8739767670631409, -0.0045825885608792305, 0.4859461188316345),
			["1T"]    = CFrame.new(-2575.8994140625, 5520.0126953125, -497.5552978515625, -0.35144782066345215, 0.11206050962209702, -0.9294766783714294, -4.966403399642161e-10, 0.9928105473518372, 0.1196962296962738, 0.9362074732780457, 0.04206698015332222, -0.34892112016677856),
			["1Qa"]   = CFrame.new(-2545.148193359375, 5412.826171875, -492.65814208984375, -0.3677334785461426, 0.19836995005607605, -0.9085270762443542, 5.7478555248735574e-09, 0.9769830703735352, 0.21331679821014404, 0.9299312233924866, 0.07844372093677521, -0.359269380569458),
			["100Qa"] = CFrame.new(-2562.197998046875, 5517.86767578125, -538.7166748046875, 0.33505526185035706, -0.08316205441951752, 0.9385212063789368, -1.4254795122070618e-09, 0.9960971474647522, 0.08826383203268051, -0.9421984553337097, -0.029573265463113785, 0.33374759554862976),
			["10Qi"]  = CFrame.new(-2589.568359375, 5517.20556640625, -452.5893249511719, 0.25166216492652893, -0.04476019740104675, 0.9667795300483704, -1.045821096390398e-09, 0.9989299774169922, 0.04624870419502258, -0.9678151607513428, -0.011639050208032131, 0.2513928711414337),
			["1Sx"]   = CFrame.new(-2601.894775390625, 5554.14404296875, -553.6808471679688, 0.21773260831832886, -0.07590394467115402, 0.973052442073822, -8.812110485756364e-10, 0.9969713687896729, 0.07776976376771927, -0.9760084748268127, -0.0169330146163702, 0.21707317233085632),
			["250Sx"] = CFrame.new(-2635.088134765625, 5570.9736328125, -430.3068542480469, 0.12318385392427444, -0.44049012660980225, 0.8892660737037659, -5.471348263341724e-09, 0.8960908651351929, 0.4438707232475281, -0.9923838376998901, -0.05467770993709564, 0.11038392037153244),
			["60Sp"]  = CFrame.new(-2634.080322265625, 5551.03564453125, -505.6524658203125, -0.09716413170099258, 0.07217694073915482, -0.9926477670669556, 1.558496109943519e-09, 0.9973669648170471, 0.07252007722854614, 0.9952683448791504, 0.007046348415315151, -0.09690829366445541),
			["150Oc"] = CFrame.new(-2742.633544921875, 5635.08544921875, -538.0248413085938, -0.234732985496521, 0.2672315835952759, -0.9346056580543518, -3.563440653664429e-09, 0.9614691734313965, 0.27491268515586853, 0.9720599055290222, 0.06453107297420502, -0.22568853199481964),
		}
		local PSY_NAMES = { "1M", "1B", "1T", "1Qa", "100Qa", "10Qi", "1Sx", "250Sx", "60Sp", "150Oc" }
		local stG1, stG2 = pt(G1, "Psychic gate 1"), pt(G2, "Psychic gate 2 (1Sx and up)")
		for _, n in ipairs(PSY_NAMES) do
			local st = pt(PS[n], n .. " Psychic spot")
			local steps
			if n == "1Sx" or n == "250Sx" or n == "60Sp" or n == "150Oc" then steps = { stG1, stG2, st }
			else steps = { stG1, st } end
			local from = {}   -- (already in the Psychic sky: no need for gate 1 again)
			for i = 2, #steps do from[#from + 1] = steps[i] end
			ROUTES[n .. " Psy"] = { group = "psy", steps = steps, fromArea = from }
		end
		-- MOVEMENT SPEED / JUMP POWER: the same three points first, then their own point, then LAND (always, these are trained on the ground)
		local MS1 = CFrame.new(-482.3914489746094, 461.54827880859375, 1377.466552734375, -0.9916168451309204, 0.08373937010765076, -0.09840603917837143, -5.1842961035220014e-09, 0.7615792751312256, 0.6480717658996582, 0.1292131245136261, 0.6426388621330261, -0.7551948428153992)
		local MS2 = CFrame.new(-484.49652099609375, 253.65676879882812, 1403.634765625, -0.9986979961395264, 0.002359315985813737, -0.050958842039108276, -2.7660740364865433e-10, 0.9989299178123474, 0.04624892398715019, 0.05101342871785164, 0.046188704669475555, -0.9976292848587036)
		local MS3 = CFrame.new(-511.8984375, 268.3683776855469, 1464.4403076171875, 0.024852965027093887, -0.043163225054740906, -0.998758852481842, 2.4813234800191708e-11, 0.999067485332489, -0.0431765578687191, 0.9996911287307739, 0.001073065446689725, 0.024829788133502007)
		local JP1 = CFrame.new(-458.3583679199219, 259.52813720703125, 1486.3251953125, 0.9996217489242554, 0.016761813312768936, -0.02180243469774723, 8.258953937412272e-11, 0.7927871942520142, 0.6094985008239746, 0.02750099077820778, -0.6092680096626282, 0.7924873232841492)
		local MV1 = CFrame.new(-446.0002746582031, 260.2065734863281, 1451.65478515625, 0.9888192415237427, 0.030268002301454544, -0.1460147500038147, 3.0709996767797065e-09, 0.9791830778121948, 0.2029789537191391, 0.14911893010139465, -0.2007095068693161, 0.9682351350784302)
		local stMS1, stMS2, stMS3 = pt(MS1, "Speed/Jump point 1 (high)"), pt(MS2, "Speed/Jump point 2"), pt(MS3, "Speed/Jump point 3")
		ROUTES["Movement Speed"] = { group = "mjp", land = true, steps = { stMS1, stMS2, stMS3, pt(MV1, "Movement Speed spot") }, fromArea = { pt(MV1, "Movement Speed spot") } }
		ROUTES["Jump Power"]     = { group = "mjp", land = true, steps = { stMS1, stMS2, stMS3, pt(JP1, "Jump Power spot") },     fromArea = { pt(JP1, "Jump Power spot") } }
		
		-- HIDDEN (Under the Map): every NPC except the Primal goes through H1, then H2 (down under the map). From H2 it can go anywhere (not the Primal).
		-- The Primal is next to the 1B Fist: it is flown to directly, without H1 / H2. NEVER lands (under the map you would fall into the void).
		local H1 = CFrame.new(2365.332275390625, 673.521240234375, -2395.18359375, -0.06843572109937668, -0.08805742859840393, 0.9937617778778076, -8.7521920266731e-11, 0.9960970878601074, 0.0882643610239029, -0.9976555109024048, 0.006040435284376144, -0.06816862523555756)
		local H2 = CFrame.new(2410.095458984375, 86.65782165527344, -2395.570068359375, -0.007402654737234116, -0.08301583677530289, 0.9965207576751709, -4.0025267822318966e-11, 0.996548056602478, 0.08301810920238495, -0.9999725818634033, 0.000614554388448596, -0.007377101108431816)
		ROUTES["Hidden (under the map)"] = { group = "hidden", noLand = true, steps = { pt(H1, "Hidden gate (high)"), pt(H2, "Hidden: under the map") }, fromArea = { pt(H2, "Hidden: under the map") } }
		
		-- UNDER THE MAP, per NPC: the hub's own under-the-map spot of each Hunt target (copied from the hub). Everyone goes H1 -> H2 -> the NPC spot,
		-- except the Primal (next to the 1B Fist): straight there. Already under the map = straight to the NPC spot. Never lands.
		local UM_SPOTS = {
			{ "Bully", CFrame.new(505.4705505371094, 122.7073974609375, 686.3409423828125, -0.2276787906885147, -0.026425877586007118, 0.9733776450157166, -9.273602719073182e-12, 0.9996317028999329, 0.027138637378811836, -0.9737362861633301, 0.006178892217576504, -0.22759494185447693) },
			{ "Gangster", CFrame.new(-355.33502197265625, 124.45430755615234, -146.63705444335938, -0.0464170016348362, -0.0029301231261342764, 0.9989178776741028, 7.1527254605352475e-12, 0.9999957084655762, 0.0029332847334444523, -0.9989221692085266, 0.00013615428179036826, -0.04641680046916008) },
			{ "Crusher", CFrame.new(-347.14752197265625, 124.47986602783203, -701.232177734375, -0.0464170016348362, -0.00293012335896492, 0.9989178776741028, 1.0134390722449371e-11, 0.9999957084655762, 0.002933284966275096, -0.9989221692085266, 0.0001361542963422835, -0.04641680046916008) },
			{ "Scarface", CFrame.new(-2278.62060546875, 124.42417907714844, 582.7819213867188, -0.0464169979095459, -0.0029301238246262074, 0.9989178776741028, 4.939789029212438e-12, 0.9999957084655762, 0.0029332854319363832, -0.9989221692085266, 0.00013615431089419872, -0.04641680046916008) },
			{ "The Bolt", CFrame.new(-2293.966064453125, 124.42619323730469, 1400.9227294921875, 0.7051237225532532, -0.053537461906671524, 0.7070603370666504, 5.427477578479056e-09, 0.9971456527709961, 0.07550224661827087, -0.7090842723846436, -0.05323841795325279, 0.7031110525131226) },
			{ "Primal", CFrame.new(712.8800048828125, 2577.576416015625, -2976.542724609375, 0.3393864333629608, -0.21087510883808136, 0.9167052507400513, -3.211333421404561e-09, 0.9745475649833679, 0.2241809070110321, -0.9406470656394958, -0.0760839581489563, 0.33074820041656494) },
			{ "Rogue", CFrame.new(1179.79150390625, 124.4358901977539, -2254.838134765625, -0.15057815611362457, 0.2108849436044693, 0.9658435583114624, -2.0963741853563533e-09, 0.9769830107688904, -0.2133171707391739, -0.988598108291626, -0.03212090954184532, -0.14711230993270874) },
			{ "Slayer", CFrame.new(660.0868530273438, 124.44527435302734, -2420.366943359375, 0.7678411602973938, -0.15935689210891724, -0.6205040812492371, -8.866465783796684e-09, 0.9685686826705933, -0.24874630570411682, 0.6406402587890625, 0.1909976601600647, 0.7437068819999695) },
			{ "Rogue + Slayer", CFrame.new(963.1048583984375, 124.53071594238281, -2576.120849609375, -0.002801403170451522, -0.008676943369209766, 0.9999584555625916, 8.334574892222835e-13, 0.999962329864502, 0.008676977828145027, -0.9999960660934448, 0.00002430771382933017, -0.0028012976981699467) },
			{ "Champion", CFrame.new(-2235.550537109375, 124.46719360351562, -1966.005859375, -0.22767974436283112, 0.0763506218791008, 0.9707381129264832, -1.1717550540968347e-10, 0.996921181678772, -0.07840997725725174, -0.973736047744751, -0.017852364107966423, -0.22697876393795013) },
			{ "Overlord", CFrame.new(-2016.574951171875, 124.6078872680664, -1971.697265625, -0.22767972946166992, 0.07635065913200378, 0.9707381129264832, 5.020396320887244e-10, 0.996921181678772, -0.07841001451015472, -0.973736047744751, -0.01785236969590187, -0.22697874903678894) },
		}
		local UM_ROUTE_NAMES = {}
		for _, e in ipairs(UM_SPOTS) do
			local name, cf = e[1], e[2]
			local st = pt(cf, name .. " (under the map)")
			local rn = "Under: " .. name
			if name == "Primal" then
				ROUTES[rn] = { group = "primal", noLand = true, steps = { st }, fromArea = { st } }
			else
				ROUTES[rn] = { group = "hidden", noLand = true, steps = { pt(H1, "Hidden gate (high)"), pt(H2, "Hidden: under the map"), st }, fromArea = { st } }
			end
			UM_ROUTE_NAMES[#UM_ROUTE_NAMES + 1] = rn
		end
		
		local ROUTE_NAMES = { "100 BT", "10K BT", "100K BT (Igloo)", "1M BT", "10M BT", "1B BT", "100B BT", "10T BT", "100 FS", "100K FS", "1B FS", "100B FS", "10T FS",
			"1M Psy", "1B Psy", "1T Psy", "1Qa Psy", "100Qa Psy", "10Qi Psy", "1Sx Psy", "250Sx Psy", "60Sp Psy", "150Oc Psy", "Movement Speed", "Jump Power", "Hidden (under the map)" }
		for _, n in ipairs(UM_ROUTE_NAMES) do ROUTE_NAMES[#ROUTE_NAMES + 1] = n end
		for name, g in pairs({ ["100 BT"] = "city100", ["10K BT"] = "city100", ["100K BT (Igloo)"] = "igloo", ["1M BT"] = "m1", ["10M BT"] = "volcano",
			["1B BT"] = "cluster", ["100B BT"] = "cluster", ["10T BT"] = "cluster" }) do ROUTES[name].group = g end
		
		---------------------------------------------------------------- WHERE YOU ARE and HOW YOU LEAVE (so no Reset is needed any more)
		-- areas: the group, a centre and a radius. The nearest one you are inside is "where you are". None = spawn / somewhere else / just died.
		local AREAS = {
			{ group = "city100", cf = E,   r = 60 },    -- the 100 BT spot
			{ group = "city100", cf = K10, r = 60 },    -- the 10K BT spot
			{ group = "igloo",   cf = P4,  r = 80 },
			{ group = "m1",      cf = M1,  r = 100 },
			{ group = "volcano", cf = W10, r = 70 },
			{ group = "cluster", cf = Q2,  r = 40, sub = "Q2" },   -- 1B spot
			{ group = "cluster", cf = R2,  r = 40, sub = "R2" },   -- 100B spot
			{ group = "cluster", cf = S2,  r = 40, sub = "S2" },   -- 10T spot
			{ group = "fist1", cf = F1b, r = 60 },
			{ group = "fist2", cf = F2b, r = 120 },
			{ group = "fist3", cf = F3,  r = 120 },
			{ group = "fist4", cf = F4,  r = 120 },
			{ group = "fist5", cf = F5,  r = 120 },
			{ group = "psy", cf = G1, r = 200 },   -- anywhere around the Psychic sky
			{ group = "psy", cf = G2, r = 200 },
			{ group = "mjp", cf = MV1, r = 60 },
			{ group = "mjp", cf = JP1, r = 60 },
			{ group = "hidden", cf = H2, r = 250 },
		}
		for _, e in ipairs(UM_SPOTS) do   -- (standing at an NPC's under-the-map spot counts as "under the map"; the Primal is its own sky spot)
			AREAS[#AREAS + 1] = { group = e[1] == "Primal" and "primal" or "hidden", cf = e[2], r = 120 }
		end
		-- the exits (the points you fly to to get OUT of the area; the destination route goes on from the last one, without its own A):
		local X1 = CFrame.new(367.478271484375, 260.6500549316406, -432.68341064453125, -0.008109780959784985, 0.40208375453948975, -0.9155669808387756, -2.2790939968597712e-10, 0.9155970811843872, 0.4020969867706299, 0.999967098236084, 0.0032609186600893736, -0.007425291463732719)
		local X2 = CFrame.new(404.5091857910156, 249.34376525878906, -432.38360595703125, -0.008109711110591888, 5.8364971522451015e-08, -0.999967098236084, -5.636255893427811e-13, 1, 5.8366897093264924e-08, 0.999967098236084, 4.739022507749269e-10, -0.008109711110591888)
		local X3 = CFrame.new(369.8551940917969, 479.16094970703125, -140.4132537841797, -0.992621123790741, -0.003314872272312641, 0.12121188640594482, 3.29275356980574e-10, 0.9996262788772583, 0.027337530627846718, -0.12125720083713531, 0.027135811746120453, -0.9922501444816589)
		local I1 = CFrame.new(1217.1376953125, 577.0025024414062, 2149.495849609375, 0.5943270921707153, -0.12315685302019119, 0.7947375178337097, -3.162081041452325e-09, 0.9882048964500427, 0.15313760936260223, -0.8042234182357788, -0.0910138338804245, 0.5873169302940369)
		local function areaOf(pos)
			local bestG, bestSub, bestD = nil, nil, math.huge
			for _, a in ipairs(AREAS) do
				local d = (pos - a.cf.Position).Magnitude
				if d <= a.r and d < bestD then bestG, bestSub, bestD = a.group, a.sub, d end
			end
			return bestG, bestSub
		end
		-- returns { steps = {points to fly to}, teleport = cf or nil }
		local function exitFor(group, sub)
			if group == "city100" then   -- 100 BT / 10K: out through X1, X2, up to X3
				return { steps = { pt(X1, "exit 1 (before the pool)"), pt(X2, "exit 2 (outside)"), pt(X3, "exit 3 (high up)") } }
			elseif group == "igloo" then -- back through the Igloo points to the first one, then I1
				return { steps = { pt(P3, "Igloo 3 (back)"), pt(P2, "Igloo 2 (back)"), pt(P1, "Igloo 1 (back)"), pt(I1, "exit (high up)") } }
			elseif group == "mjp" then   -- the Movement Speed / Jump Power place: back the way you came in (the three shared points, in reverse)
				return { steps = { stMS3, stMS2, stMS1 } }
			elseif group == "hidden" or group == "primal" then -- from under the map (or the Primal sky spot) it can go anywhere
				return { steps = {} }
			elseif group == "m1" then    -- no walls: nothing
				return { steps = {} }
			elseif group == "fist1" then -- the 100 FS spot is on the ground: back up to its first point
				return { steps = { pt(F1a, "100 FS point 1 (back)") } }
			elseif group == "fist2" or group == "fist3" or group == "fist4" or group == "fist5" or group == "psy" then   -- up in the sky: nothing to leave
				return { steps = {} }
			elseif group == "volcano" then -- teleport to the first point (above the volcano)
				return { steps = {}, teleport = V10 }
			elseif group == "cluster" then -- back the way you came in, then A
				local back = { Q2 = { stQ1, stY1, stUp }, R2 = { stR1, stQ2, stQ1, stY1, stUp }, S2 = { stS1, stR2, stR1, stQ2, stQ1, stY1, stUp } }
				return { steps = back[sub] or { stQ1, stY1, stUp } }
			end
			return { steps = {} }
		end
		return { ROUTES = ROUTES, AREAS = AREAS, exitFor = exitFor, areaOf = areaOf, UM_SPOTS = UM_SPOTS, pt = pt, getChar = getChar }
	end)()
	local ROUTES, AREAS, exitFor, areaOf, pt, getChar = PD.ROUTES, PD.AREAS, PD.exitFor, PD.areaOf, PD.pt, PD.getChar
	local PM = SPTS.pm or {}
	SPTS.pm = PM
	local SPEED, TURN, STUCK, ARRIVE = 400, 120, 3, 3   -- max studs / second, degrees / second, seconds, studs
	local cmd, faceDir, curTarget, lastFlat = nil, nil, nil, nil
	local cur = nil   -- the trip running now: { cancel = bool }

	-- which route a target CFrame belongs to: the hub's training spots (SPTS.SPOTS) and the Hunt's under-the-map spots
	local keyList = nil
	local function buildKeys()
		keyList = {}
		local BT = { ["100 BT area"] = "100 BT", ["10K BT area"] = "10K BT", ["100K BT area (Igloo)"] = "100K BT (Igloo)", ["1M BT area"] = "1M BT",
			["10M BT area"] = "10M BT", ["1B BT area"] = "1B BT", ["100B BT area"] = "100B BT", ["10T BT area"] = "10T BT" }
		for _, list in pairs(SPTS.SPOTS or {}) do
			for _, sp in ipairs(list) do
				local key = BT[sp.name]
				if not key then
					if sp.name == "Movement Speed spot" then key = "Movement Speed"
					elseif sp.name == "Jump Power spot" then key = "Jump Power"
					else
						local f = sp.name:match("^(%S+) FS area$")
						local p = sp.name:match("^(%S+) Psychic area$")
						if f then key = f .. " FS" elseif p then key = p .. " Psy" end
					end
				end
				if key and ROUTES[key] and sp.cf then keyList[#keyList + 1] = { pos = sp.cf.Position, key = key, r = 6 } end
			end
		end
		for _, e in ipairs(PD.UM_SPOTS) do keyList[#keyList + 1] = { pos = e[2].Position, key = "Under: " .. e[1], r = 25 } end
	end
	local function keyFor(cf)
		if not keyList then buildKeys() end
		local best, bd = nil, math.huge
		for _, k in ipairs(keyList) do
			local d = (k.pos - cf.Position).Magnitude
			if d <= k.r and d < bd then best, bd = k.key, d end
		end
		return best
	end

	---------------- flying: the game's own parts
	local function stopFly()
		local hrp = getChar()
		local bv = hrp and hrp:FindFirstChild("FlyBodyVel")
		if bv then pcall(function() bv.Velocity = Vector3.zero end) end
	end
	local function turnToward(dir, dt)
		if not faceDir then faceDir = dir return end
		local ang = math.acos(math.clamp(faceDir:Dot(dir), -1, 1))
		local stepA = math.rad(TURN) * dt
		if ang <= stepA or ang < 0.0005 then faceDir = dir return end
		if ang > 3.1 then
			dir = (dir + faceDir:Cross(Vector3.yAxis).Unit * 0.3).Unit
			ang = math.acos(math.clamp(faceDir:Dot(dir), -1, 1))
		end
		local t = stepA / ang
		local v = (faceDir * math.sin((1 - t) * ang) + dir * math.sin(t * ang)) / math.sin(ang)
		if v.Magnitude > 0.001 then faceDir = v.Unit end
	end
	local function applyFly()
		if not (cmd and faceDir) then return end
		local hrp = getChar()
		if not hrp then return end
		local bv, bg = hrp:FindFirstChild("FlyBodyVel"), hrp:FindFirstChild("FlyBodyGyro")
		-- LOOK the way you fly, up and down too (like the game's own flight)
		local flat = Vector3.new(faceDir.X, 0, faceDir.Z)
		if flat.Magnitude > 0.05 then lastFlat = flat.Unit end
		local up = Vector3.yAxis
		if math.abs(faceDir.Y) > 0.98 and lastFlat then up = faceDir.Y > 0 and -lastFlat or lastFlat end
		local look = CFrame.lookAt(hrp.Position, hrp.Position + faceDir, up)
		if bg then bg.CFrame = look else pcall(function() hrp.CFrame = look end) end
		if bv then
			-- it only MOVES once it faces (about) the right way; it slows down near the point so it doesn't overshoot
			if faceDir:Dot(cmd) >= 0.8 and curTarget then
				bv.Velocity = cmd * math.min(SPEED, (curTarget - hrp.Position).Magnitude * 8)
			else
				bv.Velocity = Vector3.zero
			end
		end
	end
	connect(RunService.Heartbeat, function(dt)
		if not cmd then return end
		SPTS.lastHubTp = os.clock()   -- (the "moved by something else" watcher stays quiet while the hub moves you)
		turnToward(cmd, dt)
		pcall(applyFly)
	end)
	connect(RunService.Stepped, function() if cmd then pcall(applyFly) end end)
	pcall(function() RunService:UnbindFromRenderStep("WORST_PM_CAM") end)
	RunService:BindToRenderStep("WORST_PM_CAM", Enum.RenderPriority.Camera.Value + 1, function()
		if not (cmd and faceDir) then return end
		pcall(applyFly)
		local cam = workspace.CurrentCamera
		local hrp = getChar()
		if cam and hrp then pcall(function() cam.CFrame = CFrame.lookAt(hrp.Position - faceDir * 14 + Vector3.new(0, 3, 0), hrp.Position + faceDir * 30) end) end
	end)
	table.insert(cleanupHooks, function()
		cmd = nil
		if cur then cur.cancel = true end
		pcall(function() RunService:UnbindFromRenderStep("WORST_PM_CAM") end)
	end)

	-- fly to cf. Returns "arrived", "teleported" or "stopped"
	local function flyTo(cf, token)
		curTarget = cf.Position
		local hrp = getChar()
		if not hrp then return "stopped" end
		local anchor, anchorAt, t0 = hrp.Position, os.clock(), os.clock()
		while alive and not token.cancel do
			hrp = getChar()
			if not hrp then cmd = nil return "stopped" end
			local to = cf.Position - hrp.Position
			if to.Magnitude <= ARRIVE then cmd = nil stopFly() return "arrived" end
			cmd = to.Unit
			-- (the game makes FlyBodyVel a moment after take-off: waiting for it is not "stuck")
			if (not hrp:FindFirstChild("FlyBodyVel") and os.clock() - t0 < 2) or (faceDir and faceDir:Dot(cmd) < 0.8) then anchor, anchorAt = hrp.Position, os.clock() end
			if (hrp.Position - anchor).Magnitude >= 10 then anchor, anchorAt = hrp.Position, os.clock() end
			if os.clock() - anchorAt >= STUCK then   -- stuck: teleport to the point
				cmd = nil
				stopFly()
				pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero hrp.CFrame = cf end)
				SPTS.log("info", "Player Mode: stuck - teleported to the point.")
				return "teleported"
			end
			task.wait(0.1)
		end
		cmd = nil
		stopFly()
		return "stopped"
	end

	local function jumpThenTeleport(why, to)
		local hrp, hum = getChar()
		if not hrp then return false end
		SPTS.log("info", "Player Mode: " .. why .. " - jumping, then teleporting.")
		hum.Jump = true
		pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
		task.wait(0.4)
		hrp = getChar()
		if not hrp then return false end
		SPTS.logTp("Player Mode (can't fly)", hrp, to)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = to
		return true
	end

	local function trip(who, to, token)
		local hrp, hum = getChar()
		if not hrp then return false end
		local key = keyFor(to)
		local route = key and ROUTES[key]
		local generic = route == nil
		if generic then route = { steps = { pt(to, "the spot") }, fromArea = { pt(to, "the spot") } } end
		local final = route.steps[#route.steps].cf
		local dist = (hrp.Position - final.Position).Magnitude
		if generic then
			if dist < 25 then   -- (a short hop: no flight needed)
				SPTS.logTp(who, hrp, to)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.CFrame = to
				return true
			end
		elseif dist <= 8 then
			return true   -- (already at the spot)
		end
		-- WHERE ARE YOU? -> the points to fly
		local grp, sub = areaOf(hrp.Position)
		local steps, teleportCF = {}, nil
		if grp ~= nil and grp == route.group then
			steps = route.fromArea
		elseif grp ~= nil then
			local ex = exitFor(grp, sub)
			teleportCF = ex.teleport
			for _, st in ipairs(ex.steps) do steps[#steps + 1] = st end
			for i, st in ipairs(route.steps) do
				if not (i == 1 and st.name:sub(1, 1) == "A" and st.name:find("high up", 1, true)) then steps[#steps + 1] = st end
			end
		else
			steps = route.steps
		end
		SPTS.log("info", ("Player Mode (%s): %s -> %s (%d point%s)"):format(who, grp or "spawn / elsewhere", key or "a free spot", #steps, #steps == 1 and "" or "s"))
		-- CAN'T FLY: jump, then teleport
		if not PM.canFly() then return jumpThenTeleport("you can't fly yet", to) end
		if teleportCF then   -- (the volcano is a closed place: teleport out to the first point above it)
			SPTS.logTp(who .. " (volcano exit)", hrp, teleportCF)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = teleportCF
			task.wait(0.4)
		end
		-- TAKE OFF (3 tries)
		local flying = PM.says() == true
		if not flying then
			for _ = 1, 3 do
				if token.cancel then return false end
				hrp, hum = getChar()
				if not hrp then return false end
				if PM.takeOff(hum) then flying = true break end
			end
		end
		if not flying then return jumpThenTeleport("couldn't take off 3 times", to) end
		PM.markFlew(true)
		hrp, hum = getChar()
		if not hrp then return false end
		local oldAuto = hum.AutoRotate
		hum.AutoRotate = false
		local cam0 = workspace.CurrentCamera
		faceDir = cam0 and cam0.CFrame.LookVector or hrp.CFrame.LookVector
		local finished = true
		for _, st in ipairs(steps) do
			if token.cancel or not alive then finished = false break end
			local target = st.cf
			if st.dyn then target = st.dyn() or st.cf end   -- (a point worked out NOW: straight up from where you are)
			local res = flyTo(target, token)
			if res == "stopped" then finished = false break end
		end
		cmd, faceDir, curTarget = nil, nil, nil
		stopFly()
		pcall(function() local _, h = getChar() if h then h.AutoRotate = oldAuto end end)
		if not finished then return false end
		-- LAND (the training happens on the ground), unless Hunt runs / under the map / the chain or Meditate stays in the air
		local _, h2 = getChar()
		local noLand = route.noLand or (SPTS.huntActive and not route.land)
		if h2 and not noLand and not (SPTS.stayFlyNow and SPTS.stayFlyNow()) then PM.land(h2) end
		return true
	end

	-- the hub's move: SPTS.moveTo calls this when Move Method = Player Mode
	function PM.go(who, hrp, to, manual)
		if cur then
			if not manual then return false end   -- (the hub's own loops wait for the trip that is running)
			cur.cancel = true
			local t0 = os.clock()
			while cur and os.clock() - t0 < 3 do task.wait(0.05) end
		end
		local token = { cancel = false }
		cur = token
		local ok, res = pcall(trip, who, to, token)
		cmd, faceDir, curTarget = nil, nil, nil
		if cur == token then cur = nil end
		if not ok then error(res, 0) end
		return res == true
	end
end

-- BLACK SCREEN (Settings > Ui): the screen turns fully black (3D rendering off) and a card in the middle shows your specs:
-- username (follows the footer Show / Hide button), the 5 stats, the current Main Quest, how long it takes to finish (Fist / Body /
-- Psychic only, and only while Auto Kill is off) and what the hub is doing now. The hub window stays on top of the black
-- (the black layer is under it); drag the window aside or use Mini Ui to see the whole card. Turning it off (or unloading) puts 3D back.
do
	local RunService = game:GetService("RunService")
	local on, overlay = false, nil
	local ringGrad, ringRot = nil, 0   -- the card's border light: it turns by its own loop below (the hub's shared one only runs while the window shows)
	local vals = {}   -- row key -> the value label
	local function set3d(enabled) pcall(function() RunService:Set3dRenderingEnabled(enabled) end) end
	local PW = 640
	local function build()
		overlay = new("Frame", {
			Name = "WORSTBlackScreen", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 0, Visible = false,
		}, gui)
		local card = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PW, 480),
			BackgroundColor3 = C.panel, BackgroundTransparency = 0.05, BorderSizePixel = 0,
		}, overlay)
		corner(card, UDim.new(0, 22))
		ringGrad = new("UIGradient", {   -- (same look as the hub's ash border)
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.00, Color3.fromRGB(38, 38, 38)),
				ColorSequenceKeypoint.new(0.30, Color3.fromRGB(48, 48, 48)),
				ColorSequenceKeypoint.new(0.46, Color3.fromRGB(125, 125, 125)),
				ColorSequenceKeypoint.new(0.50, Color3.fromRGB(235, 235, 235)),
				ColorSequenceKeypoint.new(0.54, Color3.fromRGB(125, 125, 125)),
				ColorSequenceKeypoint.new(0.70, Color3.fromRGB(48, 48, 48)),
				ColorSequenceKeypoint.new(1.00, Color3.fromRGB(38, 38, 38)),
			}),
		}, stroke(card, Color3.new(1, 1, 1), 2.5, 0.1))
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		new("UIScale", { Scale = math.min(1, vp.X * 0.92 / PW, vp.Y * 0.92 / 500) }, card)
		new("TextLabel", {
			Position = UDim2.fromOffset(28, 16), Size = UDim2.fromOffset(PW - 56, 30), BackgroundTransparency = 1, Text = "WORST  ·  Black Screen",
			TextColor3 = C.text, TextSize = 24, Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
		}, card)
		new("TextLabel", {
			Position = UDim2.fromOffset(28, 46), Size = UDim2.fromOffset(PW - 56, 20), BackgroundTransparency = 1,
			Text = "3D rendering is off - turn Black Screen off in Settings > Ui to see the game again.",
			TextColor3 = C.sub, TextSize = 13, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
		}, card)
		local y = 80
		local function row(key, name, h)
			h = h or 30
			new("TextLabel", {
				Position = UDim2.fromOffset(28, y), Size = UDim2.fromOffset(180, h), BackgroundTransparency = 1, Text = name,
				TextColor3 = C.sub, TextSize = 15, Font = Enum.Font.GothamMedium,
				TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			}, card)
			local v = new("TextLabel", {
				Position = UDim2.fromOffset(220, y), Size = UDim2.fromOffset(PW - 248, h), BackgroundTransparency = 1, Text = "...",
				TextColor3 = C.text, TextSize = 17, Font = Enum.Font.GothamBold, TextWrapped = true, RichText = false,
				TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			}, card)
			vals[key] = v
			y = y + h + 6
			return v
		end
		local pl = row("player", "Roblox username")
		if FX.names then
			FX.names.add(pl, player.Name, "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
		else
			pl.Text = player.Name
		end
		row("FS", "Fist Strength")
		row("BT", "Body Toughness")
		row("PP", "Psychic Power")
		row("MS", "Movement Speed")
		row("JF", "Jump Force")
		row("quest", "Current Quest", 92)
		row("time", "Time to finish", 50)
		row("now", "Doing now", 50)
		card.Size = UDim2.fromOffset(PW, y + 14)
	end
	local function update()
		if not (overlay and on) then return end
		for _, st in ipairs(SPTS.STATS) do
			local lab = vals[st.key]
			if lab then
				local ok, cur = pcall(SPTS.read, st)
				local okM, m = pcall(SPTS.mult, st)
				lab.Text = (ok and cur) and (SPTS.fmt(cur) .. ((okM and m) and ("    " .. m) or "")) or "--"
			end
		end
		-- the current Main Quest: every part that isn't finished
		local list = SPTS._readQuests and SPTS._readQuests("Main")
		local lines = {}
		for _, q in ipairs(list or {}) do
			if not q.done then lines[#lines + 1] = ("%s  %s  (%d%%)"):format(q.name, q.prog, math.floor((q.pct or 0) * 100)) end
		end
		local head = SPTS.mainQuest and ("#" .. SPTS.mainQuest.No .. "  ") or ""
		local qt
		if not list then qt = "Can't read the Main Quest panel."
		elseif #lines == 0 then qt = head .. "All parts are done."
		else
			if #lines > 3 then
				local extra = #lines - 3
				lines = { lines[1], lines[2], lines[3], ("+%d more"):format(extra) }
			end
			qt = head .. table.concat(lines, "\n")
		end
		vals.quest.Text = qt
		local ok, s1 = pcall(SPTS.questEstimateText)
		vals.time.Text = ok and s1 or "--"
		local S, now = FX.Status, nil
		for _, k in ipairs(S.order) do if S.text[k] then now = S.text[k] break end end
		vals.now.Text = now or "Idle - nothing is running"
	end
	local blackEntry = {
		type = "toggle", name = "Black Screen", icon = "🌑", default = false,
		desc = "Screen goes black (3D rendering off) and your specs show in the middle. Good for AFK farming.",
		callback = function(v)
			on = v == true
			if on then
				if not overlay then build() end
				overlay.BackgroundTransparency = 1
				overlay.Visible = true
				TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 0 }):Play()
				set3d(false)
				pcall(update)
			else
				set3d(true)
				if overlay then
					TweenService:Create(overlay, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
					task.delay(0.22, function() if overlay and not on then overlay.Visible = false end end)
				end
			end
		end,
	}
	for _, pg in ipairs(TAB_SCRIPTS.Settings.pages) do
		if pg.name == "Ui" then
			table.insert(pg.entries, 2, blackEntry)   -- (right under Animated Background)
			break
		end
	end
	task.spawn(function()
		while alive do
			if on then pcall(update) end
			task.wait(1)
		end
	end)
	connect(RunService.Heartbeat, throttled(function(dt)   -- the border light turns, also while the hub window is hidden
		if not (on and ringGrad and ringGrad.Parent) then return end
		ringRot = (ringRot + math.min(dt, 0.1) * 60) % 360
		ringGrad.Rotation = ringRot
	end))
end

-- MOVE COVER: a plain black screen (no specs, 3D stays on) that hides how Auto Train moves you. SPTS.coverOn() makes the screen
-- black (and waits until it is), SPTS.coverOff() brings it back. Auto Train uses it around every move to a training spot:
-- on BEFORE the take-off, off after the move (and the landing). Death Grind: every trip (to the rest spot and back) is covered.
-- SPTS.coverMoves = false switches it off. It sits under the hub window, like the Black Screen. Safety: it never stays more than 90 s.
do
	SPTS.coverMoves = false   -- (off for now; true = the black screen around moves)
	local cover, token = nil, 0
	function SPTS.coverOn(maxSecs)   -- maxSecs = the safety time (default 90 s; Hunt asks for longer)
		if not (SPTS.coverMoves and alive) then return end
		if not cover then
			cover = new("Frame", {
				Name = "WORSTMoveCover", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 0, Visible = false,
			}, gui)
		end
		token = token + 1
		local my = token
		cover.Visible = true
		TweenService:Create(cover, TweenInfo.new(0.12), { BackgroundTransparency = 0 }):Play()
		task.delay(maxSecs or 90, function() if token == my then SPTS.coverOff() end end)
		task.wait(0.15)   -- (fully black before anything else happens)
	end
	function SPTS.coverOff()
		token = token + 1
		local my = token
		if not cover then return end
		TweenService:Create(cover, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
		task.delay(0.32, function() if cover and token == my then cover.Visible = false end end)
	end
	-- HUNT: the cover stays on while Hunt fights. When Hunt is over, Auto Train's move back takes over the cover (it fades after the
	-- landing). If nobody does within 10 s (Auto Train off, Auto Kill turned off ...), this brings the screen back by itself.
	function SPTS.coverFallback()
		local t = token
		task.delay(10, function() if token == t then SPTS.coverOff() end end)
	end
	-- HUNT IS OVER (or paused): going back home is covered too. Under Auto Train the screen goes black right away (its move back
	-- keeps it black until it has landed). Without Auto Train nothing takes over, so the fallback brings the screen back.
	function SPTS.coverHome()
		if SPTS.isAutoTrain and SPTS.isAutoTrain() then SPTS.coverOn(90) end
		SPTS.coverFallback()
	end
end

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
			-- picked BY YOU (not by Auto Quest): Auto Quest keeps your Sub Train as long as its Main Train stays this one
			if not SPTS.questSettingSub and not Config.applying then SPTS.subManual = { main = SPTS.mainShown, sub = opt } end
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
			SPTS.isAutoTrain = function() return on end   -- (Hunt asks: is Auto Train running?)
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
			-- SPOT CHANGE LOG: one Logs line each time the spot changes, with the reason and the stat the hub read at that moment
			-- (shows if a move came from the rest timer, healing, or a stat reading that dropped for a moment)
			local lastLoggedSpot = {}   -- mode -> the spot name last logged
			local function logMove(mode, name, why, sa, tgtName)
				local from = lastLoggedSpot[mode]
				lastLoggedSpot[mode] = name
				if not from or from == name then return end
				SPTS.log("info", ("Moved %s -> %s (%s; %s read as %s, best spot for it: %s)"):format(
					from, name, why, tostring(sa.key), SPTS.fmt(sa.have), tostring(tgtName)))
			end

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
				if SPTS.tpBlocked() then return end   -- (just respawned: wait, see RESPAWN_HOLD)
				SPTS.lastSpotCF, SPTS.lastSpotAt = spot, os.clock()   -- (Anti Report looks at this spot)
				if SPTS.antiCheckSpot and SPTS.antiCheckSpot(spot) then return end   -- a player is at that spot: hopping instead
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if not hrp then return end
				if (hrp.Position - spot.Position).Magnitude > (leashOf[spot] or SPOT_RADIUS) then
					-- HIDE THE MOVE: the screen goes black BEFORE the take-off and comes back once you have arrived (and landed)
					SPTS.coverOn()
					-- BT CHAIN: you can't jump (so not fly) with the chain on. Chain off -> fly -> move -> chain on -> Space lands you.
					-- (holdTool waits while chainMoveUntil is set, so it doesn't put the chain on before the move)
					local chainTrip = SPTS.chainActive(SPTS.mainTrain) and SPTS.belowMin ~= SPTS.mainTrain
					if chainTrip then SPTS.chainMoveUntil, SPTS.chainSent = os.clock() + 30, nil end
					local okRun, errRun = pcall(function()
						-- FLY FIRST (Always Fly): up to 10 take-offs before the move; no luck = it moves anyway
						if SPTS.ensureFly then
							SPTS.ensureFly(10)
							hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
							if not hrp or SPTS.tpBlocked() then return end   -- (died / respawned meanwhile)
						end
						-- ALWAYS FLY OFF: one jump first, the teleport happens in the air
						if not SPTS.flyAlways and SPTS.jumpOnce then
							SPTS.jumpOnce()
							hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
							if not hrp or SPTS.tpBlocked() then SPTS.flyHoldUntil = 0 return end
						end
						hrp.AssemblyLinearVelocity = Vector3.zero
						SPTS.moveTo("Auto Train spot", hrp, spot, false)
						SPTS.flyHoldUntil = 0   -- (the tools may come back now)
						-- chain: on right after the move (still in the air), THEN land with Space (the chain stays on)
						if chainTrip and SPTS.chainOnNow then
							local ch2 = player.Character
							local hm2 = ch2 and ch2:FindFirstChildOfClass("Humanoid")
							if hm2 and hm2.Health > 0 and SPTS.chainActive(SPTS.mainTrain) then
								SPTS.chainOnNow(SPTS.chain)
								SPTS.chainSent = SPTS.chain
								SPTS.log("weight", "Put on BT Chain " .. SPTS.chain .. " (slot 5) after the move")
							end
						end
						-- LAND after the move (Death Grind resting: stays up until the move to the death spot)
						if SPTS.landNow and not SPTS.dgRest then SPTS.landNow(chainTrip) end
						-- STAYING IN THE AIR (BT chain / Meditate / dumbbell): the flight can leave you floating above the spot, so once the tool is on
						-- and the flight has settled, teleport to the spot's CFrame once more (the screen is still black, you keep flying)
						if SPTS.stayFlyNow and SPTS.stayFlyNow() and not SPTS.dgRest then
							task.wait(1.2)
							local ch3 = player.Character
							local h3 = ch3 and ch3:FindFirstChild("HumanoidRootPart")
							if h3 and not SPTS.tpBlocked() and (h3.Position - spot.Position).Magnitude > 2 then
								h3.AssemblyLinearVelocity = Vector3.zero
								SPTS.moveTo("Auto Train spot (again, in the air)", h3, spot, false)
							end
						end
					end)
					SPTS.chainMoveUntil = 0
					SPTS.coverOff()
					if not okRun then error(errRun, 0) end
				end
			end

			-- JUMPED OUT OF THE SPOT: the jump / take-off to enter the flight state can throw you out of a small area (Body Toughness,
			-- Psychic). Called a moment after every take-off: if you are further from the spot than its leash, you are put back at once
			-- (not only at the next 1-5 s check). Only when you train at a spot (not "where you are").
			local lastJumpFix = 0
			function SPTS.fixAfterJump()
				local spot = spotCF
				local cs = SPTS.currentSpot
				if not spot or not cs or cs.name == "where you are" then return end
				if SPTS.tpBlocked() or SPTS.idleLeft() > 0 or SPTS.huntActive then return end
				if SPTS.antiCheckSpot and SPTS.antiCheckSpot(spot) then return end
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if not (hrp and hum and hum.Health > 0) then return end
				-- ALWAYS after a take-off: if the jump / flight left you more than 1.5 studs from the spot's CFrame (floating above it,
				-- or thrown out of a small area), you are teleported back to the CFrame (you keep flying)
				local far = (hrp.Position - spot.Position).Magnitude
				if far <= 1.5 then return end
				hrp.AssemblyLinearVelocity = Vector3.zero
				SPTS.moveTo("Auto Train spot", hrp, spot, false)
				if os.clock() - lastJumpFix > 20 then
					lastJumpFix = os.clock()
					SPTS.log("info", ("After the take-off you were %d studs from %s - moved back to its CFrame"):format(math.floor(far), tostring(cs.name)))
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
				SPTS.dgRest = false   -- (true only while Death Grind rests at the lower spot: the hub stays in the air until the death spot)
				-- just respawned: do nothing for RESPAWN_HOLD seconds, then go to the right spot right away
				-- (Fist Weight does not wait for the respawn hold: it needs no move. Anti Report idle / Anti Staff still hold it)
				if SPTS.tpBlocked() and not (SPTS.fwActive and SPTS.fwActive() and SPTS.idleLeft() <= 0 and SPTS.noTpLeft() <= 0) then
					local left = SPTS.idleLeft()
					if left > 0 then
						FX.Status.set("equip", ("Idle after a player killed you - back to work in %d:%02d"):format(left // 60, math.floor(left % 60)))
					elseif SPTS.noTpLeft() > 0 then
						local nl = SPTS.noTpLeft()
						FX.Status.set("equip", ("Staff teleport - not going back to the spot for %d:%02d"):format(nl // 60, math.floor(nl % 60)))
					else
						FX.Status.set("equip", "Respawned - waiting a moment before moving")
					end
					return
				end
				if SPTS.afterRespawn then SPTS.afterRespawn, force = false, true end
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

				if sa.below and hum.Health > 0 and mode == "Psychic" then
					-- PSYCHIC UNDER 1M PP: meditating can't hurt you, so the hub never moves you - you meditate where you are
					-- (and fly while doing it when you have 10K Jump Force: x10 PP, see FLY WHILE MEDITATING below)
					SPTS.belowMin = mode
					atIdx, spotCF, belowAnchor = nil, nil, nil
					SPTS.psyBelowAt = os.clock()
					SPTS.currentSpot = { mode = mode, name = "where you are" }
					local fly = SPTS.flyingNow and " (flying: x10)" or (SPTS.flyWhy and (" (not flying: " .. SPTS.flyWhy .. ")") or "")
					FX.Status.set("equip", ("Meditating where you are%s - %s opens at %s"):format(fly, list[1].name, SPTS.fmt(list[1].at)))
					return
				end
				if sa.below and hum.Health > 0 then
					local hrp = char:FindFirstChild("HumanoidRootPart")
					if not belowAnchor and hrp then belowAnchor = hrp.CFrame end   -- where training starts
					SPTS.belowMin = mode
					atIdx, spotCF = nil, belowAnchor
					local tick = tickDamage(hum)
					if tick > 0 and hum.Health <= tick * TICKS_LEFT and hrp and belowAnchor and not SPTS.tpBlocked() then
						-- about to die: back to where training started
						hrp.AssemblyLinearVelocity = Vector3.zero
						SPTS.moveTo("Auto Train back to start", hrp, belowAnchor, false)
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
					local pickCF = SPTS.rollSpot(list[want], changed or force)
					leashOf[pickCF] = leashOf[pickCF] or leashOf[list[want].cf]
					spotCF = pickCF
					SPTS.currentSpot = { mode = mode, name = list[want].name }
					logMove(mode, list[want].name, resting and "resting after a death" or "rest over / Death Grind target", sa, list[tgt].name)
					SPTS.dgRest = resting == true
					local every = ((leashOf[list[want].cf] or SPOT_RADIUS) < 15) and TIGHT_CHECK or SPOT_CHECK
					if changed or force or os.clock() - lastSpotCheck >= every then
						lastSpotCheck = os.clock()
						pcall(keepAtSpot, pickCF)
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
				local pickCF = SPTS.rollSpot(list[want], changed or force)
				leashOf[pickCF] = leashOf[pickCF] or leashOf[list[want].cf]
				spotCF = pickCF
				SPTS.currentSpot = { mode = mode, name = list[want].name }
				logMove(mode, list[want].name, healing and "healing" or (want == target and "best spot for your stat" or "held back"), sa, list[target].name)
				local every = ((leashOf[list[want].cf] or SPOT_RADIUS) < 15) and TIGHT_CHECK or SPOT_CHECK
				if mode == "Movement Speed" or mode == "Jump Power" then
					-- once only: you can walk / run anywhere after that (back to the spot only after a death)
					if changed or force or respawnTp then
						if char:FindFirstChild("HumanoidRootPart") then
							respawnTp = false
							lastSpotCheck = os.clock()
							pcall(keepAtSpot, pickCF)
						end
					end
				elseif changed or force or os.clock() - lastSpotCheck >= every then
					lastSpotCheck = os.clock()
					pcall(keepAtSpot, pickCF)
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
			local VK = { One = 0x31, Two = 0x32, Three = 0x33, Space = 0x20, KeypadOne = 0x61 }
			local lastKey = nil   -- the key the hub pressed last (nil = none yet)

			-- MOBILE: the game starts / stops flying on a real touch of the on-screen JUMP BUTTON (tested on Arceus: key presses
			-- jump but never fly). Returns the middle of the jump button (screen position) when touch controls are showing, else nil.
			function SPTS.jumpButtonPos()
				if not UserInputService.TouchEnabled then return nil end
				local pg = player:FindFirstChild("PlayerGui")
				if not pg then return nil end
				local jb = nil
				for _, d in ipairs(pg:GetDescendants()) do
					if d.Name == "JumpButton" and (d:IsA("ImageButton") or d:IsA("TextButton")) then jb = d break end
				end
				if not (jb and jb.Visible and jb.AbsoluteSize.X > 0) then return nil end
				local sg = jb:FindFirstAncestorOfClass("ScreenGui")
				local inset = (sg and sg.IgnoreGuiInset) and Vector2.zero or game:GetService("GuiService"):GetGuiInset()
				SPTS.jumpPosSeen = jb.AbsolutePosition + jb.AbsoluteSize / 2 + inset   -- (remembered: where to touch when it is hidden)
				return SPTS.jumpPosSeen
			end

			-- ON A PHONE: any injected KEYBOARD press makes Roblox switch to keyboard controls and HIDE the touch controls (the jump
			-- button vanishes). So on a phone the hub avoids keyboard presses: W / S = Humanoid:Move, Space = a tap on the jump button,
			-- Walk / Run = a tap on the game's own W/R button.
			function SPTS.onPhone()
				if not UserInputService.TouchEnabled then return false end
				local pg = player:FindFirstChild("PlayerGui")
				return pg ~= nil and pg:FindFirstChild("TouchGui") ~= nil
			end
			-- A MOUSE (the cursor shows) or a KEYBOARD press makes Roblox hide the joystick + jump button. Any touch brings them back,
			-- so the hub sends one touch in the far top-left corner (nothing is there) after it had to use mouse / keyboard.
			function SPTS.touchTap(x, y)
				pcall(function()
					local vim = game:GetService("VirtualInputManager")
					vim:SendTouchEvent(9, 0, x, y)
					task.wait(0.05)
					vim:SendTouchEvent(9, 2, x, y)
				end)
			end
			-- the touch that brings the controls back: on the spot where the jump button was last seen (the far corner if never seen)
			function SPTS.restoreTouch()
				local c = SPTS.jumpPosSeen
				if c then SPTS.touchTap(c.X, c.Y) else SPTS.touchTap(3, 3) end
			end
			-- one line in the Logs at most every 15 s per topic (so we can see what the hub did on a phone)
			local noteAt = {}
			function SPTS.phoneNote(topic, text)
				if os.clock() - (noteAt[topic] or -99) < 15 then return end
				noteAt[topic] = os.clock()
				SPTS.log("info", text)
			end
			-- taps the game's W/R (Walk / Run) button with a real touch. Returns true when the button was found and tapped.
			function SPTS.tapWalkRun()
				local pg = player:FindFirstChild("PlayerGui")
				if not pg then return false end
				-- the game's own Walk/Run hotkey button: firing its signals switches Walk/Run (tested on Arceus: WalkSpeed 109 -> 10)
				local sg0 = pg:FindFirstChild("ScreenGui")
				local hk = sg0 and sg0:FindFirstChild("NewHotkey_Frame")
				local wr = hk and hk:FindFirstChild("WalkRunToggle")
				if wr and wr:IsA("GuiButton") and typeof(firesignal) == "function" then
					for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }) do
						pcall(function() firesignal(wr[sig]) end)
					end
					return true
				end
				for _, d in ipairs(pg:GetDescendants()) do
					if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text == "W/R" and d.Visible and d.AbsoluteSize.X > 0 then
						local sg = d:FindFirstAncestorOfClass("ScreenGui")
						local inset = (sg and sg.IgnoreGuiInset) and Vector2.zero or game:GetService("GuiService"):GetGuiInset()
						local c = d.AbsolutePosition + d.AbsoluteSize / 2 + inset
						local ok = pcall(function()
							local vim = game:GetService("VirtualInputManager")
							vim:SendTouchEvent(8, 0, c.X, c.Y)
							task.wait(0.05)
							vim:SendTouchEvent(8, 2, c.X, c.Y)
						end)
						return ok
					end
				end
				SPTS.phoneNote("walkbtn", "Phone: the W/R button was not found on screen - Walk/Run uses the keyboard key instead (that hides the joystick for a moment)")
				return false
			end

			-- Presses a key like your keyboard would. (Space on a phone = a tap on the jump button. alt = use keypress instead.)
			local function pressKey(kc, alt)
				if kc == Enum.KeyCode.Space then
					local c = SPTS.jumpButtonPos()
					if not c and SPTS.onPhone() then   -- (the touch controls are hidden: a touch brings them back; wait up to 1.5 s for them)
						for tries = 1, 10 do
							if tries % 3 == 1 then SPTS.restoreTouch() end
							task.wait(0.15)
							c = SPTS.jumpButtonPos()
							if c then break end
						end
						if not c then
							SPTS.phoneNote("jump", "Phone: the jump button is hidden and didn't come back - no jump (a keyboard Space would hide the controls again)")
							return
						end
					end
					if c then
						local okT = pcall(function()
							local vim = game:GetService("VirtualInputManager")
							vim:SendTouchEvent(7, 0, c.X, c.Y)
							task.wait(0.05)
							vim:SendTouchEvent(7, 2, c.X, c.Y)
						end)
						if okT then return end
					end
				end
				if alt and typeof(keypress) == "function" and typeof(keyrelease) == "function" and VK[kc.Name] then
					keypress(VK[kc.Name]); task.wait(0.05); keyrelease(VK[kc.Name])
					return
				end
				if SPTS.onPhone() then SPTS.phoneNote("key" .. kc.Name, "Phone: sent the keyboard key " .. kc.Name .. " (the joystick + jump button hide until the next touch)") end
				local ok = pcall(function()
					local vim = game:GetService("VirtualInputManager")
					vim:SendKeyEvent(true, kc, false, game)
					task.wait(0.05)
					vim:SendKeyEvent(false, kc, false, game)
				end)
				if not ok and typeof(keypress) == "function" and typeof(keyrelease) == "function" then
					keypress(VK[kc.Name]); task.wait(0.05); keyrelease(VK[kc.Name])
				end
				if SPTS.onPhone() then SPTS.restoreTouch() end   -- (a key press hid the touch controls: bring them back)
			end

			-- FLY WHILE MEDITATING (Psychic under 1M PP): meditating while flying gives x10 PP.
			-- Flying = what you do by hand: double SPACE (jump, then space in the air), then Meditate. Needs 10K Jump Force
			-- (the game: "Need at least 10K Jump Force to fly!").
			-- FLYING OR NOT: the game itself tells the server about once a second: RemoteEvent "Update_Flying_Status" true / false.
			-- The hub reads that message as it goes out (it is passed on unchanged). True = flying: nothing is pressed.
			-- False = not flying: take off. (Executor without hookmetamethod: the hub looks at your character instead.)
			SPTS.flyPsy = true
			-- ALWAYS FLY while Auto Train is on, whenever the training is NOT Movement / Jump (the Settings > General toggle sets this).
			-- Not wanted: Main Train Movement Speed / Jump Power, a Sub Train that taps W / S and jumps, a BT chain, BT push-ups,
			-- Auto Kill (Hunt) / Reputation running. Flying still needs 10K Jump Force + 10K Psychic Power.
			SPTS.flyAlways = true
			SPTS.flyStay = false   -- true = ALSO stay in the air all the time while Auto Train is on (the old Always Fly)
			-- FLYING NEEDS MAIN QUEST #10 DONE (the "10K JF + 10K PP" quest). The game tells us which Main Quest you are on
			-- (UpdateBasicStats -> QuestData.MainQuest = { No = 22, Done = false }). Not known yet = flying is allowed (the stats
			-- check and the failed-take-off handling decide). Change the number here if it turns out to be another quest.
			SPTS.FLY_QUEST = 10
			SPTS.mainQuest = nil
			-- VOLCANO EXCEPTION: when you are standing IN the volcano (the 10M BT area) right now, no flight is wanted there (closed place):
			-- the hub moves you straight away. Only where you ARE, not where you're going. Radius = a guess, change it here.
			SPTS.VOLCANO_RADIUS = 60
			function SPTS.inVolcano()
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if not hrp then return false end
				for _, sp in ipairs(SPTS.SPOTS["Body Toughness"] or {}) do
					if sp.name == "10M BT area" then return (hrp.Position - sp.cf.Position).Magnitude <= SPTS.VOLCANO_RADIUS end
				end
				return false
			end
			function SPTS.flyUnlocked()
				local q = SPTS.mainQuest
				if not q then return true end
				return q.No > SPTS.FLY_QUEST or (q.No == SPTS.FLY_QUEST and q.Done == true)
			end
			task.spawn(function()
				local rs = game:GetService("ReplicatedStorage")
				local rem = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 30)
				if not rem then return end
				connect(rem.OnClientEvent, function(d)
					if type(d) ~= "table" or d[1] ~= "UpdateBasicStats" or type(d[2]) ~= "table" then return end
					local qd = d[2].QuestData
					local mq = type(qd) == "table" and qd.MainQuest
					if type(mq) == "table" and tonumber(mq.No) then
						SPTS.mainQuest = { No = tonumber(mq.No), Done = mq.Done == true }
					end
				end)
			end)
			SPTS.flyingNow = false
			SPTS.flyStatus, SPTS.flyStatusAt = nil, 0
			local flyHooked = false
			local function hookFlyStatus()
				if flyHooked then return end
				flyHooked = true
				pcall(function()
					if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then return end
					local wrap = (typeof(newcclosure) == "function") and newcclosure or function(f) return f end
					local old
					old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
						if getnamecallmethod() == "FireServer" then
							local a = ...
							if type(a) == "table" and a[1] == "Update_Flying_Status" then
								SPTS.flyStatus, SPTS.flyStatusAt = a[2] == true, os.clock()
							end
						end
						return old(self, ...)
					end))
				end)
			end
			-- true / false from the game's own message (nil = no fresh message)
			local function gameSaysFlying()
				if SPTS.flyStatus ~= nil and os.clock() - SPTS.flyStatusAt < 2.5 then return SPTS.flyStatus end
				return nil
			end
			-- ALWAYS WALK (the toggle under Always Fly): before every take-off the hub makes sure you are in the game's WALK state
			-- (slower, lower jump: running fast / jumping high bumps the ceiling in closed places and the flight fails).
			-- Walk / Run is a hotkey the game keeps on the server (Register_Hotkey_Request <key>, "WalkRunToggle"): the hub sets that
			-- key to SPTS.WALK_KEY, then presses it. It looks at your WalkSpeed / JumpPower to know if you're slow (tested by hand:
			-- Walk = WalkSpeed 10 / JumpPower 50, Run = 98 / 129 on this account - Run grows with your stats, Walk doesn't).
			SPTS.walkAlways = true
			SPTS.WALK_KEY = Enum.KeyCode.KeypadOne
			SPTS.SLOW_WALKSPEED, SPTS.SLOW_JUMP = 16, 60   -- at or under both = slow enough
			local walkKeySeen = nil   -- the key the game says Walk / Run is on right now
			task.spawn(function()
				local rs = game:GetService("ReplicatedStorage")
				local rem = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 30)
				if not rem then return end
				connect(rem.OnClientEvent, function(d)
					if type(d) == "table" and d[1] == "Register_Hotkey_Handler" and type(d[2]) == "table" and d[2].WalkRunToggle then
						walkKeySeen = tostring(d[2].WalkRunToggle)
					end
				end)
			end)
			local hubWalk = false   -- true once the HUB switched you from Run to Walk (so only the hub's own switch is undone)
			local function isSlow(hum)
				if hum.WalkSpeed > SPTS.SLOW_WALKSPEED then return false end
				if hum.UseJumpPower then return hum.JumpPower <= SPTS.SLOW_JUMP end
				return true
			end
			-- returns true when you are in Walk (slow) at the end
			local function ensureSlow()
				if not SPTS.walkAlways then return true end
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not (hum and hum.Health > 0) then return false end
				if isSlow(hum) then return true end
				if UserInputService:GetFocusedTextBox() then return false end   -- (a key press would be typed into the box)
				-- PHONE: the W/R tap didn't switch last time (and the Keypad 1 key never does, it only hides the joystick) - not again for 10 min
				if SPTS.onPhone() and os.clock() < (SPTS.phoneWalkOff or 0) then return false end
				local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
				if rem and walkKeySeen ~= SPTS.WALK_KEY.Name then
					pcall(function() rem:FireServer({ "Register_Hotkey_Request", SPTS.WALK_KEY, "WalkRunToggle" }) end)
					local t0 = os.clock()
					while alive and walkKeySeen ~= SPTS.WALK_KEY.Name and os.clock() - t0 < 3 do task.wait(0.1) end
				end
				for i = 1, 3 do   -- (the key TOGGLES: after a press the hub waits to see the change before it presses again)
					-- phone: tap the W/R button (tries 1 and 2); otherwise / after that the key (3rd try on a PC: keypress instead)
					if SPTS.onPhone() then
						if i > 2 then break end   -- (phone: taps only, no keyboard)
						SPTS.tapWalkRun()
					else
						pressKey(SPTS.WALK_KEY, i == 3)
					end
					local t0 = os.clock()
					while alive and os.clock() - t0 < 1.2 do
						if isSlow(hum) then
							hubWalk = true
							SPTS.log("info", "Switched to Walk before flying (slower, so you don't bump the ceiling).")
							return true
						end
						task.wait(0.1)
					end
				end
				if SPTS.onPhone() then SPTS.phoneWalkOff = os.clock() + 600 end
				SPTS.log("info", "Couldn't switch to Walk after 3 presses - flying anyway." .. (SPTS.onPhone() and " (phone: not trying again for 10 minutes)" or ""))
				return false
			end
			-- BACK TO RUN: when Auto Train is turned off, the Walk the hub switched on is switched off again (same key press).
			-- It only presses when the hub made you walk AND you are still slow now (if you already switched back, nothing is pressed).
			local function restoreRun()
				if not (hubWalk and alive) then return end
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not (hum and hum.Health > 0) then return end
				if not isSlow(hum) then hubWalk = false return end   -- (already running)
				if UserInputService:GetFocusedTextBox() then return end
				for i = 1, 3 do
					if SPTS.onPhone() then
						if i > 2 then break end
						SPTS.tapWalkRun()
					else
						pressKey(SPTS.WALK_KEY, i == 3)
					end
					local t0 = os.clock()
					while alive and os.clock() - t0 < 1.2 do
						if not isSlow(hum) then
							hubWalk = false
							SPTS.log("info", "Auto Train is off - back to Run.")
							return
						end
						task.wait(0.1)
					end
				end
				SPTS.log("info", "Couldn't switch back to Run after 3 presses - press the Walk/Run key (Keypad 1) yourself.")
			end
			-- takes off like you do: Meditate away, SPACE (jump), SPACE in the air. Meditate comes back once flying.
			local lastTakeoff = 0
			local failed, flyBlockedUntil = 0, 0   -- take-offs in a row that didn't fly; after 3 the hub waits 5 minutes
			local function takeOff(hum, noBlock)   -- noBlock = used by "fly before moving": no 5-minute block, just try again
				if SPTS.idleLeft() > 0 then return false end   -- (idle = completely still)
				ensureSlow()   -- (Always Walk: slow first, then the jump)
				lastTakeoff = os.clock()
				SPTS.flyHoldUntil = os.clock() + 3   -- (hands stay empty until flying, max 3 s)
				hum:UnequipTools()
				SPTS.chainSent = nil   -- (the chain comes off with the tools: it is asked for again once you are flying)
				task.wait(0.3)
				pressKey(Enum.KeyCode.Space)
				task.wait(SPTS.jumpButtonPos() and 0.42 or 0.3)   -- (on a phone the second tap comes a bit later, like a finger)
				pressKey(Enum.KeyCode.Space)
				-- wait for the game to say "flying" (then Meditate goes back in your hand right away)
				local t0 = os.clock()
				local flew = false
				while alive and os.clock() - t0 < 3 do
					local says = gameSaysFlying()
					if says == true then flew = true break end
					if says == nil and hum.FloorMaterial == Enum.Material.Air and hum.RootPart
						and hum.RootPart.AssemblyLinearVelocity.Y > -25 and os.clock() - t0 > 1.5 then flew = true break end
					task.wait(0.1)
				end
				SPTS.flyHoldUntil = 0
				-- didn't fly 3 times in a row = you can't fly yet: stop trying for 5 minutes (no jumping around for nothing)
				if flew then failed = 0 elseif not noBlock then
					failed = failed + 1
					if failed >= 3 then
						failed, flyBlockedUntil = 0, os.clock() + 300
						SPTS.log("info", "Couldn't take off 3 times - you can't fly yet. Trying again in 5 minutes.")
					end
				end
				return flew
			end
			-- LANDING: when Always Fly is switched off or Auto Train is turned off, the flight the hub started is switched off too.
			-- It does what you do by hand: Meditate away, then ONE press of SPACE (taking off is two) - then waits for the game to say
			-- "not flying" (if it still doesn't land, the Logs say so after 3 tries).
			local hubFlew = false   -- true once the hub wanted you flying (so it only lands a flight the hub started)
			local lastLand, landFails = 0, 0
			connect(player.CharacterAdded, function() hubFlew = false end)
			local function landOff(hum, why, keepTool)   -- keepTool = the BT chain is on: it stays (Space still lands you while sitting)
				lastLand = os.clock()
				SPTS.flyHoldUntil = os.clock() + 3   -- (hands stay empty meanwhile)
				if not keepTool then
					hum:UnequipTools()
					task.wait(0.3)
				end
				pressKey(Enum.KeyCode.Space)   -- (one press of Space lands you)
				local t0, down = os.clock(), false
				while alive and os.clock() - t0 < 2.5 do
					local says = gameSaysFlying()
					if says == false or (says == nil and hum.FloorMaterial ~= Enum.Material.Air) then down = true break end
					task.wait(0.1)
				end
				SPTS.flyHoldUntil = 0
				if down then
					hubFlew, landFails = false, 0
					SPTS.log("info", "Landed (" .. (why or "Always Fly or Auto Train was turned off") .. ").")
				else
					landFails = landFails + 1
					if landFails >= 3 then
						hubFlew, landFails = false, 0
						SPTS.log("info", "Couldn't stop the flight 3 times - land by hand (press Space).")
					end
				end
			end
			-- true when Always Fly wants you in the air right now (same rules as the fly loop below)
			local function alwaysWanted(forMove)   -- forMove = the fly-before-a-move check: a BT chain flies too (the chain comes on after the move)
				if not (SPTS.flyAlways and on) or (SPTS.huntActive and not forMove) or SPTS.grindBusy or not SPTS.flyUnlocked() or SPTS.inVolcano() then return false end
				local m = SPTS.mainTrain
				return not SPTS.MODE_STAT[m]                                       -- (Movement Speed / Jump Power: no)
					and not (SPTS.SUB_FOR[m] and SPTS.subMoves() and not SPTS.belowMin)  -- (the W / S + jump Sub Train: no)
					and SPTS.belowMin ~= "Body Toughness"                          -- (push-ups: no)
			end
			-- STAY FLYING for the BT chain and for Meditate: the chain / Meditate go on while you are already in the air (that works), so
			-- there is no landing after the move, and the flight stays on while that training runs. (Needs Auto Train + Always Fly.)
			function SPTS.stayFlyNow()
				if not alwaysWanted(true) then return false end
				if SPTS.chainActive(SPTS.mainTrain) then return true end
				if SPTS.fistWeight then   -- the dumbbell stays in your hand: no landing, no emptying the hands
					local ch = player.Character
					if ch and ch:FindFirstChild("Fist Training2") then return true end
				end
				return SPTS.holdsMeditate ~= nil and SPTS.holdsMeditate() == true
			end
			-- FLY BEFORE MOVING: before Auto Train moves you to a training spot (also the Death Grind trips back to it), it first gets
			-- you in the air - up to `tries` take-offs. Already flying = nothing to do. All tries failed = the move happens anyway
			-- (the next move tries again, `tries` more times). Needs 10K Jump Force + 10K Psychic Power, or it moves right away.
			-- The fly loop below waits while this runs (flyBusy). Returns true when you are flying.
			local flyBusy = false
			local function ensureFly(tries)
				if flyBusy or not alwaysWanted(true) then return true end
				local jf, pp = sptsStat("JF"), sptsStat("PP")
				if (jf or 0) < 10e3 or (pp or 0) < 10e3 then return false end
				local function flyingOk(hum)
					local says = gameSaysFlying()
					if says ~= nil then return says end
					return hum.FloorMaterial == Enum.Material.Air and hum.RootPart ~= nil and hum.RootPart.AssemblyLinearVelocity.Y > -25
				end
				flyBusy = true
				local okRun, flying = pcall(function()
					hookFlyStatus()
					for i = 1, tries do
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						if not (alive and hum and hum.Health > 0 and alwaysWanted(true)) then return false end
						if flyingOk(hum) then return true end
						FX.Status.set("equip", ("Taking off before moving (try %d/%d)"):format(i, tries))
						if takeOff(hum, true) then return true end
					end
					return false
				end)
				flyBusy = false
				flying = okRun and flying == true
				if flying then
					hubFlew = true
				else
					SPTS.log("info", ("Couldn't take off %d times before moving - moving anyway."):format(tries))
				end
				return flying
			end
			SPTS.ensureFly = ensureFly
			-- PLAYER MODE needs these (see the Player Mode block after the Move Method block)
			SPTS.pm = SPTS.pm or {}
			SPTS.pm.canFly = function()
				if not SPTS.flyUnlocked() then return false end
				return (sptsStat("JF") or 0) >= 10e3 and (sptsStat("PP") or 0) >= 10e3
			end
			SPTS.pm.says = function() return gameSaysFlying() end
			SPTS.pm.markFlew = function(v) hubFlew = v end
			SPTS.pm.takeOff = function(hum) hookFlyStatus() return takeOff(hum, true) end
			SPTS.pm.land = function(hum)
				for _ = 1, 3 do
					if gameSaysFlying() == false then break end
					landOff(hum, "Player Mode arrived")
					if not hubFlew then break end
				end
				hubFlew = false
			end
			-- ALWAYS FLY OFF: the move still starts with ONE jump. Tools come off (Meditate / chain), you jump once (no flying) and the
			-- teleport happens in the air. The caller sets SPTS.flyHoldUntil = 0 after the move so the tools come back.
			-- Already flying (the game says so) = nothing to do. Returns true when you left the ground.
			function SPTS.jumpOnce()
				local ch = player.Character
				local hm = ch and ch:FindFirstChildOfClass("Humanoid")
				if not (hm and hm.Health > 0) then return false end
				hookFlyStatus()
				if gameSaysFlying() == true then return true end
				SPTS.flyHoldUntil = os.clock() + 4   -- (hands stay empty until the move is done)
				pcall(function() hm:UnequipTools() end)
				task.wait(0.3)
				pressKey(Enum.KeyCode.Space)   -- (phone: a tap on the jump button)
				local up = false
				local t0 = os.clock()
				while alive and os.clock() - t0 < 0.6 do
					if hm.FloorMaterial == Enum.Material.Air then up = true break end
					task.wait(0.03)
				end
				if not up then   -- the press didn't lift you: a plain jump
					pcall(function() hm:ChangeState(Enum.HumanoidStateType.Jumping) end)
					t0 = os.clock()
					while alive and os.clock() - t0 < 0.6 do
						if hm.FloorMaterial == Enum.Material.Air then up = true break end
						task.wait(0.03)
					end
				end
				return up
			end
			-- LAND AFTER THE MOVE: called right after Auto Train's move to a spot. Lands you if the hub flew you there
			-- (one Space press, up to 3 tries). Death Grind: while it is resting at the lower spot (SPTS.dgRest) it stays in the air
			-- and only lands after the move to the death spot.
			function SPTS.landNow(keepTool)
				if flyBusy or not hubFlew then return end
				if SPTS.stayFlyNow() then return end   -- (chain / Meditate training: stay in the air)
				local ch = player.Character
				local hm = ch and ch:FindFirstChildOfClass("Humanoid")
				if not (hm and hm.Health > 0) then return end
				hookFlyStatus()
				local says = gameSaysFlying()
				if says == false or (says == nil and hm.FloorMaterial ~= Enum.Material.Air) then hubFlew = false return end
				for _ = 1, 3 do
					if not hubFlew or not alive then break end
					landOff(hm, "after the move", keepTool)
				end
			end
			task.spawn(function()
				local notSince = nil
				while alive do
					task.wait(0.3)
					local ok = pcall(function()
						if flyBusy then return end   -- ("fly before moving" is taking off right now)
						if SPTS.idleLeft() > 0 then return end   -- (Anti Report / Anti Staff idle: no take-off, no landing, nothing)
						local jf, pp = sptsStat("JF"), sptsStat("PP")
						-- Fly needs 10K Jump Force (the game's message) and 10K Psychic Power (the SPTS wiki)
						local psyCase = (SPTS.flyPsy and SPTS.psyBelowAt and os.clock() - SPTS.psyBelowAt < 3) and true or false
						local alwaysCase = (SPTS.flyStay or SPTS.stayFlyNow()) and alwaysWanted()   -- (off: flight is only around the moves, see ensureFly / landNow)
						local unlocked = SPTS.flyUnlocked()
						if not unlocked and not SPTS.flyLockLogged and ((SPTS.flyAlways and on) or psyCase) then
							SPTS.flyLockLogged = true
							SPTS.log("info", ("Flying is locked until Main Quest #%d is finished (you are on #%s) - not flying yet."):format(
								SPTS.FLY_QUEST, tostring(SPTS.mainQuest and SPTS.mainQuest.No or "?")))
						elseif unlocked then
							SPTS.flyLockLogged = nil
						end
						local want = (psyCase or alwaysCase) and unlocked and (jf or 0) >= 10e3
							and (pp or 0) >= 10e3 and os.clock() >= flyBlockedUntil
						if want then hubFlew = true end
						-- Always Fly switched off, or Auto Train turned off: land (only a flight the hub started)
						if not want and hubFlew and not psyCase and (not on or not SPTS.flyAlways) and os.clock() - lastLand > 4 then
							local ch0 = player.Character
							local hm0 = ch0 and ch0:FindFirstChildOfClass("Humanoid")
							if hm0 and hm0.Health > 0 then
								hookFlyStatus()
								local says0 = gameSaysFlying()
								if says0 == false or (says0 == nil and hm0.FloorMaterial ~= Enum.Material.Air) then
									hubFlew = false   -- (already on the ground)
								else
									landOff(hm0)
								end
							end
						end
						-- (what the fly part is doing, shown in the status line: lets us see why it isn't flying)
						if not want then
							SPTS.flyingNow, notSince = false, nil
							SPTS.flyWhy = (not unlocked) and ("flying unlocks after Main Quest #" .. SPTS.FLY_QUEST)
								or (not (psyCase or alwaysCase)) and "flying isn't used for this training"
								or (os.clock() < flyBlockedUntil and ("can't fly yet - tries again in " .. math.ceil((flyBlockedUntil - os.clock()) / 60) .. " min"))
								or ((jf or 0) < 10e3 and ("Jump Force " .. (jf and SPTS.fmt(jf) or "unknown") .. " - flying needs 10K"))
								or ("Psychic Power " .. (pp and SPTS.fmt(pp) or "unknown") .. " - flying needs 10K")
							return
						end
						hookFlyStatus()
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						local hrp = char and char:FindFirstChild("HumanoidRootPart")
						if not (hum and hrp and hum.Health > 0) then notSince = nil return end
						local says = gameSaysFlying()
						local flying
						if says ~= nil then
							flying = says   -- the game's own word
						else
							-- no message read: look at the character (up in the air and not falling fast = flying)
							flying = hum.FloorMaterial == Enum.Material.Air and hrp.AssemblyLinearVelocity.Y > -25
						end
						if flying then
							SPTS.flyingNow, notSince, SPTS.flyWhy = true, nil, nil
							return
						end
						SPTS.flyingNow = false
						notSince = notSince or os.clock()
						SPTS.flyWhy = (says == false) and "the game says not flying" or "on the ground"
						-- not flying for 1.5 s, and the last take-off was 5+ s ago: take off (no spam)
						if os.clock() - notSince > 1.5 and os.clock() - lastTakeoff > 5 then
							SPTS.flyWhy = "taking off"
							takeOff(hum)
							notSince = nil
							task.spawn(function()   -- (the jump can fly you out of the area: check a few times while it settles)
								for _, d in ipairs({ 0.7, 0.9, 1.2 }) do
									task.wait(d)
									if SPTS.fixAfterJump then pcall(SPTS.fixAfterJump) end
								end
							end)
						end
					end)
					if not ok then task.wait(1) end
				end
			end)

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
				["Fist Weight"] = Enum.KeyCode.One,
				["Body Toughness"] = Enum.KeyCode.Three }   -- (Psychic main + Body Toughness sub: meditating in the BT area)   -- (Fist Weight with no dumbbell yet = the normal Fist)
			local function keyFor(mode)
				if SPTS.belowMin == mode then
					if mode == "Body Toughness" then return Enum.KeyCode.Two, false end   -- push-ups until 100 BT
					return TOOL_KEY[mode], mode == "Psychic"
				end
				if SPTS.SUB_FOR[mode] and mode ~= "Psychic" and not (SPTS.fistWeight and SPTS.subTrain == "Body Toughness") then   -- (Psychic's Sub Train is only the dumbbell, see DUMBBELL; Fist Weight + BT: the dumbbell too)
					local k = SUB_KEY[SPTS.subTrain]
					if k then return k, (SPTS.subTrain == "Psychic" or SPTS.subTrain == "Body Toughness") end
				end
				return TOOL_KEY[mode], mode == "Psychic"
			end

			function SPTS.holdsMeditate() local k = keyFor(SPTS.mainTrain) return k == Enum.KeyCode.Three end
			-- DUMBBELL ([Special] only): the dumbbell ("Fist Training2") is the only tool in your hand, then "FistWeight_Request" n
			-- starts Weight n. (Fist Weight main / Body Toughness + Fist Weight Sub Train.) Two tools at once is gone: the chain and
			-- Meditate are always held on their own. The request waits for the game's answer and is sent again when it doesn't
			-- come (ping can lose one), and when no gain tick came for a while. With no dumbbell yet (under 250T FS) it is the normal training.
			local DUMB = "Fist Training2"
			local NO_TICK_FS = 3   -- seconds without a Fist gain tick -> the request is sent again
			local dualWant, wasDual = nil, false   -- (what the hands should hold now: { weight = n }, or nil = the normal tool code)
			local dz = { sentAt = 0, okAt = 0, tickAt = 0, sent = nil, logSig = nil }   -- sent = the weight asked for last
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
					if SPTS.bodyChains and SPTS.chainActive(mode) then return nil end   -- (the chain is held on its own, see holdTool)
					return { weight = n }
				end
				return nil
			end
			-- FIST WEIGHT RUNNING: Main Train = Fist Weight and a dumbbell is ready. Then Auto Train waits for nothing (not for Auto Kill,
			-- not for the respawn wait) - only the anti parts (Anti Report idle / Anti Staff) can hold it.
			function SPTS.fwActive() return SPTS.fistWeight == true and SPTS.mainTrain == "Fist" and bestDumbbell() > 0 end
			task.spawn(function()
				local rs = game:GetService("ReplicatedStorage")
				local rem = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 30)
				if not rem then return end
				connect(rem.OnClientEvent, function(d)
					if type(d) ~= "table" then return end
					local a = d[1]
					if a == "OnEquipFSWeight" then dz.okAt = os.clock()
					elseif a == "FS_Gained_Handler" then dz.tickAt = os.clock() end
				end)
			end)
			local function dzRequest(w)
				local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
				if not rem then return end
				dz.sentAt = os.clock()
				dz.sent = w.weight
				pcall(function() rem:FireServer({ "FistWeight_Request", w.weight }) end)
			end
			local function startDumbbell(my)
				task.spawn(function()
					while on and alive and my == runId do
						local w = dualWant
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						if w and SPTS.idleLeft() <= 0 and (not SPTS.huntActive or SPTS.fistWeight) and hum and hum.Health > 0 and os.clock() >= (SPTS.chainReadyAt or 0)
							and os.clock() >= (SPTS.flyHoldUntil or 0) then
							-- anything else in your hand goes back (the Fist tool, push-ups, the chain, Meditate ...)
							for _, t in ipairs(char:GetChildren()) do
								if t:IsA("Tool") and t.Name ~= DUMB then t.Parent = player.Backpack end
							end
							local bp = player:FindFirstChild("Backpack")
							if not char:FindFirstChild(DUMB) then
								local t = bp and bp:FindFirstChild(DUMB)
								if t then
									t.Parent = char
									task.wait(0.3)
									dzRequest(w)
									dz.tickAt = os.clock()
								end
							elseif dz.sent ~= w.weight then
								-- a new weight (your stat grew) or just switched here: send it
								dzRequest(w)
								dz.tickAt = os.clock()
							else
								-- no answer within 0.6 s -> again
								if dz.sentAt > 0 and dz.okAt < dz.sentAt and os.clock() - dz.sentAt > 0.6 then dzRequest(w) end
								-- no gain tick for too long -> again
								if os.clock() - dz.tickAt > NO_TICK_FS and os.clock() - dz.sentAt > NO_TICK_FS then dzRequest(w) end
							end
						elseif not w then
							dz.sent = nil   -- (coming back later sends it again)
						end
						-- one log line when what is held changes
						local logSig = w and tostring(w.weight) or nil
						if logSig ~= dz.logSig then
							dz.logSig = logSig
							if w then SPTS.log("weight", "Holding Dumbbell Weight " .. SPTS.ROMAN[w.weight]) end
						end
						task.wait(0.5)
					end
				end)
			end
			connect(player.CharacterAdded, function() dz.sent = nil end)   -- (after a respawn it is sent again)

			-- BT CHAIN: the chain is the tool on slot 5 (equipping it puts you in a sitting state like Psychic, unequipping it
			-- cancels the chain). With a chain picked there is NO Sub Train: only the chain is held.
			local CHAIN_KEY = Enum.KeyCode.Five
			-- the chain only starts when it is IN YOUR HAND first: press 5, then ask for chain n
			local function chainOnNow(n)
				if SPTS.idleLeft() > 0 then return end
				equipKey(CHAIN_KEY)
				task.wait(0.5)
				local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
				if rem then pcall(function() rem:FireServer({ "BTWeight_Request", n }) end) end
			end
			SPTS.chainOnNow = chainOnNow   -- (used by the move: chain on right after it, see keepAtSpot)
			local function holdTool(mode)
				if SPTS.idleLeft() > 0 then return end   -- (idle = no tool changes)
				-- (taking off to fly: hands stay empty for a moment, see FLY WHILE MEDITATING)
				if os.clock() < (SPTS.flyHoldUntil or 0) then return end
				if os.clock() < (SPTS.chainMoveUntil or 0) then return end   -- (a move with the BT chain is running: see keepAtSpot)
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
			local touchHeld, touchBound = { W = false, S = false }, false
			local function touchMoveStep()
				local c = player.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				if not h then return end
				local z = (touchHeld.W and -1 or 0) + (touchHeld.S and 1 or 0)
				if z ~= 0 then h:Move(Vector3.new(0, 0, z), true) end   -- (camera-relative, applied after the game's own controls every frame)
			end
			local function keyState(kc, down)
				if SPTS.onPhone() then   -- (phone: no keyboard presses, they hide the jump button)
					local n = kc.Name
					if n == "W" or n == "S" then
						touchHeld[n] = down
						if down and not touchBound then
							touchBound = true
							pcall(function() game:GetService("RunService"):BindToRenderStep("WORSTTouchMove", Enum.RenderPriority.Input.Value + 1, touchMoveStep) end)
						end
						if not (touchHeld.W or touchHeld.S) and touchBound then
							touchBound = false
							pcall(function() game:GetService("RunService"):UnbindFromRenderStep("WORSTTouchMove") end)
						end
						return
					elseif n == "Space" then
						if down then pressKey(Enum.KeyCode.Space) end
						return
					end
				end
				local ok = pcall(function() game:GetService("VirtualInputManager"):SendKeyEvent(down, kc, false, game) end)
				if not ok then
					local f = down and keypress or keyrelease
					if typeof(f) == "function" then pcall(f, MOVE_VK[kc.Name]) end
				end
			end
			local function wiggleWanted()
				return SPTS.SUB_FOR[SPTS.mainTrain] and SPTS.subMoves() and not SPTS.belowMin and not SPTS.huntActive and not SPTS.tpHeld()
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

			-- IN A JUMP AREA? Goes by where you REALLY are, not only by the spot's name: with the dumbbell (Fist Weight) the spot is
			-- "where you are", so the name never matched and it never jumped, even standing in the 1M BT area.
			-- The NEAREST training spot decides (the 1B / 100B / 10T BT rooms are only 18-42 studs apart: only 1B jumps), within its
			-- leash (and the random-spot radius).
			local function jumpAreaHere(hrp)
				local cs = SPTS.currentSpot
				if cs and JUMP_OK[cs.name] then return true end
				if not hrp then return false end
				local best, bestD
				for _, list in pairs(SPTS.SPOTS) do
					for _, sp in ipairs(list) do
						local d = (hrp.Position - sp.cf.Position).Magnitude
						if not bestD or d < bestD then best, bestD = sp, d end
					end
				end
				if not (best and JUMP_OK[best.name]) then return false end
				return bestD <= math.max(leashOf[best.cf] or SPOT_RADIUS, (SPTS.AROUND_RADIUS or 0) + 2)
			end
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
							local farAway = false
							if hrp and spotCF then
								local off = hrp.Position - spotCF.Position
								local flat = Vector3.new(off.X, 0, off.Z)
								-- NOT AT THE SPOT (just respawned, or a move that hasn't happened yet): no W / S taps at all. With the spot far away the
								-- steering below taps ONE key all the time ("the button is pressed") and walks you off.
								if flat.Magnitude > 25 then farAway = true end
								if flat.Magnitude > LEASH and not SPTS.tpBlocked() then   -- drifted too far: back on the spot
									hrp.AssemblyLinearVelocity = Vector3.zero
									SPTS.moveTo("Auto Train W/S leash", hrp, spotCF, false)
									flat = Vector3.zero
								end
								local cam = workspace.CurrentCamera
								local look = cam and Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
								if look and look.Magnitude > 0.01 then along = flat:Dot(look.Unit) end
							end
							local function tap(kc) keyState(kc, true); task.wait(WIGGLE_HOLD); keyState(kc, false) end
							if SPTS.noTpLeft() > 0 then
								tap(Enum.KeyCode.W); tap(Enum.KeyCode.S)   -- (Anti Staff: keeps doing the movement where you are, no steering back)
							elseif farAway then
								task.wait(0.3)
							elseif along > STEER then
								tap(Enum.KeyCode.S)          -- too far forward: step back only
							elseif along < -STEER then
								tap(Enum.KeyCode.W)          -- too far back: step forward only
							else
								tap(Enum.KeyCode.W); tap(Enum.KeyCode.S)
							end
							if os.clock() - lastJump >= JUMP_EVERY and jumpAreaHere(char:FindFirstChild("HumanoidRootPart")) then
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
					SPTS.trainOn = on   -- (Show Aura in Anti Report looks at this)
					lastSent = nil   -- turning it on always equips once
					lastMode = nil   -- ...and teleports once
					lastKey = nil    -- ...and checks the tool
					atIdx, healing, belowAnchor, SPTS.belowMin = nil, false, nil, nil
					runId = runId + 1
					dualWant, wasDual = nil, false
					if not on then FX.Status.set("equip", nil) SPTS.currentSpot, SPTS.belowMin = nil, nil task.spawn(restoreRun) return end
					local my = runId   -- (off + on quickly never leaves two loops running)
					startWiggle(my)
					startDumbbell(my)
					task.spawn(function()
						while on and alive and my == runId do
							if SPTS.huntActive and not (SPTS.fwActive and SPTS.fwActive()) then   -- Auto Kill Bully is running: Auto Train waits (and goes back to its spot after). Fist Weight does not wait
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
							while os.clock() - t0 < 2 and not SPTS.wakeEquip and (SPTS.huntActive ~= true or (SPTS.fwActive and SPTS.fwActive())) and on and alive do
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
	local stickSince = 0          -- when that quest was picked (the pick is not changed for a while, see STICK_FOR)
	local STICK_FOR = 1200        -- seconds: Auto Quest stays with the quest it picked at least this long (no BT <-> Psychic flipping)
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
				if not q.reward then   -- (other layouts: the first "AmountTxt" anywhere inside the row)
					local am = row:FindFirstChild("AmountTxt", true)
					q.reward = (am and (am:IsA("TextLabel") or am:IsA("TextButton"))) and am.Text or nil
				end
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
		SPTS.questSettingSub = true
		pcall(subEntry.callback, opt)
		SPTS.questSettingSub = false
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
		-- [Special]: Body quest -> Body Chains (if a chain is possible) or the dumbbell (250T FS) in the BT area, Psychic quest -> Psychic.
		-- One tool at a time. Without them: the normal plan below.
		if pick.mode == "Psychic" or pick.mode == "Body Toughness" then   -- (Normal and Special plan the same)
			local hasDumbbell = (sptsStat("FS") or 0) >= SPTS.FIST_WEIGHTS[1]
			if pick.mode == "Psychic" then
				-- under 1M PP: meditate in the BT area when a Body Toughness quest is open too, or when you picked that yourself
				if SPTS.psyUnder1M() then
					local btOpen = false
					for _, q in ipairs(list) do if not q.done and q.mode == "Body Toughness" and q.cur then btOpen = true end end
					if btOpen or (SPTS.mainShown == "Psychic" and SPTS.subTrain == "Body Toughness") then return "Psychic", "Body Toughness" end
				end
				return "Psychic", "None"
			end
			if SPTS.bestChain() > 0 then
				return "Body Chains", "None"
			end
			if hasDumbbell then
				return "Body Toughness", "Fist Weight"
			end
		end
		local U = {}
		for _, q in ipairs(list) do
			if not q.done and q.mode and q.cur then U[q.mode] = true end
		end
		-- Body Toughness + Psychic quests both open: the BT area with Psychic as Sub Train (meditating there trains both at once)
		-- (needs the Meditate tool)
		local both = (pick.mode == "Psychic" and U["Body Toughness"]) or (pick.mode == "Body Toughness" and U.Psychic)
		if both and SPTS.hasTool and SPTS.hasTool("Meditate") then return "Body Toughness", "Psychic" end
		if pick.mode == "Psychic" then return "Psychic", nil end
		-- Speed / Jump quests: their own spot near the gym (treadmill / trampoline) ONLY when Speed / Jump is all that's left.
		-- With a Fist or Body Toughness quest open too: that spot instead, and Speed / Jump are trained there with the leg weight.
		if (pick.mode == "Movement Speed" or pick.mode == "Jump Power") and not (U.Fist or U["Body Toughness"]) then return pick.mode, nil end
		local move = pick.mode == "Movement Speed" or pick.mode == "Jump Power"
		local main
		if pick.mode == "Body Toughness" or (move and U["Body Toughness"]) then
			main = "Body Toughness"   -- BT area: BT + Fist + Speed + Jump at once
		else
			main = "Fist"             -- Fist quest (the Fist crystal is better for it), or speed / jump without a BT quest
		end
		-- [Special] a Fist quest with the dumbbell: Main Train Fist Weight (the dumbbell works anywhere - no teleport to the Fist spot)
		if main == "Fist" and SPTS.canUse("Fist Weight") == true then main = "Fist Weight" end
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
			-- Auto Quest started it, so it is SAVED as off (the saved configuration must not keep Auto Train on after the quest is off)
			if autoEntry._id then Config.override[autoEntry._id] = false end
		elseif not v and startedAT then
			if autoEntry._get() then autoEntry._setUI(false) end
			startedAT = false
			if autoEntry._id then Config.override[autoEntry._id] = nil end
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
		-- keep the current quest: for STICK_FOR seconds whatever the estimates say (they move with what you train and made it flip back and
		-- forth), and after that only when the other one is less than half the time
		if current and pick and pri(current) == pri(pick) and (os.clock() - stickSince < STICK_FOR or effort(pick) > effort(current) * 0.5) then pick = current end
		if (pick and pick.key or nil) ~= stickKey then stickSince = os.clock() end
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
			-- YOUR SUB TRAIN WINS: if you changed the Sub Train yourself, Auto Quest leaves it alone while its Main Train
			-- stays the same. When the quest needs another Main Train, your pick is forgotten and the quest picks again.
			local lock = SPTS.subManual
			if lock then
				if lock.main == SPTS.mainShown then sub = lock.sub else SPTS.subManual = nil end
			end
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

	-- QUEST ESTIMATE rows (the numbers come from the Stats part below: SPTS.questEstimateText, refreshed every second)
	local questTimeRow = { type = "info", name = "Quest Time", icon = "⏳", noSave = true, desc = "Calculating..." }
	local questPartsRow = { type = "info", name = "Quest Parts", icon = "📋", noSave = true, desc = "" }
	SPTS.questRows = { time = questTimeRow, parts = questPartsRow }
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
		questTimeRow,
		questPartsRow,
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
				SPTS.moveTo("Teleport page", hrp, cf, true)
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
	SPTS.getTokens = tokens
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
		for _, r in ipairs(prioRows) do
			local t = "Paused - Smart Upgrades is on."
			if r._desc and r._desc.Text ~= t then r._desc.Text = t end
		end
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
		if st.areas and SPTS.estimateTick then return (SPTS.estimateTick(key, cur, goal)) end   -- (areas + dumbbell + chain: see walkTime)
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

	-- TICKS = seconds between two gains ("normal"): Fist 0.72, Psychic 1.52, Body Toughness 0.72 for push-ups but 1.25 in an area.
	-- Movement Speed / Jump Force are left out of every time estimate (they have no areas and no tick here).
	SPTS.TICK = { FS = 0.72, BTPUSH = 0.72, BT = 1.25, PP = 1.52 }
	local EST_BYKEY = {}
	for _, st in ipairs(EST_STATS) do EST_BYKEY[st.key] = st end
	-- GAIN OF ONE TICK, with the dumbbell and the chain: read from the game's own data (ClientDataStorage_Module).
	--   Fist: from the first dumbbell weight your FS can lift (250T for Weight I) a lift gives the weight's Give, not the area's.
	--   Body Toughness: from the first chain (25T) the area's gain is multiplied by the chain's GiveMulti, and every area has the chain's own numbers.
	-- seg(key, value, dumb, chain) -> give, nextAt.   dumb = true: use the dumbbell when your FS can lift one.
	--   chain = 0: no chain, n: that chain, -1: the best chain your BT is enough for (and it moves up to the next chain on the way)
	SPTS.est = {}
	local EG = SPTS.est
	function EG.data()
		if not EG.store then pcall(function() EG.store = require(game:GetService("ReplicatedStorage"):FindFirstChild("ClientDataStorage_Module", true)) end) end
		return type(EG.store) == "table" and EG.store or {}
	end
	local function gi(t, i) return t and (t[i] or t[tostring(i)]) end
	function EG.dumbbell(v)
		local W = EG.data().FS_Weight
		if type(W) ~= "table" then return nil end
		local best, nextReq
		for i = 1, 200 do   -- (every weight the game has - it used to stop at 12, so later weights were never counted)
			local w = gi(W, i)
			if w == nil then break end
			local req = type(w) == "table" and type(w.Req) == "table" and tonumber(w.Req.FistStrength)
			local g = type(w) == "table" and tonumber(w.Give)
			if req and g then
				if v >= req then best = g elseif not nextReq or req < nextReq then nextReq = req end
			end
		end
		if not best then return nil end
		return best, nextReq
	end
	function EG.chainOf(v)   -- the best chain your BT is enough for (0 = none)
		local k, best = SPTS.deathGrind and 1 or SPTS.SAFE_X, 0
		for n, t in ipairs(SPTS.CHAIN_REAL or {}) do
			local first = t["100 BT area"]
			if first and v >= math.max(first * k, SPTS.CHAIN_MIN) then best = n end
		end
		return best
	end
	function EG.chainSeg(st, v, n, auto)
		local k = SPTS.deathGrind and 1 or SPTS.SAFE_X
		local ct = SPTS.CHAIN_REAL and SPTS.CHAIN_REAL[n]
		local w = gi(EG.data().BT_Weight, n)
		local gm = type(w) == "table" and tonumber(w.GiveMulti)
		if not (ct and gm) then return nil end
		local idx, nextAt
		for i, a in ipairs(st.areas) do
			if a.spot and ct[a.spot] then
				if not idx or v >= ct[a.spot] * k then idx = i end
			end
		end
		if not idx then return nil end
		for i = idx + 1, #st.areas do
			local a = st.areas[i]
			if a.spot and ct[a.spot] and ct[a.spot] * k > v then nextAt = ct[a.spot] * k break end
		end
		if auto then
			local c2 = SPTS.CHAIN_REAL[n + 1]
			local f = c2 and c2["100 BT area"] and math.max(c2["100 BT area"] * k, SPTS.CHAIN_MIN)
			if f and f > v and (not nextAt or f < nextAt) then nextAt = f end
		end
		-- WITH A CHAIN every area is x2 the one before: 100 BT area = GiveMulti, 10K = x2, Igloo = x4, 1M = x8 ... 10T = x128
		-- (NOT the normal area values 5, 10, 20, 50, 100, 2000, 40K, 800K - those jump x20 at the top, chains don't: the
		-- chain's own BT numbers also rise a steady x2.65 per area). Checked in-game: Chain III in the 10K area at x32,768
		-- gives exactly 32,768 x 100B x 2 = 6.5536Qa a tick; Chain I in the 100 BT area: 40.96K -> 12.29B (= GiveMulti 1.5M x 8,192).
		local step = 0
		for i = 1, idx do if st.areas[i].spot then step = step + 1 end end   -- (100 BT area = step 1)
		return gm * 2 ^ math.max(step - 1, 0), nextAt
	end
	-- YOUR GEAR BONUS (hardcoded from what the game itself sends and keeps):
	--   every gain message is { "FS_Gained_Handler", newTotal, base, bonus }: base = give x your multiplier, bonus = the gear part on top.
	--   bonus / base is your exact bonus (e.g. 1.766T / 573.4B = 3.08 = +308%). It is the sum of what your EQUIPPED items give that stat
	--   (ClientPlrData.Equipment -> ItemConfig Stat, e.g. Thunder God +300) plus ClientPlrData.PassiveBonus (the collection / set bonus, e.g. +8).
	--   So: gain per tick = give x multiplier x (1 + bonus%).
	SPTS.gainSeen = SPTS.gainSeen or {}
	do
		local rs = game:GetService("ReplicatedStorage")
		task.spawn(function()
			local rem = rs:FindFirstChild("RemoteEvent") or rs:WaitForChild("RemoteEvent", 30)
			if not rem then return end
			connect(rem.OnClientEvent, function(d)
				if type(d) ~= "table" or type(d[1]) ~= "string" then return end
				if d[1] == "OnEquipBTWeight" then   -- the chain you put on (its weight: Chain I = 25T, 0 = none)
					local w = tonumber(d[2]) or 0
					local best, bestD = 0, nil
					if w > 0 then
						for n, t in ipairs(SPTS.CHAIN_REAL or {}) do
							local f = t["100 BT area"]
							local dd = f and math.abs(math.log(w) - math.log(f))
							if dd and (not bestD or dd < bestD) then best, bestD = n, dd end
						end
					end
					SPTS.wornChain = best
					return
				end
				local k = d[1]:match("^(%a%a)_Gained_Handler$")
				local base, bonus = tonumber(d[3]), tonumber(d[4])
				if k and base and bonus and base > 0 then
					local now, prev = os.clock(), SPTS.gainSeen[k]
					local dt = prev and now - prev.at
					if not (dt and dt > 0.2 and dt < 5) then dt = prev and prev.dt end   -- (a pause in training is not a tick)
					SPTS.gainSeen[k] = { ratio = bonus / base, base = base, gain = base + bonus, at = now, dt = dt }
				end
			end)
		end)
	end
	local GEAR_STAT = { FS = "FistStrength", BT = "BodyToughness", PP = "PsychicPower" }
	-- the gear bonus from your equipped items + PassiveBonus (nil = can't read it)
	function EG.gearFromItems(key)
		local stat = GEAR_STAT[key]
		if not stat then return nil end
		local d
		pcall(function() local g = getrenv and getrenv()._G d = g and g.ClientPlrData end)
		if not d then pcall(function() d = _G.ClientPlrData end) end
		if type(d) ~= "table" or type(d.Equipment) ~= "table" then return nil end
		if not EG.items then pcall(function() local cfg = require(game:GetService("ReplicatedStorage"):FindFirstChild("ItemConfig", true)) EG.items = cfg.Items or cfg end) end
		if type(EG.items) ~= "table" then return nil end
		local pct = 0
		for _, id in pairs(d.Equipment) do
			local it = EG.items[id]
			if type(it) == "table" and type(it.Stat) == "table" then pct = pct + (tonumber(it.Stat[stat]) or 0) end
		end
		if type(d.PassiveBonus) == "table" then pct = pct + (tonumber(d.PassiveBonus[stat]) or 0) end
		return pct
	end
	-- factor (1 + bonus), the bonus in %, and where it came from; nil = unknown
	function EG.gear(key)
		local seen = SPTS.gainSeen[key]
		if seen then return 1 + seen.ratio, seen.ratio * 100, "from the game" end
		local pct = EG.gearFromItems(key)
		if pct then return 1 + pct / 100, pct, "from your gear" end
		for _, k2 in ipairs({ "FS", "BT", "PP" }) do   -- (the bonus is the same for the three stats)
			local o = SPTS.gainSeen[k2]
			if o then return 1 + o.ratio, o.ratio * 100, "from the game" end
		end
		-- not training anything right now: the bonus saved with the last real-gain match (this stat first)
		for _, k2 in ipairs({ key, "FS", "BT", "PP" }) do
			local sv = SPTS.calib and SPTS.calib[k2]
			local gf = sv and sv.v == 4 and tonumber(sv.gf)   -- (4 = CALIB_V below)
			if gf and gf >= 1 then return gf, (gf - 1) * 100, "saved from the game" end
		end
		return nil
	end
	-- which chain you REALLY train with: the one whose gain matches what the game gives you right now (needs a BT gain in the
	-- last 30 s), else the one the game said you put on, else the hub's own setting (Body Chains = the best one, else none)
	local CALIB_V = 4   -- (saved real-gain matches made by an older formula are not used)
	-- your EXACT Body Toughness setup right now, from your gains: every chain (and no chain) in every area is a candidate and
	-- the one whose gain is closest to the game's base wins (they are all at least x1.95 apart, so it can't mix them up).
	-- Returns chain (0 = none), the area's step (1 = 100 BT area), the model gain for 1 multiplier - or nil (not training BT)
	function EG.btActual()
		local seen = SPTS.gainSeen.BT
		local st = EST_BYKEY.BT
		if not (seen and st and os.clock() - seen.at < 30 and seen.base > 0) then return nil end
		local want = seen.base / multOf("BT")
		local bestN, bestS, bestG, bestD
		local function try(n, sIdx, g)
			if g and g > 0 then
				local dd = math.abs(math.log(g) - math.log(want))
				if not bestD or dd < bestD then bestN, bestS, bestG, bestD = n, sIdx, g, dd end
			end
		end
		local step = 0
		for _, a in ipairs(st.areas) do
			if a.spot then step = step + 1 end
			try(0, step, a.give)   -- (no chain: the normal area values; step 0 = push-ups)
		end
		for n = 1, #(SPTS.CHAIN_REAL or {}) do
			local w = gi(EG.data().BT_Weight, n)
			local gm = type(w) == "table" and tonumber(w.GiveMulti)
			if gm then for sIdx = 1, step do try(n, sIdx, gm * 2 ^ (sIdx - 1)) end end
		end
		if bestD and bestD < math.log(1.4) then return bestN, bestS, bestG end
		return nil
	end
	function EG.btChain()
		local n = EG.btActual()
		if n then return n, "from your gains" end
		if SPTS.wornChain then return SPTS.wornChain, "the chain you equipped" end
		local sv = SPTS.calib.BT
		if sv and sv.v == CALIB_V and tonumber(sv.chain) then return tonumber(sv.chain), "saved from your gains" end
		return SPTS.bodyChains and -1 or 0, "the hub's Main Train"
	end
	-- SAVED MATCH: the last real-gain match of every stat (with its dumbbell / chain), kept in calc_calib.json, so the estimates
	-- stay matched while you train something else and after a rejoin. Train a stat a few seconds once and it is remembered.
	local CALIB_FILE = "calc_calib.json"
	SPTS.calib = SPTS.calib or {}
	pcall(function()
		local raw = Store.read(CALIB_FILE)
		local d = raw and game:GetService("HttpService"):JSONDecode(raw)
		if type(d) == "table" then SPTS.calib = d end
	end)
	local calibSavedAt = 0
	local function saveCalib(key, rec)
		SPTS.calib[key] = rec
		if os.clock() - calibSavedAt > 30 then   -- (the file at most every 30 s)
			calibSavedAt = os.clock()
			pcall(function() Store.write(CALIB_FILE, game:GetService("HttpService"):JSONEncode(SPTS.calib)) end)
		end
	end
	-- is the dumbbell REALLY in use? From your Fist gains (the closer match wins), else Main Train "Fist Weight"
	-- your EXACT Fist setup right now, from your gains: every dumbbell weight and every Fist area is a candidate, the closest
	-- to the game's base wins. Returns true = a dumbbell, the weight number (or the area), the model gain - or nil
	function EG.fsActual()
		local seen = SPTS.gainSeen.FS
		local st = EST_BYKEY.FS
		if not (seen and st and os.clock() - seen.at < 30 and seen.base > 0) then return nil end
		local want = seen.base / multOf("FS")
		local bestDumb, bestI, bestG, bestD
		local function try(isDumb, i, g)
			if g and g > 0 then
				local dd = math.abs(math.log(g) - math.log(want))
				if not bestD or dd < bestD then bestDumb, bestI, bestG, bestD = isDumb, i, g, dd end
			end
		end
		for i, a in ipairs(st.areas) do try(false, i, a.give) end
		local W = EG.data().FS_Weight
		if type(W) == "table" then
			for i = 1, 200 do
				local w = gi(W, i)
				if w == nil then break end
				try(true, i, type(w) == "table" and tonumber(w.Give))
			end
		end
		if bestD and bestD < math.log(1.4) then return bestDumb, bestI, bestG end
		return nil
	end
	function EG.fsDumb()
		local d = EG.fsActual()
		if d ~= nil then return d, "from your gains" end
		local sv = SPTS.calib.FS
		if sv and sv.v == CALIB_V and sv.dumb ~= nil then return sv.dumb == true, "saved from your gains" end
		return SPTS.fistWeight == true, "the hub's Main Train"
	end
	-- LIVE CORRECTION: what the game REALLY gives you (base + gear bonus per tick, ticks measured) divided by what the model
	-- (area x multiplier x chain x gear / tick) says for your real stat right now. Every estimate is multiplied by it, so the
	-- area you really stand in, your real chain and every bonus are all counted. Needs a gain of that stat in the last 30 s.
	-- returns: correction, the record it came from ({ gain, dt, at = os.time() }), true when it is the saved one
	-- your EXACT Psychic area right now, from your gains: every area (and flying x10 under 1M) is a candidate, the closest
	-- to the game's base wins (the areas are x10 - x100 apart, so it can't mix them up). Returns the model gain, or nil
	function EG.ppActual()
		local seen = SPTS.gainSeen.PP
		local st = EST_BYKEY.PP
		if not (seen and st and os.clock() - seen.at < 30 and seen.base > 0) then return nil end
		local want = seen.base / multOf("PP")
		local bestG, bestD
		for i, a in ipairs(st.areas) do
			for _, g in ipairs(i == 1 and { a.give, a.give * 10 } or { a.give }) do   -- (the first area: also flying x10)
				local dd = math.abs(math.log(g) - math.log(want))
				if not bestD or dd < bestD then bestG, bestD = g, dd end
			end
		end
		if bestD and bestD < math.log(1.4) then return bestG end
		return nil
	end
	function EG.liveCorr(key)
		local seen, real = SPTS.gainSeen[key], sptsStat(key)
		local sv = SPTS.calib[key]
		local saved = sv and sv.v == CALIB_V and tonumber(sv.c) and sv.c > 0 and sv or nil
		if not (seen and real and seen.dt and seen.gain and os.clock() - seen.at < 30) then
			return saved and saved.c, saved, saved ~= nil   -- not training it now: the saved match (nil = never measured)
		end
		local chain = (key == "BT" and EG.btChain()) or 0
		local dumb = key == "FS" and EG.fsDumb() or false
		local g
		if key == "BT" then local _, _, g2 = EG.btActual() g = g2 end      -- (the area / chain you REALLY train in)
		if key == "FS" then local _, _, g2 = EG.fsActual() g = g2 end      -- (the weight / area you REALLY use)
		if key == "PP" then g = EG.ppActual() end                          -- (the Psychic area you REALLY meditate in)
		g = g or EG.seg(key, real, dumb, chain)
		local tk = SPTS.tickOf(key, real)
		local gf = EG.gear(key) or 1
		if not (g and g > 0 and tk) then return saved and saved.c, saved, saved ~= nil end
		local model = multOf(key) * g * gf / tk
		local c = (seen.gain / seen.dt) / model
		if not (c > 0 and c < math.huge) then return saved and saved.c, saved, saved ~= nil end   -- (only a broken number is refused)
		local rec = { v = CALIB_V, c = c, gf = gf, gain = seen.gain, dt = seen.dt, at = os.time(), dumb = key == "FS" and dumb or nil,
			chain = key == "BT" and chain or nil }
		saveCalib(key, rec)
		return c, rec, false
	end
	-- keep the saved match fresh while you train (every 10 s, whatever page is open)
	task.spawn(function()
		while alive do
			task.wait(10)
			for _, k in ipairs({ "FS", "BT", "PP" }) do pcall(EG.liveCorr, k) end
		end
	end)
	-- the FASTEST chain at this BT (auto): every chain you can wear is compared (a new chain starts again in its first area,
	-- so it is only worth it once it beats the old chain in its best area). Returns chain, its gain, where something changes next
	-- (any chain's next area, or the next chain becoming wearable) - then it is compared again.
	function EG.bestChainAt(v)
		local st = EST_BYKEY.BT
		local top = EG.chainOf(v)
		if top == 0 then return 0 end
		local bestN, bestG, nx
		for n = 1, top do
			local g, na = EG.chainSeg(st, v, n, false)
			if g and (not bestG or g > bestG) then bestN, bestG = n, g end
			if na and na > v and (not nx or na < nx) then nx = na end
		end
		local k = SPTS.deathGrind and 1 or SPTS.SAFE_X
		local c2 = SPTS.CHAIN_REAL and SPTS.CHAIN_REAL[top + 1]
		local f = c2 and c2["100 BT area"] and math.max(c2["100 BT area"] * k, SPTS.CHAIN_MIN)
		if f and f > v and (not nx or f < nx) then nx = f end
		return bestN or 0, bestG, nx
	end
	function EG.seg(key, v, dumb, chain)
		local st = EST_BYKEY[key]
		if key == "FS" and dumb then
			local g, nx = EG.dumbbell(v)
			if g then return g, nx end
		end
		if key == "BT" and chain and chain > 0 then
			local g, nx = EG.chainSeg(st, v, chain, false)
			if g then return g, nx end
		end
		if key == "BT" and chain and chain < 0 then
			local n, g, nx = EG.bestChainAt(v)
			if n > 0 and g then return g, nx end
		end
		local idx = areaIndex(st, v)
		local nextA = st.areas[idx + 1]
		local give = st.areas[idx].give
		-- PSYCHIC UNDER 1M: Auto Train meditates while FLYING there (SPTS.flyPsy) = x10 (the game's flying bonus)
		if key == "PP" and SPTS.flyPsy and nextA and nextA.at == 1e6 then give = give * 10 end
		return give, nextA and nextA.at or nil
	end
	function SPTS.tickOf(key, value)
		if key == "BT" then
			local first = BT_SPOT["100 BT area"]
			if first and value then
				local ok, need = pcall(SPTS.spotNeed, "Body Toughness", first)
				if ok and need and value < need then return SPTS.TICK.BTPUSH end   -- (under the first area: push-ups)
			end
			return SPTS.TICK.BT
		end
		return SPTS.TICK[key]
	end
	-- seconds to go from cur to goal when one tick gives  perUnit x the area's Give  (perUnit = your multiplier, times a bonus).
	-- Walks through the areas: a better area opens at its "at" number and gives more. Second result = the first area jump on the way.
	function SPTS.walkTime(key, cur, goal, perUnit)
		local st = EST_BYKEY[key]
		if not (st and st.areas and cur and goal and perUnit and perUnit > 0) then return nil end
		if cur >= goal then return 0 end
		local v, total, firstJump, guard, jumps = cur, 0, nil, 0, {}
		-- always the BEST gear your stat allows (like the original hub): the best dumbbell weight for your Fist, the best chain
		-- for your Body Toughness (the FASTEST chain you can wear, see EG.bestChainAt) - moving up on the way.
		-- (your real gains are still matched with what you really wear right now, see EG.liveCorr)
		local dumb, chain = true, -1
		perUnit = perUnit * (EG.liveCorr(key) or 1)   -- (matched to your real gains when the game sent some lately)
		-- ADAPTIVE OFF: you stay in the zone you are in NOW - one speed all the way to the goal (no next areas / weights / chains).
		-- The zone you are in = found from your gains (training that stat now, and the stat you typed is your real one), else
		-- the zone your stat puts you in.
		if SPTS.calcAdaptive == false then
			local real = sptsStat(key)
			local g0
			if real and math.abs(cur - real) <= real * 0.01 then
				if key == "BT" then local _, _, g = EG.btActual() g0 = g
				elseif key == "FS" then local _, _, g = EG.fsActual() g0 = g
				elseif key == "PP" then g0 = EG.ppActual() end
			end
			g0 = g0 or EG.seg(key, cur, dumb, chain)
			if not (g0 and g0 > 0) then return nil end
			return (goal - cur) / (perUnit * g0) * SPTS.tickOf(key, cur), nil, {}
		end
		while v < goal and guard < 200 do
			guard = guard + 1
			local give, nextAt = EG.seg(key, v, dumb, chain)   -- (with them: they count as soon as your stat is enough for them)
			if nextAt and nextAt <= v then nextAt = nil end
			local segEnd = nextAt and math.min(goal, nextAt) or goal
			total = total + (segEnd - v) / (perUnit * give) * SPTS.tickOf(key, v)
			v = segEnd
			local g2 = (nextAt and v >= nextAt and v < goal) and EG.seg(key, v, dumb, chain)
			if g2 and g2 ~= give then   -- (every step on the way that really changes the speed: a better area / dumbbell weight / chain)
				local j = { at = nextAt, t = total, x = g2 / give, chain = key == "BT" and (EG.bestChainAt(v)) or nil }
				jumps[#jumps + 1] = j
				firstJump = firstJump or j
			end
		end
		return total, firstJump, jumps
	end
	-- the gain of ONE tick for 1 point of (multiplier x Give): from your own measured speed (this stat first, else another stat,
	-- each turned into "per tick" with its own tick time). Never measured yet = 1 (rough). Second result: true when it is rough.
	function SPTS.tickBase(key)
		local gf = EG.gear(key)   -- (hardcoded: give x multiplier x gear factor, no measuring)
		if gf then return gf, false end
		local function from(k2, m2)
			local st2 = EST_BYKEY[k2]
			if not (st2 and st2.areas and m2 and m2.rate) then return nil end
			local tk = SPTS.tickOf(k2, m2.value)
			local d = EG.seg(k2, m2.value, m2.dumb, m2.chain or 0) * (m2.mult or multOf(k2))   -- (what it was when you were measured)
			if not (tk and d > 0) then return nil end
			return m2.rate * tk / d
		end
		local b1 = from(key, SPTS.statRate[key])
		if b1 then return b1, false end
		for k2, m2 in pairs(SPTS.statRate) do
			b1 = from(k2, m2)
			if b1 then return b1, false end
		end
		return 1, true
	end
	-- time for a real stat of yours (Fist / Body / Psychic only): seconds (or nil), and true when it is only a rough guess
	function SPTS.estimateTick(key, cur, goal)
		local base, rough = SPTS.tickBase(key)
		local t = SPTS.walkTime(key, cur, goal, base * multOf(key))
		return t, rough
	end
	local QUEST_KEY = { Fist = "FS", ["Body Toughness"] = "BT", Psychic = "PP" }
	local QUEST_SHORT = { FS = "Fist", BT = "Body", PP = "Psychic" }
	-- the current MAIN quest: every unfinished Fist / Body / Psychic part, one after another (Move / Jump / Defeat parts are not counted).
	-- Only works while Auto Kill (Hunt) is off: Hunt stops the training.
	function SPTS.questEstimate()
		local he = SPTS.huntEntry
		if he and he._get and he._get() then return { hunt = true } end
		local list = SPTS._readQuests and SPTS._readQuests("Main")
		if not list then return { noPanel = true } end
		local out = { parts = {}, total = 0, rough = false, skipped = 0, unknown = false, no = SPTS.mainQuest and SPTS.mainQuest.No }
		for _, q in ipairs(list) do
			if not q.done then
				local key = q.mode and QUEST_KEY[q.mode]
				if key and q.cur and q.goal then
					local t, rough = SPTS.estimateTick(key, q.cur, q.goal)
					out.parts[#out.parts + 1] = { key = key, prog = q.prog, pct = q.pct or 0, t = t, reward = SPTS.parse(q.reward) }
					if t then out.total = out.total + t else out.unknown = true end
					if rough then out.rough = true end
				else
					out.skipped = out.skipped + 1
				end
			end
		end
		return out
	end
	-- the unfinished Fist / Body / Psychic parts of one quest panel ("Main" or "Daily") with time + token reward each, or nil + a reason
	-- Main: ONE entry - all the parts' rewards are given together when the LAST part is done (time = all unfinished parts one after another).
	-- Daily / Weekly: one entry per part (each reward comes when that part is done).
	-- returns list (or nil + reason), and a warning text (or nil)
	function SPTS.questParts(kind)
		local he = SPTS.huntEntry
		if he and he._get and he._get() then return nil, "Auto Kill (Hunt) is on" end
		local list = SPTS._readQuests and SPTS._readQuests(kind)
		if not list then return nil, "can't find the " .. kind .. " Quest panel" end
		if kind == "Main" then
			local total, reward, unknown, blocked, noRead = 0, 0, false, false, false
			for _, q in ipairs(list) do
				local rw = SPTS.parse(q.reward)
				if rw then reward = reward + rw else noRead = true end
				if not q.done then
					local key = q.mode and QUEST_KEY[q.mode]
					if key and q.cur and q.goal then
						local t = SPTS.estimateTick(key, q.cur, q.goal)
						if t then total = total + t else unknown = true end
					else
						blocked = true
					end
				end
			end
			if blocked then return {}, "the Main Quest has Move/Jump/Defeat parts, so its reward is not counted" end
			return { { kind = "Main", t = (not unknown) and total or nil, reward = reward } }, noRead and "some Main rewards can't be read" or nil
		end
		local out = {}
		for _, q in ipairs(list) do
			local key = q.mode and QUEST_KEY[q.mode]
			if not q.done and not q.claimed and key and q.cur and q.goal then
				out[#out + 1] = { kind = kind, t = (SPTS.estimateTick(key, q.cur, q.goal)), reward = SPTS.parse(q.reward) }
			end
		end
		return out
	end
	-- two texts: the summary line and the list of parts
	function SPTS.questEstimateText()
		local q = SPTS.questEstimate()
		if q.hunt then
			local t = "Turn Auto Kill (Hunt) off to see this - Hunt stops the training."
			return t, t
		end
		if q.noPanel then return "Can't find the Main Quest panel.", "" end
		local skip = (q.skipped > 0) and (("  ·  %d Move/Jump/Defeat part%s not counted"):format(q.skipped, q.skipped == 1 and "" or "s")) or ""
		if #q.parts == 0 then
			return "Nothing to train in the Main Quest right now." .. skip, ""
		end
		local parts = {}
		for _, pt in ipairs(q.parts) do
			parts[#parts + 1] = ("%s %s (%d%%) %s"):format(QUEST_SHORT[pt.key] or pt.key, pt.prog, math.floor(pt.pct * 100), pt.t and duration(pt.t) or "?")
		end
		local sum = ("Main Quest #%s  ·  about %s left%s%s%s"):format(tostring(q.no or "?"), duration(q.total),
			q.unknown and " (some parts can't be worked out)" or "", q.rough and "  ·  rough: your speed isn't measured yet" or "", skip)
		return sum, table.concat(parts, "  ·  ")
	end

	-- CALCULATE page: type a stat, your multiplier and a goal -> how long it takes (area jumps and ticks included).
	-- A blank Current Stat / Multiplier uses your real one. It uses  gain per tick = multiplier x the area's Give  (no Presence / Rank bonus).
	local CALC_STATS = { EST_STATS[1], EST_STATS[2], EST_STATS[3], { name = "Tokens", key = "TOKENS", tokens = true } }   -- Fist, Body, Psychic, Tokens
	local CALC_NAMES, CALC_BY = {}, {}
	for i, st in ipairs(CALC_STATS) do CALC_NAMES[i] = st.name CALC_BY[st.name] = st end
	estStat = CALC_STATS[1]
	local calcCur, calcMult, calcGoal = nil, nil, nil
	-- TOKENS mode: its own rows (shown instead of the stat rows when "Tokens" is picked)
	local TK = { perMin = 500, quests = true, statRows = {}, tokRows = {} }
	-- "3h 20m", "90m", "2d", "45s", "1.5h"  (a plain number = minutes) -> seconds
	function TK.parseDur(text)
		local s2 = tostring(text or ""):lower()
		local total, found = 0, false
		for n, u in s2:gmatch("([%d%.]+)%s*(%a*)") do
			local v = tonumber(n)
			if v then
				local c = u:sub(1, 1)
				total = total + v * ((c == "d" and 86400) or (c == "h" and 3600) or (c == "s" and 1) or 60)
				found = true
			end
		end
		return found and total or nil
	end
	-- show the stat rows or the token rows (the list closes the gap of a hidden row by itself)
	function TK.apply()
		local tk = estStat and estStat.tokens == true
		for _, e in ipairs(TK.statRows) do if e._row and e._row.Visible == tk then e._row.Visible = not tk end end
		for _, e in ipairs(TK.tokRows) do if e._row and e._row.Visible ~= tk then e._row.Visible = tk end end
	end
	-- the multiplier choices: "Your real multiplier", then 1, 2, 4, 8 ... 1,048,576 (2^0 .. 2^20)
	local MULT_REAL = "Your real multiplier"
	local MULT_OPTIONS, MULT_BY = { MULT_REAL }, {}
	for i = 0, 20 do
		local n = 2 ^ i
		local label = string.format("%d", n)
		while true do   -- 1048576 -> 1,048,576
			local fixed, hits = label:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
			label = fixed
			if hits == 0 then break end
		end
		MULT_OPTIONS[#MULT_OPTIONS + 1] = label
		MULT_BY[label] = n
	end
	-- the result row is also the ADAPTIVE switch (the hub's own toggle row: text on the left, switch on the right)
	--   ON  = the time counts every next zone (area / dumbbell weight / chain) as soon as your stat reaches it
	--   OFF = you keep training in the zone you are in now, at your current speed, all the way to the goal
	SPTS.calcAdaptive = true
	local calcResult   -- (declared first so its own switch can rename it)
	calcResult = { type = "toggle", name = "Adaptive Calculator", icon = "🧮", default = true, desc = "Type your goal above.",
		callback = function(v)
			SPTS.calcAdaptive = v ~= false
			-- (only the shown title changes - the saved setting keeps the name "Adaptive Calculator")
			local tl = calcResult and calcResult._title
			if tl then tl.Text = SPTS.calcAdaptive and "Adaptive Calculator" or "Calculator" end
		end }
	local estimateEntries = {
		{
			type = "dropdown", name = "Calculate Stat", icon = "📈", options = CALC_NAMES, default = estStat.name, width = 240,
			desc = "Which stat to calculate (Movement Speed and Jump Force have no time estimate). Tokens = the 500 you get every minute (+ quest rewards), with its own rows.",
			callback = function(opt) estStat = CALC_BY[opt] or estStat TK.apply() end,
		},
		{
			type = "input", name = "Current Stat", icon = "📍", placeholder = "blank = your real stat", default = "",
			desc = "The stat you have now (K, M, B, T, Qa ... or 1e15 work). Leave empty to use your real stat.",
			callback = function(text) calcCur = SPTS.parse(text) end,
		},
		{
			-- DROPDOWN "Multiplier": the game's multipliers double every time (1, 2, 4, 8 ... up to 1,048,576 = about 1M)
			type = "dropdown", name = "Multiplier", icon = "✖", options = MULT_OPTIONS, default = MULT_REAL, width = 240,
			desc = "Your multiplier for that stat (it doubles: 1, 2, 4, 8 ... up to 1M). Pick the first one to use your real multiplier.",
			callback = function(opt) calcMult = MULT_BY[opt] end,
		},
		{
			type = "input", name = "Goal", icon = "🎯", placeholder = "e.g. 1Qa or 500B", default = "",
			desc = "The amount you want to reach (K, M, B, T, Qa, Qi, Sx, Sp, Oc, No, Dc or 1e15 all work).",
			callback = function(text) calcGoal = SPTS.parse(text) end,
		},
		{
			type = "input", name = "How much do you have now?", icon = "📍", placeholder = "blank = your real tokens", default = "",
			desc = "Tokens you have now (K, M, B, T ... or 1e9 work). Leave empty to use your real tokens.",
			callback = function(text) TK.have = SPTS.parse(text) end,
		},
		{
			type = "input", name = "How much do you want?", icon = "🎯", placeholder = "e.g. 5M (blank = skip)", default = "",
			desc = "The token amount you want. It shows how long it takes to get there.",
			callback = function(text) TK.want = SPTS.parse(text) end,
		},
		{
			type = "input", name = "How long from now?", icon = "⏱", placeholder = "e.g. 3h 20m, 90m, 2d (blank = skip)", default = "",
			desc = "A time from now (a plain number = minutes). It shows how many tokens you will have then.",
			callback = function(text) TK.time = TK.parseDur(text) end,
		},
		{
			type = "toggle", name = "Include Quests?", icon = "📜", default = true,
			desc = "Adds the token rewards of the unfinished Main and Daily quests (each one when it would finish, one after another). Not counted while Auto Kill (Hunt) is on.",
			callback = function(v) TK.quests = v == true end,
		},
		calcResult,
	}
	for i, e in ipairs(estimateEntries) do   -- rows 2-4 = stat rows, 5-8 = token rows (the dropdown is row 1, the result is last)
		if i >= 2 and i <= 4 then TK.statRows[#TK.statRows + 1] = e elseif i >= 5 and i <= 8 then TK.tokRows[#TK.tokRows + 1] = e end
	end
	local function calcRefresh()
		if calcResult._desc then
			local st = estStat
			local cur = calcCur or (not st.tokens and sptsStat(st.key)) or nil
			local mult = calcMult or (not st.tokens and multOf(st.key)) or 1
			TK.apply()
			local t
			if st.tokens then
				-- TOKENS: 500 every minute + (Include Quests) the Main / Daily quest rewards, each added when its part would be finished
				local rate = TK.perMin / 60
				local tcur = TK.have or (SPTS.getTokens and SPTS.getTokens())
				local events, note = {}, "quests not included"
				if TK.quests then
					local cum, unk, why, warns, items = 0, 0, nil, {}, {}
					for _, kind in ipairs({ "Main", "Daily" }) do
						local parts, reason, warn = SPTS.questParts(kind)
						if not parts then why = reason break end
						if warn then warns[#warns + 1] = warn end
						for _, pt in ipairs(parts) do
							if pt.t then
								cum = cum + pt.t
								if pt.reward and pt.reward > 0 then
									events[#events + 1] = { cum, pt.reward }
									items[#items + 1] = ("%s +%s at %s"):format(pt.kind, SPTS.fmt(pt.reward), duration(cum))
								end
							else unk = unk + 1 end
						end
					end
					note = why and (why .. ", so quest rewards are not counted") or
						((#items > 0 and table.concat(items, ", ") or "no quest rewards to add") ..
							(unk > 0 and (", " .. unk .. " part(s) can't be worked out") or "") .. (#warns > 0 and (" (" .. table.concat(warns, "; ") .. ")") or ""))
				end
				local function tokensAt(sec)
					local v = tcur + rate * sec
					for _, e in ipairs(events) do if e[1] <= sec then v = v + e[2] end end
					return v
				end
				local function timeTo(goal)
					local have, tnow = tcur, 0
					if have >= goal then return 0 end
					for _, e in ipairs(events) do
						local reach = have + rate * (e[1] - tnow)
						if reach >= goal then return tnow + (goal - have) / rate end
						have, tnow = reach + e[2], e[1]
						if have >= goal then return tnow end
					end
					return tnow + (goal - have) / rate
				end
				if not tcur then
					t = "Can't read your tokens yet. Type them in the first box."
				elseif not TK.time and not TK.want then
					t = ("Fill 'How much do you want?' (how long it takes) or 'How long from now?' (how many you will have). You get %d tokens every minute."):format(TK.perMin)
				else
					local lines = {}
					if TK.time then
						local after = tokensAt(TK.time)
						lines[#lines + 1] = ("After %s: ~%s tokens (now %s, +%s from the minutes, +%s from quests)"):format(duration(TK.time), SPTS.fmt(after),
							SPTS.fmt(tcur), SPTS.fmt(rate * TK.time), SPTS.fmt(after - tcur - rate * TK.time))
					end
					if TK.want then
						if tcur >= TK.want then lines[#lines + 1] = "You already have " .. SPTS.fmt(TK.want) .. " tokens!"
						else
							local tt = timeTo(TK.want)
							local fin = os.date("*t", os.time() + math.floor(tt))
							lines[#lines + 1] = ("To reach %s tokens: ~%s (around %02d:%02d)"):format(SPTS.fmt(TK.want), duration(tt), fin.hour, fin.min)
						end
					end
					t = table.concat(lines, "  ·  ") .. "  ·  " .. TK.perMin .. "/min  ·  " .. note .. "  ·  spending is not counted"
				end
			elseif not cur then
				t = "Type your current stat (or open the game's stats menu once so the hub can read it)."
			elseif not calcGoal then
				t = "Type the stat you want in Goal above."
			elseif cur >= calcGoal then
				t = "You already have " .. SPTS.fmt(calcGoal) .. "!"
			else
				local base = SPTS.tickBase(st.key)
				local total = SPTS.walkTime(st.key, cur, calcGoal, mult * (base or 1))
				if not total then
					t = "Can't calculate that."
				else
					t = ("%s %s -> %s at x%s: ~%s"):format(st.name, SPTS.fmt(cur), SPTS.fmt(calcGoal), SPTS.fmt(mult), duration(total))
				end
			end
			if calcResult._desc.Text ~= t then calcResult._desc.Text = t end
			local tl, nm = calcResult._title, SPTS.calcAdaptive == false and "Calculator" or "Adaptive Calculator"
			if tl and tl.Text ~= nm then tl.Text = nm end
		end
		-- the Quest page (Main > Quest): the estimate of the current Main Quest
		local qr = SPTS.questRows
		if qr and qr.time._desc then
			local s1, s2 = SPTS.questEstimateText()
			if qr.time._desc.Text ~= s1 then qr.time._desc.Text = s1 end
			if qr.parts._desc and qr.parts._desc.Text ~= s2 then qr.parts._desc.Text = s2 end
		end
	end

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
				for _, s2 in ipairs(EST_STATS) do   -- remember every stat that is gaining right now (Auto Quest + the estimates use it)
					local r2 = speedOf(s2.key)
					local v2 = sptsStat(s2.key)
					if r2 and r2 > 0 and v2 then
						local usedChain = 0
						if s2.key == "BT" and SPTS.chainActive("Body Toughness") then usedChain = SPTS.chain or 0 end
						SPTS.statRate[s2.key] = { rate = r2, value = v2, mult = multOf(s2.key),
							dumb = s2.key == "FS" and (SPTS.fistWeight == true or SPTS.subTrain == "Fist Weight"), chain = usedChain }
					end
					-- ESTIMATE CHECK: every 3 minutes of steady training, one Logs line: the real gain per minute next to what the estimate expects
					SPTS.estChk = SPTS.estChk or {}
					local c = SPTS.estChk[s2.key]
					if r2 and r2 > 0 and v2 then
						if not c then
							SPTS.estChk[s2.key] = { t = now, v = v2 }
						elseif now - c.t >= 180 then
							local m = SPTS.statRate[s2.key]
							local base, rough = SPTS.tickBase(s2.key)
							local tk = SPTS.tickOf(s2.key, v2)
							local gNow = EG.seg(s2.key, v2, m and m.dumb, m and m.chain or 0)
							local gFut, nextAt = EG.seg(s2.key, v2, true, -1)
							local mu = multOf(s2.key)
							local real = (v2 - c.v) / (now - c.t) * 60
							local fmtn = SPTS.fmt
							SPTS.log("info", ("Estimate check %s: real %s/min  |  expected now %s/min  |  forecast pace %s/min  |  give %s, forecast give %s, x%s, tick %ss, base %s%s%s  |  build %s"):format(
								s2.key, fmtn(real), fmtn(base * mu * gNow / tk * 60), fmtn(base * mu * gFut / tk * 60), fmtn(gNow), fmtn(gFut), fmtn(mu), tostring(tk),
								string.format("%.3g", base), rough and " (rough)" or "",
								(m and m.chain and m.chain > 0) and (", chain " .. m.chain) or ((m and m.dumb) and ", dumbbell" or ""), tostring(SPTS.BUILD)))
							SPTS.estChk[s2.key] = { t = now, v = v2 }
						end
					else
						SPTS.estChk[s2.key] = nil   -- (not gaining: start counting again when it is)
					end
				end
			end)
			pcall(calcRefresh)
			task.wait(1)
		end
	end)

	-- GAIN FAILSAFE (Psychic): standing at a spot that does not give the gain it should (a place a bit off the training area) is
	-- found by comparing the REAL gain with the EXPECTED one (your multipliers, boosts and the area's give - the same numbers as the
	-- Estimate check). Every 60 s while Auto Train meditates at a Psychic spot: real gain under 50 % of expected two times in a row
	-- = the hub goes to the CENTRE of that area (no random place) and stays there. It acts at most once per 10 minutes.
	SPTS.GAIN_MIN = 0.5
	task.spawn(function()
		local w, bad, quietUntil = nil, 0, 0
		while alive do
			task.wait(5)
			pcall(function()
				local cs, at = SPTS.currentSpot, SPTS.lastSpotAt
				local meditating = SPTS.holdsMeditate ~= nil and SPTS.holdsMeditate() == true
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if not (SPTS.trainOn and cs and cs.mode == "Psychic" and at and os.clock() - at < 20 and meditating and hrp and hum and hum.Health > 0)
					or SPTS.huntActive or SPTS.grindBusy or SPTS.idleLeft() > 0 or os.clock() < quietUntil
					or os.clock() - (SPTS.lastHubTp or 0) < 15 then
					w, bad = nil, 0   -- (not training there right now, or just moved: measure again from zero)
					return
				end
				local v = sptsStat("PP")
				if not v then return end
				if not w or w.name ~= cs.name then w, bad = { t = os.clock(), v = v, name = cs.name }, 0 return end
				if os.clock() - w.t < 60 then return end
				local base, rough = SPTS.tickBase("PP")
				local tk = SPTS.tickOf("PP", w.v)
				local gNow = EG.seg("PP", w.v, false, 0)
				local expected = (not rough and base and tk and tk > 0) and (base * multOf("PP") * gNow / tk * 60) or nil
				local real = (v - w.v) / (os.clock() - w.t) * 60
				w = { t = os.clock(), v = v, name = cs.name }
				if not expected or expected <= 0 then bad = 0 return end
				if real >= expected * SPTS.GAIN_MIN then bad = 0 return end
				bad = bad + 1
				SPTS.log("info", ("Gain check at %s: real %s/min is under %d%% of the expected %s/min (%d/2)"):format(cs.name, SPTS.fmt(real), SPTS.GAIN_MIN * 100, SPTS.fmt(expected), bad))
				if bad < 2 then return end
				bad, w, quietUntil = 0, nil, os.clock() + 600
				for _, sp in ipairs(SPTS.SPOTS.Psychic or {}) do
					if sp.name == cs.name then
						sp._pick = sp.cf   -- the centre: the hub keeps you near this one from now on
						SPTS.log("info", "Gain failsafe: going to the centre of " .. cs.name .. " (the gain was too low).")
						SPTS.moveTo("Gain failsafe", hrp, sp.cf, false)
						SPTS.lastSpotCF, SPTS.lastSpotAt = sp.cf, os.clock()
					end
				end
			end)
		end
	end)

	local buyEntries = {
		{
			-- TOGGLE "Auto Buy Multipliers": presses + whenever you have enough tokens
			type = "toggle", name = "Auto Buy Multipliers", icon = GAME_ICONS.skull,
			desc = "Buys the stat picked below whenever you have enough tokens.",
			-- greyed out + switched off while Smart Upgrades (Main > Quest) is on: Smart decides then
			isLocked = function() return SPTS.smartOn == true, true end,
			lockedDesc = function() return "Off while Smart Upgrades is on (Main > Quest) - Smart decides the upgrades." end,
			callback = function(v)
				on = v == true
				if not on and not SPTS.smartOn then FX.Status.set("buy", nil) end
			end,
		},
		buyRow,
		keepRow,
		prioRows[1], prioRows[2], prioRows[3], prioRows[4], prioRows[5],
	}
	TAB_SCRIPTS.Stats = { pages = {
		{ name = "Buy", entries = buyEntries },
		{ name = "Calculate", entries = estimateEntries },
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
--      Only fights NPCs where your Fist + Body is at least the recommended TP. Died there -> respawns and goes back (no death lock).
-- Auto Train pauses while this runs. Every kill goes to the Logs.
do
	-- every target: name in the dropdown, the NPC name(s) it kills, where to stand, and a requirement (only the Bully has one)
	local NEED_BT, NEED_FS = 100e6, 50e6
	local TARGETS = {   -- (in tier order: this is also the order of the Target dropdown)
		{ name = "Bully", names = { "bully" }, needs = true,
			cf = CFrame.new(492.793212890625, 249.28199768066406, 686.3600463867188, 0.3826415240764618, 8.54769499625263e-09, -0.9238969087600708, -2.4712699442375197e-08, 1, -9.832372693807656e-10, 0.9238969087600708, 2.3208214017245155e-08, 0.3826415240764618),
			cfUnder = CFrame.new(505.4705505371094, 122.7073974609375, 686.3409423828125, -0.2276787906885147, -0.026425877586007118, 0.9733776450157166, -9.273602719073182e-12, 0.9996317028999329, 0.027138637378811836, -0.9737362861633301, 0.006178892217576504, -0.22759494185447693) },
		{ name = "Gangster", names = { "gangster" }, needBT = 16e9, needFS = 10e9,   -- (tested: no deaths from here)
			cf = CFrame.new(-336.9456787109375, 249.30551147460938, -147.54061889648438, -0.7313212156295776, 2.633148099562277e-08, 0.6820331811904907, 9.567330261361917e-10, 1, -3.758145794563461e-08, -0.6820331811904907, -2.6831592947473837e-08, -0.7313212156295776),
			cfUnder = CFrame.new(-355.33502197265625, 124.45430755615234, -146.63705444335938, -0.0464170016348362, -0.0029301231261342764, 0.9989178776741028, 7.1527254605352475e-12, 0.9999957084655762, 0.0029332847334444523, -0.9989221692085266, 0.00013615428179036826, -0.04641680046916008) },
		{ name = "Crusher", names = { "crusher" },
			cf = CFrame.new(-347.2413024902344, 247.95269775390625, -701.3753051757812, -0.7776007056236267, 4.3723307641130305e-08, -0.628758430480957, 6.075062231047923e-09, 1, 6.20259470451856e-08, 0.628758430480957, 4.441167078539365e-08, -0.7776007056236267),
			cfUnder = CFrame.new(-347.14752197265625, 124.47986602783203, -701.232177734375, -0.0464170016348362, -0.00293012335896492, 0.9989178776741028, 1.0134390722449371e-11, 0.9999957084655762, 0.002933284966275096, -0.9989221692085266, 0.0001361542963422835, -0.04641680046916008) },
		{ name = "Scarface", names = { "scarface" },
			cf = CFrame.new(-2278.56298828125, 246.09629821777344, 582.5565795898438, -0.9832631349563599, -4.754829063813304e-08, -0.18219128251075745, -4.456400404251326e-08, 1, -2.0473814643651167e-08, 0.18219128251075745, -1.201197363798201e-08, -0.9832631349563599),
			cfUnder = CFrame.new(-2278.62060546875, 124.42417907714844, 582.7819213867188, -0.0464169979095459, -0.0029301238246262074, 0.9989178776741028, 4.939789029212438e-12, 0.9999957084655762, 0.0029332854319363832, -0.9989221692085266, 0.00013615431089419872, -0.04641680046916008) },
		{ name = "The Bolt", names = { "the bolt" },
			cf = CFrame.new(-2293.96923828125, 246.09629821777344, 1400.876953125, -0.9890100955963135, -1.1950902489843429e-08, 0.14784781634807587, -8.859021072282758e-09, 1, 2.157110579048549e-08, -0.14784781634807587, 2.002425603109259e-08, -0.9890100955963135),
			cfUnder = CFrame.new(-2293.966064453125, 124.42619323730469, 1400.9227294921875, 0.7051237225532532, -0.053537461906671524, 0.7070603370666504, 5.427477578479056e-09, 0.9971456527709961, 0.07550224661827087, -0.7090842723846436, -0.05323841795325279, 0.7031110525131226) },
		{ name = "Primal", names = { "primal" },
			cf = CFrame.new(712.9458618164062, 2677.583740234375, -2976.531982421875, -0.7294393181800842, -5.130388558427512e-08, -0.6840454936027527, -1.6433149951922132e-08, 1, -5.747702047642633e-08, 0.6840454936027527, -3.068497989033858e-08, -0.7294393181800842),
			cfUnder = CFrame.new(712.8800048828125, 2577.576416015625, -2976.542724609375, 0.3393864333629608, -0.21087510883808136, 0.9167052507400513, -3.211333421404561e-09, 0.9745475649833679, 0.2241809070110321, -0.9406470656394958, -0.0760839581489563, 0.33074820041656494) },
		{ name = "Rogue", names = { "rogue" },
			cf = CFrame.new(1105.9505615234375, 246.71112060546875, -2380.462890625, -0.5174376368522644, -8.285737607138799e-08, 0.8557209372520447, -4.5357800848577767e-10, 1, 9.655330046598465e-08, -0.8557209372520447, 4.957217569767636e-08, -0.5174376368522644),
			-- "Under the Map (Risky)" ON: this spot instead (far enough that they can't attack, close enough that they spawn)
			cfUnder = CFrame.new(1179.79150390625, 124.4358901977539, -2254.838134765625, -0.15057815611362457, 0.2108849436044693, 0.9658435583114624, -2.0963741853563533e-09, 0.9769830107688904, -0.2133171707391739, -0.988598108291626, -0.03212090954184532, -0.14711230993270874) },
		{ name = "Slayer", names = { "slayer" },
			cf = CFrame.new(963.2611694335938, 247.64891052246094, -2575.990966796875, -0.5900475978851318, -1.0303516373433297e-10, 0.8073684573173523, -7.46106607607544e-08, 1, -5.4399951210371e-08, -0.8073684573173523, -9.233685460685592e-08, -0.5900475978851318),
			cfUnder = CFrame.new(660.0868530273438, 124.44527435302734, -2420.366943359375, 0.7678411602973938, -0.15935689210891724, -0.6205040812492371, -8.866465783796684e-09, 0.9685686826705933, -0.24874630570411682, 0.6406402587890625, 0.1909976601600647, 0.7437068819999695) },
		{ name = "Rogue + Slayer", names = { "rogue", "slayer" },   -- same island: stands between them and kills both
			cf = CFrame.new(963.2611694335938, 247.64891052246094, -2575.990966796875, -0.5900475978851318, -1.0303516373433297e-10, 0.8073684573173523, -7.46106607607544e-08, 1, -5.4399951210371e-08, -0.8073684573173523, -9.233685460685592e-08, -0.5900475978851318),
			cfUnder = CFrame.new(963.1048583984375, 124.53071594238281, -2576.120849609375, -0.002801403170451522, -0.008676943369209766, 0.9999584555625916, 8.334574892222835e-13, 0.999962329864502, 0.008676977828145027, -0.9999960660934448, 0.00002430771382933017, -0.0028012976981699467) },
		{ name = "Champion", names = { "champion" },
			cf = CFrame.new(-2235.695556640625, 244.47647094726562, -1965.85986328125, -0.9987974166870117, -4.9281414504775967e-08, -0.049027711153030396, -5.031258965004781e-08, 1, 1.9798459760522746e-08, 0.049027711153030396, 2.2241360753127992e-08, -0.9987974166870117),
			cfUnder = CFrame.new(-2235.550537109375, 124.46719360351562, -1966.005859375, -0.22767974436283112, 0.0763506218791008, 0.9707381129264832, -1.1717550540968347e-10, 0.996921181678772, -0.07840997725725174, -0.973736047744751, -0.017852364107966423, -0.22697876393795013) },
		{ name = "Overlord", names = { "overlord" },
			cf = CFrame.new(-2016.5736083984375, 244.59310913085938, -1971.781982421875, -0.9999335408210754, -2.988218739119475e-08, -0.011526615358889103, -2.9032412030005617e-08, 1, -7.389024858639459e-08, 0.011526615358889103, -7.355069442382955e-08, -0.9999335408210754),
			cfUnder = CFrame.new(-2016.574951171875, 124.6078872680664, -1971.697265625, -0.22767972946166992, 0.07635065913200378, 0.9707381129264832, 5.020396320887244e-10, 0.996921181678772, -0.07841001451015472, -0.973736047744751, -0.01785236969590187, -0.22697874903678894) },
	}
	-- HUNT SPOTS: none. Every visit uses the target's own CFrame above (you land a few studs behind it and WALK onto it).
	local HUNT_SPOTS = {}   -- (empty on purpose: every target uses ONLY its own CFrame in TARGETS above, no random spots)
	for _, t in ipairs(TARGETS) do
		local list = HUNT_SPOTS[t.name]
		if list and #list > 0 then t.spots, t.cf = list, list[1] end
	end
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
	for _, t in ipairs(TARGETS) do if t.cfUnder then t.cfNormal = t.cf end end   -- (Rogue / Slayer: the normal spot, kept for when "Under the Map" is off)
	local target = TARGETS[1]
	-- the minimums the hub itself uses (shown in the SPTS Wiki > NPC pop-up): name -> { bt, fs }
	SPTS.huntNeeds = {}
	for _, t in ipairs(TARGETS) do
		if t.needs then SPTS.huntNeeds[t.name] = { bt = NEED_BT, fs = NEED_FS }
		elseif t.needBT then SPTS.huntNeeds[t.name] = { bt = t.needBT, fs = t.needFS or 0 } end
	end

	-- MODES: one target, "Multiple" (your Priority 1-5 list) or "ALL" (every NPC, weakest first = the game's own set order)
	--   Multiple / ALL: when the target is cleared, its respawn timer starts and the hub goes to the NEXT target that is ready
	--   (instead of waiting); nothing ready -> trains until the soonest one is back.
	--   ALL: a kill marks the NPC "Possible" (saved in WORST - SPTS/hunt_results.json). Dying there no longer blocks it.
	local ALL_ORDER = { "Bully", "Gangster", "Crusher", "Scarface", "The Bolt", "Primal", "Rogue", "Slayer", "Champion", "Overlord" }
	local mode = "Strongest"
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
			if type(d) == "table" then
				results = d
				for name, r in pairs(results) do   -- (death locks are gone: forget the ones saved by older versions)
					if type(r) == "table" and r.status == "no" then results[name] = nil end
				end
			end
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
	-- UNDER THE MAP (Risky), Special only. ON = every NPC is hunted from its spot under the map (far enough that they can't hit you, close
	-- enough that they spawn). Per NPC:
	--   1. Total Power (Fist + Body) must reach the minimum: Rogue 20Qi, the others the recommended TP (the board / Wiki number).
	--   2. At its NORMAL spot ONE Sphere Punch must take 30% of its HP. Passed = it uses the under-the-map spot from then on.
	--      Not passed = it trains until your FIST (only Fist, not Body Toughness) is enough, then it tests again.
	--   It ignores the "died here" lock and Too Tough. Saved in WORST - SPTS/hunt_under.json.
	SPTS.dontDie = false
	-- ONLY these accounts get Under the Map (the toggle is hidden for everyone else and it never turns on)
	SPTS.UM_USERS = { ["worst_uron"] = true, ["875387548"] = true, ["w_testsa"] = true }
	SPTS.UM_OK = SPTS.SPECIAL == true   -- (Sinstick: every account in SPECIAL_IDS, not the author's name list above)
	local UM = { ok = {}, fail = {}, zero = {}, MIN = { Rogue = 20e18, Slayer = 100e18 }, PCT = 0.10 }   -- (minimum Total Power: Rogue 20Qi, Slayer 100Qi)   -- PCT = the share of their HP one punch must take (10%)
	pcall(function()
		local raw = Store.read("hunt_under.json")
		local d = raw and HttpService:JSONDecode(raw)
		if type(d) == "table" then
			if type(d.ok) == "table" then UM.ok = d.ok end
			if type(d.fail) == "table" and d.v == 2 then UM.fail = d.fail end   -- (saved "needs more Fist" notes from the old 30% rule are dropped: they test again at 10%)
		end
	end)
	function UM.save() pcall(Store.write, "hunt_under.json", HttpService:JSONEncode({ v = 2, ok = UM.ok, fail = UM.fail })) end
	function UM.on() return SPTS.UM_OK == true and SPTS.dontDie == true end
	function UM.name(name) return UM.on() and TARGET_BY[name] ~= nil end
	-- the Total Power needed (nil = unknown: nothing blocks a picked NPC, but "Strongest" skips it)
	function UM.need(name)
		local t = TARGET_BY[name]
		if not t then return nil end
		local need
		for _, part in ipairs(t.names) do
			local disp = part:gsub("^%l", string.upper):gsub(" %l", string.upper)
			local b = readBoards()[disp]
			local n = UM.MIN[disp] or (b and b.req and b.req * FIGHT_MARGIN)
			if n and (not need or n > need) then need = n end
		end
		return need
	end
	-- TOTAL POWER LIMIT: REMOVED (Sinstick) - no NPC is skipped for your Total Power (the board's "Recommend" TP, the tested
	-- minimums, Hidden's TP minimums). Only the damage tests (Too Tough, Hidden's 10% punch) still decide.
	-- Set to true to bring the limit back.
	local TP_LIMIT = false
	-- why this NPC can't be hunted under the map right now (text), or nil
	function UM.blocked(name)
		local need, tp = UM.need(name), myTP()
		if TP_LIMIT and need and tp and tp < need then   -- (Total Power limit: off, see TP_LIMIT)
			return ("needs %s Total Power (you have %s)"):format(SPTS.fmt(need), SPTS.fmt(tp))
		end
		local f = TP_LIMIT and UM.fail[name]   -- (Sinstick: the 10% punch no longer blocks - you are safe under the map anyway)
		if f then
			local fs = sptsStat("FS")
			if fs and fs >= f.needFS then
				UM.fail[name], UM.zero[name] = nil, nil
				UM.save()
			elseif fs then
				return ("needs %s Fist to take 10%% of its HP in one punch (you have %s)"):format(SPTS.fmt(f.needFS), SPTS.fmt(fs))
			end
		end
		return nil
	end
	-- each NPC stands on its under-the-map spot only when it PASSED the 30% test (and the toggle is on); else its normal spot
	function UM.apply()
		for _, t in ipairs(TARGETS) do
			if t.cfUnder then
				-- (Sinstick: Hidden ON = under the map right away - no first fight at the normal spot, where they can kill you)
				local want = UM.on() and t.cfUnder or t.cfNormal
				if t.cf ~= want then t.cf = want end
			end
		end
	end
	local function impossible(name)
		if not TP_LIMIT then return false end
		if UM.name(name) then return false end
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
	-- DEATH LOCK: REMOVED (Sinstick) - nothing marks an NPC "Not possible" any more, so these always allow it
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
	local function locked(name)
		if UM.name(name) then return false end
		return not allowedInAll(name)
	end
	local AREA_LEASH = 80    -- studs: further than this from the target's area -> back to it
	local HUNT_MIN_HP = 0.4  -- under 40 % HP it doesn't go (back) to a target: Auto Train (Death Grind too) keeps going meanwhile
	local PULL_RANGE = 300   -- studs: targets this close to you are pulled
	local PULL_RANGE_BOTH = 450   -- ("Rogue + Slayer": they stand further apart, so the pull reaches further)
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
	local HIDDEN_DOWN = 12   -- studs LOWER than you the stack is held while Hidden (Under the Map) is ON: the Sphere goes DOWN, nobody sees it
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
		if UM.name(name) then return false end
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
		if UM.on() then return (not TP_LIMIT or UM.need(name) ~= nil) and not UM.blocked(name) end   -- Under the Map: its own rules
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
		if UM.on() and UM.pick then return UM.pick() end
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
	-- Under the Map: the strongest NPC that is not blocked (Total Power known and reached, Fist enough for the 30% punch)
	UM.pick = function()
		local h = hierarchy()
		local order = {}   -- strongest first
		for i = #h, 1, -1 do order[#order + 1] = h[i] end
		local ri, si = table.find(order, "Rogue"), table.find(order, "Slayer")
		if ri and si then table.insert(order, math.min(ri, si), "Rogue + Slayer") end
		for _, n in ipairs(order) do
			if TARGET_BY[n] and (not TP_LIMIT or UM.need(n)) and not UM.blocked(n) then return TARGET_BY[n] end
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
	local function rotationBase()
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
			if t and locked(t.name) then blocked = true end   -- (never true now: death locks were removed)
			if t and not seen[n] and not blocked and (not t.needs or canHunt()) then
				seen[n] = true
				list[#list + 1] = t
			end
		end
		return list
	end
	local function rotation()
		local list = rotationBase()
		if UM.on() and mode ~= "single" then   -- Under the Map: leave out the NPCs that are blocked (Total Power / Fist)
			local ok = {}
			for _, t in ipairs(list) do if not UM.blocked(t.name) then ok[#ok + 1] = t end end
			if #ok > 0 then return ok end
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
		-- PC ONLY: the REAL R key, so the game plays the animation and sends the punch itself. The mouse is put on the spot first
		-- (R aims where the mouse is) and your character turns toward it. Phone / executors without key presses, a focused text box, or
		-- a spot that is off screen: the remote below is used instead (no animation).
		if pos and VIM_ok and UserInputService.KeyboardEnabled and not (SPTS.onPhone and SPTS.onPhone())
			and UserInputService:GetFocusedTextBox() == nil then
			local char0 = player.Character
			local hrp0 = char0 and char0:FindFirstChild("HumanoidRootPart")
			local cam0 = workspace.CurrentCamera
			if hrp0 and cam0 then
				local v, onScreen = cam0:WorldToViewportPoint(pos)
				if onScreen then
					pcall(function() hrp0.CFrame = CFrame.lookAt(hrp0.Position, Vector3.new(pos.X, hrp0.Position.Y, pos.Z)) end)
					pcall(function() VIM:SendMouseMoveEvent(v.X, v.Y, game) end)
					task.wait(0.03)
					pressR()
					return
				end
			end
		end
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
		if cam and VIM_ok and not (SPTS.onPhone and SPTS.onPhone()) then   -- (phone: no mouse, it hides the joystick + jump button)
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
			-- A saved Auto Kill starts right away on every server (rejoin, hop, new server) - it only stops when YOU turn it off.
			if v == true and Config.applying then SPTS.log("hunt", "Auto Kill is back on (saved) - it stays on until you turn it off") end
			on = v == true and SPTS.huntAccess()   -- (Special users, or a valid Hunt key)
			SPTS.killOn = on   -- (Show Aura in Anti Report looks at this)
			if v == true and not on then   -- (saved ON but the key ran out: switch the toggle back off)
				local e = SPTS.huntEntry
				if e and e._setUI then task.defer(e._setUI, false) end
			end
			runId = runId + 1
			if not on then
				SPTS.huntActive = false
				if SPTS.coverHome then SPTS.coverHome() end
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
			-- QUICK KILL (needs Pull enemies): when ONE Sphere Punch is enough to kill the strongest NPC of the target, the hub
			-- teleports to the CFrame, pulls and punches ONCE right away (no walking, no random wait), and goes on as soon as they are dead.
			-- Your damage is LEARNED from real punches (health the NPCs lose, per Fist; a kill counts as "at least that much") and saved in
			-- WORST - SPTS/hunt_dmg.json. Not dead after the punch = the old fight for that visit (and the damage is learned again).
			local QUICK_ON = true
			local dmgPerFS = nil
			pcall(function()
				local raw = Store.read("hunt_dmg.json")
				if raw then local d = HttpService:JSONDecode(raw) if type(d) == "table" and tonumber(d.perFS) then dmgPerFS = tonumber(d.perFS) end end
			end)
			local maxHpSeen = {}              -- target name -> the biggest MaxHealth seen for it
			local quickFailed, quickAt, quickUsed, quickLogged = false, nil, false, false
			local dmgPunch, lastDmgSave, lastDmgLog = nil, 0, 0
			local umPunch = nil   -- Under the Map: the punch being measured (the 30% test at the NPC's normal spot)
			-- HUNT CHECK (Logs): every pulled NPC is watched. 3 s pulled with no damage = one Logs line (health, ForceField, the model's
			-- attributes), and when it finally takes damage = one line with how long it took. Shows if NPCs are pulled before they are active.
			local pullSeen = setmetatable({}, { __mode = "k" })
			local lastCheckLog = 0
			local function huntCheck(h)
				local st = pullSeen[h]
				local now = os.clock()
				if not st then
					local m = h.Parent
					st = { t = now, hp = h.Health, name = m and m.Name or "?", dmg = false, logged = false,
						ff = (m and m:FindFirstChildOfClass("ForceField")) ~= nil }
					pullSeen[h] = st
					return
				end
				if st.dmg then return end
				if h.Health < st.hp then
					st.dmg = true
					if st.logged then
						SPTS.log("info", ("Hunt check: %s took its first damage after %.1f s of being pulled"):format(st.name, now - st.t))
					end
				elseif not st.logged and now - st.t >= 3 and now - lastCheckLog > 2 then
					st.logged, lastCheckLog = true, now
					local m, extra = h.Parent, {}
					for k, v in pairs(m and m:GetAttributes() or {}) do
						if #extra < 6 then extra[#extra + 1] = k .. "=" .. tostring(v) end
					end
					local ffNow = (m and m:FindFirstChildOfClass("ForceField")) ~= nil
					SPTS.log("info", ("Hunt check: %s pulled for 3 s with no damage  |  health %s/%s  |  ForceField: %s%s"):format(
						st.name, SPTS.fmt(h.Health), SPTS.fmt(h.MaxHealth), ffNow and "yes" or "no",
						#extra > 0 and ("  |  " .. table.concat(extra, ", ")) or ""))
				end
			end
			local function newVisit() lastPunch, pullChecked, quickFailed, quickAt, quickUsed, quickLogged, dmgPunch = nil, false, false, nil, false, false, nil end
			-- (Hidden ON = ALWAYS pulled: you are ~125 studs under the NPCs, a punch at where they really stand can't reach them)
			local function pulling() return SPTS.pullEnemies == true or UM.on() end
			local function quickOn()
				if not (QUICK_ON and pulling() and not quickFailed and dmgPerFS and target) then return false end
				local mh, fs = maxHpSeen[target.name], sptsStat("FS")
				return (mh and fs and dmgPerFS * fs >= mh * 0.999) and true or false
			end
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
					-- nothing to hunt right now: Auto Kill stays ON, trains meanwhile and looks again in 60 s
					away, awayUntil = true, os.clock() + 60
					SPTS.huntActive = false
					if SPTS.coverHome then SPTS.coverHome() end
					SPTS.log("hunt", "Nothing to hunt in this list right now - training, checking again in 60 s (Auto Kill stays on)")
					return
				end
				target = soon
				away, awayUntil = true, readyAt[soon.name] or os.clock()
				SPTS.huntActive = false
				if SPTS.coverHome then SPTS.coverHome() end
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
				if target.under then
					if off.Magnitude > 2 and not SPTS.tpBlocked() then
						hrp.AssemblyLinearVelocity = Vector3.zero
						SPTS.logTp("Hunt under map", hrp, CFrame.new(target.cf.Position) * (hrp.CFrame - hrp.CFrame.Position))
						hrp.CFrame = CFrame.new(target.cf.Position) * (hrp.CFrame - hrp.CFrame.Position)
					end
				elseif off.Magnitude < 3 and os.clock() < (SPTS.huntWalkUntil or 0) then
					SPTS.huntWalkUntil = 0   -- walked onto the spot: the fight can start
				elseif off.Magnitude > 12 and not SPTS.tpBlocked() and os.clock() - (SPTS.huntWalkAt or 0) > 1 then
					-- NOT FROZEN any more: hits can push you around like a normal player. Pushed more than 12 studs away ->
					-- you WALK back to the spot (no teleport). (Further than AREA_LEASH = 80 studs still teleports, see below.)
					SPTS.huntWalkAt = os.clock()
					hum:MoveTo(target.cf.Position)
				end
				if not cache then pulled = 0 return end
				-- every target is stacked STACK_DIST studs in front of you (no mouse needed), and the punch is aimed at them
				local look = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
				if look.Magnitude < 0.01 then look = Vector3.new(target.cf.LookVector.X, 0, target.cf.LookVector.Z) end
				if look.Magnitude < 0.01 then look = Vector3.new(0, 0, -1) end
				local spot = CFrame.new(hrp.Position + look.Unit * STACK_DIST - Vector3.new(0, UM.on() and HIDDEN_DOWN or 0, 0))
				local n, sum, stack, nearest, nd = 0, Vector3.zero, {}, nil, nil
				local pullRange = (target.name == "Rogue + Slayer") and PULL_RANGE_BOTH or PULL_RANGE
				for _, b in ipairs(cache) do
					if b.hum.Parent and b.hum.Health > 0 and (b.root.Position - hrp.Position).Magnitude < pullRange then
						if pulling() then
							pcall(function()
								b.root.AssemblyLinearVelocity = Vector3.zero
								b.root.CFrame = spot * CFrame.Angles(0, math.pi, 0)   -- facing you
							end)
							sum = sum + b.root.Position
							stack[#stack + 1] = b.hum
							pcall(huntCheck, b.hum)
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
					-- (Grind - Sacrifice / Victory - comes first: Auto Kill waits)
					if SPTS.grindBusy then FX.Status.set("hunt", "Waiting - Grind (Sacrifice / Victory) comes first") task.wait(0.5) continue end
					-- training while the Bullies respawn: Auto Train / Auto Quest run again, then it comes back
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
					-- UNDER THE MAP (Risky): the right spot for each NPC, and the minimum Total Power / Fist (else it trains)
					UM.apply()
					if UM.on() and mode ~= "Strongest" then
						local why = UM.blocked(target.name)
						if why then
							SPTS.huntActive = false
							cache = nil
							FX.Status.set("hunt", ("Under the Map: %s %s - training"):format(target.name, why))
							task.wait(1)
							continue
						end
					end
					-- STRONGEST: nothing you can hunt -> train; the target can't be hunted anymore (died there / Too Tough) -> next strongest
					if mode == "Strongest" then
						local best = strongestPick()
						if not best then
							SPTS.huntActive = false
							cache, test = nil, nil
							FX.Status.set("hunt", UM.on() and "Under the Map: no NPC is open yet (Total Power / Fist too low) - training" or tooWeakText())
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
					if SPTS.idleLeft() > 0 then   -- (Anti Report: idle after a player killed you)
						SPTS.huntActive = false
						task.wait(0.5)
						continue
					end
					if not SPTS.huntActive then SPTS.huntActive = true end   -- (after a death lock ended: Hunt takes over again)
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hrp and hum and hum.Health > 0 then
						-- stay at the target's area
						if (hrp.Position - target.cf.Position).Magnitude > AREA_LEASH and not SPTS.tpBlocked() then
							-- a random spot from HUNT_SPOTS, land 5-9 studs behind it, then WALK onto it (no punches until there)
							if target.spots then target.cf = target.spots[math.random(1, #target.spots)] end
							local spot = target.cf
							local back = Vector3.new(-spot.LookVector.X, 0, -spot.LookVector.Z)
							if back.Magnitude < 0.01 then back = Vector3.new(0, 0, 1) end
							local start = spot.Position + back.Unit * (5 + math.random() * 4)
							-- EVERY TELEPORT IS COVERED, THE FIGHT IS SHOWN: the screen goes black, (under Auto Train you take off first - the
							-- Meditate / BT chain come off so you can jump), you move to the target, the screen comes back and you fight in
							-- the air. When it is over the screen goes black again and Auto Train takes you back to its spot.
							SPTS.coverOn(40)
							if SPTS.isAutoTrain and SPTS.isAutoTrain() then
								if SPTS.ensureFly then
									SPTS.ensureFly(10)
									char = player.Character
									hrp = char and char:FindFirstChild("HumanoidRootPart")
									hum = char and char:FindFirstChildOfClass("Humanoid")
									if not (hrp and hum and hum.Health > 0) or SPTS.tpBlocked() then task.wait(0.2) continue end   -- (died / respawned meanwhile)
								end
							end
							if not SPTS.flyAlways and SPTS.jumpOnce then   -- (Always Fly off: one jump, then the teleport in the air)
								SPTS.jumpOnce()
								char = player.Character
								hrp = char and char:FindFirstChild("HumanoidRootPart")
								hum = char and char:FindFirstChildOfClass("Humanoid")
								if not (hrp and hum and hum.Health > 0) or SPTS.tpBlocked() then SPTS.flyHoldUntil = 0 task.wait(0.2) continue end
							end
							hrp.AssemblyLinearVelocity = Vector3.zero
							local quickGo = quickOn()
							if quickGo then   -- QUICK KILL: straight onto the CFrame, no walking
								SPTS.moveTo("Hunt to target", hrp, spot, false)
							else
								SPTS.moveTo("Hunt to target", hrp, CFrame.lookAt(start, Vector3.new(spot.Position.X, start.Y, spot.Position.Z)), false)
								hum:MoveTo(spot.Position)
							end
							SPTS.flyHoldUntil = 0
							SPTS.coverOff()   -- (arrived: the fight is shown)
							SPTS.huntWalkUntil = quickGo and 0 or (os.clock() + 3)   -- (max 3 s of walking, then it fights anyway)
							cache, hits, lastHp, arrivedAt = nil, {}, nil, os.clock()
							newVisit()
						end
						-- look for targets (new ones spawn after kills)
						if not cache or os.clock() - cacheAt > SCAN_EVERY then
							cache, cacheAt = findTargets(target), os.clock()
							for _, b in ipairs(cache) do   -- (the biggest MaxHealth of this target: Quick Kill compares your damage with it)
								local mh = b.hum.MaxHealth
								if mh and mh > 0 and mh > (maxHpSeen[target.name] or 0) then maxHpSeen[target.name] = mh end
							end
						end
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
						if mode == "Strongest" and not UM.on() and not tested[target.name] and (pullChecked or not pulling()) then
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
						-- LEARN YOUR DAMAGE (0.5 s after a punch): the health the pulled NPCs lost. A kill only says "at least that much".
						if dmgPunch and os.clock() - dmgPunch.t >= 0.5 then
							local dp = dmgPunch
							dmgPunch = nil
							local fsNow = dp.fs
							if fsNow and fsNow > 0 then
								local trueDmg, lower = 0, 0
								for h, hp0 in pairs(dp.hp) do
									if h.Parent and h.Health > 0 then trueDmg = math.max(trueDmg, hp0 - h.Health)
									else lower = math.max(lower, hp0) end
								end
								local newRatio
								if trueDmg > 0 then newRatio = trueDmg / fsNow
								elseif lower > 0 and (not dmgPerFS or lower / fsNow > dmgPerFS) then newRatio = lower / fsNow end
								if newRatio and newRatio ~= dmgPerFS then
									dmgPerFS = newRatio
									if os.clock() - lastDmgSave > 10 then
										lastDmgSave = os.clock()
										pcall(Store.write, "hunt_dmg.json", HttpService:JSONEncode({ perFS = dmgPerFS }))
									end
									if os.clock() - lastDmgLog > 30 then
										lastDmgLog = os.clock()
										SPTS.log("info", ("Hunt damage: one Sphere Punch does %s%s at %s Fist"):format(
											SPTS.fmt(dmgPerFS * fsNow), trueDmg > 0 and "" or " or more", SPTS.fmt(fsNow)))
									end
								end
							end
						end
						-- UNDER THE MAP: 0.5 s after the punch - did it take 30% of their HP?
						if umPunch and os.clock() - umPunch.t >= 0.5 then
							local up = umPunch
							umPunch = nil
							if UM.on() and up.name == target.name and not UM.ok[up.name] then
								local best = 0
								for h, hp0 in pairs(up.hp) do
									local mh = (h.MaxHealth > 0) and h.MaxHealth or hp0
									local lost = (not h.Parent or h.Health <= 0) and 1 or math.max(hp0 - h.Health, 0) / math.max(mh, 1)
									if lost > best then best = lost end
								end
								local fs = up.fs or sptsStat("FS") or 0
								if best >= UM.PCT then
									UM.ok[up.name], UM.fail[up.name], UM.zero[up.name] = { fs = fs, at = os.time() }, nil, nil
									UM.save()
									UM.apply()
									SPTS.log("hunt", ("Under the Map: one punch took %d%% of %s's HP - hunting it from under the map now"):format(math.floor(best * 100), up.name))
								elseif best > 0 or (UM.zero[up.name] or 0) >= 3 then
									-- (Sinstick: under 10% no longer sends you to train - it keeps fighting from under the map, just slower)
									UM.ok[up.name], UM.fail[up.name], UM.zero[up.name] = { fs = fs, at = os.time(), pct = best }, nil, nil
									UM.save()
									SPTS.log("hunt", ("Under the Map: one punch takes %d%% of %s's HP - fighting it from under the map anyway (slower)"):format(
										math.floor(best * 100), up.name))
								else
									UM.zero[up.name] = (UM.zero[up.name] or 0) + 1   -- (no damage at all: the punch may not have landed, tries again)
								end
							end
						end
						-- QUICK KILL did not kill them all within 1.6 s: the normal fight for the rest of this visit
						if quickAt and os.clock() - quickAt > 1.6 then
							quickAt = nil
							if pulled > 0 then
								quickFailed = true
								SPTS.log("hunt", "Quick Kill: not dead after one punch - fighting normally here")
							end
						end
						-- press R
						if pulled > 0 then
							local quick = quickOn()
							local gap = quick and (rEvery() + 0.02) or (SPTS.rGap or rEvery())
							if os.clock() - lastR >= gap and (quick or os.clock() >= (SPTS.huntWalkUntil or 0)) then
								lastR = os.clock()
								-- NOT A ROBOT RHYTHM: the next punch comes 0.05 - 0.45 s after the cooldown (random), and now and then
								-- (about 1 punch in 25) there's a short pause of 1.5 - 4 s, like a person would have
								SPTS.rGap = rEvery() + 0.05 + math.random() * 0.4
								if not quick and math.random(1, 25) == 1 then SPTS.rGap = SPTS.rGap + 1.5 + math.random() * 2.5 end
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
								-- (remember the stack's health: 0.5 s later it tells how hard the punch hit)
								dmgPunch = { t = os.clock(), fs = sptsStat("FS"), hp = {} }
								for _, h in ipairs(lastStack) do dmgPunch.hp[h] = h.Health end
								if quick then
									quickUsed = true
									quickAt = quickAt or os.clock()
									if not quickLogged then
										quickLogged = true
										SPTS.log("hunt", ("Quick Kill at %s: one Sphere Punch (about %s damage, they have %s HP)"):format(
											target.name, SPTS.fmt((dmgPerFS or 0) * (dmgPunch.fs or 0)), SPTS.fmt(maxHpSeen[target.name] or 0)))
									end
								end
								if UM.on() and not UM.ok[target.name] and not umPunch then   -- Under the Map: measure how much of their HP this punch takes
									umPunch = { t = os.clock(), name = target.name, fs = sptsStat("FS"), hp = {} }
									for _, b in ipairs(cache or {}) do
										if b.hum.Parent and b.hum.Health > 0 and (not aimPos or (b.root.Position - aimPos).Magnitude < 30) then
											umPunch.hp[b.hum] = b.hum.Health
										end
									end
								end
								task.spawn(punchAt, aimPos)
							end
							FX.Status.set("hunt", ("Fighting %s - %d %s, %d killed"):format(target.name, pulled, pulling() and "pulled" or "near (punched where they are)", kills))
						elseif os.clock() - lastKillAt < 3 and os.clock() - lastKillAt > (quickUsed and 0.12 or 0.8) then
							-- just cleared every one here
							readyAt[target.name] = lastKillAt + SPTS.respawnWait
							if mode == "single" or mode == "Strongest" then
								away = true
								awayUntil = lastKillAt + SPTS.respawnWait
								SPTS.huntActive = false
								if SPTS.coverHome then SPTS.coverHome() end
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
						-- dead: respawn and go back (no death lock)
						-- (a death somewhere else - e.g. Death Grind in a BT area while the targets respawn - is not the target's fault)
						local diedHere = hrp and (hrp.Position - target.cf.Position).Magnitude <= AREA_LEASH
						if hum and hum.Health <= 0 and not deadNow and not diedHere then
							deadNow = true
						end
						if hum and hum.Health <= 0 and not deadNow then
							deadNow = true
							deathsInRow = deathsInRow + 1
							if SPTS.coverFallback then SPTS.coverFallback() end   -- (died: the black screen goes away after a moment)
							hits, lastHp = {}, nil
							-- (no death lock: after respawning it goes back to the target)
							SPTS.log("death", ("Died at %s - respawning, then back"):format(target.name))
							deathsInRow = 0
							away, healing = false, false
							test = nil
							if mode ~= "single" and mode ~= "Strongest" then moveOn("Died at " .. target.name) end   -- (single / Strongest: back to the same target after respawning)
						end
						FX.Status.set("hunt", "Waiting: respawning")
					end
					if hum and hum.Health > 0 then deadNow = false end
					task.wait(quickOn() and 0.03 or 0.1)
				end
				if frameConn then frameConn:Disconnect() end
				if my == runId then
					SPTS.huntActive = false
					if SPTS.coverHome then SPTS.coverHome() end
				end
			end)
		end,
	}
	-- (the packs code sits in its own do-block so its locals don't count towards Luau's 200-local limit; these are shared)
	local shards, hideScreens, packRow, amountRow, packToggle, openOnceRow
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
	SPTS.getShards = function() return shards end
	local packOn, packRun = false, 0
	local waitingResult = nil    -- text of the open that is waiting for its result (for the Logs)

	-------------------------------------------------- CARD POPUP: shows the cards you got after a roll / auto roll (its own small ScreenGui, never sends anything)
	local showCards = (function()
		local popGui = Instance.new("ScreenGui")
		popGui.Name = "WORSTCardPopup"
		popGui.ResetOnSpawn = false
		popGui.IgnoreGuiInset = true
		popGui.DisplayOrder = 2147483646
		popGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		popGui.Parent = record.guiHome or gui.Parent
		task.spawn(function()
			while alive do task.wait(1) end
			pcall(function() popGui:Destroy() end)
		end)
		local function corner(o, r) local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, r) c.Parent = o return c end
		local function lbl(par, props)
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency = 1
			l.Font = Enum.Font.GothamBold
			l.TextColor3 = Color3.new(1, 1, 1)
			for k, v in pairs(props) do l[k] = v end
			l.Parent = par
			return l
		end
	---------------------------------------------------------------- rarity colours
	local RARITY = {
		common = Color3.fromRGB(176, 176, 186), uncommon = Color3.fromRGB(96, 206, 118), rare = Color3.fromRGB(72, 146, 255),
		epic = Color3.fromRGB(176, 96, 255), legendary = Color3.fromRGB(255, 196, 56), mythic = Color3.fromRGB(255, 84, 96),
		exclusive = Color3.fromRGB(255, 120, 200), secret = Color3.fromRGB(80, 235, 235),
	}
	local function rarityColor(name)
		local k = tostring(name or ""):lower()
		if RARITY[k] then return RARITY[k] end
		local h = 0
		for i = 1, #k do h = (h * 31 + k:byte(i)) % 360 end   -- an unknown rarity name gets its own steady colour
		return Color3.fromHSV(h / 360, 0.6, 1)
	end

	---------------------------------------------------------------- layouts (from your drawings)
	local STAGE_W, STAGE_H = 800, 550

	-- my own layout: cards in neat centred rows. { centre x, centre y, width, height, rotation }
	local function layoutFor(n)
		local cw, ch, gap, per
		if n == 1 then cw, ch, gap, per = 230, 330, 20, 1
		elseif n == 2 then cw, ch, gap, per = 200, 290, 28, 2
		elseif n == 3 then cw, ch, gap, per = 190, 275, 26, 3
		elseif n <= 5 then cw, ch, gap, per = 150, 218, 18, n
		elseif n <= 10 then cw, ch, gap, per = 126, 182, 14, math.ceil(n / 2)
		else cw, ch, gap, per = 108, 156, 12, 6 end
		local rows = math.ceil(n / per)
		local out = {}
		local base = math.floor(n / rows)   -- rows are balanced, so 9 = 5 + 4
		local extra = n - base * rows
		local idx = 0
		for r = 0, rows - 1 do
			local count = base + ((r < extra) and 1 or 0)
			for c = 0, count - 1 do
				idx = idx + 1
				local x = STAGE_W / 2 + (c - (count - 1) / 2) * (cw + gap)
				local y = STAGE_H / 2 + (r - (rows - 1) / 2) * (ch + gap)
				if n == 3 and c == 1 then y = y - 14 end   -- the middle card of x3 sits a little higher
				out[idx] = { x, y, cw, ch, 0 }
			end
		end
		return out
	end

	---------------------------------------------------------------- the popup
	local current = nil     -- { frame, token }
	local token = 0


	local function imageFor(info)
		if type(info) ~= "table" then return nil end
		for _, k in ipairs({ "Image", "Icon", "Thumbnail", "ImageId", "Picture" }) do
			local v = info[k]
			if type(v) == "number" then return "rbxassetid://" .. v end
			if type(v) == "string" and v ~= "" then
				if v:find("rbxasset") or v:find("http") then return v end
				if tonumber(v) then return "rbxassetid://" .. v end
			end
		end
		return nil
	end

	-- one card: picture box on top, name, rarity tag, x-amount badge
	local function makeCard(parent, item, slot)
		local w, h = slot[3], slot[4]
		local col = rarityColor(item.rarity)
		local card = Instance.new("Frame")
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Size = UDim2.fromOffset(w, h)
		card.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
		card.BorderSizePixel = 0
		corner(card, math.floor(w * 0.08))
		local st = Instance.new("UIStroke")
		st.Color = col
		st.Thickness = 2.5
		st.Parent = card
		local g = Instance.new("UIGradient")
		g.Rotation = 90
		g.Color = ColorSequence.new(col:Lerp(Color3.fromRGB(18, 18, 24), 0.7), Color3.fromRGB(18, 18, 24))
		g.Parent = card

		local art = Instance.new("Frame")
		art.Position = UDim2.fromOffset(8, 8)
		art.Size = UDim2.new(1, -16, 0.6, 0)
		art.BackgroundColor3 = col:Lerp(Color3.new(0, 0, 0), 0.7)
		art.BorderSizePixel = 0
		art.Parent = card
		corner(art, math.floor(w * 0.06))
		if item.image then
			local pic = Instance.new("ImageLabel")
			pic.BackgroundTransparency = 1
			pic.Image = item.image
			pic.ScaleType = Enum.ScaleType.Fit
			pic.Size = UDim2.fromScale(0.9, 0.9)
			pic.AnchorPoint = Vector2.new(0.5, 0.5)
			pic.Position = UDim2.fromScale(0.5, 0.5)
			pic.Parent = art
		else
			lbl(art, { Text = string.upper(string.sub(item.name, 1, 1)), TextSize = math.floor(h * 0.3), TextColor3 = col,
				TextTransparency = 0.25, Size = UDim2.fromScale(1, 1) })
		end

		local nameSize = math.clamp(math.floor(w * 0.105), 11, 24)
		lbl(card, { Text = item.name, TextSize = nameSize, TextWrapped = true,
			Position = UDim2.new(0, 6, 0.63, 0), Size = UDim2.new(1, -12, 0.2, 0) })
		local tag = Instance.new("Frame")
		tag.AnchorPoint = Vector2.new(0.5, 1)
		tag.Position = UDim2.new(0.5, 0, 1, -9)
		tag.Size = UDim2.new(0.72, 0, 0.1, 0)
		tag.BackgroundColor3 = col
		tag.BorderSizePixel = 0
		tag.Parent = card
		corner(tag, 99)
		lbl(tag, { Text = string.upper(item.rarity), TextSize = math.clamp(math.floor(w * 0.085), 9, 18), TextColor3 = Color3.fromRGB(12, 12, 14),
			Size = UDim2.fromScale(1, 1) })

		if (item.qty or 1) > 1 then
			local b = Instance.new("Frame")
			b.AnchorPoint = Vector2.new(1, 0)
			b.Position = UDim2.new(1, -12, 0, 12)
			b.Size = UDim2.fromOffset(math.max(38, w * 0.3), math.max(24, w * 0.18))
			b.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
			b.BorderSizePixel = 0
			b.Parent = card
			corner(b, 99)
			local bs = Instance.new("UIStroke")
			bs.Color = col
			bs.Thickness = 1.5
			bs.Parent = b
			lbl(b, { Text = "x" .. tostring(item.qty), TextSize = math.clamp(math.floor(w * 0.1), 12, 22), Size = UDim2.fromScale(1, 1) })
		end
		card.Parent = parent
		return card
	end

	local function closePopup(fade)
		local cur = current
		if not cur then return end
		current = nil
		local f = cur.frame
		if fade then
			TweenService:Create(f, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
			for _, d in ipairs(f:GetDescendants()) do
				if d:IsA("Frame") or d:IsA("TextButton") then pcall(function() TweenService:Create(d, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play() end) end
			end
			task.delay(0.28, function() pcall(function() f:Destroy() end) end)
		else
			pcall(function() f:Destroy() end)
		end
	end

	-- items = { { name = "...", rarity = "...", qty = 1, image = nil }, ... }
	local function showCards(items, title)
		if not alive or #items == 0 then return end
		closePopup(false)
		token = token + 1
		local my = token

		local back = Instance.new("TextButton")   -- full-screen backdrop: a tap closes it
		back.Name = "CardPopup"
		back.Size = UDim2.fromScale(1, 1)
		back.BackgroundColor3 = Color3.new(0, 0, 0)
		back.BackgroundTransparency = 1
		back.Text = ""
		back.AutoButtonColor = false
		back.ZIndex = 5
		back.Parent = popGui
		TweenService:Create(back, TweenInfo.new(0.25), { BackgroundTransparency = 0.38 }):Play()
		current = { frame = back }
		back.MouseButton1Click:Connect(function() if current and current.frame == back then closePopup(true) end end)

		local stage = Instance.new("Frame")
		stage.AnchorPoint = Vector2.new(0.5, 0.5)
		stage.Position = UDim2.fromScale(0.5, 0.52)
		stage.Size = UDim2.fromOffset(STAGE_W, STAGE_H)
		stage.BackgroundTransparency = 1
		stage.ZIndex = 6
		stage.Parent = back
		local scale = Instance.new("UIScale")
		scale.Parent = stage
		local function fit()
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
			scale.Scale = math.clamp(math.min(vp.X * 0.92 / STAGE_W, vp.Y * 0.82 / STAGE_H), 0.3, 1.4)
		end
		fit()
		local cam = workspace.CurrentCamera
		if cam then connect(cam:GetPropertyChangedSignal("ViewportSize"), fit) end

		local head = lbl(back, { Text = title or ("You got " .. #items .. (#items == 1 and " card" or " cards")), TextSize = 30,
			AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.04), Size = UDim2.new(0.8, 0, 0, 40), ZIndex = 7 })
		head.TextTransparency = 1
		TweenService:Create(head, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
		local hint = lbl(back, { Text = "Tap anywhere to close", TextSize = 16, TextColor3 = Color3.fromRGB(190, 190, 195), Font = Enum.Font.Gotham,
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.97), Size = UDim2.new(0.8, 0, 0, 24), ZIndex = 7 })

		local slots = layoutFor(#items)
		for i, item in ipairs(items) do
			local slot = slots[i]
			if not slot then break end
			local card = makeCard(stage, item, slot)
			card.ZIndex = 7
			for _, d in ipairs(card:GetDescendants()) do if d:IsA("GuiObject") then d.ZIndex = 8 end end
			local cs = Instance.new("UIScale")
			cs.Scale = 0
			cs.Parent = card
			card.Position = UDim2.fromOffset(STAGE_W / 2, STAGE_H / 2)   -- all cards start in the middle and fly out
			card.Rotation = slot[5] + 40
			task.delay((i - 1) * 0.07, function()
				if not alive or my ~= token then return end
				local info = TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				TweenService:Create(card, info, { Position = UDim2.fromOffset(slot[1], slot[2]), Rotation = slot[5] }):Play()
				TweenService:Create(cs, info, { Scale = 1 }):Play()
			end)
		end

		local holdSeconds = SPTS.cardHold or 6
		if holdSeconds > 0 then
			task.delay(holdSeconds + #items * 0.07, function()
				if alive and my == token and current and current.frame == back then closePopup(true) end
			end)
		end
	end


		return showCards
	end)()

	SPTS.cardPopup = true
	SPTS.cardHold = 6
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
				if #parts > 0 then SPTS.log("buy", (waitingResult or "Pack") .. " -> " .. table.concat(parts, ", ")) end
				if SPTS.cardPopup then
					local cards = {}
					for _, it in ipairs(data[2]) do
						local info = type(it) == "table" and it[2]
						if type(info) == "table" then
							cards[#cards + 1] = { name = tostring(info.Name or it[1] or "?"), rarity = tostring(info.Rarity or "Common"),
								qty = tonumber(info.Quantity) or 1,
								image = (type(info.Image) == "string" and info.Image ~= "" and info.Image) or (type(info.Image) == "number" and ("rbxassetid://" .. info.Image)) or nil }
						end
					end
					if #cards > 0 then
						local n = #cards
						pcall(showCards, cards, (waitingResult and (waitingResult .. "  -  ") or "") .. n .. (n == 1 and " card" or " cards"))
					end
				end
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
		if shards == nil then return ("Shards: unknown yet (learned on your next kill)  ·  x%d needs %s"):format(pickAmount, SPTS.fmt(need)) end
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
			packOn = v == true and SPTS.SPECIAL   -- (Shop tab = Special only)
			packRun = packRun + 1
			if not packOn then FX.Status.set("packs", nil) return end
			local my = packRun
			task.spawn(function()
				while packOn and alive and my == packRun do
					local need = pickPack.cost * pickAmount
					-- (the shop's answer also tells your shards - used until the game sends its own shard message)
					if shards == nil and tonumber(SPTS.shopShards) then shards = tonumber(SPTS.shopShards) end
					if shards == nil then
						-- shards unknown yet: NOTHING is sent (no test opens - a server sees those as buying without the money)
						FX.Status.set("packs", "Waiting to learn your shard count (after your next kill)")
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
	openOnceRow = {
		-- BUTTON "Open Pack": opens the picked pack ONE time (the Auto Open Packs toggle keeps opening)
		type = "button", name = "Open Pack", icon = GAME_ICONS.money, btnText = "Open", noSave = true,
		desc = "Opens the picked pack (and the Open amount) one time only. Needs enough shards.",
		run = function()
			if shards == nil and tonumber(SPTS.shopShards) then shards = tonumber(SPTS.shopShards) end
			local need = pickPack.cost * pickAmount
			-- (same rule as Auto Open Packs: shards unknown = nothing is sent - an open without the money looks bad to the server)
			if shards == nil then error("shards not known yet (they show after your next kill)") end
			if shards < need then error(("not enough shards (%s / %s)"):format(SPTS.fmt(shards), SPTS.fmt(need))) end
			if not openPack(pickPack, pickAmount) then error("couldn't find the game's RemoteEvent") end
			return true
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

	local huntPicked = {}   -- the ticked targets (name -> true)
	local targetRow = {
		-- DROPDOWN "Target" (tick up to 5): nothing ticked = Strongest, one NPC, several NPCs (like ALL, but only the ticked ones,
		-- weakest first), or ALL (every NPC, weakest first)
		type = "dropdown", name = "Target", icon = GAME_ICONS.fistPin, options = TARGET_OPTIONS, width = 220,
		multi = true, picked = huntPicked, clearOption = "Strongest", emptyText = "Strongest", maxPicked = 5,
		desc = "Tick up to 5. Strongest (nothing ticked: only the strongest you can beat), one NPC, several NPCs (weakest first, only the ticked ones) or ALL.",
		onMax = function() SPTS.log("hunt", "Target: 5 is the most you can tick") end,
		callback = function(opt)
			if opt == "ALL" and huntPicked.ALL then   -- ALL stands alone
				for k in pairs(huntPicked) do if k ~= "ALL" then huntPicked[k] = nil end end
			elseif opt and opt ~= "ALL" and opt ~= "Strongest" and huntPicked[opt] then
				huntPicked.ALL = nil
			end
			local list = {}
			for _, n in ipairs(TARGET_NAMES) do if huntPicked[n] then list[#list + 1] = n end end   -- (weakest first)
			if huntPicked.ALL then
				mode = "ALL"
			elseif #list == 0 then
				mode = "Strongest"
			elseif #list == 1 then
				mode, target = "single", TARGET_BY[list[1]] or target
			else
				mode, picks = "Multiple", list
			end
			if on and opt then SPTS.log("hunt", "Target changed: " .. (huntPicked.ALL and "ALL" or (#list > 0 and table.concat(list, ", ") or "Strongest"))) end
		end,
	}

	-- details: kills this session per NPC, and the ALL results
	-- SLIDER "Respawn Wait": seconds you train after clearing a target before going back to it (every mode), 15 s - 5 min, steps of 5 s
	local pullRow = {
		-- TOGGLE "Pull enemies": pull the NPCs to you and hold them (OFF = punch them where they stand)
		-- SAVED: a saved ON comes back by itself, on every server version.
		type = "toggle", name = "Pull enemies", icon = "🧲", default = false,
		desc = "RISKY - may get you banned. ON: pulls the NPCs to you and holds them there. OFF: punches them where they stand.",
		callback = function(v)
			SPTS.pullEnemies = v == true
		end,
	}
	SPTS.pullRow = pullRow
	local dontDieRow = {
		type = "toggle", name = "Hidden", icon = "🕳", default = false,
		desc = "Special only (the accounts in SPECIAL_IDS). ON: every NPC is hunted from a spot under the map right away (they spawn but can't hit you) and is always PULLED down to you (Pull enemies is used automatically - the ban risk that comes with it applies). No Total Power minimum, no test fight at the normal spot.",
		callback = function(v)
			SPTS.dontDie = v == true and SPTS.UM_OK == true
			UM.apply()
			if on then SPTS.log("hunt", "Under the Map " .. (SPTS.dontDie and "ON" or "OFF")) end
		end,
	}
	SPTS.huntEntry = entry   -- (used to switch Auto Kill off when the Hunt key runs out)
	local respawnRow = {
		type = "slider", name = "Respawn Wait", icon = "⏳", min = 10, max = 300, default = RESPAWN, step = 1, suffix = " s",
		stops = (function() local t = { 10, 11, 12, 13, 14, 15 } for v = 20, 300, 5 do t[#t + 1] = v end return t end)(),
		desc = "After clearing a target, trains this long before going back to it (10 s to 5 minutes: 1 s steps up to 15 s, then 5 s steps).",
		format = function(v)
			v = math.floor(v)
			if v < 60 then return v .. " s" end
			return ("%dm %02ds"):format(v // 60, v % 60)
		end,
		callback = function(v) SPTS.respawnWait = math.max(tonumber(v) or RESPAWN, 10) end,
	}
	local killInfo = { type = "info", name = "Kill Details", icon = "📊", noSave = true, desc = "No kills yet this session." }
	-- BUTTON "Reset Fear": forgets every "too tough" mark so Hunt goes back to them now
	local fearRow = {
		type = "button", name = "Reset Fear", icon = "😨", btnText = "Reset", noSave = true,
		desc = "Forgets the NPCs marked \"Too Tough\" (damage test), so Hunt goes back to them now.",
		run = function()
			local n = 0
			for name, r in pairs(results) do
				if type(r) == "table" and r.status == "no" then results[name] = nil n = n + 1 end
			end
			for name in pairs(tough) do tough[name] = nil n = n + 1 end
			saveResults()
			saveTough()
			SPTS.log("hunt", ("Reset Fear: forgot %d NPC%s you died at / couldn't hurt - Hunt goes back to them now."):format(n, n == 1 and "" or "s"))
			return true
		end,
	}
	-- TOGGLE "Spam Sphere": sends the Sphere Punch again and again (every cooldown) toward where you face, with or without an NPC
	local spamRun = false
	local function startSpam()
		if spamRun then return end
		spamRun = true
		task.spawn(function()
			while alive and SPTS.spamSphere do
				pcall(function()
					local char = player.Character
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hrp and hum and hum.Health > 0 and SPTS.idleLeft() <= 0 and not SPTS.tpBlocked() then
						punchAt(hrp.Position + hrp.CFrame.LookVector * 40)
					end
				end)
				task.wait(rEvery() + 0.02)
			end
			spamRun = false
		end)
	end
	local spamRow = {
		type = "toggle", name = "Spam Sphere", icon = "💥", default = false,
		desc = "Sends the Sphere Punch again and again (every cooldown) in front of you, even when there is no NPC. Saved like the other toggles: if it was on, it is on again after you execute.",
		callback = function(v)
			SPTS.spamSphere = v == true
			if SPTS.spamSphere then startSpam() end
			SPTS.log("hunt", "Spam Sphere " .. (SPTS.spamSphere and "ON" or "OFF"))
		end,
	}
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
	local popupRow = {
		-- TOGGLE "Show Card Popup": pops up the cards you got after each roll / auto roll
		type = "toggle", name = "Show Card Popup", icon = "🃏", default = true,
		desc = "Shows the cards you got after each roll or Auto Open (x1 one card, x3 three, x9 nine). Tap the popup to close it.",
		callback = function(v) SPTS.cardPopup = v == true end,
	}
	local HOLD_OPTS = { "3 s", "6 s", "10 s", "Until I tap" }
	local HOLD_VAL = { ["3 s"] = 3, ["6 s"] = 6, ["10 s"] = 10, ["Until I tap"] = 0 }
	local popupHoldRow = {
		-- DROPDOWN "Popup Stays": how long the card popup stays on screen
		type = "dropdown", name = "Popup Stays", icon = "⏱", options = HOLD_OPTS, default = "6 s", width = 150,
		desc = "How long the card popup stays before it closes by itself.",
		callback = function(opt) SPTS.cardHold = HOLD_VAL[opt] or 6 end,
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

	local collClaimRow, equipBestRow   -- (the Collectibles code below sits in its own do-block, like the packs)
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
	--                     Items that come in versions (wings: Wing4_1, Wing4_2 ...) need the version you own as a 2nd value:
	--                     { "Claim_Collection_Reward", "Wing4", "Wing4_2" } (seen in a remote capture). The game answers with
	--                     "Collection_Claimed_Handler" { itemID = "Wing4" }. The hub tries the version you own first, then the others.
	--   Hunt Index set  : RemoteEvent:FireServer({ "Claim_SetItem_Reward", <set number> })    e.g. 2 = Gangster
	-- A Collection tile can be claimed when its ClaimBtn shows. The tiles are only numbered, so the item ID is found by the
	-- tile's name in the game's ReplicatedStorage.Modules.ItemConfig (Items[itemID].Name).
	-- A Hunt Index set can be claimed when it is complete (5/5), its Claim button shows and it isn't "Activated" yet.
	local SET_ID = { Bully = 1, Gangster = 2, Crusher = 3, Scarface = 4, ["The Bolt"] = 5, Primal = 6, Rogue = 7, Slayer = 8, Champion = 9, Overlord = 10 }
	local collClaimOn = true
	local collTried = {}
	local collWarned, collWarnedName = false, {}   -- (each "can't see / can't find" line is written once)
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
					map[(it.Name:gsub("^%s+", ""):gsub("%s+$", "")):lower()] = tostring(id):match("^(.-)_%d+$") or id   -- (Wing4_2 -> Wing4)
				end
			end
		end)
		if next(map) then nameToId = map end
		return map
	end
	local itemsCache
	local function itemsTable()
		if itemsCache then return itemsCache end
		pcall(function()
			local mod = game:GetService("ReplicatedStorage"):FindFirstChild("ItemConfig", true)
			local cfg = mod and require(mod)
			if cfg and type(cfg.Items) == "table" then itemsCache = cfg.Items end
		end)
		return itemsCache or {}
	end
	-- the versions of an item in the game's data: "Wing4" -> { "Wing4_1", "Wing4_2", ... } (empty = it has no versions)
	local variantCache = {}
	local function variantsOf(base)
		if variantCache[base] then return variantCache[base] end
		local pat = "^" .. base:gsub("%p", "%%%0") .. "_(%d+)$"
		local list = {}
		for id in pairs(itemsTable()) do
			local n = tostring(id):match(pat)
			if n then list[#list + 1] = { id = tostring(id), n = tonumber(n) } end
		end
		table.sort(list, function(x, y) return x.n < y.n end)
		local ids = {}
		for i, e in ipairs(list) do ids[i] = e.id end
		if next(itemsTable()) then variantCache[base] = ids end
		return ids
	end
	-- every item ID the game's own data of you mentions (inventory, equipped ...): { ["Wing4_2"] = true, ... } (empty if it can't be read)
	local function ownedSet()
		local out = {}
		local d
		pcall(function()
			local g = getrenv and getrenv()._G
			d = g and g.ClientPlrData
		end)
		if not d then pcall(function() d = _G.ClientPlrData end) end
		if type(d) ~= "table" then return out end
		local function scan(t, depth)
			if depth > 4 then return end
			local idf = t.itemID or t.ItemID
			if type(idf) == "string" then out[idf] = true end
			for k, v in pairs(t) do
				if type(k) == "string" and k:match("^%a+%d+_%d+$") and v then out[k] = true end
				if type(v) == "table" then scan(v, depth + 1)
				elseif type(v) == "string" and v:match("^%a+%d+_%d+$") then out[v] = true end
			end
		end
		pcall(scan, d, 0)
		return out
	end
	-- one try per check (every 5 s): the version you own first, then the others, lowest number first; after all of them it waits a minute
	local collState, collNames = {}, {}   -- base ID -> { i = next try, pauseUntil, last = the version sent last }
	local function tryClaimItem(remote, base, nm)
		local st = collState[base]
		if not st then st = { i = 1, pauseUntil = 0 } collState[base] = st end
		if os.clock() < st.pauseUntil then return end
		collNames[base] = nm
		local list = variantsOf(base)
		if #list == 0 then   -- no versions: the ID alone (armor ...)
			st.pauseUntil, st.last = os.clock() + 30, base
			pcall(function() remote:FireServer({ "Claim_Collection_Reward", base }) end)
			return
		end
		local own, order, seen = ownedSet(), {}, {}
		for _, v in ipairs(list) do if own[v] then order[#order + 1] = v seen[v] = true end end
		for _, v in ipairs(list) do if not seen[v] then order[#order + 1] = v end end
		if st.i > #order then st.i, st.pauseUntil = 1, os.clock() + 60 return end
		local v = order[st.i]
		st.i = st.i + 1
		st.last = v
		pcall(function() remote:FireServer({ "Claim_Collection_Reward", base, v }) end)
	end
	task.spawn(function()   -- the game's answer: the reward was claimed
		local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent") or game:GetService("ReplicatedStorage"):WaitForChild("RemoteEvent", 30)
		if not rem then return end
		connect(rem.OnClientEvent, function(d)
			if type(d) == "table" and d[1] == "Collection_Claimed_Handler" and type(d[2]) == "table" and d[2].itemID then
				local base = tostring(d[2].itemID)
				local st = collState[base]
				SPTS.log("quest", ("Claimed collection reward: %s%s"):format(collNames[base] or base,
					(st and st.last and st.last ~= base) and (" (" .. st.last .. ")") or ""))
				collState[base] = nil
			end
		end)
	end)
	local function claimCollections()
		local RS = game:GetService("ReplicatedStorage")
		local remote = RS:FindFirstChild("RemoteEvent")
		local sg = player.PlayerGui:FindFirstChild("ScreenGui")
		if not (remote and sg) then return end
		-- Collection tiles
		local coll = sg:FindFirstChild("CollectionFrame", true)
		local sf = coll and coll:FindFirstChild("Container_SF")
		if not sf and not collWarned then
			collWarned = true
			SPTS.log("info", "Auto Claim Collection can't see the Collection screen yet - open the game's MENU > Collection once.")
		end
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
						if id then
							tryClaimItem(remote, id, nm)
							task.wait(0.4)
						elseif not collWarnedName[nm] then
							collWarnedName[nm] = true
							SPTS.log("info", "Auto Claim Collection: couldn't find the item ID of \"" .. nm .. "\"")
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
			if collClaimOn and SPTS.SPECIAL then pcall(claimCollections) end   -- (Shop tab = Special only)
			task.wait(5)
		end
	end)
	-- TOGGLE "Auto Equip Best": presses the Inventory's "Equip Best" now and then every 5 minutes
	--   RemoteEvent:FireServer({ "InvRequest", "EquipBestEquipment_Request" })  -> the game answers "Inv_Handler" "EquipmentUpdated"
	local EQUIP_EVERY = 300
	local equipRun = 0
	equipBestRow = {
		type = "toggle", name = "Auto Equip Best", icon = "🛡", default = false,
		desc = "Presses Equip Best in your Inventory (wings, armor, presence) now, and again every 5 minutes.",
		callback = function(v)
			equipRun = equipRun + 1
			if not (v == true and SPTS.SPECIAL) then return end   -- (Shop tab = Special only)
			local my = equipRun
			task.spawn(function()
				while alive and equipRun == my do
					local rem = game:GetService("ReplicatedStorage"):FindFirstChild("RemoteEvent")
					if rem then pcall(function() rem:FireServer({ "InvRequest", "EquipBestEquipment_Request" }) end) end
					local t0 = os.clock()
					while alive and equipRun == my and os.clock() - t0 < EQUIP_EVERY do task.wait(1) end
				end
			end)
		end,
	}

	end   -- (collectibles)
	SPTS.ui = SPTS.ui or {}
	SPTS.ui.bully = entry
	-- lets Auto Quest point Auto Kill at a target ("Bully" for Defeat City Bully)
	SPTS.ui.setHuntTarget = function(name)
		local t = TARGET_BY[name]
		if not t or (t == target and mode == "single") then return end
		mode, target = "single", t
		for k in pairs(huntPicked) do huntPicked[k] = nil end
		huntPicked[name] = true
		if targetRow._refreshMulti then targetRow._refreshMulti() end
	end
	TAB_SCRIPTS.Hunt = { pages = {
		{ name = "Kill", entries = (function()
			local list = { targetRow, entry, pullRow }
			if SPTS.UM_OK then list[#list + 1] = dontDieRow end   -- Hidden: every Special account sees it (Sinstick)
			for _, e in ipairs({ respawnRow, fearRow, spamRow, killInfo, allInfo }) do list[#list + 1] = e end
			return list
		end)() },
	} }
	-- Trade + Collectibles live in the Shop tab now (built below)
	SPTS._shopTrade = { packRow, amountRow, packToggle, openOnceRow, hideRow, popupRow, popupHoldRow, tradeInfo }
	SPTS._shopColl = { collClaimRow, equipBestRow }   -- (the old text rows are replaced by the picture cards in the Shop tab)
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
		-- (only cards that can really be seen: not on a hidden page, not while the window is hidden or opening / closing)
		local function shown(o)
			local p = o.Parent
			while p and p ~= gui do
				if p:IsA("GuiObject") and not p.Visible then return false end
				p = p.Parent
			end
			return true
		end
		while alive do
			rot = (rot + 3) % 360
			if window.Visible and not SPTS.uiBusy then
				for gr in pairs(shines) do
					if not gr.Parent then shines[gr] = nil
					elseif shown(gr) then gr.Rotation = rot end
				end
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
				if tonumber(d[2].Shards) then shards = tonumber(d[2].Shards) SPTS.shopShards = shards end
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
		if SPTS.SPECIAL then askShop() end   -- (what you own + your Shards; Shop tab = Special only)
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
				if not shards or not SPTS.SPECIAL then return end   -- (Shop tab = Special only)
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
	-- the card helpers, shared with the SPTS Wiki tab below
	SPTS.kit = { txt = txt, pills = pills, grid = grid, clearGrid = clearGrid, fit = fit, cardFrame = cardFrame, lively = lively,
		slideSwap = slideSwap, squish = squish, statText = statText, statTotal = statTotal, items = items, RARITY = RARITY,
		GREEN = GREEN, GREY = GREY }
end
-- SPTS WIKI tab: everything in the game, read from the game's own data (so it updates itself), with a search.
--   ItemConfig.Items                     -> Items (pictures, stats, where you get them)
--   ClientDataStorage_Module:
--     FS_Training / BT_Training / PP_Training / BT_Weight / FS_Weight -> Training Spots
--     Quest_INFO / DailyandWeekliQuest_INFO / Unlocked_INFO            -> Quests, Skills
--     Lootbox_INFO / RollRNGPrice                                      -> Packs
--     Set_INFO / NPC_Area_INFO                                         -> Hunt
--   Ranks: the wiki's numbers (not in the game's data).
do
	local K = SPTS.kit or {}
	local RS = game:GetService("ReplicatedStorage")
	local fmt = SPTS.fmt
	local storage
	local function data()
		if not storage then pcall(function() storage = require(RS:FindFirstChild("ClientDataStorage_Module", true)) end) end
		return type(storage) == "table" and storage or {}
	end
	local function num(t) local n = {} for k in pairs(t or {}) do if tonumber(k) then n[#n + 1] = tonumber(k) end end table.sort(n) return n end
	local function get(t, i) return t and (t[i] or t[tostring(i)]) end
	local NEED_NAME = { FistStrength = "FS", BodyToughness = "BT", PsychicPower = "PP", MovementSpeed = "MS", JumpForce = "JF" }
	local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
	local GOLD, BLUE = Color3.fromRGB(255, 210, 90), Color3.fromRGB(120, 200, 255)
	local WHITE = Color3.new(1, 1, 1)
	local TYPE_LABEL = { Wing = "Wing", Armor = "Armor", Aura = "Presence" }
	-- PICTURES: the game's own icons (skills / ranks: picked with the Icon Picker; missing ones are looked up in your screens)
	local SKILL_ICON = {
		WalkRunToggle = "rbxassetid://135520584322894", Invisibility = "rbxassetid://128917204008147", AuraToggle = "rbxassetid://111169740371686",
		KillingIntentAura = "rbxassetid://70612865794319", BulletPunch = "rbxassetid://82633695624878", Punch = "rbxassetid://119493568351872",
		Dash = "rbxassetid://111574551858840", Teleport = "rbxassetid://91590909271309", SpherePunch = "rbxassetid://87670014073213",
		Weight = GAME_ICONS.legWeight, BTWeight = GAME_ICONS.chain, ["Fist Training2"] = GAME_ICONS.dumbbell,
	}
	-- RANKS (from the game's rank screen, RankEmblemFrame.RankNImgBtn): picture + power multiplier. F = Rank1 ... X = Rank10, XX = Rank11
	local RANK_ICON = {
		"rbxassetid://122130534612200", "rbxassetid://76732620282313", "rbxassetid://97443380435116", "rbxassetid://98180239500147",
		"rbxassetid://70872201541353", "rbxassetid://74473827977237", "rbxassetid://113249214528260", "rbxassetid://118021304616965",
		"rbxassetid://134413019171947", "rbxassetid://106719881214332", "rbxassetid://110375867012805", "rbxassetid://129476203823490",
		"rbxassetid://127612571042385", "rbxassetid://107505138182492", "rbxassetid://101883149199112", "rbxassetid://130033044222814",
		"rbxassetid://86023264195703", "rbxassetid://119287818038313", "rbxassetid://120270847738564", "rbxassetid://107774382768985",
		"rbxassetid://125998399030835", "rbxassetid://102413781271606",
	}
	local RANK_MULT = { "1.1", "1.2", "1.3", "1.4", "1.6", "1.8", "2", "2.2", "2.4" }   -- (10+ = 2.8; read live from the screen when possible)
	-- letter, Total Power, alive time (the wiki's numbers - not in the game's data). nil = nobody knows yet
	local RANK_REQ = { { "F" }, { "E", 100, 300 }, { "D", 1e3, 300 }, { "C", 10e3, 600 }, { "B", 100e3, 600 }, { "A", 1e6, 3600 },
		{ "S", 10e6, 8 * 3600 }, { "SS", 100e6, 16 * 3600 }, { "SSS", 1e9, 24 * 3600 }, { "X", 100e9, 48 * 3600 }, { "XX" } }
	local function rankName(i) return RANK_REQ[i] and RANK_REQ[i][1] or ("#" .. i) end
	local function rankMult(i)
		local pg = player:FindFirstChild("PlayerGui")
		local b = pg and pg:FindFirstChild("Rank" .. i .. "ImgBtn", true)
		local t = b and b:FindFirstChild("PowerMulti_Txt")
		local m = t and t.Text:match("[%d%.]+")
		return m or RANK_MULT[i] or "2.8"
	end
	local function hms(sec)
		sec = math.floor(sec or 0)
		local d, h, m = sec // 86400, (sec % 86400) // 3600, (sec % 3600) // 60
		if d > 0 then return ("%dd %dh"):format(d, h) end
		if h > 0 then return ("%dh %dm"):format(h, m) end
		return ("%dm %ds"):format(m, sec % 60)
	end
	-- a picture inside an object of the game's screens with that name (or nil)
	local function screenIcon(name)
		local pg = player:FindFirstChild("PlayerGui")
		local o = pg and pg:FindFirstChild(name, true)
		if not o then return nil end
		if (o:IsA("ImageLabel") or o:IsA("ImageButton")) and o.Image ~= "" then return o.Image end
		local im = o:FindFirstChildWhichIsA("ImageLabel", true) or o:FindFirstChildWhichIsA("ImageButton", true)
		return (im and im.Image ~= "") and im.Image or nil
	end
	local CAT_ICON = { Fist = GAME_ICONS.fist, Body = GAME_ICONS.bt, Psychic = GAME_ICONS.pp }
	local WEAR = { Armor = "Wear: 100M BT", Aura = "Wear: 1B PP", Wing = "Wear: 10M FS" }
	local ITEM_WHAT   -- (filled in further down, next to the guide cards)
	pcall(function()
		local sc = require(RS:FindFirstChild("ItemShopConfig", true))
		if type(sc) == "table" and type(sc.WearRequirement) == "table" then WEAR = sc.WearRequirement end
	end)
	-- detail lines for the pop-up: { text, colour }
	local function D(...) local t = {} for _, x in ipairs({ ... }) do if x and x[1] and x[1] ~= "" then t[#t + 1] = x end end return t end
	-- WIKI EXPLANATIONS (Training Spots). Only from: the game's own data, the SPTS wiki (superpowertrainingsimulator.wiki)
	-- and what we tested with the hub. Same order as SPTS.SPOTS.
	local SPOT_INFO = {
		Fist = {
			{ name = "Rock", where = "In the park next to spawn, Sath and the Safe Zone",
				what = "A big white boulder. Punch it (standing on it works too). The only Fist Strength area you can use without flying.",
				tip = "It's next to the Safe Zone, so other players may farm kills here." },
			{ name = "Crystal", where = "On a cloud above the Tornado",
				what = "A blue glowing crystal. You need Fly to reach it.",
				tip = "Fly unlocks at 10K Jump Force and 10K Psychic Power." },
			{ name = "Blue God Star", where = "In the sky, about as high as the Floating Zen Temple",
				what = "The first and smallest God Star. Hard to see in the day (it's sky-coloured), it glows blue at night.",
				tip = "Hitting a God Star below its requirement costs health and gives nothing." },
			{ name = "Green God Star", where = "High in the sky above the Iceberg",
				what = "A bigger star with rings around it - easier to spot.",
				tip = "Hitting a God Star below its requirement costs health and gives nothing." },
			{ name = "Red God Star", where = "The highest point of the map, above the centre",
				what = "A huge star you can walk on - the strongest Fist Strength area.",
				tip = "After this one, keep training Fist Strength with the dumbbells (Fist Weight)." },
		},
		Body = {
			{ name = "Ice Bath", where = "City Port (a long brick warehouse - you reach it during the first quests with Sath)",
				what = "A pool full of ice blocks. The first Body Toughness area." },
			{ name = "Fire Bath", where = "City Port, next to the Ice Bath", what = "A stone basin of flames." },
			{ name = "Iceberg", where = "A pointed iceberg in the sea", what = "You train inside it - go in through the opening at the bottom." },
			{ name = "Tornado", where = "On a tall rock pillar in the sea, under a dark cloud",
				what = "A huge tornado. The Crystal (Fist Strength) floats on the cloud above it." },
			{ name = "Volcano", where = "A dark volcano with lava at the top", what = "You train inside - go in through the gap in the rocks." },
			{ name = "Hell Fire Pit", where = "Devil's Secret Training Area (behind the global leaderboards, green door under a wooden porch)",
				what = "A red room full of green smoke." },
			{ name = "Green Acid Pool", where = "Devil's Secret Training Area", what = "A room with a glowing green acid floor." },
			{ name = "Red Acid Pool", where = "Devil's Secret Training Area", what = "A red room with glowing red acid - the strongest Body Toughness area.",
				tip = "After this one, keep training Body Toughness with Body Chains." },
		},
		Psychic = {
			{ name = "First Lawn", where = "Zen Temple, right of the waterfall", what = "A small grass lawn with a tree." },
			{ name = "Second Lawn", where = "Zen Temple, left of the waterfall", what = "A grass lawn with a tree." },
			{ name = "Bridge", where = "Zen Temple, above the waterfall", what = "The red wooden bridge over the waterfall." },
			{ name = "Waterfall", where = "Zen Temple, the middle", what = "The glowing waterfall - you stand inside it." },
			{ name = "Spirit Lantern", where = "Zen Temple, right of the bridge", what = "A lawn under a tree with a small glowing lantern." },
			{ name = "Yin Yang Lawn", where = "Zen Temple, left of the bridge", what = "A lawn under a big tree with a yin-yang sign on the ground." },
			{ name = "Life Tree", where = "Zen Temple, above the Spirit Lantern", what = "A tree with glowing golden leaves." },
			{ name = "Mind Moai", where = "Zen Temple, above the Yin Yang Lawn", what = "A lawn with a small stone head that glows purple." },
			{ name = "Spirit Gate", where = "Zen Temple, the top", what = "The red gate with a glowing circle in the middle." },
			{ name = "Crescent Moon", where = "Behind and above the Spirit Gate", what = "A large crescent moon with glowing rings - the strongest Psychic Power spot.",
				note = "The wiki says 15Oc PP opens it; the hub uses 150Oc." },
		},
	}
	-- leg weights: what the wiki says (the hub's own numbers don't match these yet)
	local LEG_WIKI = { ["100 LB"] = { "x2", "100 MS / about 9K JF" }, ["1 TON"] = { "x5", "4.5K MS / about 207.5K JF" },
		["10 TON"] = { "x10", "565.8K MS / about 2M JF" }, ["100 TON"] = { "x20", "4.67M MS / about 12M JF" } }
	-- the guide card at the top of the Training Spots page (one per filter)
	local function bullets(t, list, col) for _, x in ipairs(list) do t[#t + 1] = { "  • " .. x, col } end return t end
	local GUIDE = { Training = {
		All = { cat = "Guide", title = "How training works", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.alert,
			lines = "Gains, areas, and the order to train in", extra = "From the game's data, the SPTS wiki and our own tests",
			details = bullets({
				{ "Gains: Every training tick gives one gain: your stat multiplier × the area's multiplier (× your Presence bonus).", WHITE },
				{ "Areas: Most areas only work once your stat is high enough. Train in the best one you can use.", WHITE },
				{ "Order:", WHITE } }, {
				"First Main Quests near spawn: the Rock and the leg weights",
				"Body Toughness at the Ice Bath and Fire Bath (City Port)",
				"10K Jump Force + 10K Psychic Power: Fly - opens the Crystal, the Zen Temple and the sky",
				"Then the God Stars, the Devil's Secret Training Area and the Zen Temple as you grow",
				"After the last areas: dumbbells for Fist Strength, chains for Body Toughness" }, K.GREEN) },
		Fist = { cat = "Guide", title = "Fist Strength", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.fist,
			lines = "Punch damage. Train by punching.", extra = "Areas multiply every punch",
			details = D({ "What it does: The damage of your punches and energy attacks.", WHITE },
				{ "Train: Punch. Punching thin air gives x1; an area multiplies that.", WHITE },
				{ "Areas: Punch the object (standing on the Rock works too).", WHITE },
				{ "Careful: Hitting a God Star below its requirement costs health and gives nothing.", Color3.fromRGB(255, 120, 120) },
				{ "Fighting: Body Toughness blocks punches. 10x their BT in Fist Strength can kill in one hit.", C.sub },
				{ "After the Red God Star: The dumbbells (Fist Weight) - they work anywhere.", K.GREEN }) },
		Body = { cat = "Guide", title = "Body Toughness", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.bt,
			lines = "Max health + defence. Push-ups or dangerous areas.", extra = "Areas hurt you until your BT is high enough",
			details = D({ "What it does: Your max health and your defence against punches.", WHITE },
				{ "Train: Push-ups, or standing in a dangerous area (much faster).", WHITE },
				{ "Speed: An area gives a gain about every 1.25 s (push-ups: 0.72 s) - the multiplier more than makes up for it.", WHITE },
				{ "Damage: Below an area's requirement it hurts you. From about 1/20 of it you already gain BT (with heavy damage). About 4x the requirement is safe to AFK.", Color3.fromRGB(255, 120, 120) },
				{ "Death Grind (hub): ON trains at the lower number and accepts dying now and then. OFF only uses areas that are safe to AFK.", C.sub },
				{ "Fighting: 10x the attacker's Fist Strength in BT reflects all their damage. Psychic attacks ignore BT.", C.sub },
				{ "After the Red Acid Pool: Body Chains.", K.GREEN }) },
		Psychic = { cat = "Guide", title = "Psychic Power", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.pp,
			lines = "Psychic attacks. Train by meditating.", extra = "All areas are on the Floating Zen Temple",
			details = D({ "What it does: Psychic attacks, seeing invisible players, and defence against psychic attacks.", WHITE },
				{ "Train: Meditate (the Meditate tool from the Main Quests).", WHITE },
				{ "Where: All areas are on the Floating Zen Temple in the sky - you need Fly. Higher up = stronger.", WHITE },
				{ "Before 1M PP: Meditate while flying for x10.", K.GREEN },
				{ "Careful: Below an area's requirement you take damage instead of gaining PP.", Color3.fromRGB(255, 120, 120) },
				{ "Note: The flying x10 doesn't add on top of a temple area.", C.sub }) },
		Gym = { cat = "Guide", title = "Movement Speed + Jump Force", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.ms,
			lines = "No areas - leg weights instead.", extra = "The hub uses the Gym's treadmill and trampoline",
			details = D({ "Movement Speed: Running speed and Teleport distance. Train by running.", WHITE },
				{ "Jump Force: Jump height and flight speed. Train by jumping.", WHITE },
				{ "No areas: Wear the best leg weight you can - it multiplies both.", K.GREEN },
				{ "AFK (hub): Movement Speed uses the treadmill, Jump Power the trampoline.", C.sub }) },
		Weights = { cat = "Guide", title = "Weights, dumbbells and chains", sub = "Guide - press to read", subColor = GOLD, image = GAME_ICONS.dumbbell,
			lines = "What each one trains", extra = "Leg weights, dumbbells and chains",
			details = D({ "Leg weights: Multiply Movement Speed and Jump Force training.", WHITE },
				{ "Dumbbells (Fist Weight): Train Fist Strength anywhere. Each one is about 20x the one before.", WHITE },
				{ "Body Chains: You go through every Body Toughness area again, each much stronger.", WHITE }) },
	} }

	---------------------------------------------------------------- the entries (built once, the first time a page opens)
	-- entry = { cat, title, sub, subColor, lines (green), extra (grey), image, rarity, find (search text) }
	local cache
	local function add(list, e)
		e.find = (table.concat({ e.title or "", e.sub or "", e.lines or "", e.extra or "", e.cat or "", e.tags or "" }, " ")):lower()
		list[#list + 1] = e
	end
	local function build()
		local d, items = data(), (K.items and K.items()) or {}
		local out = { Training = {}, Items = {}, Quests = {}, Skills = {}, Packs = {}, Hunt = {}, NPC = {}, Ranks = {} }
		local function itemName(id) local it = items[id] return it and (it.DisplayName or it.Name) or tostring(id) end

		-- TRAINING SPOTS: the hub's spots (names + where it opens) + the game's gain ("Give") of each area
		local function areas(cat, spots, train, offset, tag)
			for i, sp in ipairs(spots or {}) do
				local t = get(train, i + offset) or {}
				local info = (SPOT_INFO[cat] or {})[i] or {}
				local extra = ("Opens at %s %s"):format(fmt(sp.real or sp.at or 0), tag)
				if t.Damage then
					extra = extra .. (" · takes %s HP a tick · Death Grind from %s, safe AFK from %s"):format(fmt(t.Damage), fmt(sp.at or 0), fmt(sp.afk or sp.at or 0))
				end
				add(out.Training, { cat = cat, title = info.name or sp.name, sub = info.name and (cat .. " · " .. sp.name) or cat, subColor = BLUE,
					image = CAT_ICON[cat], cf = sp.cf, give = t.Give, statKey = tag,
					lines = t.Give and ("x%s %s gain"):format(fmt(t.Give), tag) or "", extra = extra,
					details = D({ info.what and ("What it is: " .. info.what) or "", WHITE },
						{ info.where and ("Where: " .. info.where) or "", WHITE },
						{ t.Give and ("Gain: x%s %s per tick"):format(fmt(t.Give), tag) or "", K.GREEN },
						{ ("Opens at %s %s"):format(fmt(sp.real or sp.at or 0), tag), WHITE },
						{ t.Damage and ("Damage: %s HP every tick"):format(fmt(t.Damage)) or "", Color3.fromRGB(255, 120, 120) },
						{ t.Damage and ("Death Grind (hub): from %s BT"):format(fmt(sp.at or 0)) or "", C.sub },
						{ t.Damage and ("Safe AFK from full HP (hub): from %s BT"):format(fmt(sp.afk or sp.at or 0)) or "", C.sub },
						{ t.Req and t.Req.MainQuest and ("Needs Main Quest #%d"):format(t.Req.MainQuest) or "", C.sub },
						{ info.tip and ("Tip: " .. info.tip) or "", GOLD },
						{ info.note and ("Note: " .. info.note) or "", K.GREY }) })
			end
		end
		add(out.Training, { cat = "Fist", title = "Anywhere (punching)", sub = "Fist", subColor = BLUE, lines = "x1 FS gain", extra = "No area needed", image = GAME_ICONS.fist,
			details = D({ "What it is: Punching thin air, anywhere.", WHITE }, { "Gain: x1 FS - every Fist Strength area multiplies this.", K.GREEN },
				{ "Tip: The dumbbells (Fist Weight) also work anywhere and are far stronger.", GOLD }) })
		areas("Fist", SPTS.SPOTS.Fist, d.FS_Training, 1, "FS")
		areas("Body", SPTS.SPOTS["Body Toughness"], d.BT_Training, 0, "BT")
		add(out.Training, { cat = "Psychic", title = "Anywhere (meditating)", sub = "Psychic", subColor = BLUE, lines = "x1 PP gain", extra = "Needs the Meditate tool (Main Quest)", image = GAME_ICONS.pp,
			details = D({ "What it is: Meditating anywhere (needs the Meditate tool from the Main Quests).", WHITE },
				{ "Gain: x1 PP - x10 while flying.", K.GREEN }, { "Tip: Before 1M PP, meditate while flying. The x10 doesn't add on top of a temple area.", GOLD }) })
		areas("Psychic", SPTS.SPOTS.Psychic, d.PP_Training, 1, "PP")
		add(out.Training, { cat = "Gym", title = "Treadmill (AFK MS)", sub = "Gym", subColor = BLUE, lines = "Movement Speed while AFK",
			extra = "In the Gym. x1 - only your leg weight multiplies it.", image = GAME_ICONS.ms,
			details = D({ "What it is: The treadmill in the Gym - run on it to train Movement Speed while AFK.", WHITE }, { "Gain: x1 - only your leg weight multiplies it.", K.GREEN },
				{ "Tip: Movement Speed has no areas - wear the best leg weight you can.", GOLD }),
			cf = SPTS.SPOTS["Movement Speed"] and SPTS.SPOTS["Movement Speed"][1] and SPTS.SPOTS["Movement Speed"][1].cf })
		add(out.Training, { cat = "Gym", title = "Trampoline (AFK JF)", sub = "Gym", subColor = BLUE, lines = "Jump Force while AFK",
			extra = "In the Gym. x1 - only your leg weight multiplies it.", image = GAME_ICONS.arm,
			details = D({ "What it is: The trampoline in the Gym - jump on it to train Jump Force while AFK.", WHITE }, { "Gain: x1 - only your leg weight multiplies it.", K.GREEN },
				{ "Tip: Jump Force has no areas - wear the best leg weight you can.", GOLD }),
			cf = SPTS.SPOTS["Jump Power"] and SPTS.SPOTS["Jump Power"][1] and SPTS.SPOTS["Jump Power"][1].cf })
		for _, i in ipairs(num(d.BT_Weight)) do
			local w = get(d.BT_Weight, i)
			add(out.Training, { cat = "Weights", title = "Body Chain " .. (ROMAN[i] or i), sub = "Chain (BT)", subColor = BLUE,
				lines = ("x%s BT gain"):format(fmt(w.GiveMulti or 0)),
				extra = ("Starts at %s BT (needs the chain tool, Main Quest #23)"):format(fmt(w.AreaStartBT or 0)), tags = "chains btweight", image = GAME_ICONS.chain,
				details = (function()
					local det = D({ "What it is: A chain you wear while training Body Toughness. It multiplies your BT gains a lot.", WHITE },
						{ "How it works: Wearing it sends you back to the first area (Ice Bath) - you go through every BT area again, each much stronger. Even the Ice Bath with a chain beats the Red Acid Pool without one.", WHITE },
						{ ("Gain: x%s BT"):format(fmt(w.GiveMulti or 0)), K.GREEN },
						{ ("Starts at: %s BT (needs the chain tool, Main Quest #23)"):format(fmt(w.AreaStartBT or 0)), C.sub })
					local ct = SPTS.CHAIN_REAL and SPTS.CHAIN_REAL[i]
					if ct then
						det[#det + 1] = { "BT needed per area:", WHITE }
						for j, sp in ipairs(SPTS.SPOTS["Body Toughness"] or {}) do
							if ct[sp.name] then det[#det + 1] = { "  • " .. ((SPOT_INFO.Body[j] or {}).name or sp.name) .. " - " .. fmt(ct[sp.name]) .. " BT", K.GREEN } end
						end
					end
					det[#det + 1] = { "AFK: With a chain, about 2.1x an area's number was already safe (from the wiki).", C.sub }
					return det
				end)() })
		end
		for _, i in ipairs(num(d.FS_Weight)) do
			local w = get(d.FS_Weight, i)
			add(out.Training, { cat = "Weights", title = "Dumbbell Weight " .. (ROMAN[i] or i), sub = "Dumbbell (FS)", subColor = BLUE,
				lines = ("+%s FS a lift"):format(fmt(w.Give or 0)),
				extra = ("Needs %s FS (and the dumbbell tool, Main Quest #24)"):format(fmt(w.Req and w.Req.FistStrength or 0)), tags = "dumbbells fist training2", image = GAME_ICONS.dumbbell,
				details = D({ "What it is: A dumbbell you lift to train Fist Strength. It works anywhere - no area needed.", WHITE },
					{ ("Gain: +%s FS a lift"):format(fmt(w.Give or 0)), K.GREEN },
					{ ("Needs: %s FS (and the dumbbell tool, Main Quest #24)"):format(fmt(w.Req and w.Req.FistStrength or 0)), C.sub },
					{ "How it works: Each weight is about 20x the one before (from the wiki).", WHITE }) })
		end
		for _, w in ipairs(SPTS.LEGS or {}) do
			local need = {}
			if w.ms then need[#need + 1] = fmt(w.ms) .. " MS" end
			if w.jf then need[#need + 1] = fmt(w.jf) .. " JF" end
			add(out.Training, { cat = "Weights", title = "Leg Weight " .. w.name, sub = "Leg weight (MS / JF)", subColor = BLUE,
				lines = "Multiplies Speed + Jump training", extra = "Needs " .. table.concat(need, " / ") .. ((w.sure ~= "sure") and " (not sure yet)" or ""), tags = "leg weight", image = GAME_ICONS.legWeight,
				details = D({ "What it is: A weight you wear on your legs. It multiplies Movement Speed and Jump Force training.", WHITE },
					{ "How to get it: From the Main Quests with Sath.", WHITE },
					{ LEG_WIKI[w.name] and ("Multiplier (wiki): " .. LEG_WIKI[w.name][1]) or "Multiplier: not known yet", K.GREEN },
					{ "Needs (hub): " .. table.concat(need, " / ") .. ((w.sure ~= "sure") and " (not sure yet)" or ""), C.sub },
					{ LEG_WIKI[w.name] and ("Needs (wiki): " .. LEG_WIKI[w.name][2]) or "", C.sub },
					{ LEG_WIKI[w.name] and "Note: The hub's numbers and the wiki's don't match yet." or "", K.GREY }) })
		end

		-- where every item comes from
		local from, fromList = {}, {}
		local function src(id, text)
			from[id] = from[id] and (from[id] .. " · " .. text) or text
			fromList[id] = fromList[id] or {}
			table.insert(fromList[id], text)
		end
		for _, p in ipairs(num(d.Lootbox_INFO)) do
			local box, total = get(d.Lootbox_INFO, p), 0
			for _, e in pairs(box or {}) do if type(e) == "table" then total = total + (tonumber(e.chance) or 0) end end
			for _, e in pairs(box or {}) do
				if type(e) == "table" and e.itemName then
					src(e.itemName, ("Pack %d (%s%%)"):format(p, total > 0 and string.format("%.3g", (tonumber(e.chance) or 0) / total * 100) or "?"))
				end
			end
		end
		for _, s in ipairs(num(d.Set_INFO)) do
			local set = get(d.Set_INFO, s)
			for _, id in pairs(set and set.SetItems or {}) do src(id, "Hunt: " .. tostring(set.Name)) end
		end

		-- ITEMS
		for id, it in pairs(items) do
			if type(it) == "table" and TYPE_LABEL[it.Type] then
				local where = from[id] or ""
				if it.ShopExclusive and it.ShardPrice then where = (where ~= "" and (where .. " · ") or "") .. "Shop: " .. fmt(it.ShardPrice) .. " Shards" end
				local det = { { ITEM_WHAT[it.Type] and ("What it is: " .. ITEM_WHAT[it.Type]) or "", WHITE },
					{ "Stats: " .. (K.statText(it.Stat) ~= "" and K.statText(it.Stat) or "none"), K.GREEN } }
				if det[1][1] == "" then table.remove(det, 1) end
				if next(it.CollectionBonus or {}) then det[#det + 1] = { "Collection bonus: " .. K.statText(it.CollectionBonus), C.sub } end
				if WEAR[it.Type] then det[#det + 1] = { tostring(WEAR[it.Type]), C.sub } end
				det[#det + 1] = { "Where to get it:", WHITE }
				for _, w in ipairs(fromList[id] or {}) do det[#det + 1] = { "  • " .. w, BLUE } end
				if it.ShopExclusive and it.ShardPrice then det[#det + 1] = { "  • Exclusive Shop: " .. fmt(it.ShardPrice) .. " Shards", BLUE } end
				if not fromList[id] and not (it.ShopExclusive and it.ShardPrice) then det[#det + 1] = { "  • unknown", K.GREY } end
				-- how those places work (from the SPTS wiki)
				local hasPack, hasHunt = false, false
				for _, w in ipairs(fromList[id] or {}) do
					if w:find("^Pack") then hasPack = true end
					if w:find("^Hunt") then hasHunt = true end
				end
				if hasPack then det[#det + 1] = { "Packs: Roll them at the Shard Collector (the park in the middle of the city) for Shards - x1, x3 or x9 at a time.", C.sub } end
				if hasHunt then det[#det + 1] = { "Hunt: Gang enemies drop an armor piece 10% of the time (20% with the x2 Armor Drop gamepass).", C.sub } end
				if it.ShopExclusive and it.ShardPrice then det[#det + 1] = { "Exclusive Shop: The Shop Keeper, across the street from the Shard Collector.", C.sub } end
				if it.Limited then det[#det + 1] = { "Limited", GOLD } end
				det[#det + 1] = { "Game ID: " .. tostring(id), K.GREY }
				add(out.Items, { cat = TYPE_LABEL[it.Type], title = it.DisplayName or it.Name or tostring(id),
					sub = tostring(it.Rarity or "?") .. " · " .. TYPE_LABEL[it.Type] .. ((it.Category and it.Category ~= it.Type) and (" · " .. it.Category) or ""),
					rarity = it.Rarity, lines = K.statText and K.statText(it.Stat) or "", extra = where ~= "" and where or "Where: unknown",
					image = tostring(it.Image or ""), total = K.statTotal and K.statTotal(it.Stat) or 0, tags = tostring(id), details = det })
			end
		end
		table.sort(out.Items, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.title < b.title end)

		-- SKILLS (+ which quest unlocks what)
		local unlocks = {}
		local qCount = #num(d.Quest_INFO)
		local WARN = { SpherePunch = "SpherePunchFS", BulletPunch = "BulletPunchFS", Teleport = "TeleportMS" }
		for key, u in pairs(d.Unlocked_INFO or {}) do
			if type(u) == "table" then
				local nm = u.title or u.name or key
				local q = tonumber(u.QuestNo) or 0
				unlocks[q] = unlocks[q] and (unlocks[q] .. ", " .. nm) or nm
				local cat = (u.catagory == "Tool" and "Tools") or (u.catagory == "SettingFrame" and "Settings") or "Skills"
				local when = (q == 0) and "You have it from the start"
					or (q > qCount and ("Main Quest #%d - not in the game yet"):format(q)) or ("Unlocked by Main Quest #%d"):format(q)
				local warn = WARN[key] and d.WarnMsg and d.WarnMsg[WARN[key]]
				add(out.Skills, { cat = cat, title = nm, sub = cat == "Skills" and ("Skill" .. (u.mobileName and (" · mobile button " .. u.mobileName) or "")) or cat:sub(1, -2),
					subColor = BLUE, lines = when, extra = warn or "", q = q, tags = key,
					image = SKILL_ICON[key] or (cat == "Skills" and screenIcon(key)) or (cat == "Settings" and GAME_ICONS.sun) or nil,
					details = D({ when, K.GREEN }, { warn or "", Color3.fromRGB(255, 200, 90) },
						{ u.mobileName and ("Mobile button: " .. u.mobileName) or "", C.sub },
						{ u.defaultKey and ("PC key: " .. u.defaultKey) or "", C.sub }, { "Game name: " .. tostring(key), K.GREY }) })
			end
		end
		table.sort(out.Skills, function(a, b) return a.q < b.q end)
		for _, k in ipairs({ "FlyJP" }) do
			if d.WarnMsg and d.WarnMsg[k] then add(out.Skills, { cat = "Skills", title = "Fly", sub = "Skill", subColor = BLUE, lines = "Unlocked by Jump Force", extra = d.WarnMsg[k], q = 99, image = screenIcon("Fly") }) end
		end

		-- QUESTS: Main (needs, tokens, unlocks) + Daily / Weekly
		for _, n in ipairs(num(d.Quest_INFO)) do
			local q = get(d.Quest_INFO, n)
			local need = {}
			for _, r in ipairs(num(q.Req)) do
				local req = get(q.Req, r)
				for k, v in pairs(req or {}) do
					if k ~= "HeaderTxt" then
						need[#need + 1] = NEED_NAME[k] and (fmt(v) .. " " .. NEED_NAME[k]) or (("defeat %s %s"):format(tostring(v), tostring(req.HeaderTxt or k):gsub("^Defeat ", "")))
					end
				end
			end
			local det = { #need > 0 and { "Needs:", WHITE } or { "Needs: nothing (starting quest)", K.GREEN } }
			for _, x in ipairs(need) do det[#det + 1] = { "  • " .. x, K.GREEN } end
			det[#det + 1] = { "Reward: " .. fmt(q.Reward or 0) .. " tokens", GOLD }
			if unlocks[n] then det[#det + 1] = { "Unlocks: " .. unlocks[n], BLUE } end
			add(out.Quests, { cat = "Main", title = "Main Quest #" .. n, sub = "Reward: " .. fmt(q.Reward or 0) .. " tokens", subColor = GOLD,
				lines = #need > 0 and table.concat(need, " · ") or "(start)", extra = unlocks[n] and ("Unlocks: " .. unlocks[n]) or "", n = n, popSub = "Main quest",
				image = GAME_ICONS.alert, details = det })
		end
		local dw = {}
		for stat, panels in pairs(d.DailyandWeekliQuest_INFO or {}) do
			for panel, qs in pairs(panels or {}) do
				for key, q in pairs(qs or {}) do
					local p = (panel == "DailyQuest") and "Daily" or "Weekly"
					dw[#dw + 1] = { cat = p, title = ("%s: Train %s %s"):format(p, fmt(q.req or 0), stat), sub = "Reward: " .. fmt(q.reward or 0) .. " tokens",
						subColor = GOLD, lines = "", extra = "VIP doubles the reward", n = (p == "Daily" and 100 or 200) + (q.layoutIndex or 0), tags = key, popSub = p .. " quest",
						image = GAME_ICONS.skull, details = D({ ("Train %s %s"):format(fmt(q.req or 0), stat), K.GREEN },
							{ "Reward: " .. fmt(q.reward or 0) .. " tokens (VIP: " .. fmt((q.reward or 0) * 2) .. ")", GOLD },
							{ p == "Daily" and "Resets every day" or "Resets every week", C.sub }) }
				end
			end
		end
		table.sort(dw, function(a, b) return a.n < b.n end)
		for _, e in ipairs(dw) do add(out.Quests, e) end

		-- PACKS
		for _, p in ipairs(num(d.Lootbox_INFO)) do
			local box, total, list = get(d.Lootbox_INFO, p), 0, {}
			for _, e in pairs(box or {}) do if type(e) == "table" and e.itemName then total = total + (tonumber(e.chance) or 0) list[#list + 1] = e end end
			table.sort(list, function(a, b) return (tonumber(a.chance) or 0) > (tonumber(b.chance) or 0) end)
			local parts, pics = {}, {}
			for _, e in ipairs(list) do
				local pct = total > 0 and string.format("%.3g", (tonumber(e.chance) or 0) / total * 100) or "?"
				parts[#parts + 1] = ("%s %s%%"):format(itemName(e.itemName), pct)
				local it = items[e.itemName] or {}
				pics[#pics + 1] = { image = tostring(it.Image or ""), text = itemName(e.itemName) .. "\n" .. pct .. "%", rarity = it.Rarity }
			end
			local rare = list[#list] and items[list[#list].itemName]
			add(out.Packs, { cat = "Packs", title = "Pack " .. p, sub = "Price: " .. fmt(get(d.RollRNGPrice, p) or 0) .. " shards", subColor = BLUE,
				lines = table.concat(parts, " · "), extra = "At the Shard Collector (Mystery Merchant)", image = rare and tostring(rare.Image or "") or nil,
				rarity = rare and rare.Rarity, pics = pics,
				details = D({ "Price: " .. fmt(get(d.RollRNGPrice, p) or 0) .. " shards an open", GOLD }, { "At the Shard Collector (Mystery Merchant)", C.sub },
					{ "What it can give:", WHITE }) })
		end

		-- HUNT: the NPC tiers, where they are, their set + bonus
		for _, s in ipairs(num(d.Set_INFO)) do
			local set = get(d.Set_INFO, s)
			local area = get(d.NPC_Area_INFO, s)
			local names, pics = {}, {}
			for _, id in ipairs(set.SetItems or {}) do
				names[#names + 1] = itemName(id)
				local it = items[id] or {}
				pics[#pics + 1] = { image = tostring(it.Image or ""), text = itemName(id), rarity = it.Rarity }
			end
			local head = items["Head" .. s]
			add(out.Hunt, { cat = "Hunt", title = tostring(set.Name), sub = ("Tier %d · %s"):format(s, area and area.Name or "?"), subColor = BLUE,
				lines = "Set bonus: " .. (K.statText and K.statText(set.SetBonus) or ""), extra = "Drops: " .. table.concat(names, ", "),
				image = head and tostring(head.Image or "") or nil, rarity = head and head.Rarity, pics = pics,
				details = D({ ("Tier %d"):format(s), WHITE }, { "Where: " .. tostring(area and area.Name or "?"), BLUE },
					{ "Set bonus (all 5 items): " .. (K.statText and K.statText(set.SetBonus) or ""), K.GREEN }, { "Drops:", WHITE }) })
		end

		-- NPC: every enemy of the game. Names, tiers, areas, the drops and the set bonus come from the game's Hunt data; the
		-- recommended stats and the shard / armor rates come from the board above each spawn (Workspace.MonsterSpawns).
		do
			local boards = {}
			local folder = workspace:FindFirstChild("MonsterSpawns")
			for _, spawnF in ipairs(folder and folder:GetChildren() or {}) do
				local gui = spawnF:FindFirstChild("DropRate_BBGUI", true)
				if gui then
					local function txt(n)
						local l = gui:FindFirstChild(n, true)
						if l and (l:IsA("TextLabel") or l:IsA("TextButton")) then return (l.Text:gsub("<[^>]->", "")) end
						return ""
					end
					local nm = txt("Name_Txt")
					if nm ~= "" then
						boards[nm:lower()] = {
							name = nm, tier = tonumber(txt("Tier_Txt"):match("(%d+)")), req = SPTS.parse(txt("Req_Txt"):match(":%s*([%d%.]+%a*)")),
							shard = txt("Shard"):match("([%d%.]+%%)"), armor = txt("Armor"):match("([%d%.]+%%)"),
						}
					end
				end
			end
			local HUB_NPC = { Bully = true, Gangster = true, Crusher = true, Scarface = true, ["The Bolt"] = true, Primal = true,
				Rogue = true, Slayer = true, Champion = true, Overlord = true }
			local used = {}
			local function npcEntry(name, tier, areaName, set, s)
				local board = boards[name:lower()]
				used[name:lower()] = true
				local needs = SPTS.huntNeeds and SPTS.huntNeeds[name]
				local rec = board and board.req and (fmt(board.req) .. " TP") or nil
				local pics = {}
				for _, id in ipairs(set and set.SetItems or {}) do
					local it = items[id] or {}
					pics[#pics + 1] = { image = tostring(it.Image or ""), text = itemName(id), rarity = it.Rarity }
				end
				local det = D(
					{ "Where: " .. (areaName or "unknown"), BLUE },
					{ "Tier: " .. tostring(tier or "?"), WHITE },
					{ "Recommended stats: " .. (rec and (rec .. " (your Fist Strength + Body Toughness added together)")
						or "not loaded yet - go near it once so the game shows it"), K.GREEN },
					{ needs and ("Hub minimum: %s Body Toughness + %s Fist Strength (Auto Kill waits until you have both)"):format(fmt(needs.bt), fmt(needs.fs)) or "", C.sub },
					{ board and board.shard and ("Shard drop: " .. board.shard .. " (the sign above it)") or "", GOLD },
					{ board and board.armor and ("Armor drop: " .. board.armor .. " per kill (the sign above it)") or "", GOLD },
					{ set and next(set.SetBonus or {}) and ("Set bonus (all 5 items): " .. K.statText(set.SetBonus)) or "", K.GREEN },
					{ "Tip: Fighting uses Fist Strength + Body Toughness only - Psychic, Speed and Jump don't help (the hub's notes).", C.sub },
					{ "Tip: Body Toughness blocks punches. In fights, 10x the other side's Body Toughness in Fist Strength can kill in one hit (wiki).", C.sub },
					{ "Tip: Gang enemies drop one armor piece of their set: 10% a kill, 20% with the x2 Armor Drop Chance gamepass (wiki).", C.sub },
					{ HUB_NPC[name] and ("Tip: Hunt tab > Auto Kill > Target > " .. name .. " hunts it. If you die there, it respawns and goes back.") or "", C.sub },
					{ "Drops:", WHITE })
				local head = s and items["Head" .. s]
				add(out.NPC, { cat = "NPC", title = name, sub = ("Tier %s · %s"):format(tostring(tier or "?"), areaName or "unknown area"), subColor = BLUE,
					lines = "Recommended: " .. (rec or "not loaded yet"),
					extra = ("Shard %s · Armor %s"):format(board and board.shard or "?", board and board.armor or "?"),
					image = head and tostring(head.Image or "") or nil, rarity = head and head.Rarity, pics = pics, details = det,
					n = tonumber(tier) or 99, tags = name .. " " .. (areaName or "") .. " enemy monster npc" })
			end
			for _, s in ipairs(num(d.Set_INFO)) do
				local set = get(d.Set_INFO, s)
				local area = get(d.NPC_Area_INFO, s)
				npcEntry(tostring(set.Name), s, area and area.Name or nil, set, s)
			end
			for _, bd in pairs(boards) do   -- (any enemy the game has a board for but no Hunt set)
				if not used[bd.name:lower()] then npcEntry(bd.name, bd.tier, nil, nil, nil) end
			end
			table.sort(out.NPC, function(x, y) if x.n ~= y.n then return x.n < y.n end return x.title < y.title end)
		end

		-- RANKS (from the wiki - the game's data doesn't have them)
		for ri = 1, #RANK_ICON do
			local req = RANK_REQ[ri] or {}
			local tp = req[2] and fmt(req[2]) or (ri == 1 and "-" or "unknown")
			local alive = req[3] and hms(req[3]) or (ri == 1 and "-" or "unknown")
			local mult = rankMult(ri)
			add(out.Ranks, { cat = "Ranks", title = "Rank " .. rankName(ri), sub = ("Rank %d · power x%s"):format(ri, mult), subColor = GOLD,
				lines = ("Total Power %s · alive %s"):format(tp, alive),
				extra = req[2] and "Dying resets your alive time." or "Requirements not known yet",
				image = RANK_ICON[ri], tags = "x" .. mult,
				details = D({ ("Power multiplier: x%s"):format(mult), K.GREEN }, { "Total Power (all 5 stats added): " .. tp, GOLD },
					{ "Alive time in one go: " .. alive, WHITE },
					{ "Dying resets your alive time (it carries over between servers).", C.sub },
					{ ri >= 10 and "Ranks 10+ all show x2.8 in the game right now - the top ones are probably not finished yet." or "", K.GREY }) })
		end
		return out
	end
	local function all() if not cache then cache = build() end return cache end
	-- the Ranks page's first card: YOUR rank, alive time and the next rank (fresh every time the page draws)
	local function youCard()
		local pd
		pcall(function() local g = getrenv and getrenv()._G pd = g and g.ClientPlrData end)
		if type(pd) ~= "table" then pcall(function() pd = _G.ClientPlrData end) end
		if type(pd) ~= "table" or not pd.Rank then
			return { cat = "Ranks", title = "Your rank", sub = "can't read it yet", lines = "", extra = "", image = GAME_ICONS.rank }
		end
		local r, alive = tonumber(pd.Rank) or 1, tonumber(pd.AliveTime) or 0
		local total = 0
		for _, st in ipairs(SPTS.STATS) do local ok, v = pcall(SPTS.read, st) if ok and v then total = total + v end end
		local nxt = RANK_REQ[r + 1]
		local need = "Next: unknown"
		if nxt and nxt[2] then
			local parts = {}
			parts[#parts + 1] = total >= nxt[2] and "Total Power ✓" or ("Total Power %s / %s"):format(fmt(total), fmt(nxt[2]))
			parts[#parts + 1] = alive >= nxt[3] and "alive time ✓" or ("alive %s more"):format(hms(nxt[3] - alive))
			need = ("Next: Rank %s - %s"):format(nxt[1], table.concat(parts, " · "))
		end
		return { cat = "Ranks", title = ("You: Rank %s (%d)"):format(rankName(r), r), sub = ("power x%s · alive %s"):format(rankMult(r), hms(alive)),
			subColor = K.GREEN, lines = need, extra = "Showing: Rank " .. rankName(tonumber(pd.SelectedRank) or r) .. " · dying resets the alive time",
			image = RANK_ICON[r], details = D({ ("Your rank: %s (%d) - power x%s"):format(rankName(r), r, rankMult(r)), K.GREEN },
				{ "Alive time now: " .. hms(alive), WHITE }, { "Total Power: " .. fmt(total), GOLD }, { need, BLUE }) }
	end

	---------------------------------------------------------------- the big pop-up (click a card)
	local function popup(e)
		local pg = pages["Wiki"]
		if not pg or pg:FindFirstChild("WORST_WikiPopup") then return end
		local function tw(o, props, t, st, dir)
			TweenService:Create(o, TweenInfo.new(t, st or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
		end
		local dim = new("TextButton", { Name = "WORST_WikiPopup", Position = UDim2.fromOffset(295, 77), Size = UDim2.fromOffset(1122, 774),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 40 }, pg)
		corner(dim, UDim.new(0, 22))
		tw(dim, { BackgroundTransparency = 0.45 }, 0.25)
		local TS = game:GetService("TextService")
		local P, GAP, LW = 16, 6, 132          -- padding, space between rows, width of the label column
		local PW = e.cf and 880 or 600         -- spots: 3D view on the left, details on the right
		local COLX = e.cf and (P + 508 + P) or P   -- where the header + rows start
		local CW = PW - COLX - P               -- width of that column
		local LABEL_C = Color3.fromRGB(185, 185, 185)
		-- a quiet outline (the hub's cards use the same grey, a bit see-through here so it isn't busy)
		local function soft(st) if st then st.Transparency = 0.5 end return st end

		---------------- 1) the details -> tidy rows ({ label, value, colour })
		local det = e.details or D({ e.lines or "", K.GREEN }, { e.extra or "", C.sub })
		-- YOU GAIN: the area's gain x your own multiplier of that stat (read now)
		if e.give and e.statKey then
			local mult
			for _, st in ipairs(SPTS.STATS) do
				if st.key == e.statKey then
					local ok, t = pcall(SPTS.mult, st)
					mult = ok and t and SPTS.parse((t:gsub("^%s*[xX]", "")))
				end
			end
			local copy = table.clone(det)
			table.insert(copy, math.min(2, #copy + 1), { mult and ("You gain: %s %s per tick (x%s × your x%s)"):format(
				fmt(e.give * mult), e.statKey, fmt(e.give), fmt(mult)) or "You gain: can't read your multiplier yet", GOLD })
			det = copy
		end
		local hasPics = e.pics and #e.pics > 0
		local picsTitle
		local rows = {}
		for _, d2 in ipairs(det) do
			local t, col = tostring(d2[1] or ""), d2[2]
			local bullet = t:match("^%s*•%s*(.+)$")
			local last = rows[#rows]
			if bullet and last and last.list then
				last.list[#last.list + 1] = bullet          -- "  • x" lines join the row above them ("Needs", "Where to get it")
				last.col = last.col or col
			elseif t ~= "" and t ~= e.sub then           -- (a line that only repeats the header is left out)
				local lab, val = t:match("^([^:]+):%s*(.*)$")
				if lab and #lab <= 32 then
					if val == "" then rows[#rows + 1] = { label = lab, list = {} }
					else rows[#rows + 1] = { label = lab, value = val, col = col } end
				else
					rows[#rows + 1] = { value = t, col = col }   -- a sentence: one full-width row
				end
			end
		end
		local kept = {}
		for _, r in ipairs(rows) do
			if r.list and #r.list == 0 then
				if hasPics then picsTitle = picsTitle or r.label   -- ("What it can give:" / "Drops:" -> the title of the picture row)
				else r.value = "none" r.list = nil kept[#kept + 1] = r end
			else
				kept[#kept + 1] = r
			end
		end
		rows = kept
		local rowsH = 0
		for i, r in ipairs(rows) do
			r.text = r.list and table.concat(r.list, "\n") or r.value
			local vw = r.label and (CW - 24 - LW) or (CW - 24)
			local sz = TS:GetTextSize(r.text, 14, Enum.Font.GothamBold, Vector2.new(vw, 10000))
			r.h = math.max(18, math.ceil(sz.Y)) + 16
			rowsH = rowsH + r.h + (i > 1 and GAP or 0)
		end

		---------------- 2) the panel (sized to what's inside)
		local HEAD = 64
		local PICS_H = hasPics and (10 + 22 + 146) or 0
		local PH, boxH
		if e.cf then
			PH = P + 440 + P
			boxH = PH - (P + HEAD + 10) - (10 + 48 + P)        -- (room for the Teleport There button under the rows)
		else
			boxH = math.min(rowsH, 640 - (P + HEAD + 10) - PICS_H - P)
			PH = P + HEAD + (#rows > 0 and (10 + boxH) or 0) + PICS_H + P
		end
		local panel = new("TextButton", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PW, PH),
			BackgroundColor3 = C.panel, Text = "", AutoButtonColor = false, ZIndex = 41 }, dim)
		corner(panel, UDim.new(0, 18))
		stroke(panel, K.RARITY[e.rarity] or C.stroke, 1.5)
		local sc = new("UIScale", { Scale = 0.3 }, panel)
		tw(sc, { Scale = 1 }, 0.35, Enum.EasingStyle.Back)
		local function close()
			tw(sc, { Scale = 0.3 }, 0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In)
			tw(dim, { BackgroundTransparency = 1 }, 0.2)
			task.delay(0.2, function() dim:Destroy() end)
		end
		dim.MouseButton1Click:Connect(close)
		-- while the pop-up is open the Wiki page behind it can't scroll (the 3D view's scroll-to-zoom was scrolling the page too)
		local frozen = {}
		for _, sf in ipairs(pg:GetDescendants()) do
			if sf:IsA("ScrollingFrame") and sf.ScrollingEnabled and not sf:IsDescendantOf(dim) then
				frozen[#frozen + 1] = sf
				sf.ScrollingEnabled = false
			end
		end
		dim.Destroying:Connect(function()
			for _, sf in ipairs(frozen) do pcall(function() sf.ScrollingEnabled = true end) end
		end)

		---------------- 3) the header: one row card (round picture badge, title, sub, X)
		local head = new("Frame", { Position = UDim2.fromOffset(COLX, P), Size = UDim2.fromOffset(CW, HEAD), BackgroundColor3 = C.card, BorderSizePixel = 0 }, panel)
		corner(head, UDim.new(0, 14))
		soft(stroke(head, C.stroke, 1))
		local tx = 14
		if e.image and e.image ~= "" then
			local b = new("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = C.iconBg, BorderSizePixel = 0 }, head)
			corner(b, UDim.new(1, 0))
			stroke(b, K.RARITY[e.rarity] or C.stroke, 1)
			new("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(32, 32),
				BackgroundTransparency = 1, Image = e.image, ScaleType = Enum.ScaleType.Fit }, b)
			tx = 64
		end
		local tl = K.txt(head, e.title or "", tx, 11, CW - tx - 52, 22, 17, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
		tl.TextTruncate = Enum.TextTruncate.AtEnd
		local sl = K.txt(head, e.popSub or e.sub or "", tx, 34, CW - tx - 52, 18, 13, e.subColor or K.RARITY[e.rarity] or C.sub, Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
		sl.TextTruncate = Enum.TextTruncate.AtEnd
		local x = new("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(30, 30),
			BackgroundColor3 = C.iconBg, Text = "X", TextColor3 = C.text, TextSize = 14, Font = Enum.Font.GothamBold, AutoButtonColor = false, ZIndex = 43 }, head)
		corner(x, UDim.new(1, 0))
		stroke(x, C.stroke, 1)
		if K.squish then K.squish(x) end
		x.MouseButton1Click:Connect(close)

		---------------- 4) the 3D view + Teleport There (Training Spots only)
		if e.cf then
			-- 3D LIVE VIEW: copies of the map pieces around the spot, with a camera circling them (drag to turn it)
			local VW, VH = 508, 440
			local vp = new("ViewportFrame", { Position = UDim2.fromOffset(P, P), Size = UDim2.fromOffset(VW, VH), Active = true,
				BackgroundColor3 = C.window, Ambient = Color3.fromRGB(170, 170, 175), LightColor = WHITE,
				LightDirection = Vector3.new(-0.5, -1, -0.6) }, panel)
			corner(vp, UDim.new(0, 14))
			soft(stroke(vp, C.stroke, 1))
			local hint = K.txt(vp, "Building the view...", 0, VH / 2 - 15, VW, 30, 14, C.sub)
			local cam = new("Camera", { FieldOfView = 50 }, vp)
			vp.CurrentCamera = cam
			local center = e.cf.Position
			local angle, pitch, dragging, lastPos, dist = 0, 0.45, false, nil, 75
			local R, MAX = 60, 500
			task.spawn(function()
				local params = OverlapParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				local skip = {}
				for _, pl in ipairs(Players:GetPlayers()) do if pl.Character then skip[#skip + 1] = pl.Character end end
				params.FilterDescendantsInstances = skip
				local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(center, R, params) end)
				parts = ok and parts or {}
				table.sort(parts, function(a, b) return (a.Position - center).Magnitude < (b.Position - center).Magnitude end)
				local model = new("Model", {}, vp)
				local n = 0
				for i, part in ipairs(parts) do
					if not vp.Parent then return end
					if n >= MAX then break end
					if part.Transparency < 1 and not part:IsA("Terrain") then
						local c
						pcall(function()
							local was = part.Archivable
							part.Archivable = true
							c = part:Clone()
							part.Archivable = was
						end)
						if c then
							for _, ch in ipairs(c:GetDescendants()) do
								if not (ch:IsA("DataModelMesh") or ch:IsA("Decal") or ch:IsA("SurfaceAppearance") or ch:IsA("BasePart")) then
									pcall(function() ch:Destroy() end)
								end
							end
							c.Anchored = true
							c.Parent = model
							n = n + 1
						end
					end
					if i % 60 == 0 then task.wait() end   -- (a few at a time: no freeze)
				end
				-- YOUR AVATAR standing where you'd be (a copy of your character; a green ball if it can't be copied)
				local me
				pcall(function()
					local ch = player.Character
					if not ch then return end
					local was = ch.Archivable
					ch.Archivable = true
					me = ch:Clone()
					ch.Archivable = was
				end)
				if me then
					for _, d2 in ipairs(me:GetDescendants()) do
						if d2:IsA("BaseScript") or d2:IsA("Sound") or d2:IsA("ParticleEmitter") or d2:IsA("Trail") or d2:IsA("Beam")
							or d2:IsA("BillboardGui") or d2:IsA("ForceField") or d2:IsA("Tool") then
							pcall(function() d2:Destroy() end)
						elseif d2:IsA("BasePart") then
							d2.Anchored = true
						end
					end
					pcall(function() me:PivotTo(e.cf) end)
					me.Parent = model
				else
					new("Part", { Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Material = Enum.Material.Neon,
						Color = Color3.fromRGB(73, 211, 31), Anchored = true, CFrame = CFrame.new(center + Vector3.new(0, 2, 0)) }, model)
				end
				hint.Text = (n == 0) and "Not loaded on your game yet - go near it once (or use Teleport There)." or ""
			end)
			vp.InputBegan:Connect(function(i)
				if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
					dragging, lastPos = true, i.Position
				end
			end)
			vp.InputChanged:Connect(function(i)
				if i.UserInputType == Enum.UserInputType.MouseWheel then
					dist = math.clamp(dist * (1 - i.Position.Z * 0.12), 20, 220)   -- (scroll = zoom)
				end
			end)
			local c1 = UserInputService.InputEnded:Connect(function(i)
				if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
			end)
			local c2 = UserInputService.InputChanged:Connect(function(i)
				if dragging and lastPos and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
					local d = i.Position - lastPos   -- (the change since last time: works for mouse AND touch)
					lastPos = i.Position
					angle = angle + d.X * 0.01   -- (drag left = the view turns left)
					pitch = math.clamp(pitch + d.Y * 0.006, 0.05, 1.4)
				end
			end)
			local c3
			c3 = game:GetService("RunService").RenderStepped:Connect(function(dt)
				if not vp.Parent then c1:Disconnect() c2:Disconnect() c3:Disconnect() return end
				if not dragging then angle = angle + dt * 0.25 end
				local pos = center + Vector3.new(math.cos(angle) * math.cos(pitch), math.sin(pitch), math.sin(angle) * math.cos(pitch)) * dist
				cam.CFrame = CFrame.lookAt(pos, center)
			end)
			local hintBar = K.txt(vp, "Drag to turn · scroll to zoom", 0, VH - 26, VW, 18, 12, K.GREY)
			hintBar.ZIndex = 2
			local tp = new("TextButton", { Position = UDim2.fromOffset(COLX, PH - P - 48), Size = UDim2.fromOffset(CW, 48), BackgroundColor3 = C.iconBg,
				Text = "Teleport There", TextColor3 = C.text, TextSize = 16, Font = Enum.Font.GothamBold, AutoButtonColor = false, ZIndex = 42 }, panel)
			corner(tp, UDim.new(0, 12))
			stroke(tp, C.stroke, 1.5)
			if K.squish then K.squish(tp) end
			tp.MouseButton1Click:Connect(function()
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if not hrp then return end
				hrp.AssemblyLinearVelocity = Vector3.zero
				SPTS.moveTo("Wiki Teleport There", hrp, e.cf, true)
				tp.Text = "Teleported!"
				task.delay(1.5, function() if tp.Parent then tp.Text = "Teleport There" end end)
			end)
		end

		---------------- 5) the rows (label on the left, value on the right; scrolls only when there are too many)
		if #rows > 0 then
			local box = new("ScrollingFrame", { Position = UDim2.fromOffset(COLX, P + HEAD + 10), Size = UDim2.fromOffset(CW, boxH),
				BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.stroke,
				CanvasSize = UDim2.fromOffset(0, rowsH), ScrollingDirection = Enum.ScrollingDirection.Y }, panel)
			new("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, box)
			local rw = (rowsH > boxH) and (CW - 8) or CW   -- (leave room for the scroll bar)
			for i, r in ipairs(rows) do
				local f = new("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(rw, r.h), BackgroundColor3 = C.card, BorderSizePixel = 0 }, box)
				corner(f, UDim.new(0, 10))
				soft(stroke(f, C.stroke, 1))
				if r.label then
					K.txt(f, r.label, 12, 8, LW - 8, r.h - 16, 13, LABEL_C, Enum.Font.GothamMedium, Enum.TextXAlignment.Left).TextYAlignment = Enum.TextYAlignment.Top
					K.txt(f, r.text, 12 + LW, 8, rw - 24 - LW, r.h - 16, 14, r.col or C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Left).TextYAlignment = Enum.TextYAlignment.Top
				else
					K.txt(f, r.text, 12, 8, rw - 24, r.h - 16, 14, r.col or C.sub, Enum.Font.GothamBold, Enum.TextXAlignment.Left).TextYAlignment = Enum.TextYAlignment.Top
				end
			end
		end

		---------------- 6) a row of small pictures (pack contents, set items)
		if hasPics then
			local y0 = PH - P - 146 - 22
			K.txt(panel, picsTitle or "Contents", P + 4, y0, PW - 2 * P, 18, 13, LABEL_C, Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
			local strip = new("ScrollingFrame", { Position = UDim2.fromOffset(P, y0 + 22), Size = UDim2.fromOffset(PW - 2 * P, 146),
				BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.stroke,
				ScrollingDirection = Enum.ScrollingDirection.X, CanvasSize = UDim2.fromOffset(#e.pics * 114 - 6, 0) }, panel)
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, strip)
			for i, pc in ipairs(e.pics) do
				local f = new("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(108, 138), BackgroundColor3 = C.card, BorderSizePixel = 0 }, strip)
				corner(f, UDim.new(0, 10))
				stroke(f, K.RARITY[pc.rarity] or C.stroke, 1)
				local s2 = new("UIScale", { Scale = 0 }, f)
				task.delay(0.15 + i * 0.05, function() if s2.Parent then tw(s2, { Scale = 1 }, 0.35, Enum.EasingStyle.Back) end end)
				new("ImageLabel", { Position = UDim2.fromOffset(20, 8), Size = UDim2.fromOffset(68, 68), BackgroundTransparency = 1,
					Image = pc.image or "", ScaleType = Enum.ScaleType.Fit }, f)
				K.txt(f, pc.text or "", 4, 80, 100, 54, 12, C.text, Enum.Font.GothamBold)
			end
		end
	end
	-- the whole card is a button that opens the pop-up
	local function clickable(f, e)
		local b = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 5 }, f)
		b.MouseButton1Click:Connect(function() popup(e) end)
	end

	---------------------------------------------------------------- one card
	local function wideCard(g, i, e)
		local f = K.cardFrame(g, i, e.rarity)
		local x = 14
		local img
		if e.image and e.image ~= "" then
			img = new("ImageLabel", { Position = UDim2.fromOffset(10, 12), Size = UDim2.fromOffset(84, 84), BackgroundTransparency = 1,
				Image = e.image, ScaleType = Enum.ScaleType.Fit }, f)
			x = 104
		end
		K.lively(f, img, i, e.rarity, true)
		local w = 510 - x - 12
		K.txt(f, e.title, x, 8, w, 22, 16, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
		K.txt(f, e.sub or "", x, 30, w, 18, 13, e.subColor or (K.RARITY[e.rarity] or C.sub), Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
		K.txt(f, e.lines or "", x, 48, w, 34, 13, K.GREEN, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
		K.txt(f, e.extra or "", x, 82, w, 30, 12, K.GREY, nil, Enum.TextXAlignment.Left)
		clickable(f, e)
	end
	-- ITEMS: what each type is (from the SPTS wiki) + the guide cards on top of the Items page
	ITEM_WHAT = {
		Wing = "A pair of wings for your wing slot. Your first pair (Beginner Wings) comes from a Main Quest; more come from Shard Collector packs or the Exclusive Shop.",
		Armor = "An armor piece - armor gives you extra health (HP). Each gang has its own 5-piece set (Helmet, Shoulders, Body, Hands, Legs); stronger gangs drop better armor.",
		Aura = "A Presence aura - it multiplies how much Fist Strength, Body Toughness and Psychic Power you gain. You wear one at a time.",
	}
	local function guide(title, image, lines, extra, det)
		return { cat = "Guide", title = title, sub = "Guide - press to read", subColor = GOLD, image = image, lines = lines, extra = extra, details = det }
	end
	GUIDE.Items = {
		All = guide("About items", GAME_ICONS.alert, "Wings, Armor, Presence", "Where they come from, Shards, packs", bullets({
			{ "Types: Wings, Armor and Presence auras.", WHITE },
			{ "To wear: " .. WEAR.Wing:gsub("^Wear: ", "Wings ") .. ", " .. WEAR.Armor:gsub("^Wear: ", "Armor ") .. ", " .. WEAR.Aura:gsub("^Wear: ", "Presence ") .. ".", C.sub },
			{ "Where from:", WHITE } }, {
			"Shard Collector packs (Shards) - wings and Presence auras",
			"Gang enemies (Hunt) - armor sets",
			"Exclusive Shop (Shop Keeper) - for Shards",
			"A Main Quest - your first wings (Beginner Wings)" }, K.GREEN)),
		Wing = guide("About wings", GAME_ICONS.shard, "Packs or the Exclusive Shop", "Every pack has one pair of wings", D(
			{ "First pair: Beginner Wings, a Main Quest reward.", WHITE },
			{ "More: Shard Collector packs, or the Exclusive Shop (Shop Keeper).", WHITE },
			{ "Packs: Every pack has one pair of wings - it's the most likely item in that pack.", K.GREEN },
			{ "To wear: " .. WEAR.Wing:gsub("^Wear: ", ""), C.sub })),
		Armor = guide("About armor", GAME_ICONS.skull, "Dropped by gang enemies", "10% a kill (20% with x2 gamepass)", D(
			{ "What it does: Gives you extra health (HP).", WHITE },
			{ "Sets: Each of the 10 gangs (Bully up to Overlord) has its own 5-piece set: Helmet, Shoulders, Body, Hands, Legs. Stronger gangs drop better armor.", WHITE },
			{ "Drop chance: 10% a kill. With the x2 Armor Drop Chance gamepass: 20% (the sign above the gang shows it).", K.GREEN },
			{ "Note: The Hunt Index always shows the base chance.", C.sub },
			{ "Also: The Exclusive Shop sells some.", C.sub },
			{ "To wear: " .. WEAR.Armor:gsub("^Wear: ", ""), C.sub })),
		Presence = guide("About Presence", GAME_ICONS.sun, "Multiplies FS, BT and PP gains", "One at a time", D(
			{ "What it does: Multiplies how much Fist Strength, Body Toughness and Psychic Power you gain.", WHITE },
			{ "Example: Same dumbbell - no aura 1, Eye of Abyss 1.05, Singularity 2.42 (tested by the wiki).", K.GREEN },
			{ "Where from: Shard Collector packs (each pack has two, rarer than its wings) or the Exclusive Shop. Singularity is not from a pack.", WHITE },
			{ "Turn off: Disable Presence in Settings (unlocked by a Main Quest).", C.sub },
			{ "To wear: " .. WEAR.Aura:gsub("^Wear: ", ""), C.sub })),
	}

	local function picCard(g, i, e)
		local f = K.cardFrame(g, i, e.rarity)
		local img = new("ImageLabel", { Position = UDim2.fromOffset((160 - 84) / 2, 6), Size = UDim2.fromOffset(84, 84), BackgroundTransparency = 1,
			Image = e.image or "", ScaleType = Enum.ScaleType.Fit }, f)
		K.lively(f, img, i, e.rarity, true)
		K.txt(f, e.title, 4, 92, 152, 30, 13, Color3.new(1, 1, 1), Enum.Font.GothamBold)
		K.txt(f, e.sub or "", 4, 122, 152, 16, 11, K.RARITY[e.rarity] or C.sub, Enum.Font.GothamMedium)
		K.txt(f, e.lines or "", 4, 138, 152, 30, 12, K.GREEN, Enum.Font.GothamBold)
		K.txt(f, e.extra or "", 4, 168, 152, 48, 10, K.GREY)
		clickable(f, e)
	end

	---------------------------------------------------------------- one page: search box + filters + cards
	--   key = which list, filters = { "All", ... } (nil = none), pic = small picture cards, limit = most cards shown
	local function page(name, key, filters, pic, limit)
		return {
			type = "gallery", name = "Wiki " .. name, noSave = true, height = 300,
			build = function(row)
				local CW, CH, PER = 510, 118, 2
				if pic then CW, CH, PER = 160, 222, 6 end
				local GAP, TOP = 12, 64
				local box = new("TextBox", { Position = UDim2.fromOffset(22, 14), Size = UDim2.fromOffset(filters and 380 or 1020, 36),
					BackgroundColor3 = Color3.fromRGB(28, 28, 28), Text = "", PlaceholderText = "Search " .. name .. "...",
					PlaceholderColor3 = Color3.fromRGB(150, 150, 150), TextColor3 = Color3.new(1, 1, 1), TextSize = 15, Font = Enum.Font.Gotham,
					ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left }, row)
				corner(box, UDim.new(0, 12))
				stroke(box, C.stroke, 1)
				new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, box)
				local g = K.grid(row, TOP, CW, CH, GAP)
				local filter = filters and filters[1] or "All"
				local function render()
					K.clearGrid(g)
					local q = box.Text:lower():gsub("^%s+", ""):gsub("%s+$", "")
					local list = {}
					if key == "Search" then
						if #q >= 2 then
							for _, k in ipairs({ "Items", "Training", "Quests", "Skills", "Packs", "Hunt", "NPC", "Ranks" }) do
								for _, e in ipairs(all()[k]) do if e.find:find(q, 1, true) then list[#list + 1] = e end end
							end
						end
					else
						if key == "Ranks" and q == "" then local ok, y = pcall(youCard) if ok and y then list[1] = y end end
						if q == "" and GUIDE[key] and GUIDE[key][filter] then list[#list + 1] = GUIDE[key][filter] end   -- (the guide card comes first)
						for _, e in ipairs(all()[key]) do
							if (filter == "All" or e.cat == filter) and (q == "" or e.find:find(q, 1, true)) then list[#list + 1] = e end
						end
					end
					local shown = math.min(#list, limit or 400)
					for i = 1, shown do (pic and picCard or wideCard)(g, i, list[i]) end
					if shown == 0 then
						local empty = new("Frame", { LayoutOrder = 1, BackgroundTransparency = 1 }, g)
						K.txt(empty, (key == "Search" and #q < 2) and "Type at least 2 letters - searches every page (items, quests, skills, packs, ...)."
							or "Nothing found.", 0, 0, CW, CH, 14, C.sub)
					elseif #list > shown then
						local more = new("Frame", { LayoutOrder = shown + 1, BackgroundTransparency = 1 }, g)
						K.txt(more, ("+%d more - type more to narrow it down"):format(#list - shown), 0, 0, CW, CH, 13, C.sub)
						shown = shown + 1
					end
					K.fit(row, TOP, math.max(shown, 1), PER, CH, GAP)
				end
				local busy = 0
				box:GetPropertyChangedSignal("Text"):Connect(function()
					busy = busy + 1
					local my = busy
					task.delay(0.3, function() if my == busy then pcall(render) end end)   -- (waits until you stop typing)
				end)
				if filters then
					K.pills(row, filters, 1066 - 22 - #filters * 118 + 8, 15, filters[1], function(n, dir)
						filter = n
						K.slideSwap(row, g, dir, render)
					end)
				end
				task.defer(function() pcall(render) end)
			end,
		}
	end

	TAB_SCRIPTS.Wiki = { pages = {
		{ name = "Search", entries = { page("everything", "Search", nil, false, 40) } },
		{ name = "Training Spots", entries = { page("Training Spots", "Training", { "All", "Fist", "Body", "Psychic", "Gym", "Weights" }) } },
		{ name = "Items", entries = { page("Items", "Items", { "All", "Wing", "Armor", "Presence" }, true) } },
		{ name = "Quests", entries = { page("Quests", "Quests", { "Main", "Daily", "Weekly" }) } },
		{ name = "Skills", entries = { page("Skills", "Skills", { "All", "Skills", "Tools", "Settings" }) } },
		{ name = "Packs", entries = { page("Packs", "Packs") } },
		{ name = "Hunt", entries = { page("Hunt", "Hunt") } },
		{ name = "NPC", entries = { page("NPCs", "NPC") } },
		{ name = "Ranks", entries = { page("Ranks", "Ranks") } },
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
				SPTS.moveTo("Teleport to Player", mine, their.CFrame * CFrame.new(0, 0, 4), true)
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

-- PLAYERS -> a page of the Hunt tab (Special users + Hunt key users)
if TAB_SCRIPTS.Hunt and TAB_SCRIPTS.Hunt.pages and TAB_SCRIPTS.Players then
	table.insert(TAB_SCRIPTS.Hunt.pages, { name = "Players", entries = TAB_SCRIPTS.Players })
end

do
-- GRIND (Hunt tab, "Reputation" page - Special only): two of YOUR accounts farm kills on each other.
--   Sacrifice: every minute it goes next to the picked player, uses R (Sphere Punch) on them once, then waits to get killed.
--   Victory:   waits until the picked player turns Lawbreaker (or hits you), then Sphere Punches them until they're dead.
-- Only WHILE it's actually doing something (going there + waiting to die / fighting) it comes first: Auto Train / Auto
-- Quest / Auto Kill wait (SPTS.huntActive + SPTS.grindBusy). During the minute in between (the cooldown) they run as usual.
if SPTS.SPECIAL and TAB_SCRIPTS.Hunt and TAB_SCRIPTS.Hunt.pages then
	local VIM = game:GetService("VirtualInputManager")
	local RS = game:GetService("ReplicatedStorage")
	local SAC_EVERY = 60   -- seconds between two sacrifices
	local pick, sacOn, vicOn, sacRun, vicRun = nil, false, false, 0, 0
	local opts = { "(pick a player)" }
	local function refreshOpts()
		table.clear(opts)
		for _, p in ipairs(Players:GetPlayers()) do if p ~= player then opts[#opts + 1] = p.Name end end
		if #opts == 0 then opts[1] = "(nobody else here)" end
	end
	refreshOpts()
	local function target() return pick and Players:FindFirstChild(pick) or nil end
	local function partsOf(p)
		local c = p and p.Character
		return c and c:FindFirstChildOfClass("Humanoid"), c and c:FindFirstChild("HumanoidRootPart")
	end
	-- R = Sphere Punch: the hub sends what R sends (aimed at pos, no mouse needed). No remote -> presses R.
	local function sphere(pos)
		local rem = RS:FindFirstChild("RemoteEvent")
		if rem then pcall(function() rem:FireServer({ "Skill_SpherePunch", pos }) end) return end
		pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.R, false, game)
			task.wait(0.05)
			VIM:SendKeyEvent(false, Enum.KeyCode.R, false, game)
		end)
	end
	-- the picked player's status as the player list (top right) shows it: the label next to their name
	local function statusOf(p)
		local pg = player:FindFirstChildOfClass("PlayerGui")
		if not (pg and p) then return nil end
		for _, l in ipairs(pg:GetDescendants()) do
			if l:IsA("TextLabel") and (l.Text == p.Name or l.Text == p.DisplayName) and l.Parent then
				for _, sib in ipairs(l.Parent:GetChildren()) do
					if sib ~= l and sib:IsA("TextLabel") and sib.Text ~= "" and sib.Text ~= l.Text then return sib.Text end
				end
			end
		end
		return nil
	end
	-- "busy" only while acting (not during the cooldown): then everything else waits
	local acting = { sac = false, vic = false }
	local function setActing(k, v)
		local was = acting.sac or acting.vic
		acting[k] = v and true or false
		local now = acting.sac or acting.vic
		SPTS.grindBusy = now
		if now then SPTS.huntActive = true elseif was then SPTS.huntActive = false end
	end
	local info = { type = "info", name = "Grind Status", icon = "📊", noSave = true, desc = "Pick your other account, then turn one toggle on." }
	local function say(t) if info._desc and info._desc.Text ~= t then info._desc.Text = t end end

	local pickRow = {
		type = "dropdown", name = "Grind Player", icon = "👤", options = opts, default = opts[1], width = 300, noSave = true,
		desc = "Your other account (the one that gets killed / that kills you).",
		onOpen = refreshOpts,
		callback = function(o) pick = Players:FindFirstChild(o) and o or nil end,
	}
	local sacRow = {
		type = "toggle", name = "Sacrifice", icon = "🩸", noSave = true,
		desc = "Every minute: goes next to the Grind Player, uses R (Sphere Punch) on them once, then waits to get killed. In between, your other features keep running.",
		callback = function(v)
			sacOn = v == true
			sacRun = sacRun + 1
			if not sacOn then setActing("sac", false) say("Sacrifice off.") return end
			local my = sacRun
			task.spawn(function()
				local nextAt = 0
				while sacOn and alive and my == sacRun do
					setActing("sac", false)   -- (cooldown / waiting: everything else runs)
					local t = target()
					local hum, hrp = partsOf(player)
					local th, thrp = partsOf(t)
					if not t then say("Pick the Grind Player first.")
					elseif not (hum and hrp and hum.Health > 0) or SPTS.tpHeld() then say("Waiting for you to respawn...")
					elseif not (th and thrp and th.Health > 0) then say(("Waiting for %s..."):format(t.Name))
					elseif os.clock() < nextAt then say(("Next sacrifice in %d s"):format(math.ceil(nextAt - os.clock())))
					else
						-- next to them, facing them, then R (Sphere Punch) once - from here until you die, it comes first
						setActing("sac", true)
						local back = thrp.CFrame * CFrame.new(0, 0, 6)
						hrp.AssemblyLinearVelocity = Vector3.zero
						SPTS.moveTo("Sacrifice", hrp, CFrame.lookAt(back.Position, Vector3.new(thrp.Position.X, back.Position.Y, thrp.Position.Z)), false)
						task.wait(0.3)
						sphere(thrp.Position)
						SPTS.log("hunt", "Sacrifice: attacked " .. t.Name .. " - waiting to get killed")
						nextAt = os.clock() + SAC_EVERY
						-- wait to die (max 40 s)
						local w0 = os.clock()
						while sacOn and alive and my == sacRun and hum.Parent and hum.Health > 0 and os.clock() - w0 < 40 do
							say(("Waiting to get killed by %s... %d s"):format(t.Name, os.clock() - w0))
							task.wait(0.3)
						end
					end
					task.wait(0.3)
				end
			end)
		end,
	}
	local vicRow = {
		type = "toggle", name = "Victory", icon = "🏆", noSave = true,
		desc = "Waits until the Grind Player turns Lawbreaker (or hits you), then Sphere Punches them until they're dead. While waiting, your other features keep running.",
		callback = function(v)
			vicOn = v == true
			vicRun = vicRun + 1
			if not vicOn then setActing("vic", false) say("Victory off.") return end
			local my = vicRun
			task.spawn(function()
				local lastHp, hitAt = nil, 0
				while vicOn and alive and my == vicRun do
					setActing("vic", false)   -- (waiting: everything else runs)
					local t = target()
					local hum, hrp = partsOf(player)
					local th, thrp = partsOf(t)
					if hum then
						if lastHp and hum.Health < lastHp - 1 and thrp and hrp and (thrp.Position - hrp.Position).Magnitude < 60 then hitAt = os.clock() end
						lastHp = hum.Health
					end
					if not t then say("Pick the Grind Player first.")
					elseif not (hum and hrp and hum.Health > 0) then say("Waiting for you to respawn...") lastHp = nil
					elseif not (th and thrp and th.Health > 0) then say(("Waiting for %s to come back..."):format(t.Name))
					else
						local st = statusOf(t) or "?"
						local bad = st:lower():find("lawbreaker", 1, true) or os.clock() - hitAt < 3
						if not bad then
							say(("%s is %s - waiting for them to attack"):format(t.Name, st))
						else
							-- fight: face them and Sphere Punch about every 1.1 s until they're dead (max 20 s)
							setActing("vic", true)   -- (fighting: it comes first)
							SPTS.log("hunt", ("Victory: %s is %s - attacking"):format(t.Name, st))
							local f0 = os.clock()
							while vicOn and alive and my == vicRun and th.Parent and th.Health > 0 and hum.Health > 0 and os.clock() - f0 < 20 do
								hrp.CFrame = CFrame.lookAt(hrp.Position, Vector3.new(thrp.Position.X, hrp.Position.Y, thrp.Position.Z))
								sphere(thrp.Position)
								say(("Attacking %s (%s)"):format(t.Name, st))
								task.wait(1.05 + math.random() * 0.3)
							end
							hitAt = 0
						end
					end
					task.wait(0.4)
				end
			end)
		end,
	}
	table.insert(TAB_SCRIPTS.Hunt.pages, { name = "Reputation", entries = { pickRow, sacRow, vicRow, info } })
end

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
	-- optional entry.stops = the exact values the slider can have (spread evenly along the bar), e.g. 10,11,...,15,20,25...
	local stops = entry.stops
	local function stopIdx(v)
		local bi, bd = 1, math.huge
		for i, sv in ipairs(stops) do
			local d = math.abs(sv - v)
			if d < bd then bi, bd = i, d end
		end
		return bi
	end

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
		if stops then a = (#stops > 1) and (stopIdx(value) - 1) / (#stops - 1) or 0 end
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		valueLbl.Text = entry.format and entry.format(value) or (tostring(value) .. suffix)
	end

	-- Sets the slider value (rounded to the step) and fires its callback.
	local function setValue(v, fire)
		if stops then
			v = stops[stopIdx(v)]
		else
			v = min + math.floor((v - min) / step + 0.5) * step
			v = math.clamp(math.round(v * 10000) / 10000, min, max)
		end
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
		if stops then setValue(stops[math.floor(a * (#stops - 1) + 0.5) + 1], true) else setValue(min + a * (max - min), true) end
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
						if not picked[opt] and entry.maxPicked then   -- a limit on how many can be ticked
							local n = 0
							for _ in pairs(picked) do n = n + 1 end
							if n >= entry.maxPicked then
								if entry.onMax then safe(entry.onMax, opt) end
								return
							end
						end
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
		-- (no auto focus: the dropdown opens as a plain list; tap the Search box when you want to type)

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
			-- LAZY: built the first time its page is actually shown (nothing heavy is made for pages you never open)
			task.spawn(function()
				local function shown()
					local o = row
					while o and not o:IsA("ScreenGui") do
						if o:IsA("GuiObject") and not o.Visible then return false end
						o = o.Parent
					end
					return o ~= nil
				end
				while alive and row.Parent and not shown() do task.wait(0.4) end
				if not (alive and row.Parent) then return end
				local ok, err = pcall(entry.build, row)
				if not ok then warn("[WORST Hub] " .. tostring(entry.name) .. ": " .. tostring(err)) end
			end)
		end
	end,
}

-- CARD POPUP: click a card (not its toggle / slider / ...) and it opens big: the full name, the FULL description (wrapped, nothing cut
-- off) and the real control of that card (it is moved into the popup while it is open and goes back to the card when it closes).
local CardPop = { cur = nil }
do
	local TextService = game:GetService("TextService")
	local function plain(t) return (tostring(t or ""):gsub("<[^>]+>", "")) end
	function CardPop.close()
		local c = CardPop.cur
		if not c then return end
		CardPop.cur = nil
		if c.conn then c.conn:Disconnect() end
		if c.row and c.row.Parent then
			for _, o in ipairs(c.moved) do if o.Parent == c.panel then o.Parent = c.row end end
		end
		c.back:Destroy()
	end
	function CardPop.open(row, entry, before)
		CardPop.close()
		if closeOpenDropdown then pcall(closeOpenDropdown) end
		local W = 1066
		local moved = {}
		for _, o in ipairs(row:GetChildren()) do if not before[o] then moved[#moved + 1] = o end end
		local back = new("TextButton", {
			Name = "CardPopup", Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1,
			Text = "", AutoButtonColor = false, Active = true, ZIndex = 40, BorderSizePixel = 0,
		}, window)
		local panel = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 16), Size = UDim2.fromOffset(W, 240),
			BackgroundColor3 = Color3.fromRGB(16, 16, 16), BorderSizePixel = 0, Active = true, ZIndex = 41,
		}, back)
		corner(panel, UDim.new(0, 20))
		stroke(panel, C.stroke, 1.5)
		badge(panel, nil, entry.icon or "▶", 48, 42, 48)
		local nm = label(panel, entry.name or "", 92, 42, 22, C.text, Enum.Font.GothamMedium)
		nm.Size = UDim2.fromOffset(640, 32)
		new("Frame", { Position = UDim2.fromOffset(30, 84), Size = UDim2.fromOffset(W - 60, 1), BackgroundColor3 = C.stroke, BackgroundTransparency = 0.4, BorderSizePixel = 0 }, panel)
		local desc = new("TextLabel", {
			Position = UDim2.fromOffset(30, 100), Size = UDim2.fromOffset(W - 60, 24), BackgroundTransparency = 1, RichText = true,
			TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			TextSize = 18, Font = Enum.Font.Gotham, TextColor3 = C.text, Text = "",
		}, panel)
		local close = new("TextButton", {
			Size = UDim2.fromOffset(110, 34), BackgroundColor3 = FIELD, BorderSizePixel = 0, AutoButtonColor = false,
			Text = "Close", TextColor3 = C.text, TextSize = 16, Font = Enum.Font.GothamMedium,
		}, panel)
		corner(close, UDim.new(0, 10))
		stroke(close, C.stroke, 1)
		local function layout()
			local txt = tostring(entry._desc and entry._desc.Text or entry.desc or "")
			desc.Text = txt ~= "" and txt or "(no description)"
			local ok, sz = pcall(function() return TextService:GetTextSize(plain(desc.Text), 18, Enum.Font.Gotham, Vector2.new(W - 60, 5000)) end)
			local h = (ok and sz.Y or 40) + 6
			desc.Size = UDim2.fromOffset(W - 60, h)
			local total = 100 + h + 20 + 34 + 20
			panel.Size = UDim2.fromOffset(W, math.max(total, 150))
			close.Position = UDim2.fromOffset(W - 30 - 110, panel.Size.Y.Offset - 20 - 34)
		end
		layout()
		for _, o in ipairs(moved) do o.Parent = panel end
		local c = { row = row, panel = panel, back = back, moved = moved }
		if entry._desc then c.conn = entry._desc:GetPropertyChangedSignal("Text"):Connect(layout) end
		CardPop.cur = c
		back.MouseButton1Click:Connect(CardPop.close)
		close.MouseButton1Click:Connect(CardPop.close)
		tween(back, { BackgroundTransparency = 0.45 }, 0.15)
		tweenX(panel, { Position = UDim2.new(0.5, 0, 0.5, 0) }, 0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end
end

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
			-- the whole card is a button: a click on it (not on its control) opens the Card popup. It sits first, so the controls are above it.
			local hit = new("TextButton", { Name = "CardHit", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, BorderSizePixel = 0 }, row)

			badge(row, nil, entry.icon or "▶", 48, 42, 48)
			entry._title = label(row, entry.name or "Unnamed", 92, 30, 19, C.text, Enum.Font.GothamMedium)
			-- kept on the entry so scripts can show live status text here
			local descLabel = label(row, entry.desc or "", 92, 57, 16, C.sub, Enum.Font.Gotham)
			local narrow = entry.type == "dropdown" or entry.type == "keybind" or entry.type == "slider"
			descLabel.Size = UDim2.fromOffset(entry.type == "configsave" and 500 or (entry.type == "info" and 940 or (narrow and 590 or 720)), 24)
			descLabel.TextTruncate = Enum.TextTruncate.AtEnd
			entry._desc = descLabel
			local before = {}
			for _, o in ipairs(row:GetChildren()) do before[o] = true end

			entry._id = idPrefix .. "/" .. tostring(entry.name or i)
			entry._row, entry._list, entry._order = row, list, i
			local build = builders[entry.type or "button"]
			if build then
				build(row, entry)
			else
				warn("[WORST Hub] unknown control type: " .. tostring(entry.type))
			end
			hit.MouseButton1Click:Connect(function() CardPop.open(row, entry, before) end)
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

	label(page, (tabName == "Main" and SPTS.SPECIAL) and "Special" or (tabName == "Wiki" and "SPTS Wiki") or tabName, 322, 119, 30, C.text, Enum.Font.GothamBold).RichText = false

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

-- PER ACCOUNT: every Roblox account has its own saved configuration, config_<UserId>.json
-- (so accounts on the same device never load each other's toggles). A new account starts fresh (defaults).
-- The old shared config.json is not used anymore. Named configurations (Configuration List) stay shared.
Config.FILE = "config_" .. tostring(player.UserId) .. ".json"

-- Saves the configuration (config_<UserId>.json).
function Config.save(silent)
	Store.write(Config.FILE, HttpService:JSONEncode(Config.collect()))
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
	local raw = autoOn and Store.read(Config.FILE)   -- (this account's own file)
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
				rejoin = { "Auto Rejoin", "🔄" }, reborn = { "Auto Reborn", "♻" }, sellon = { "Auto Enable Sell", "🔛" }, weight = { "Auto Buy Weight", "🏋" }, equip = { "Auto Train", "🏋" }, quest = { "Auto Quest", "📜" }, hunt = { "Auto Kill", "👊" }, packs = { "Auto Open Packs", "🛍" }, buy = { "Auto Buy Multipliers", "🛒" }, hop = { "Auto Server Hop", "🔀" }, hopver = { "Hop until below v1.17", "🔎" },
				dna = { "Auto Buy DNA", "🧬" }, alter = { "Auto Body Alter", "🔁" }, sweight = { "Smart Weight", "🧠" }, sdna = { "Smart DNA", "🧬" },
				kill = { "Auto Kill", "☠" }, tp = { "Teleport", "🚀" }, webhook = { "Webhook Logger", "📡" },
			}
			SPTS.statusMeta = META   -- (the Active list in the top bar uses the same card titles)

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
				-- While the opening animation runs the idle texts stay completely hidden: their outline (the text stroke the hub adds to every
				-- text) would still show as a ghost "Nothing queued" even with the text itself invisible.
				local introRunning = FX.introA ~= nil
				for _, idle in ipairs(record.homeIdle or {}) do
					if idle.Parent then
						if introRunning then
							if idle.TextStrokeTransparency < 1 then idle.TextStrokeTransparency = 1 end
						elseif idle.TextStrokeTransparency >= 1 and (PERF.TEXT_OUTLINE or idle.TextSize >= PERF.OUTLINE_MIN_SIZE) then
							idle.TextStrokeTransparency = 0.55   -- (what the hub gives every text; back after the opening)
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

		-- the page scrolls: box 1 = the log lines (exactly 10 visible, slide inside it for the rest), box 2 = the Updates list below it
		local outer = new("ScrollingFrame", {
			Position = UDim2.fromOffset(322, 226), Size = UDim2.fromOffset(1090, 620), BackgroundTransparency = 1, BorderSizePixel = 0,
			ScrollBarThickness = 4, ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, page)
		new("UIListLayout", { Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }, outer)
		new("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 12) }, outer)
		local logsBox = new("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(1060, 618), BackgroundColor3 = C.card, BackgroundTransparency = 0.5, BorderSizePixel = 0 }, outer)
		corner(logsBox, UDim.new(0, 16))
		stroke(logsBox, C.stroke, 1.5)
		local list = new("ScrollingFrame", {
			Position = UDim2.fromOffset(8, 7), Size = UDim2.fromOffset(1044, 604), BackgroundTransparency = 1, BorderSizePixel = 0,
			ScrollBarThickness = 4, ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, logsBox)
		new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 8) }, list)
		local empty = new("TextLabel", {
			LayoutOrder = 1e9, Size = UDim2.fromOffset(1030, 52), BackgroundTransparency = 1, Text = "Nothing yet. Things show up here as they happen.",
			TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.Gotham,
		}, list)

		local ICON = { stage = "⬆", weight = "🏋", death = "💀", quest = "✅", talk = "💬", buy = "🛒", retreat = "↩", hunt = "👊", info = "•" }
		local function clockText(t)
			local d = os.date("*t", t)
			return string.format("%02d:%02d:%02d", d.hour, d.min, d.sec)
		end
		local rows, order = {}, 0
		-- PAGES (pills under the title): All / Hunt / Training / Deaths / Quests / Buy / Anti / TP / System. Each log line belongs to one page.
		local rowCat = setmetatable({}, { __mode = "k" })
		local function catOf(e)
			local k, t = e.kind, tostring(e.text or "")
			if k == "hunt" then return "Hunt" end
			if k == "death" then return "Deaths" end
			if k == "quest" or k == "talk" then return "Quests" end
			if k == "buy" then return "Buy" end
			if k == "stage" or k == "weight" or k == "retreat" then return "Training" end
			if t:find("^Hunt") or t:find("^Quick Kill") then return "Hunt" end
			if t:find("^Anti") or t:find("^Show Aura") or t:find("^Server") or t:find("^Moved by") or t:find("^You teleported")
				or t:find("^Teleport") or t:find("^Tween") then return "Anti / TP" end
			if t:find("^Moved ") or t:find("^Estimate check") or t:find("^Flying") or t:find("^The jump") or t:find("^No ")
				or t:find("^Couldn") then return "Training" end
			return "System"
		end
		local curPage = "All"
		local pillBtns = {}
		local function applyFilter()
			local any = false
			for _, r in ipairs(rows) do
				local vis = (curPage == "All") or (rowCat[r] == curPage)
				if r.Visible ~= vis then r.Visible = vis end
				if vis then any = true end
			end
			empty.Visible = not any
			empty.Text = (#rows == 0) and "Nothing yet. Things show up here as they happen." or "Nothing on this page yet."
			list.CanvasPosition = Vector2.zero
			for nm, b in pairs(pillBtns) do b.BackgroundColor3 = (nm == curPage) and Color3.fromRGB(58, 58, 58) or Color3.fromRGB(28, 28, 28) end
		end
		do
			local px = 326
			for _, nm in ipairs({ "All", "Hunt", "Training", "Deaths", "Quests", "Buy", "Anti / TP", "System" }) do
				local w = 34 + #nm * 9
				local b = new("TextButton", {
					Position = UDim2.fromOffset(px, 186), Size = UDim2.fromOffset(w, 34), BackgroundColor3 = Color3.fromRGB(28, 28, 28), AutoButtonColor = false,
					Text = nm, TextColor3 = Color3.fromRGB(235, 235, 235), TextSize = 15, Font = Enum.Font.GothamMedium,
				}, page)
				corner(b, UDim.new(0, 12))
				stroke(b, C.stroke, 1)
				pillBtns[nm] = b
				b.MouseButton1Click:Connect(function() curPage = nm applyFilter() end)
				px = px + w + 8
			end
			pillBtns["All"].BackgroundColor3 = Color3.fromRGB(58, 58, 58)
		end
		local function addRow(e)
			order = order - 1   -- smaller LayoutOrder = higher up: the newest line is on top
			local r = new("Frame", {
				LayoutOrder = order, Size = UDim2.fromOffset(1030, 52), BackgroundColor3 = C.card, BackgroundTransparency = CARD_T, BorderSizePixel = 0,
			}, list)
			corner(r, UDim.new(0, 14))
			stroke(r, C.stroke, 1, 0.3)
			badge(r, nil, ICON[e.kind] or "•", 30, 26, 34)
			local tl = label(r, clockText(e.t), 62, 26, 14, C.sub, Enum.Font.GothamMedium)
			tl.Size, tl.RichText = UDim2.fromOffset(80, 20), false
			local tx = label(r, e.text, 140, 26, 16, C.text, Enum.Font.Gotham)
			tx.Size, tx.RichText, tx.TextTruncate = UDim2.fromOffset(874, 24), false, Enum.TextTruncate.AtEnd
			rows[#rows + 1] = r
			rowCat[r] = catOf(e)
			r.Visible = (curPage == "All") or (rowCat[r] == curPage)
			if #rows > 100 then rows[1]:Destroy(); table.remove(rows, 1) end   -- (only the newest 100 lines are drawn: fewer pieces = faster)
			if r.Visible then empty.Visible = false end
		end
		for i = math.max(1, #SPTS.logs - 99), #SPTS.logs do addRow(SPTS.logs[i]) end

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
			empty.Visible, empty.Text = true, "Nothing yet. Things show up here as they happen."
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

	-- UPDATES box (under the log lines): every update we make, newest first. Add the next update at the TOP of SPTS.UPDATES.
	SPTS.UPDATES = {
		{ title = "Sinstick v1.4", lines = {
			"Author's Updates 1-47 merged into Sinstick. Differences from the author's version:",
			"Special = your UserId in SPECIAL_IDS (top of the script), not the loader. Hops / Auto Execute load the Sinstick repo, not the loader.",
			"Hidden (Under the Map): every Special account (the author's 3-account list is not used). Website / phone dashboard page left out.",
			"Kept: Hop if fix, strict Server Count auto hop with a fresh server list, Hop until below v1.17 (5 s countdown), no Auto Kill death lock.",
		} },
		{ title = "Update 47  ·  5 Dec 2026", lines = {
			"Random places are closer to the centre now: the \"around\" radius went from 15 to 8 studs (some Psychic places were a bit outside the training area).",
			"New Gain failsafe (Psychic, Auto Train): every 60 s it compares your REAL gain with the EXPECTED one (multipliers, boosts, area give). Under 50% two times in a row = the hub goes to the CENTRE of that Psychic area and stays there (Player Mode flies there). Logs show \"Gain check\" lines and \"Gain failsafe\". It acts once per 10 minutes at most. Only Psychic for now. Not tested in-game.",
		} },
		{ title = "Update 46  ·  5 Dec 2026", lines = {
			"Fix: Hop If Player Near Spot no longer hops when nothing is running. Before, the Main Train dropdown on Body Toughness was enough, even with Auto Train off. Now the hub must be working (Auto Train, Auto Kill, Hunt, or standing at a training spot). Not tested in-game.",
		} },
		{ title = "Update 45  ·  5 Dec 2026", lines = {
			"Hop If Player Near Spot now also works while Hidden (Under the Map) is ON, whatever the main training is. A player inside the Avoid Radius (measured from where you stand under the map) makes the hub hop. Before, it only worked while training Body Toughness. Not tested in-game.",
		} },
		{ title = "Update 44  ·  5 Dec 2026", lines = {
			"Hunt with Hidden (Under the Map) ON: the pulled NPCs are now held 12 studs LOWER than you (still 6 in front), so the Sphere Punch goes down toward them and nobody can see the ball in the sky. (With the real R key, the mouse is put on them as before; if they're off screen the remote is used.) Not tested in-game.",
		} },
		{ title = "Update 43  ·  5 Dec 2026", lines = {
			"Spam Sphere is now saved like the other toggles: if it was ON, it is ON again after you execute (it was always OFF before). Not tested in-game.",
		} },
		{ title = "Update 42  ·  5 Dec 2026", lines = {
			"Hunt: target \"Rogue + Slayer\" now pulls NPCs up to 450 studs away (was 300), so it gets all the Rogue and the Slayer. Every other target is still 300. Not tested in-game.",
		} },
		{ title = "Update 41  ·  5 Dec 2026", lines = {
			"NEW Move Method: Player Mode (Settings > General). The hub flies you to the place like a player: fixed points (A first, the gates, the ways in), turning slowly like the arrow keys, looking the way it flies. No tween, no long teleports. It lands after arriving (not while Hunt runs, not under the map, not while the chain / Meditate stays in the air) and takes off again on the next move.",
			"Where you are is worked out from your position, so no Reset is needed: the area you are in has an exit, then the way goes on. After a death it plans again from the spawn. Same area = straight there. Can't fly (or 3 failed take-offs) = jump, then teleport. Stuck 3 s within 10 studs = teleport to that point.",
			"Player Mode has its OWN points: the Teleport spots are not changed. Not tested in-game.",
		} },
		{ title = "Update 40  ·  5 Dec 2026", lines = {
			"The Servers page (Settings) is now also there for Normal accounts, not only Special: Server Details, Copy Server ID, Join Server ID, Auto Execute after Hop / Rejoin, Auto Rejoin when kicked, Server Count, Hop if, Auto Server Hop and Hop Now. Shop and Players stay Special only.",
		} },
		{ title = "Update 39  ·  4 Dec 2026", lines = {
			"Sphere Punch on PC now presses the REAL R key (the game plays the animation and sends the punch itself). The mouse is moved onto the NPCs first, so don't use the mouse while Hunt or Spam Sphere is punching. Phone / no key presses / NPC off screen / a text box in focus: the remote is used like before (no animation).",
		} },
		{ title = "Update 38  ·  4 Dec 2026", lines = {
			"New toggle \"Spam Sphere\" (Hunt > Kill, under Reset Fear): sends the Sphere Punch again and again, every cooldown, in front of you - even with no NPC. Off every time you execute.",
		} },
		{ title = "Update 37  ·  4 Dec 2026", lines = {
			"Hidden: Slayer now needs 100Qi Total Power (Fist + Body Toughness), instead of the board's 490Qi. Then the 10% punch test decides.",
		} },
		{ title = "Update 36  ·  4 Dec 2026", lines = {
			"Hidden: Slayer no longer has a Total Power minimum (it was 490Qi). Only the 10% punch test decides. Rogue still needs 20Qi; the other NPCs are unchanged.",
		} },
		{ title = "Update 35  ·  4 Dec 2026", lines = {
			"The Under the Map toggle is now called \"Hidden\". The test punch now only has to take 10% of the NPC's HP (was 30%). Saved \"needs more Fist\" notes from the old rule are dropped, so every NPC is tested again.",
		} },
		{ title = "Update 34  ·  4 Dec 2026", lines = {
			"Every time Auto Train takes off to fly (jump + fly), 0.7 s, 1.6 s and 2.8 s later the hub teleports you back to the training spot CFrame if you are more than 1.5 studs from it (before, only when you were thrown outside the spot). You keep flying. Not while Hunt is active. The Logs say how far you were.",
		} },
		{ title = "Update 33  ·  4 Dec 2026", lines = {
			"Auto Train spot move while flying (BT chain / Meditate / dumbbell): you still stay in the air, but after the tool is on and the flight has settled, the hub teleports to the spot CFrame once more, so you are not left floating above it.",
		} },
		{ title = "Update 32  ·  4 Dec 2026", lines = {
			"Under the Map (Risky) is now only for 3 accounts. Everyone else does not see the toggle and it can never turn on.",
		} },
		{ title = "Update 31  ·  4 Dec 2026", lines = {
			"Respawn Wait slider: now starts at 10 s. It goes up 1 s at a time until 15 s, then 5 s at a time (up to 5 minutes).",
		} },
		{ title = "Update 30  ·  4 Dec 2026", lines = {
			"Avoid Radius slider now goes up to 1000 studs (was 300).",
		} },
		{ title = "Update 29  ·  4 Dec 2026", lines = {
			"Show Aura + Round Radius ON: a see-through grey ball (the real shape of the check) now shows around you, on top of the flat circle. Round Radius OFF: only the flat circle.",
		} },
		{ title = "Update 28  ·  4 Dec 2026", lines = {
			"Show Aura: the circle now shows whenever Show Aura is ON. Before, it also needed Hop If Player Near Spot on, Body Toughness training and something working, so it was often hidden.",
		} },
		{ title = "Update 27  ·  4 Dec 2026", lines = {
			"New toggle \"Round Radius\" (default ON = same as before). ON: the Avoid Radius is a ball, so a player above or below you counts. OFF: flat - only players at about your height (10 studs up/down) inside the radius count. It is used by Hop If Player Near Spot and Hop for all (Test).",
		} },
		{ title = "Update 26  ·  4 Dec 2026", lines = {
			"New test toggle \"Hop for all (Test)\" (Hop If Player Near Spot area): whatever you are doing, a player inside the Avoid Radius around you shows a pop-up saying the hub would hop. It does not really hop. The pop-up disappears when they leave the radius.",
		} },
		{ title = "Update 25  ·  4 Dec 2026", lines = {
			"Under the Map (Risky): new icon (the old one showed as an empty box).",
		} },
		{ title = "Update 24  ·  4 Dec 2026", lines = {
			"Hop / rejoin (Auto Execute): the loader address now ends with a changing number, so the executor can't reuse an old cached copy of the loader (that is why a loader update did not show up).",
		} },
		{ title = "Update 23  ·  4 Dec 2026", lines = {
			"Under the Map (Risky) now works for EVERY NPC (all have an under-the-map CFrame). Rules per NPC: (1) Total Power (Fist + Body) must reach the minimum - Rogue 20Qi, the others their recommended TP; (2) at the NORMAL spot one Sphere Punch must take 30% of its HP - passed = it hunts from under the map from then on (saved); not passed = it trains until your FIST (only Fist, not Body Toughness) is enough, then tests again.",
			"Strongest + Under the Map picks the strongest NPC that passes those rules. It still ignores \"died here\" and Too Tough. New CFrame for Rogue + Slayer.",
		} },
		{ title = "Update 22  ·  4 Dec 2026", lines = {
			"Logs (System): one line at start - \"Version: Special / Normal | account: <name> | why\". It says if the loader set Special, if the loader said Normal (name not in its list), or if there was no loader flag (hub run directly / old autoexecute).",
		} },
		{ title = "Update 21  ·  4 Dec 2026", lines = {
			"Under the Map (Risky) now has a minimum: Rogue needs 20Qi Total Power (Fist + Body, the real bare minimum); Slayer follows its recommended Total Power (the Wiki / board number); Rogue + Slayer needs both. Under the minimum it trains and the status says what it needs. It still ignores \"died here\" and Too Tough.",
		} },
		{ title = "Update 20  ·  4 Dec 2026", lines = {
			"Under the Map (Risky) now also works for the target \"Rogue + Slayer\": it has its own under-the-map CFrame (one spot that reaches both). Same rules: no requirement / \"died here\" / Too Tough checks while the toggle is ON.",
		} },
		{ title = "Update 19  ·  4 Dec 2026", lines = {
			"Hunt: the toggle \"Don't Die\" is now \"Under the Map (Risky)\" (Special only). Rogue's normal CFrame is back; the new low CFrame (far enough that they can't hit you, close enough that they spawn) is only used when this toggle is ON.",
			"Slayer got its own under-the-map CFrame too. ON = Rogue and Slayer are hunted from there, with no requirement / \"died here\" / Too Tough checks. Any other Target while it is ON goes to Rogue. Rogue + Slayer keeps its old spot.",
		} },
		{ title = "Update 18  ·  4 Dec 2026", lines = {
			"Hunt > Kill: new toggle \"Don't Die\" (Special only, under Pull enemies). ON = Auto Kill goes to Rogue's CFrame and hunts Rogue there, whatever the Target says, and does not care about the requirement, the \"died here\" lock or Too Tough for Rogue. Only Rogue for now. The low-HP rule (under 40%) still applies.",
		} },
		{ title = "Update 17  ·  4 Dec 2026", lines = {
			"Hunt: Rogue has a new CFrame (the spot you stand on while fighting Rogue). Rogue + Slayer keeps its own spot.",
		} },
		{ title = "Update 16  ·  4 Dec 2026", lines = {
			"Hop / rejoin (Auto Execute) now loads the SPTS Loader file (Serverhop repo) instead of the hub itself. The router checks the account name again, sets Special / Normal and loads the hub, so the check is never lost.",
		} },
		{ title = "Update 15  ·  4 Dec 2026", lines = {
			"Normal now trains exactly like Special: same Main / Sub Train lists, and Auto Quest uses the chain, the dumbbell (Fist Weight) and Psychic + Body Toughness the same way, so Main Quests work the same. Normal only misses the extras: Shop tab, Servers page, Players page, and the Hunt tab needs a key.",
		} },
		{ title = "Update 14  ·  4 Dec 2026", lines = {
			"Server hop / Auto Execute: the script that runs again in the new server now carries your Special / Normal flag. Before, a hop would have started every account as Normal.",
		} },
		{ title = "Update 13  ·  4 Dec 2026", lines = {
			"Webhook: new switch \"Edit One Message\" (on by default). ONE status message edits itself instead of sending a new one each time: what you train, tokens, what the hub is doing and running totals (deaths, hunt kills, quests, hops, problems). The bar turns red / amber / green for 10 min after a player kill or safety hop / staff teleport / Main Quest. \"Edit Every\" sets how often (10-120 s); hops and staff teleports edit it right away.",
			"Webhook: new switch \"Logs Message\" (off by default): a second message that edits itself every minute with the newest log lines that fit.",
			"The message IDs are saved with the link, so after a rejoin the hub keeps editing the same messages (a deleted message is posted again). Off = the old digest messages.",
		} },
		{ title = "Update 12  ·  4 Dec 2026", lines = {
			"Hop If Player Near Spot (Anti Report) now only works while the training is Body Toughness - that includes Body Chains and Death Grind. With Fist / Psychic / Movement / Jump a player near the spot no longer makes the hub hop. The Show Aura circle follows the same rule.",
		} },
		{ title = "Update 11  ·  4 Dec 2026", lines = {
			"Normal / Special is back: the loader sets getgenv().SPTS_SPECIAL = true for Special accounts. Special: all Main Train / Sub Train options, Shop tab, Hunt without a key, Players page, Servers page. Normal: shorter Sub Train lists, no Shop / Servers, Hunt tab needs a key. Without the flag the hub runs as Normal.",
		} },
		{ title = "Update 10  ·  3 Dec 2026", lines = {
			"Minimize on PC: no shrinking (it cost about 5 FPS). The window disappears at once and the W bubble pops in; press the bubble or the minimize key and the window is back right away, same place, tab and scroll. Phone is unchanged (it still shrinks).",
		} },
		{ title = "Update 9  ·  3 Dec 2026", lines = {
			"Minimize on PC: the shrinking and the W bubble are back (press the bubble or the minimize key to open). The window is only hidden, not unloaded, and its contents stay invisible while it shrinks, so it stays light. Update 8's instant-disappear is gone.",
		} },
		{ title = "Update 8  ·  3 Dec 2026", lines = {
			"Minimize on PC: the window just disappears (no shrinking, no bubble) and nothing can be pressed; the minimize key (Settings) shows it again, right where it was. On a phone nothing changed: the bubble stays.",
		} },
		{ title = "Update 7  ·  3 Dec 2026", lines = {
			"FPS: while the window opens or closes, only the empty frame is drawn - the contents come back at the end - and the border light / ash / glow pause meanwhile. The turning shine on rare cards now only runs for cards you can see.",
			"Logs draw only the newest 100 lines (the saved log file still keeps 200).",
			"Open / close the window again: the Speed test lines in Logs show if it got better.",
		} },
		{ title = "Update 6  ·  3 Dec 2026", lines = {
			"Logs pages: buttons under the title - All, Hunt, Training, Deaths, Quests, Buy, Anti / TP, System. Each log line goes to one page, so you can see which is for which.",
		} },
		{ title = "Update 5  ·  3 Dec 2026", lines = {
			"Speed test (for the FPS drops): every time you open or close the window, the hub writes one Logs line: 'Speed test - Open window: 31 FPS during it (normal 60) | worst frame 120 ms | 8 slow frames'. A tab click writes a line only when it was slow.",
			"Open and close the window a few times and send me those lines - they show which action costs the FPS.",
		} },
		{ title = "Update 4  ·  3 Dec 2026", lines = {
			"Quick Kill (Hunt, needs Pull enemies): when one Sphere Punch is enough to kill the strongest NPC of the target, the hub teleports straight onto the CFrame, pulls and punches once right away, then goes on (next target, or back to training) as soon as they are dead.",
			"The hub learns your damage by itself from real punches (saved in hunt_dmg.json), so the first fights are normal. A kill counts as 'at least that much'.",
			"If they are not dead 1.6 s after the quick punch, it fights normally for the rest of that visit and learns the damage again. Logs: 'Quick Kill at ...' and 'Hunt damage: ...'.",
		} },
		{ title = "Update 3  ·  3 Dec 2026", lines = {
			"Hunt check (Logs): when Pull enemies is on, a pulled NPC that takes no damage for 3 s gets one Logs line (health, ForceField, the model's attributes). When it finally takes damage, another line says how long it took. Use it to see if NPCs are pulled before they are active.",
		} },
		{ title = "Update 2  ·  3 Dec 2026", lines = {
			"Fist Weight: when Main Train is Fist Weight and a dumbbell is ready, Auto Train waits for nothing - not for Auto Kill (Hunt), not for the respawn wait. Only the anti parts (Anti Report idle, Anti Staff) can hold it.",
		} },
		{ title = "Update 1  ·  3 Dec 2026", lines = {
			"Logs: shows 10 lines in a box you can slide through to see the rest.",
			"New Updates box (this one): lists every update we make from now on, newest first.",
			"Teleport cover is OFF for now (no black screen around moves).",
		} },
	}
	do
		local outer
		for _, o in ipairs(page and page:GetChildren() or {}) do if o:IsA("ScrollingFrame") then outer = o end end
		if outer then
			local head = new("TextLabel", {
				LayoutOrder = 2, Size = UDim2.fromOffset(1060, 28), BackgroundTransparency = 1, Text = "Updates", TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = C.text, TextSize = 22, Font = Enum.Font.GothamBold, RichText = false,
			}, outer)
			local box = new("Frame", { LayoutOrder = 3, Size = UDim2.fromOffset(1060, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, outer)
			new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, box)
			for i, u in ipairs(SPTS.UPDATES) do
				local card = new("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(1060, 0), AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundColor3 = C.card, BackgroundTransparency = CARD_T, BorderSizePixel = 0 }, box)
				corner(card, UDim.new(0, 14))
				stroke(card, C.stroke, 1, 0.3)
				new("UIPadding", { PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12), PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) }, card)
				new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, card)
				new("TextLabel", { LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Text = u.title, TextXAlignment = Enum.TextXAlignment.Left,
					TextColor3 = C.text, TextSize = 18, Font = Enum.Font.GothamMedium, RichText = false }, card)
				for j, line in ipairs(u.lines) do
					new("TextLabel", { LayoutOrder = j, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
						Text = "•  " .. line, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
						TextColor3 = C.sub, TextSize = 16, Font = Enum.Font.Gotham, RichText = false }, card)
				end
			end
		end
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

	-- MOVED BY SOMETHING ELSE: if you jump more than TP_LOG_MIN studs in one frame, faster than your own speed explains, and the
	-- hub didn't just teleport you (SPTS.lastHubTp), it is the game (or another script) moving you. Written to the Logs.
	do
		local lastPos, lastLog = nil, 0
		-- THE GAME'S OWN TELEPORT (key V, when Limitless Teleport is off): when you press V, the next big jump in the next VTP_WINDOW
		-- seconds is yours, not a staff member's: it is logged as "You teleported (V)" and Anti Staff ignores it.
		SPTS.VTP_WINDOW = 15
		connect(game:GetService("UserInputService").InputBegan, function(input)
			if input.KeyCode == Enum.KeyCode.V and not game:GetService("UserInputService"):GetFocusedTextBox() then
				SPTS.lastVPress = os.clock()
			end
		end)
		connect(player.CharacterAdded, function() lastPos = nil end)
		connect(game:GetService("RunService").Heartbeat, function(dt)
			local c = player.Character
			local hrp = c and c:FindFirstChild("HumanoidRootPart")
			if not hrp then lastPos = nil return end
			local pos = hrp.Position
			if lastPos then
				local d = (pos - lastPos).Magnitude
				local expected = hrp.AssemblyLinearVelocity.Magnitude * math.min(dt, 0.2) * 1.5
				local sinceHub = os.clock() - (SPTS.lastHubTp or -999)
				if d > SPTS.TP_LOG_MIN and d > expected + 3 and sinceHub > 0.5 and os.clock() - lastLog > 0.25 then
					lastLog = os.clock()
					local spot = SPTS.currentSpot and SPTS.currentSpot.name
					if os.clock() - (SPTS.lastVPress or -999) < SPTS.VTP_WINDOW then
						SPTS.log("info", ("You teleported (V): %d studs"):format(math.floor(d + 0.5)))
					else
						SPTS.log("info", ("Moved by something else: %d studs%s (last hub teleport %s ago)"):format(
							math.floor(d + 0.5), spot and (" - spot: " .. spot) or "",
							sinceHub < 600 and (string.format("%.1f", sinceHub) .. " s") or "a long time"))
					end
				end
			end
			lastPos = pos
		end)
	end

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

-- WHILE THE WINDOW GROWS / SHRINKS only the empty frame (and its border) is drawn: every direct piece of content is hidden for the
-- animation and shown again at the end. (Scaling every card with its border + corners on each frame was the FPS drop.) Effects pause too.
local hiddenKids = nil
local function hideContents()
	SPTS.uiBusy = true
	hiddenKids = {}
	for _, c in ipairs(window:GetChildren()) do
		if c:IsA("GuiObject") and c.Visible then
			hiddenKids[#hiddenKids + 1] = c
			c.Visible = false
		end
	end
end
local function showContents()
	for _, c in ipairs(hiddenKids or {}) do
		if c.Parent then c.Visible = true end
	end
	hiddenKids = nil
	SPTS.uiBusy = false
end

-- Minimizes the hub into the small bubble.
minimize = function()
	if minimized or animating or not alive then return end
	animating = true
	mode = nil
	if SPTS.speedTest then pcall(SPTS.speedTest, "Close window", 0.9, true) end
	if closeOpenDropdown then closeOpenDropdown() end
	local onPc = not (SPTS.onPhone and SPTS.onPhone())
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
	if onPc then   -- PC: no shrinking (it cost FPS) - the window just disappears, the bubble pops in
		window.Visible = false
	else
		hideContents()
		tw(window, { Position = UDim2.fromOffset(bubblePos.X, bubblePos.Y) }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		local t = tw(uiScale, { Scale = MIN_SHRINK }, 0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		t.Completed:Wait()
		if not alive then return end
		window.Visible = false
		showContents()
	end   -- (the window is hidden now: the contents are ready for the next open)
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
	if SPTS.speedTest then pcall(SPTS.speedTest, "Open window", 0.9, true) end

	if not (SPTS.onPhone and SPTS.onPhone()) then   -- PC: the window comes back at once, right where it was
		window.Visible = true
		bubble.Visible = false
		minimized = false
		animating = false
		return
	end

	local vp = viewport()
	local tx = math.clamp(savedPos.X, -WINDOW_W * savedScale + 120, vp.X - 120)
	local ty = math.clamp(savedPos.Y, 0, vp.Y - 40)

	tw(bubbleScale, { Scale = 0 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	window.Position = UDim2.fromOffset(bubblePos.X, bubblePos.Y)
	uiScale.Scale = MIN_SHRINK
	hideContents()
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
	showContents()
	bubble.Visible = false
	minimized = false
	animating = false
end

-- Settings > Ui > Mini Ui: the hub is HIDDEN and a small box stays at the top of the screen (it can't be dragged):
--   [Toggles (n)] a list of the toggles that are on   +   the time until the current Main Quest is done.
--   Press "Show" on the box, or the minimize key, to bring the hub back.
do   -- (own block: keeps the local count down)
local strip = new("Frame", {
	Name = "WORSTMiniStrip", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(340, 96),
	BackgroundColor3 = C.window, Visible = false, ZIndex = 70, Active = true,
}, gui)
corner(strip, UDim.new(0, 18))
new("UIStroke", { Color = C.stroke, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, strip)
-- the dropdown button: the same look as the hub's dropdowns (rounded field, two-bar chevron)
local stripToggles = new("TextButton", {
	Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(238, 40), BackgroundColor3 = FIELD, AutoButtonColor = false,
	Text = "", ZIndex = 71,
}, strip)
corner(stripToggles, UDim.new(0, 14))
local stripBtnStroke = new("UIStroke", { Color = C.stroke, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, stripToggles)
local stripToggleText = new("TextLabel", {
	Position = UDim2.fromOffset(14, 0), Size = UDim2.fromOffset(190, 40), BackgroundTransparency = 1, Text = "Toggles (0)",
	TextColor3 = C.text, TextSize = 16, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 72,
}, stripToggles)
local stripChev = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -22, 0.5, 0), Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1, ZIndex = 72,
}, stripToggles)
for _, side in ipairs({ -1, 1 }) do
	new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, side * 3.5, 0.5, 0), Size = UDim2.fromOffset(9, 2),
		Rotation = side * -45, BackgroundColor3 = C.sub, BorderSizePixel = 0, ZIndex = 73,
	}, stripChev)
end
local stripShow = new("TextButton", {
	Position = UDim2.fromOffset(260, 12), Size = UDim2.fromOffset(68, 40), BackgroundColor3 = RUN_IDLE, AutoButtonColor = false,
	Text = "Show", TextColor3 = Color3.new(1, 1, 1), TextSize = 16, Font = Enum.Font.GothamMedium, ZIndex = 71,
}, strip)
corner(stripShow, UDim.new(0, 14))
new("UIStroke", { Color = C.stroke, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, stripShow)
local stripQuestName = new("TextLabel", {
	Position = UDim2.fromOffset(16, 60), Size = UDim2.fromOffset(150, 26), BackgroundTransparency = 1, Text = "Main Quest",
	TextColor3 = C.sub, TextSize = 14, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 71,
}, strip)
local stripQuest = new("TextLabel", {
	Position = UDim2.fromOffset(120, 60), Size = UDim2.fromOffset(206, 26), BackgroundTransparency = 1, Text = "...",
	TextColor3 = C.text, TextSize = 15, Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Right,
	TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 71,
}, strip)
local stripList = new("ScrollingFrame", {
	Position = UDim2.fromOffset(12, 56), Size = UDim2.fromOffset(238, 0), BackgroundColor3 = MENU_BG, Visible = false,
	BorderSizePixel = 0, ScrollBarThickness = 3, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 80,
}, strip)
corner(stripList, UDim.new(0, 12))
local stripListStroke = new("UIStroke", { Color = C.stroke, Thickness = 1, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, stripList)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, stripList)
new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 6) }, stripList)
local stripOn, stripOpen, stripSig = false, false, nil
local stripListH, stripAnimUntil = 40, 0

local function stripDuration(sec)
	sec = math.floor(sec or 0)
	local d, h, m = sec // 86400, (sec % 86400) // 3600, (sec % 3600) // 60
	if d > 0 then return ("%dd %dh %dm"):format(d, h, m) end
	if h > 0 then return ("%dh %dm"):format(h, m) end
	return ("%dm %ds"):format(m, sec % 60)
end
-- the names of every toggle that is on right now
local function onToggles()
	local names = {}
	for _, e in pairs(TAB_SCRIPTS) do
		local function look(en)
			if type(en) == "table" and en.type == "toggle" and en._get and en.name then
				local ok, v = pcall(en._get)
				if ok and v then names[#names + 1] = tostring(en.name) end
			end
		end
		if e.pages then
			for _, pg in ipairs(e.pages) do for _, en in ipairs(pg.entries or {}) do look(en) end end
		else
			for _, en in ipairs(e) do look(en) end
		end
	end
	table.sort(names)
	return names
end
local function stripRefresh()
	local names = onToggles()
	stripToggleText.Text = ("Toggles (%d)"):format(#names)

	local sig = table.concat(names, "|")
	if sig ~= stripSig then
		stripSig = sig
		for _, c in ipairs(stripList:GetChildren()) do if c:IsA("TextLabel") then c:Destroy() end end
		for i, n in ipairs(names) do
			new("TextLabel", {
				LayoutOrder = i, Size = UDim2.new(1, -12, 0, 26), BackgroundTransparency = 1, Text = n, TextColor3 = Color3.fromRGB(225, 225, 225),
				TextSize = 14, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 81,
			}, stripList)
		end
		if #names == 0 then
			new("TextLabel", { Size = UDim2.new(1, -6, 0, 26), BackgroundTransparency = 1, Text = "  Nothing is on", TextColor3 = Color3.fromRGB(150, 150, 150),
				TextSize = 14, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 81 }, stripList)
		end
	end
	stripListH = math.min(math.max(#names, 1) * 28 + 12, 210)
	if stripOpen and os.clock() > stripAnimUntil then stripList.Size = UDim2.fromOffset(238, stripListH) end   -- (not while it is opening / closing)
	local t, nm = "no estimate", "Main Quest"
	local ok, q = pcall(function() return SPTS.questEstimate and SPTS.questEstimate() end)
	if ok and type(q) == "table" then
		if q.hunt then t = "Auto Kill is on"
		elseif q.noPanel then t = "no quest panel"
		elseif not q.parts or #q.parts == 0 then t = "nothing left"
		else nm = "Main Quest #" .. tostring(q.no or "?") t = stripDuration(q.total) .. (q.rough and " (rough)" or "") end
	end
	if stripQuest.Text ~= t then stripQuest.Text = t end
	if stripQuestName.Text ~= nm then stripQuestName.Text = nm end
end
-- the same animation as the hub's dropdowns: the list grows out of the field (Quint), the items fade in one after another,
-- the chevron turns (Back), the field lights up; closing fades the items and folds the list back
local stripGen = 0
local function stripSetOpen(open)
	if open == stripOpen then return end
	stripOpen = open
	stripGen = stripGen + 1
	local my = stripGen
	if open then
		stripRefresh()
		stripAnimUntil = os.clock() + 0.4
		stripList.Visible = true
		stripList.BackgroundTransparency = 1
		stripList.Size = UDim2.fromOffset(238, 0)
		stripList.Position = UDim2.fromOffset(12, 48)
		stripListStroke.Transparency = 1
		local i = 0
		for _, c in ipairs(stripList:GetChildren()) do
			if c:IsA("TextLabel") then
				i = i + 1
				c.TextTransparency = 1
				task.delay((i - 1) * 0.03, function() if my == stripGen and c.Parent then tweenX(c, { TextTransparency = 0 }, 0.2) end end)
			end
		end
		tweenX(stripList, { Size = UDim2.fromOffset(238, stripListH), Position = UDim2.fromOffset(12, 56), BackgroundTransparency = 0 }, 0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		tweenX(stripListStroke, { Transparency = 0 }, 0.25)
		tweenX(stripChev, { Rotation = 180 }, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		tweenX(stripToggles, { BackgroundColor3 = FIELD_HOVER }, 0.15)
		tweenX(stripBtnStroke, { Color = C.accent }, 0.2)
	else
		stripAnimUntil = os.clock() + 0.3
		tweenX(stripChev, { Rotation = 0 }, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		tweenX(stripToggles, { BackgroundColor3 = FIELD }, 0.2)
		tweenX(stripBtnStroke, { Color = C.stroke }, 0.25)
		for _, c in ipairs(stripList:GetChildren()) do
			if c:IsA("TextLabel") then tweenX(c, { TextTransparency = 1 }, 0.12) end
		end
		tweenX(stripListStroke, { Transparency = 1 }, 0.16)
		tweenX(stripList, { Size = UDim2.fromOffset(238, 0), Position = UDim2.fromOffset(12, 48), BackgroundTransparency = 1 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.22, function() if my == stripGen then stripList.Visible = false end end)
	end
end
stripToggles.MouseButton1Click:Connect(function() stripSetOpen(not stripOpen) end)
stripToggles.MouseEnter:Connect(function() if not stripOpen then tweenX(stripToggles, { BackgroundColor3 = FIELD_HOVER }, 0.15) end end)
stripToggles.MouseLeave:Connect(function() if not stripOpen then tweenX(stripToggles, { BackgroundColor3 = FIELD }, 0.2) end end)
-- hides the hub (no bubble) and shows the box; or brings the hub back
local function stripShowHub()
	if not stripOn then return end
	stripOn, stripOpen = false, false
	stripGen = stripGen + 1
	strip.Visible, stripList.Visible = false, false
	stripChev.Rotation, stripToggles.BackgroundColor3, stripBtnStroke.Color = 0, FIELD, C.stroke
	window.Visible = true
	record.miniStripOn = false
end
record.miniStripRestore = stripShowHub
stripShow.MouseButton1Click:Connect(stripShowHub)
record.miniUi = function()
	if minimized or animating then return false, "The hub is already minimized" end
	if stripOn then return true end
	if closeOpenDropdown then closeOpenDropdown() end
	stripOn, stripOpen, stripSig = true, false, nil
	stripGen = stripGen + 1
	record.miniStripOn = true
	window.Visible = false
	stripList.Visible = false
	strip.Visible = true
	stripRefresh()
	task.spawn(function()
		while alive and stripOn do
			pcall(stripRefresh)
			task.wait(1)
		end
	end)
	return true
end
end   -- (Mini Ui box)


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
------------------------------------------------------------------ AUTO-FIT (follows the game window's size)
-- Roblox windowed <-> maximized: the hub keeps the SAME SHARE of the screen (the size you chose with the grip included)
-- and the same spot (its centre stays at the same place on the screen, in %). While minimized the saved size follows too.
do
	local function fitOf(vp) return math.min(vp.X / WINDOW_W, vp.Y / WINDOW_H) end
	local lastVp = viewport()
	local function remap(pos, scale, k, from, to)
		local cx = (pos.X + WINDOW_W * scale / 2) / from.X
		local cy = (pos.Y + WINDOW_H * scale / 2) / from.Y
		local ns = math.clamp(scale * k, MIN_SCALE, MAX_SCALE)
		return Vector2.new(cx * to.X - WINDOW_W * ns / 2, cy * to.Y - WINDOW_H * ns / 2), ns
	end
	local function follow()
		local vp = viewport()
		if vp.X < 200 or vp.Y < 150 then return end            -- (Roblox minimized to the taskbar: not a real size)
		if (vp - lastVp).Magnitude < 1 then return end
		if mode or animating then return end                    -- (mid drag / resize / animation: catch up afterwards)
		local k = fitOf(vp) / fitOf(lastVp)
		local onPhone = SPTS.onPhone and SPTS.onPhone()
		if minimized and savedPos and savedScale then
			savedPos, savedScale = remap(savedPos, savedScale, k, lastVp, vp)
		end
		if not minimized or not onPhone then                    -- (PC minimize keeps the real size on the hidden window)
			local p, ns = remap(Vector2.new(window.Position.X.Offset, window.Position.Y.Offset), uiScale.Scale, k, lastVp, vp)
			uiScale.Scale = ns
			local x, y = clampPosition(p.X, p.Y)
			window.Position = UDim2.fromOffset(x, y)
		end
		if bubblePos then                                       -- (the minimized circle stays on the screen too)
			local bx, by = clampBubble(bubblePos.X * vp.X / lastVp.X, bubblePos.Y * vp.Y / lastVp.Y)
			bubblePos = Vector2.new(bx, by)
			if bubble.Visible then bubble.Position = UDim2.fromOffset(bx, by) end
		end
		lastVp = vp
	end
	local function hook()
		local cam = workspace.CurrentCamera
		if cam then connect(cam:GetPropertyChangedSignal("ViewportSize"), follow) end
	end
	hook()
	connect(workspace:GetPropertyChangedSignal("CurrentCamera"), function() hook() follow() end)
	task.spawn(function()   -- (a slow check as well: catches up after a drag, or a missed resize)
		while alive do
			task.wait(1)
			pcall(follow)
		end
	end)
end

end   -- (Drag + Resize + Mini Ui bubble)

------------------------------------------------------------------ ACTIVE LIST (top bar, left of the minimize button)
-- A small button "Active: N" (N = how many toggles are ON). Press it and a list opens under it:
--   DOING NOW   = what the hub is working on right now (the same lines the Home cards show)
--   TOGGLES ON  = every toggle that is switched on, with the tab / page it lives in
-- It refreshes by itself while it is open. Press the button again, or anywhere outside, to close it.
do
	local PANEL_W, MAX_H = 440, 480
	local btn = new("TextButton", {
		Name = "ActiveListButton", Position = UDim2.fromOffset(1171, 22), Size = UDim2.fromOffset(144, 30),
		BackgroundColor3 = Color3.fromRGB(28, 28, 28), AutoButtonColor = false, Text = "Active: 0",
		TextColor3 = C.text, TextSize = 14, Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
	}, window)
	corner(btn, UDim.new(0, 10))
	local btnStroke = stroke(btn, C.stroke, 1, 0.2)
	new("UIPadding", { PaddingLeft = UDim.new(0, 14) }, btn)
	local chev = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1,
	}, btn)
	for _, side in ipairs({ -1, 1 }) do
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, side * 3.5, 0.5, 0), Size = UDim2.fromOffset(9, 2),
			Rotation = side * -45, BackgroundColor3 = C.sub, BorderSizePixel = 0,
		}, chev)
	end
	btn.MouseEnter:Connect(function() TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = Color3.fromRGB(44, 44, 44) }):Play() end)
	btn.MouseLeave:Connect(function() TweenService:Create(btn, TweenInfo.new(0.15), { BackgroundColor3 = Color3.fromRGB(28, 28, 28) }):Play() end)

	local navRank = {}
	for i, item in ipairs(navItems) do navRank[item[1]] = i end
	-- every toggle that is ON: { tab, page, name } in the order of the sidebar
	local function activeToggles()
		local out = {}
		for tabName, tab in pairs(TAB_SCRIPTS) do
			if pages[tabName] then   -- (only tabs that really exist in the sidebar)
				local function scan(entries, pageName)
					for _, en in ipairs(entries or {}) do
						if type(en) == "table" and en.type == "toggle" and en._get then
							local ok, v = pcall(en._get)
							if ok and v == true then out[#out + 1] = { tab = tabName, page = pageName, name = tostring(en.name or "?") } end
						end
					end
				end
				if tab.pages then
					for _, pg in ipairs(tab.pages) do scan(pg.entries, pg.name) end
				else
					scan(tab, nil)
				end
			end
		end
		table.sort(out, function(a, b)
			local ra, rb = navRank[a.tab] or 99, navRank[b.tab] or 99
			if ra ~= rb then return ra < rb end
			if (a.page or "") ~= (b.page or "") then return (a.page or "") < (b.page or "") end
			return a.name < b.name
		end)
		return out
	end
	-- what the hub is doing now: { title, text, left }
	local function runningNow()
		local S, out = FX.Status, {}
		for _, key in ipairs(S.order) do
			local t = S.text[key]
			if t then
				local meta = SPTS.statusMeta and SPTS.statusMeta[key]
				local at = S.untilAt[key]
				out[#out + 1] = { title = meta and meta[1] or key, text = t, left = at and math.max(at - os.clock(), 0) or nil }
			end
		end
		return out
	end

	local open, panel, catcher, scroll = false, nil, nil, nil
	local lastSig = nil
	local function render()
		if not (panel and scroll and scroll.Parent) then return end
		local tog, now = activeToggles(), runningNow()
		local parts = {}
		for _, r in ipairs(now) do parts[#parts + 1] = r.title .. "|" .. r.text .. "|" .. tostring(r.left and math.ceil(r.left) or "") end
		for _, r in ipairs(tog) do parts[#parts + 1] = r.tab .. "/" .. tostring(r.page) .. "/" .. r.name end
		local sig = table.concat(parts, "\n")
		if sig == lastSig then return end   -- (nothing changed: no rebuild, no flicker)
		lastSig = sig
		for _, c in ipairs(scroll:GetChildren()) do
			if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then c:Destroy() end
		end
		local order, height = 0, 16
		local function add(class, props)
			order = order + 1
			props.LayoutOrder = order
			return new(class, props, scroll)
		end
		local function header(text)
			add("TextLabel", { Size = UDim2.new(1, -8, 0, 22), BackgroundTransparency = 1, Text = text, TextColor3 = C.sub, TextSize = 12,
				Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left, RichText = false })
			height = height + 24
		end
		local function note(text)
			add("TextLabel", { Size = UDim2.new(1, -8, 0, 26), BackgroundTransparency = 1, Text = text, TextColor3 = Color3.fromRGB(150, 150, 150),
				TextSize = 14, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, RichText = false })
			height = height + 28
		end
		header("DOING NOW")
		if #now == 0 then note("Nothing is running right now.") end
		for _, r in ipairs(now) do
			local f = add("Frame", { Size = UDim2.new(1, -8, 0, 46), BackgroundColor3 = Color3.fromRGB(32, 32, 32), BorderSizePixel = 0 })
			corner(f, UDim.new(0, 10))
			new("TextLabel", { Position = UDim2.fromOffset(12, 4), Size = UDim2.new(1, -90, 0, 20), BackgroundTransparency = 1, Text = r.title,
				TextColor3 = C.text, TextSize = 15, Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left, RichText = false }, f)
			new("TextLabel", { Position = UDim2.fromOffset(12, 24), Size = UDim2.new(1, -24, 0, 18), BackgroundTransparency = 1, Text = r.text,
				TextColor3 = C.sub, TextSize = 12, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, RichText = false }, f)
			if r.left and r.left > 0.5 then
				new("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 4), Size = UDim2.fromOffset(70, 20), BackgroundTransparency = 1,
					Text = ("%d:%02d"):format(math.floor(r.left / 60), math.floor(r.left % 60)), TextColor3 = C.text, TextSize = 14,
					Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Right }, f)
			end
			height = height + 50
		end
		header(("TOGGLES ON  (%d)"):format(#tog))
		if #tog == 0 then note("No toggle is on.") end
		for _, r in ipairs(tog) do
			local f = add("Frame", { Size = UDim2.new(1, -8, 0, 30), BackgroundColor3 = Color3.fromRGB(26, 26, 26), BorderSizePixel = 0 })
			corner(f, UDim.new(0, 8))
			new("TextLabel", { Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.62, -12, 1, 0), BackgroundTransparency = 1, Text = r.name,
				TextColor3 = C.text, TextSize = 14, Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, RichText = false }, f)
			new("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0.38, -12, 1, 0), BackgroundTransparency = 1,
				Text = r.page and (r.tab .. " > " .. r.page) or r.tab, TextColor3 = Color3.fromRGB(150, 150, 150), TextSize = 12, Font = Enum.Font.Gotham,
				TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, RichText = false }, f)
			height = height + 32
		end
		panel.Size = UDim2.fromOffset(PANEL_W, math.min(height, MAX_H))
	end

	local function close()
		if not open then return end
		open = false
		lastSig = nil
		TweenService:Create(chev, TweenInfo.new(0.25), { Rotation = 0 }):Play()
		TweenService:Create(btnStroke, TweenInfo.new(0.2), { Color = C.stroke }):Play()
		local pn, ct = panel, catcher
		panel, catcher, scroll = nil, nil, nil
		if ct then ct:Destroy() end
		if pn then
			local sc = pn:FindFirstChildOfClass("UIScale")
			if sc then TweenService:Create(sc, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.92 }):Play() end
			TweenService:Create(pn, TweenInfo.new(0.15), { BackgroundTransparency = 1 }):Play()
			task.delay(0.16, function() pn:Destroy() end)
		end
		if closeOpenDropdown == close then closeOpenDropdown = nil end
	end
	local function openList()
		if open then return end
		if closeOpenDropdown then closeOpenDropdown() end   -- (only one dropdown at a time)
		open = true
		closeOpenDropdown = close
		catcher = new("TextButton", { Size = UDim2.fromOffset(WINDOW_W, WINDOW_H), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 49, Active = true }, window)
		panel = new("Frame", {
			Name = "ActiveListPanel", AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromOffset(1315, 58), Size = UDim2.fromOffset(PANEL_W, 120),
			BackgroundColor3 = Color3.fromRGB(20, 20, 20), BackgroundTransparency = 0, BorderSizePixel = 0, ZIndex = 50,
		}, window)
		corner(panel, UDim.new(0, 14))
		stroke(panel, C.stroke, 1, 0.2)
		local sc = new("UIScale", { Scale = 0.92 }, panel)
		TweenService:Create(sc, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		scroll = new("ScrollingFrame", {
			Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 1, -16), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
			ScrollBarImageColor3 = C.stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 51,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, panel)
		new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
		new("UIPadding", { PaddingRight = UDim.new(0, 4) }, scroll)
		-- (the rows made later need to sit above the panel)
		scroll.DescendantAdded:Connect(function(d) if d:IsA("GuiObject") then d.ZIndex = 52 end end)
		TweenService:Create(chev, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 180 }):Play()
		TweenService:Create(btnStroke, TweenInfo.new(0.2), { Color = C.accent }):Play()
		catcher.MouseButton1Click:Connect(close)
		lastSig = nil
		render()
	end
	btn.MouseButton1Click:Connect(function()
		flame(btn, 0.6)
		if open then close() else openList() end
	end)

	task.spawn(function()
		while alive do
			pcall(function()
				local n = #activeToggles()
				local t = "Active: " .. n
				if btn.Text ~= t then btn.Text = t end
				if open then render() end
			end)
			task.wait(1)
		end
	end)
	table.insert(cleanupHooks, function() open = false end)
end
------------------------------------------------------------------ OPENING ANIMATION
-- NOW: a small "Verified" card pops in (check ring, bar fills to 100 %), then it GROWS into the full hub (see playSeedCard).
--      Coming from the WORST key loader, the hub grows out of the loader's own card instead.
-- The old drawn opening below is only used if the card ever breaks:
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
	for _, idle in ipairs(record.homeIdle or {}) do idle.TextStrokeTransparency = 1 end   -- (the Home idle texts stay hidden until the opening is over)

	FX.introA = 0   -- the ash particles / bottom glow multiply their own transparency with this (they rewrite it every frame)
	add(window)
	for _, d in ipairs(window:GetDescendants()) do add(d) end
	local addConn = window.DescendantAdded:Connect(function(d) if alive then add(d) end end)
	for _, e in ipairs(rec) do put(e, 0) end   -- completely invisible
	record.introPending = false
	-- (the window stays HIDDEN while the small "Verified" card shows: nothing of the hub may be seen until it starts to grow - it is shown
	--  right before the grow / fade-in loop below). Failsafe: if the opening never gets that far, the window is shown after a while.
	task.delay(45, function()
		if alive and not record.openingStarted then record.openingStarted = true FX.introA = nil window.Visible = true end
	end)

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

	------------------------------------------------ THE OPENING: a small "Verified" card pops in, its bar fills to 100 %,
	-- then the card GROWS into the full hub (uses the same grow as the key loader handoff below).
	local function playSeedCard()
		local SEED_W, SEED_H = 300, 172
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local fit = math.min(1, vp.X * 0.8 / SEED_W, vp.Y * 0.6 / SEED_H)   -- (small screens get a smaller card)
		local card = new("Frame", {
			Name = "WORSTSeedCard", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(vp.X / 2, vp.Y / 2),
			Size = UDim2.fromOffset(SEED_W, SEED_H), BackgroundColor3 = C.window, BorderSizePixel = 0, ZIndex = 500, ClipsDescendants = true,
		}, gui)
		corner(card, UDim.new(0, 20))
		local cardStroke = ashStroke(stroke(card, Color3.new(1, 1, 1), 2, 0.05), { speed = 120 })
		local sc = new("UIScale", { Scale = 0.6 * fit }, card)
		-- check ring
		local ringWrap = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(SEED_W / 2, 30),
			Size = UDim2.fromOffset(56, 56), BackgroundTransparency = 1, ZIndex = 501 }, card)
		local ring = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 501 }, ringWrap)
		corner(ring, UDim.new(1, 0))
		stroke(ring, Color3.fromRGB(220, 220, 220), 2, 0)
		new("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "✓", TextColor3 = C.text,
			TextSize = 30, Font = Enum.Font.GothamBold, ZIndex = 502 }, ringWrap)
		local ringScale = new("UIScale", { Scale = 0 }, ringWrap)
		-- "Verified" + the loading bar
		new("TextLabel", { Position = UDim2.fromOffset(0, 98), Size = UDim2.fromOffset(SEED_W, 26), BackgroundTransparency = 1,
			Text = "Verified", TextColor3 = C.text, TextSize = 19, Font = Enum.Font.GothamBold, ZIndex = 501 }, card)
		local barBack = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(SEED_W / 2, 134),
			Size = UDim2.fromOffset(190, 6), BackgroundColor3 = Color3.fromRGB(34, 34, 34), BorderSizePixel = 0, ZIndex = 501 }, card)
		corner(barBack, UDim.new(0, 3))
		local bar = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(234, 234, 234), BorderSizePixel = 0, ZIndex = 502 }, barBack)
		corner(bar, UDim.new(0, 3))
		local function tw(o, props, t, style)
			local x = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
			x:Play()
			return x
		end
		-- 1) pop the card in, then the check
		tw(sc, { Scale = fit }, 0.4, Enum.EasingStyle.Back)
		task.wait(0.25)
		tw(ringScale, { Scale = 1 }, 0.4, Enum.EasingStyle.Back)
		task.wait(0.3)
		-- 2) the bar fills to 100 %
		local DUR, b0 = 1.0, os.clock()
		while alive and os.clock() - b0 < DUR do
			local k = (os.clock() - b0) / DUR
			bar.Size = UDim2.fromScale(1 - (1 - k) ^ 2, 1)
			RunService.RenderStepped:Wait()
		end
		bar.Size = UDim2.fromScale(1, 1)
		task.wait(0.3)
		if not alive then card:Destroy() return nil end
		-- 3) hand the card's spot + size to the grow: the hub grows out of it, the card grows along and fades away
		local ap, as = card.AbsolutePosition - gui.AbsolutePosition, card.AbsoluteSize
		return {
			x = ap.X, y = ap.Y, w = as.X, h = as.Y, t = os.clock(),
			onStart = function(info)
				for _, d in ipairs(card:GetChildren()) do if d:IsA("GuiObject") then d.Visible = false end end
				local dur = info.dur or 0.75
				local s = math.max(sc.Scale, 0.05)
				tw(card, { Position = UDim2.fromOffset(info.x + info.w / 2, info.y + info.h / 2),
					Size = UDim2.fromOffset(info.w / s, info.h / s), BackgroundTransparency = 1 }, dur, Enum.EasingStyle.Quart)
				tw(cardStroke, { Transparency = 1 }, dur * 0.8)
				task.delay(dur + 0.05, function() pcall(function() card:Destroy() end) end)
			end,
		}
	end

	-- INSTANT OPEN (Sinstick): no "Verified" card and no opening animation - the hub is just there, right away.
	-- (false = the author's opening again: the Verified card that grows into the hub)
	local INSTANT_OPEN = true
	task.spawn(function()
		local t0 = os.clock()
		local t2                      -- when phase 2 (the tabs / pages being drawn) started
		local panelRec
		-- KEY CARD HANDOFF: the WORST key loader (SPTS only) leaves the spot + size of its "Verified!" card here.
		-- Then the hub GROWS out of that card instead of drawing itself. No handoff = the normal opening below.
		local ho = env.WORST_SPTSHandoff
		env.WORST_SPTSHandoff = nil   -- (used once: a later re-execute opens normally)
		if not (type(ho) == "table" and tonumber(ho.x) and tonumber(ho.y) and tonumber(ho.w) and tonumber(ho.h)
			and tonumber(ho.t) and os.clock() - ho.t < 90) then ho = nil end
		-- no key card: our own small "Verified" card first (the old drawn-lines opening is only a fallback if it breaks)
		if not ho and not INSTANT_OPEN then
			local okSeed, seedHo = pcall(playSeedCard)
			if okSeed and type(seedHo) == "table" then ho = seedHo
			elseif not okSeed then warn("[WORST Hub] Opening card: " .. tostring(seedHo)) end
			if not alive then return end
		end
		local fx
		if not ho and not INSTANT_OPEN then
			local okFx
			okFx, fx = pcall(buildIntroFX)
			if not okFx then warn("[WORST Hub] Opening animation: " .. tostring(fx)) fx = { update = function() end } end
		end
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
		-- THE GROW (handoff only): the window starts at the key card's spot and size and grows to its normal spot and size.
		-- The window itself (background, border) comes in with the card; the tabs, panel and cards show as it reaches full size.
		local S1, P1 = uiScale.Scale, window.Position
		local growStep
		if ho then
			local GROW = 0.75   -- seconds
			local S0 = math.max(0.05, math.min(ho.w / WINDOW_W, ho.h / WINDOW_H))   -- (fits inside the card)
			local x0, y0 = ho.x + ho.w / 2 - WINDOW_W * S0 / 2, ho.y + ho.h / 2 - WINDOW_H * S0 / 2
			local x1, y1 = P1.X.Offset, P1.Y.Offset
			uiScale.Scale, window.Position = S0, UDim2.fromOffset(x0, y0)
			-- tell the key loader where the hub ends up, so its card grows + fades along with it
			if type(ho.onStart) == "function" then
				task.spawn(pcall, ho.onStart, { x = x1, y = y1, w = WINDOW_W * S1, h = WINDOW_H * S1, dur = GROW })
			end
			local g0 = os.clock()
			growStep = function()
				local k = math.clamp((os.clock() - g0) / GROW, 0, 1)
				local e = 1 - (1 - k) ^ 4   -- fast at first, soft landing
				uiScale.Scale = S0 + (S1 - S0) * e
				window.Position = UDim2.fromOffset(x0 + (x1 - x0) * e, y0 + (y1 - y0) * e)
				alphaNow = smooth(math.clamp(k / 0.35, 0, 1))
				local inner = smooth(math.clamp((k - 0.3) / 0.7, 0, 1))
				for _, g in ipairs(allGroups) do g.p, g.a = 1, inner end
				FX.introA = alphaNow
				if FX.panel and FX.panelTrans and not panelRec then
					for _, e2 in ipairs(rec) do if e2.obj == FX.panel and e2.prop == "BackgroundTransparency" then panelRec = e2 break end end
				end
				if panelRec then panelRec.val = FX.bg and FX.panelTrans or 0 end
				for _, e2 in ipairs(rec) do if e2.obj.Parent then put(e2, e2.grp and e2.grp.a or alphaNow) end end
				return k >= 1
			end
		end
		if INSTANT_OPEN and not ho then   -- (one step: everything at full - the finish below shows it exactly as normal)
			growStep = function()
				for _, g in ipairs(allGroups) do g.p, g.a = 1, 1 end
				return true
			end
		end
		record.openingStarted = true
		window.Visible = true   -- the small card is done: now the (fully transparent) window may show, and the grow / fade-in starts
		-- SAFETY NET: if the animation ever breaks, it stops right there and the hub is shown normally anyway
		-- (everything visible, the click blocker removed, and your saved configuration still loaded).
		while alive do
			local okStep, done = pcall(growStep or frameStep)
			if not okStep then
				warn("[WORST Hub] Opening animation stopped (the hub is shown normally): " .. tostring(done))
				break
			end
			if done then break end
			RunService.RenderStepped:Wait()
		end
		pcall(function() addConn:Disconnect() end)
		if ho then uiScale.Scale, window.Position = S1, P1 end   -- (exactly the normal spot + size, even if the grow broke)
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
	if record.miniStripOn then
		record.miniStripRestore()
	elseif minimized then
		task.spawn(restore)
	else
		task.spawn(minimize)
	end
end)



print("[WORST Hub] UI loaded.")
