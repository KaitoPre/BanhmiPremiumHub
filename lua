local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local lp = Players.LocalPlayer or Players.PlayerAdded:Wait()

local BANHMI_IMAGE = "rbxassetid://88927855485173"
local SETTINGS_FILE = "BanhmiHub_Settings.json"

-- Bảng dùng chung để dọn kết nối cũ khi chạy lại script
local sharedEnv = _G
if typeof(getgenv) == "function" then
	local okEnv, env = pcall(getgenv)
	if okEnv and type(env) == "table" then
		sharedEnv = env
	end
end

for _, key in ipairs({ "BanhmiHubConn", "BanhmiHubIdle", "BanhmiHubStepped", "BanhmiHubDrag" }) do
	local old = sharedEnv[key]
	if old then
		pcall(function() old:Disconnect() end)
		sharedEnv[key] = nil
	end
end

local function resolveGuiParent()
	if typeof(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			return hui
		end
	end
	local pg = lp:FindFirstChildOfClass("PlayerGui") or lp:WaitForChild("PlayerGui", 10)
	if pg then
		return pg
	end
	local okCore, core = pcall(function()
		return game:GetService("CoreGui")
	end)
	return (okCore and core) or game
end

local guiParent = resolveGuiParent()
for _, child in ipairs(guiParent:GetChildren()) do
	if child.Name == "BanhmiHub" then
		pcall(function() child:Destroy() end)
	end
end

local C = {
	bg = Color3.fromRGB(22, 46, 56),
	bar = Color3.fromRGB(27, 54, 65),
	row = Color3.fromRGB(38, 70, 83),
	box = Color3.fromRGB(30, 58, 70),
	text = Color3.fromRGB(242, 246, 248),
	sub = Color3.fromRGB(158, 184, 194),
	off = Color3.fromRGB(78, 98, 108),
	on = Color3.fromRGB(46, 175, 95),
	accent = Color3.fromRGB(36, 200, 235),
	danger = Color3.fromRGB(200, 70, 70),
}

local FARM_HEIGHT = 25 -- độ cao đứng trên đầu quái
local ATTACK_RANGE = 55 -- tầm đánh tối đa (phải lớn hơn FARM_HEIGHT)
local NEAREST_RANGE = 60 -- bán kính tìm quái của Auto Farm Nearest
local SEARCH_RANGE = math.huge -- tìm quái trên toàn bản đồ (không dùng toạ độ cố định)
local MAX_BRING = 5 -- số quái gom lại một chỗ để đánh cùng lúc
local BRING_RANGE = 100 -- chỉ gom quái trong bán kính này quanh quái chính
local FLY_SPEED = 250 -- tốc độ bay giữa các đảo

local WEAPON_OPTIONS = { "Melee", "Sword", "Blox Fruit", "Gun" }
local STAT_OPTIONS = { "Melee", "Defense", "Sword", "Gun", "Demon Fruit" }

-- ================= RAID: CẤU HÌNH =================
-- Tên remote / đường dẫn bên dưới lấy theo trí nhớ, nếu game đổi thì sửa ở đây.
local Raid = {
	CHIPS = { "Flame", "Ice", "Quake", "Light", "Dark", "String", "Rumble", "Magma", "Human: Buddha", "Sand", "Bird: Phoenix", "Dough" },
	ISLAND_COUNT = 5, -- số đảo trong 1 raid
	ISLAND_RADIUS = 250, -- chỉ đánh quái trong bán kính này quanh tâm đảo (không bay sang đảo khác)
	HOVER_Y = 35, -- độ cao đứng chờ ở giữa đảo khi quái chưa xuất hiện
	REST_Y = 60, -- độ cao đứng nghỉ trên đảo đã dọn xong
	SAFE_HEIGHT = 200, -- độ cao nghỉ khi đang ở đảo 1 (chưa có đảo nào để lùi)
	HP_LOW = 0.30, -- máu dưới mức này thì bay đi nghỉ
	HP_RESUME = 0.70, -- máu hồi tới mức này thì đánh tiếp
	REST_MAX = 120, -- nghỉ tối đa bao nhiêu giây (hết thì đánh tiếp dù máu chưa đủ)
	DONE_WAIT = 6, -- hết quái ở đảo cuối bao nhiêu giây thì coi như xong raid
	START_WAIT = 25, -- sau khi bấm Start, chờ bao nhiêu giây để vào raid
	MAX_TRIES = 3, -- bấm Start mà không vào được raid quá số lần này thì dừng
	CLICK_RANGE = 15, -- bay tới gần nút Start trong khoảng này rồi mới bấm
	MAX_BRING = 8, -- gom tối đa bao nhiêu quái
	CHIP_TOOL = "Special Microchip", -- tên chip trong túi đồ
	NPC_KEYS = { "scientist", "raid" }, -- từ khoá tên NPC bán chip trong workspace.NPCs
	NPC_POS = {}, -- điền toạ độ NPC nếu script không tự tìm thấy: [2] = Vector3.new(x, y, z), [3] = ...
	BUTTON_NAMES = { "RaidSummon2", "RaidSummon" }, -- tên nút Start Raid trong workspace.Map
	on = false,
	buy = true,
	chips = {},
}

-- Icon tab (đổi thành rbxassetid nếu muốn dùng ảnh)
local ICONS = {
	["Configs"] = "⚙",
	["Info And Status"] = "ⓘ",
	["Farming"] = "⚔",
	["Bones"] = "☠",
	["Chest"] = "▣",
	["Boss"] = "♛",
	["Player"] = "☻",
	["Setting"] = "⚙",
	["Raid"] = "⚡",
}

local function sp(name, level, npc, idx)
	return { name = name, level = level, questNpc = npc, questIndex = idx }
end

-- Dữ liệu quái / quest theo Sea (nên đối chiếu lại với game nếu thấy sai)
local MOB_SPOTS = {
	[1] = {
		sp("Bandit", 1, "BanditQuest1", 1),
		sp("Monkey", 14, "JungleQuest", 1),
		sp("Gorilla", 20, "JungleQuest", 2),
		sp("Pirate", 30, "BuggyQuest1", 1),
		sp("Brute", 40, "BuggyQuest1", 2),
		sp("Desert Bandit", 60, "DesertQuest", 1),
		sp("Desert Officer", 75, "DesertQuest", 2),
		sp("Snow Bandit", 90, "SnowQuest", 1),
		sp("Snowman", 100, "SnowQuest", 2),
		sp("Chief Petty Officer", 120, "MarineQuest2", 1),
		sp("Sky Bandit", 150, "SkyQuest", 1),
		sp("Dark Master", 175, "SkyQuest", 2),
		sp("Prisoner", 190, "PrisonerQuest", 1),
		sp("Dangerous Prisoner", 210, "PrisonerQuest", 2),
		sp("Toga Warrior", 250, "ColosseumQuest", 1),
		sp("Gladiator", 275, "ColosseumQuest", 2),
		sp("Military Soldier", 300, "MagmaQuest", 1),
		sp("Military Spy", 325, "MagmaQuest", 2),
		sp("Fishman Warrior", 375, "FishmanQuest", 1),
		sp("Fishman Commando", 400, "FishmanQuest", 2),
		sp("God's Guard", 450, "SkyExp1Quest", 1),
		sp("Shanda", 475, "SkyExp1Quest", 2),
		sp("Royal Squad", 525, "SkyExp2Quest", 1),
		sp("Royal Soldier", 550, "SkyExp2Quest", 2),
		sp("Galley Pirate", 625, "FountainQuest", 1),
		sp("Galley Captain", 650, "FountainQuest", 2),
	},
	[2] = {
		sp("Raider", 700, "Area1Quest", 1),
		sp("Mercenary", 725, "Area1Quest", 2),
		sp("Swan Pirate", 775, "Area2Quest", 1),
		sp("Factory Staff", 800, "Area2Quest", 2),
		sp("Marine Lieutenant", 875, "MarineQuest3", 1),
		sp("Marine Captain", 900, "MarineQuest3", 2),
		sp("Zombie", 950, "ZombieQuest", 1),
		sp("Vampire", 975, "ZombieQuest", 2),
		sp("Snow Trooper", 1000, "SnowMountainQuest", 1),
		sp("Winter Warrior", 1050, "SnowMountainQuest", 2),
		sp("Lab Subordinate", 1100, "IceSideQuest", 1),
		sp("Horned Warrior", 1125, "IceSideQuest", 2),
		sp("Magma Ninja", 1175, "FireSideQuest", 1),
		sp("Lava Pirate", 1200, "FireSideQuest", 2),
		sp("Ship Deckhand", 1250, "ShipQuest1", 1),
		sp("Ship Engineer", 1275, "ShipQuest1", 2),
		sp("Ship Steward", 1300, "ShipQuest2", 1),
		sp("Ship Officer", 1325, "ShipQuest2", 2),
		sp("Arctic Warrior", 1350, "FrostQuest", 1),
		sp("Snow Lurker", 1375, "FrostQuest", 2),
		sp("Sea Soldier", 1425, "ForgottenQuest", 1),
		sp("Water Fighter", 1450, "ForgottenQuest", 2),
	},
	[3] = {
		sp("Pirate Millionaire", 1500, "PiratePortQuest", 1),
		sp("Pistol Billionaire", 1525, "PiratePortQuest", 2),
		sp("Dragon Crew Warrior", 1575, "AmazonQuest", 1),
		sp("Dragon Crew Archer", 1600, "AmazonQuest", 2),
		sp("Female Islander", 1625, "AmazonQuest2", 1),
		sp("Giant Islander", 1650, "AmazonQuest2", 2),
		sp("Marine Commodore", 1700, "MarineTreeIsland", 1),
		sp("Marine Rear Admiral", 1725, "MarineTreeIsland", 2),
		sp("Fishman Raider", 1775, "DeepForestIsland3", 1),
		sp("Fishman Captain", 1800, "DeepForestIsland3", 2),
		sp("Forest Pirate", 1825, "DeepForestIsland", 1),
		sp("Mythological Pirate", 1850, "DeepForestIsland", 2),
		sp("Jungle Pirate", 1900, "DeepForestIsland2", 1),
		sp("Musketeer Pirate", 1925, "DeepForestIsland2", 2),
		sp("Reborn Skeleton", 1975, "HauntedQuest1", 1),
		sp("Living Zombie", 2000, "HauntedQuest1", 2),
		sp("Demonic Soul", 2025, "HauntedQuest2", 1),
		sp("Posessed Mummy", 2050, "HauntedQuest2", 2),
		sp("Peanut Scout", 2075, "NutsIslandQuest", 1),
		sp("Peanut President", 2100, "NutsIslandQuest", 2),
		sp("Ice Cream Chef", 2125, "IceCreamIslandQuest", 1),
		sp("Ice Cream Commander", 2150, "IceCreamIslandQuest", 2),
		sp("Cookie Crafter", 2200, "CakeQuest1", 1),
		sp("Cake Guard", 2225, "CakeQuest1", 2),
		sp("Baking Staff", 2250, "CakeQuest2", 1),
		sp("Head Baker", 2275, "CakeQuest2", 2),
		sp("Cocoa Warrior", 2300, "ChocQuest1", 1),
		sp("Chocolate Bar Battler", 2325, "ChocQuest1", 2),
		sp("Sweet Thief", 2350, "ChocQuest2", 1),
		sp("Candy Rebel", 2375, "ChocQuest2", 2),
		sp("Candy Pirate", 2400, "CandyQuest1", 1),
		sp("Snow Demon", 2425, "CandyQuest1", 2),
	},
}

-- Danh sách boss: tên trong game, Sea, level, toạ độ dự phòng.
-- Toạ độ ghi theo trí nhớ nên có thể lệch; script ưu tiên tìm boss thật trong workspace.Enemies
-- và điểm hồi sinh trong workspace._WorldOrigin.EnemySpawns, chỉ dùng toạ độ này khi không thấy.
local function boss(name, sea, lv, x, y, z)
	return { name = name, sea = sea, lv = lv, pos = Vector3.new(x, y, z) }
end

local BOSSES = {
	boss("The Gorilla King", 1, 25, -1128, 40, -451),
	boss("Bobby", 1, 55, -1131, 14, 4080),
	boss("Yeti", 1, 105, 1218, 138, -1488),
	boss("Mob Leader", 1, 120, -2844, 7, 5356),
	boss("Vice Admiral", 1, 130, -5036, 29, 4325),
	boss("Saber Expert", 1, 200, -1458, 29, -50),
	boss("Warden", 1, 220, 5278, 2, 944),
	boss("Chief Warden", 1, 230, 5206, 0, 814),
	boss("Magma Admiral", 1, 350, -5530, 12, 8764),
	boss("Fishman Lord", 1, 425, 61260, 30, 1500),
	boss("Wysper", 1, 500, -7927, 5551, -637),
	boss("Thunder God", 1, 575, -7751, 5606, -2315),
	boss("Cyborg", 1, 675, 6094, 73, 3825),
	boss("Ice Admiral", 1, 700, 1266, 26, -1400),
	boss("Greybeard", 1, 750, -5081, 85, 4257),
	boss("Diamond", 2, 750, -1736, 198, -236),
	boss("Jeremy", 2, 850, 2316, 449, 787),
	boss("Fajita", 2, 925, -2086, 73, -4208),
	boss("Don Swan", 2, 1000, 2288, 15, 863),
	boss("Darkbeard", 2, 1000, 3677, 62, -3144),
	boss("Smoke Admiral", 2, 1150, -5078, 24, -5352),
	boss("Cursed Captain", 2, 1325, 916, 181, 33422),
	boss("Awakened Ice Admiral", 2, 1400, 6473, 297, -6944),
	boss("Tide Keeper", 2, 1475, -3570, 123, -11555),
	boss("Stone", 3, 1550, -1049, 40, 6791),
	boss("Island Empress", 3, 1675, 5714, 601, 202),
	boss("Kilo Admiral", 3, 1750, 2889, 423, -7229),
	boss("Captain Elephant", 3, 1875, -13393, 319, -8423),
	boss("Beautiful Pirate", 3, 1950, 5283, 22, -110),
	boss("Longma", 3, 2000, -10238, 389, -9549),
	boss("Soul Reaper", 3, 2100, -9524, 315, 6655),
	boss("Cake Queen", 3, 2175, -709, 381, -11011),
	boss("Dough King", 3, 2300, -2150, 149, -12404),
	boss("Tyrant of the Skies", 3, 2325, -16268, 152, 1390),
	boss("rip_indra", 3, 1500, -5333, 424, -2673),
}

local BOSS_BY_NAME = {}
for _, b in ipairs(BOSSES) do
	BOSS_BY_NAME[b.name] = b
end

local SEA_BY_PLACE = {
	[2753915549] = 1, [85211729168715] = 1,
	[4442272183] = 2, [79091703265657] = 2,
	[7449423635] = 3, [100117331123089] = 3,
}

-- ================= LƯU / TẢI SETTING =================
local DEFAULTS = {
	autoFarm = false,
	autoQuest = false,
	autoNearest = false,
	weapon = "Melee",
	autoStats = false,
	stat = "Melee",
	autoHaki = true,
	autoKen = false,
	autoBones = false,
	autoBoneQuest = false,
	autoTradeBone = false,
	autoChest = false,
	bypassChest = true,
	autoFactory = false,
	autoBoss = false,
	boss = "The Gorilla King",
	autoBuyChip = true,
	raidChips = "Flame",
}

local canSave = typeof(writefile) == "function"
	and typeof(readfile) == "function"
	and typeof(isfile) == "function"

local settings = {}
for k, v in pairs(DEFAULTS) do
	settings[k] = v
end

if canSave then
	pcall(function()
		if isfile(SETTINGS_FILE) then
			local data = HttpService:JSONDecode(readfile(SETTINGS_FILE))
			if type(data) == "table" then
				for k, dv in pairs(DEFAULTS) do
					if type(data[k]) == type(dv) then
						settings[k] = data[k]
					end
				end
			end
		end
	end)
end

do
	local validWeapon = false
	for _, w in ipairs(WEAPON_OPTIONS) do
		if w == settings.weapon then
			validWeapon = true
		end
	end
	if not validWeapon then
		settings.weapon = DEFAULTS.weapon
	end
end

if not BOSS_BY_NAME[settings.boss] then
	settings.boss = DEFAULTS.boss
end

do
	local okStat = false
	for _, w in ipairs(STAT_OPTIONS) do
		if w == settings.stat then
			okStat = true
		end
	end
	if not okStat then
		settings.stat = DEFAULTS.stat
	end
end

local function saveSettings()
	if not canSave then
		return
	end
	pcall(function()
		writefile(SETTINGS_FILE, HttpService:JSONEncode(settings))
	end)
end

-- ================= HÀM TIỆN ÍCH GUI =================
local function lbl(p, txt, sz, col, font, pos, size, alignX)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Text = txt
	t.TextSize = sz
	t.TextColor3 = col
	t.Font = font
	t.TextXAlignment = alignX or Enum.TextXAlignment.Left
	t.Position = pos
	t.Size = size
	t.Parent = p
	return t
end

local function corner(inst, radius)
	pcall(function()
		local c = Instance.new("UICorner")
		c.CornerRadius = radius
		c.Parent = inst
	end)
end

local function stroke(inst, color, thick, transp)
	pcall(function()
		local s = Instance.new("UIStroke")
		s.Color = color
		s.Thickness = thick
		s.Transparency = transp
		s.Parent = inst
	end)
end

local function padding(inst, left, right)
	pcall(function()
		local pd = Instance.new("UIPadding")
		pd.PaddingLeft = UDim.new(0, left)
		pd.PaddingRight = UDim.new(0, right)
		pd.Parent = inst
	end)
end

-- ================= TRẠNG THÁI =================
local autoFarmEnabled = settings.autoFarm
local autoQuestEnabled = settings.autoQuest
local autoNearestEnabled = settings.autoNearest
local selectedWeapon = settings.weapon
local autoStatsEnabled = settings.autoStats
local selectedStat = settings.stat
local autoHakiEnabled = settings.autoHaki
local autoKenEnabled = settings.autoKen
local lastKenChar = nil
local autoBonesEnabled = settings.autoBones
local autoBoneQuestEnabled = settings.autoBoneQuest
local autoTradeEnabled = settings.autoTradeBone
local autoChestEnabled = settings.autoChest
local bypassChestEnabled = settings.bypassChest
local chestCollected = 0
local autoFactoryEnabled = settings.autoFactory
local autoBossEnabled = settings.autoBoss
local selectedBoss = settings.boss

-- Trạng thái Raid (gắn vào bảng Raid để không tốn biến local)
Raid.buy = settings.autoBuyChip
function Raid.parseChips(str)
	local valid, set = {}, {}
	for _, nm in ipairs(Raid.CHIPS) do
		valid[nm] = true
	end
	for nm in string.gmatch(tostring(str or ""), "[^,]+") do
		if valid[nm] then
			set[nm] = true
		end
	end
	return set
end
Raid.chips = Raid.parseChips(settings.raidChips)

function Raid.reset()
	Raid.phase = "idle" -- idle | fight | done | failed
	Raid.progress = 0 -- đảo cao nhất đã đánh tới
	Raid.sawMobs = false
	Raid.lastMobTick = 0
	Raid.resting = false
	Raid.restSince = 0
	Raid.restPos = nil
	Raid.locked = nil
	Raid.tries = 0
	Raid.lastAction = 0
	Raid.waitUntil = 0
	Raid.wasIn = false
	Raid.busy = false
	Raid.chipIdx = 0
	Raid.npcWarned = false
end
Raid.reset()

local lockedMob = nil
local lastQuestCheck = 0
local lastAuraCheck = 0
local lastAttackTime = 0
local hoverAnchor = nil
local lockedHoverCF = nil
local heartbeatConn = nil
local steppedConn = nil
local dragConn = nil
local lastCollideTick = 0

local function resetState()
	hoverAnchor = nil
	lockedHoverCF = nil
	local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.PlatformStand = false
		hum.AutoRotate = true
	end
end

-- ================= GUI =================
local gui = Instance.new("ScreenGui")
gui.Name = "BanhmiHub"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local WIN_W, WIN_H = 520, 470

local main = Instance.new("Frame")
main.Name = "MainFrame"
main.AnchorPoint = Vector2.new(0.5, 0.5)
main.Size = UDim2.new(0, WIN_W, 0, WIN_H)
main.Position = UDim2.new(0.5, 0, 0.5, 0)
main.BackgroundColor3 = C.bg
main.BackgroundTransparency = 0.04
main.BorderSizePixel = 0
main.ClipsDescendants = false
main.Visible = true
main.Parent = gui
corner(main, UDim.new(0, 12))

-- Tự thu nhỏ cho vừa màn hình (điện thoại)
local fitScale = 1
pcall(function()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	fitScale = math.min((vp.X - 24) / WIN_W, (vp.Y - 24) / WIN_H)
end)
local baseScale = math.clamp(math.min(1, fitScale), 0.5, 1)
local maxScale = math.clamp(math.min(1.25, fitScale), 0.5, 1.25)

local uiScale = Instance.new("UIScale")
uiScale.Scale = baseScale
uiScale.Parent = main

-- Nút tròn thu nhỏ (hình bánh mì)
local miniBtn = Instance.new("ImageButton")
miniBtn.Name = "BHMini"
miniBtn.Size = UDim2.new(0, 48, 0, 48)
miniBtn.Position = UDim2.new(0, 14, 0, 56)
miniBtn.BackgroundColor3 = C.bar
miniBtn.BackgroundTransparency = 0.2
miniBtn.Image = BANHMI_IMAGE
miniBtn.ScaleType = Enum.ScaleType.Crop
miniBtn.AutoButtonColor = false
miniBtn.BorderSizePixel = 0
miniBtn.Visible = false
miniBtn.Parent = gui
corner(miniBtn, UDim.new(1, 0))
stroke(miniBtn, C.accent, 1.5, 0.35)

miniBtn.MouseButton1Click:Connect(function()
	miniBtn.Visible = false
	main.Visible = true
end)

-- Thanh tiêu đề
local top = Instance.new("Frame")
top.Name = "TopBar"
top.Size = UDim2.new(1, 0, 0, 34)
top.BackgroundTransparency = 1
top.BorderSizePixel = 0
top.Parent = main

local divider = Instance.new("Frame")
divider.Size = UDim2.new(1, 0, 0, 1)
divider.Position = UDim2.new(0, 0, 0, 34)
divider.BackgroundColor3 = C.text
divider.BackgroundTransparency = 0.88
divider.BorderSizePixel = 0
divider.Parent = main

lbl(top, "Banhmi Hub", 14, C.text, Enum.Font.GothamMedium, UDim2.new(0, 14, 0, 0), UDim2.new(0, 90, 1, 0))
lbl(top, "Blox Fruit [ BETA ]", 13, C.sub, Enum.Font.Gotham, UDim2.new(0, 106, 0, 0), UDim2.new(0, 160, 1, 0))

local function winBtn(xOff)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, 28, 0, 28)
	b.Position = UDim2.new(1, xOff, 0, 3)
	b.BackgroundTransparency = 1
	b.Text = ""
	b.AutoButtonColor = false
	b.Parent = top
	return b
end

local function glyphBar(parent, w, h, rot)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.new(0.5, 0, 0.5, 0)
	f.Size = UDim2.new(0, w, 0, h)
	f.Rotation = rot or 0
	f.BackgroundColor3 = C.text
	f.BorderSizePixel = 0
	f.Parent = parent
	corner(f, UDim.new(1, 0))
	return f
end

local minBtn = winBtn(-100)
glyphBar(minBtn, 12, 2)

local maxBtn = winBtn(-68)
do
	local box = Instance.new("Frame")
	box.AnchorPoint = Vector2.new(0.5, 0.5)
	box.Position = UDim2.new(0.5, 0, 0.5, 0)
	box.Size = UDim2.new(0, 11, 0, 11)
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Parent = maxBtn
	corner(box, UDim.new(0, 2))
	stroke(box, C.text, 1.6, 0)
end

local closeBtn = winBtn(-36)
glyphBar(closeBtn, 15, 2, 45)
glyphBar(closeBtn, 15, 2, -45)

minBtn.MouseButton1Click:Connect(function()
	main.Visible = false
	miniBtn.Visible = true
end)

local maximized = false
maxBtn.MouseButton1Click:Connect(function()
	maximized = not maximized
	uiScale.Scale = maximized and maxScale or baseScale
end)

closeBtn.MouseButton1Click:Connect(function()
	-- Tắt hẳn script: dừng farm, ngắt vòng lặp, xoá giao diện
	-- (không đổi setting đã lưu, lần sau chạy lại vẫn giữ nguyên)
	autoFarmEnabled = false
	autoQuestEnabled = false
	autoNearestEnabled = false
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
	if steppedConn then
		steppedConn:Disconnect()
		steppedConn = nil
	end
	if dragConn then
		dragConn:Disconnect()
		dragConn = nil
	end
	if sharedEnv.BanhmiHubIdle then
		pcall(function() sharedEnv.BanhmiHubIdle:Disconnect() end)
		sharedEnv.BanhmiHubIdle = nil
	end
	pcall(resetState)
	gui:Destroy()
end)

-- Kéo cửa sổ bằng thanh tiêu đề
do
	local dragging = false
	local dragStart, startPos

	top.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = main.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end)
		end
	end)

	dragConn = UserInputService.InputChanged:Connect(function(input)
		if dragging and dragStart and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = (input.Position - dragStart) / uiScale.Scale
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	sharedEnv.BanhmiHubDrag = dragConn
end

-- Cột trái
local side = Instance.new("Frame")
side.Size = UDim2.new(0, 160, 1, -35)
side.Position = UDim2.new(0, 0, 0, 35)
side.BackgroundTransparency = 1
side.BorderSizePixel = 0
side.Parent = main

local imgBox = Instance.new("ImageLabel")
imgBox.Name = "Logo"
imgBox.Size = UDim2.new(0, 104, 0, 104)
imgBox.Position = UDim2.new(0.5, -52, 0, 8)
imgBox.BackgroundColor3 = C.row
imgBox.BackgroundTransparency = 0.3
imgBox.Image = BANHMI_IMAGE
imgBox.ScaleType = Enum.ScaleType.Crop
imgBox.BorderSizePixel = 0
imgBox.Parent = side
corner(imgBox, UDim.new(0, 12))

local searchBox = Instance.new("TextBox")
searchBox.Size = UDim2.new(1, -20, 0, 26)
searchBox.Position = UDim2.new(0, 10, 0, 118)
searchBox.BackgroundColor3 = C.row
searchBox.BackgroundTransparency = 0.4
searchBox.BorderSizePixel = 0
searchBox.PlaceholderText = "Search..."
searchBox.PlaceholderColor3 = C.sub
searchBox.Text = ""
searchBox.ClearTextOnFocus = false
searchBox.TextSize = 11
searchBox.TextColor3 = C.text
searchBox.TextXAlignment = Enum.TextXAlignment.Left
searchBox.Font = Enum.Font.Gotham
searchBox.Parent = side
corner(searchBox, UDim.new(0, 8))
padding(searchBox, 8, 26)
lbl(searchBox, "🔍", 12, C.sub, Enum.Font.Gotham, UDim2.new(1, -24, 0, 0), UDim2.new(0, 20, 1, 0), Enum.TextXAlignment.Center)

local tabList = { "Configs", "Info And Status", "Farming", "Bones", "Chest", "Boss", "Raid", "Player", "Setting" }
local pages, tabs = {}, {}

local content = Instance.new("Frame")
content.Size = UDim2.new(1, -178, 1, -46)
content.Position = UDim2.new(0, 166, 0, 42)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.Parent = main

local function showTab(name)
	for k, p in pairs(pages) do
		p.Visible = (k == name)
	end
	for k, t in pairs(tabs) do
		local on = (k == name)
		t.b.BackgroundTransparency = on and 0.25 or 0.7
		t.accent.Visible = on
		t.ic.TextColor3 = on and C.text or C.sub
		t.tx.TextColor3 = on and C.text or C.sub
	end
end

for i, name in ipairs(tabList) do
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -20, 0, 26)
	b.Position = UDim2.new(0, 10, 0, 152 + (i - 1) * 30)
	b.BackgroundColor3 = C.row
	b.BackgroundTransparency = 0.7
	b.BorderSizePixel = 0
	b.Text = ""
	b.AutoButtonColor = false
	b.Parent = side
	corner(b, UDim.new(0, 8))

	local accent = Instance.new("Frame")
	accent.Size = UDim2.new(0, 3, 0, 16)
	accent.Position = UDim2.new(0, 0, 0.5, -8)
	accent.BackgroundColor3 = C.accent
	accent.BorderSizePixel = 0
	accent.Visible = false
	accent.Parent = b
	corner(accent, UDim.new(1, 0))

	local ic = lbl(b, ICONS[name] or "•", 13, C.sub, Enum.Font.GothamBold, UDim2.new(0, 10, 0, 0), UDim2.new(0, 18, 1, 0), Enum.TextXAlignment.Center)
	local tx = lbl(b, name, 11, C.sub, Enum.Font.GothamMedium, UDim2.new(0, 34, 0, 0), UDim2.new(1, -38, 1, 0))
	tx.TextTruncate = Enum.TextTruncate.AtEnd

	local p = Instance.new("Frame")
	p.Size = UDim2.new(1, 0, 1, 0)
	p.BackgroundTransparency = 1
	p.BorderSizePixel = 0
	p.Visible = false
	p.Parent = content

	tabs[name] = { b = b, accent = accent, ic = ic, tx = tx }
	pages[name] = p
	b.MouseButton1Click:Connect(function()
		showTab(name)
	end)
end

-- Các tab chưa có tính năng
for _, name in ipairs({ "Configs" }) do
	local pg = pages[name]
	lbl(pg, name, 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))
	lbl(pg, "Đang phát triển...", 11, C.sub, Enum.Font.Gotham, UDim2.new(0, 2, 0, 34), UDim2.new(1, -8, 0, 20))
end

-- Công tắc: initial = trạng thái ban đầu (đã tải từ file), cb(v) chạy khi bật/tắt
-- Trả về { set = function(v) } để đổi trạng thái bằng code (dùng cho Reset)
local function makeToggle(parent, y, title, desc, initial, cb)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 42)
	row.Position = UDim2.new(0, 0, 0, y)
	row.BackgroundColor3 = C.row
	row.BackgroundTransparency = 0.35
	row.BorderSizePixel = 0
	row.Parent = parent
	corner(row, UDim.new(0, 10))

	lbl(row, title, 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 4), UDim2.new(1, -76, 0, 17))
	lbl(row, desc, 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 22), UDim2.new(1, -76, 0, 16))

	local pill = Instance.new("TextButton")
	pill.Size = UDim2.new(0, 46, 0, 22)
	pill.Position = UDim2.new(1, -58, 0.5, -11)
	pill.BackgroundColor3 = C.box
	pill.BorderSizePixel = 0
	pill.Text = ""
	pill.AutoButtonColor = false
	pill.Parent = row
	corner(pill, UDim.new(0, 11))
	stroke(pill, C.sub, 1.2, 0.5)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.new(0, 16, 0, 16)
	knob.Position = UDim2.new(0, 3, 0.5, -8)
	knob.BackgroundColor3 = C.sub
	knob.BorderSizePixel = 0
	knob.Parent = pill
	corner(knob, UDim.new(1, 0))

	local active = false
	local function apply(v)
		active = v
		pill.BackgroundColor3 = v and C.on or C.box
		knob.BackgroundColor3 = v and C.text or C.sub
		knob.Position = v and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8)
	end
	apply(initial == true)

	pill.MouseButton1Click:Connect(function()
		apply(not active)
		if cb then
			cb(active)
		end
	end)

	return {
		set = function(v)
			apply(v == true)
			if cb then
				cb(active)
			end
		end,
	}
end

-- Trang Farming
local farmPage = pages["Farming"]
lbl(farmPage, "Farming", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))
lbl(farmPage, "Select Weapon", 14, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 32), UDim2.new(1, 0, 0, 20))

local wRow = Instance.new("Frame")
wRow.Size = UDim2.new(1, 0, 0, 54)
wRow.Position = UDim2.new(0, 0, 0, 56)
wRow.BackgroundColor3 = C.row
wRow.BackgroundTransparency = 0.35
wRow.BorderSizePixel = 0
wRow.ZIndex = 20 -- để danh sách thả xuống nằm trên các hàng bên dưới
wRow.Parent = farmPage
corner(wRow, UDim.new(0, 10))

lbl(wRow, "Select Weapon", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 6), UDim2.new(0.5, -14, 0, 16))
local wDesc = lbl(wRow, "Chọn Vũ Khí (Cận chiến, Kiếm, Trái, Súng)", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 23), UDim2.new(0.5, -14, 0, 28))
wDesc.TextWrapped = true
wDesc.TextYAlignment = Enum.TextYAlignment.Top

local wDrop = Instance.new("TextButton")
wDrop.Size = UDim2.new(0, 100, 0, 26)
wDrop.Position = UDim2.new(1, -112, 0.5, -13)
wDrop.BackgroundColor3 = C.box
wDrop.BorderSizePixel = 0
wDrop.Text = ""
wDrop.AutoButtonColor = false
wDrop.Parent = wRow
corner(wDrop, UDim.new(0, 6))
local wDropText = lbl(wDrop, selectedWeapon, 11, C.text, Enum.Font.GothamMedium, UDim2.new(0, 10, 0, 0), UDim2.new(1, -30, 1, 0))
lbl(wDrop, "▼", 8, C.sub, Enum.Font.Gotham, UDim2.new(1, -22, 0, 0), UDim2.new(0, 14, 1, 0), Enum.TextXAlignment.Center)

local wList = Instance.new("Frame")
wList.Size = UDim2.new(0, 100, 0, #WEAPON_OPTIONS * 26 + 6)
wList.Position = UDim2.new(1, -112, 0, 46)
wList.BackgroundColor3 = C.box
wList.BorderSizePixel = 0
wList.Visible = false
wList.ZIndex = 5
wList.Parent = wRow
corner(wList, UDim.new(0, 6))
stroke(wList, C.accent, 1, 0.6)

for i, opt in ipairs(WEAPON_OPTIONS) do
	local ob = Instance.new("TextButton")
	ob.Size = UDim2.new(1, -8, 0, 24)
	ob.Position = UDim2.new(0, 4, 0, 3 + (i - 1) * 26)
	ob.BackgroundColor3 = C.row
	ob.BackgroundTransparency = 1
	ob.BorderSizePixel = 0
	ob.Text = opt
	ob.TextSize = 11
	ob.TextColor3 = C.text
	ob.Font = Enum.Font.GothamMedium
	ob.AutoButtonColor = false
	ob.ZIndex = 6
	ob.Parent = wList
	corner(ob, UDim.new(0, 5))

	ob.MouseEnter:Connect(function()
		ob.BackgroundTransparency = 0.4
	end)
	ob.MouseLeave:Connect(function()
		ob.BackgroundTransparency = 1
	end)
	ob.MouseButton1Click:Connect(function()
		selectedWeapon = opt
		wDropText.Text = opt
		wList.Visible = false
		settings.weapon = opt
		saveSettings()
	end)
end

wDrop.MouseButton1Click:Connect(function()
	wList.Visible = not wList.Visible
end)

lbl(farmPage, "Farming", 14, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 118), UDim2.new(1, 0, 0, 20))

local toggles = {}

toggles.farm = makeToggle(farmPage, 142, "Auto Farm Level", "Tự Động Cày Cấp Độ", autoFarmEnabled, function(v)
	autoFarmEnabled = v
	lockedMob = nil
	resetState()
	settings.autoFarm = v
	saveSettings()
end)

toggles.quest = makeToggle(farmPage, 190, "Auto Quest", "Tự Động Nhận Nhiệm Vụ", autoQuestEnabled, function(v)
	autoQuestEnabled = v
	settings.autoQuest = v
	saveSettings()
end)

toggles.nearest = makeToggle(farmPage, 238, "Auto Farm Nearest", "Tự Động Đánh Quái Xung Quanh", autoNearestEnabled, function(v)
	autoNearestEnabled = v
	resetState()
	settings.autoNearest = v
	saveSettings()
end)

toggles.factory = makeToggle(farmPage, 286, "Auto Factory", "Có Nhà Máy Là Tự Bay Tới Đánh (Sea 2)", autoFactoryEnabled, function(v)
	autoFactoryEnabled = v
	lockedMob = nil
	resetState()
	settings.autoFactory = v
	saveSettings()
end)

local statusLabel = lbl(farmPage, "Trạng thái: Đang tắt", 11, C.sub, Enum.Font.GothamMedium, UDim2.new(0, 2, 0, 336), UDim2.new(1, -8, 0, 18))

-- Menu thả xuống dùng chung
local function makeDropdown(parent, y, title, desc, options, initial, onPick)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 54)
	row.Position = UDim2.new(0, 0, 0, y)
	row.BackgroundColor3 = C.row
	row.BackgroundTransparency = 0.35
	row.BorderSizePixel = 0
	row.ZIndex = 20
	row.Parent = parent
	corner(row, UDim.new(0, 10))

	lbl(row, title, 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 6), UDim2.new(0.5, -14, 0, 16))
	local d = lbl(row, desc, 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 23), UDim2.new(0.5, -14, 0, 28))
	d.TextWrapped = true
	d.TextYAlignment = Enum.TextYAlignment.Top

	local drop = Instance.new("TextButton")
	drop.Size = UDim2.new(0, 100, 0, 26)
	drop.Position = UDim2.new(1, -112, 0.5, -13)
	drop.BackgroundColor3 = C.box
	drop.BorderSizePixel = 0
	drop.Text = ""
	drop.AutoButtonColor = false
	drop.Parent = row
	corner(drop, UDim.new(0, 6))
	local dropText = lbl(drop, initial, 11, C.text, Enum.Font.GothamMedium, UDim2.new(0, 10, 0, 0), UDim2.new(1, -30, 1, 0))
	lbl(drop, "▼", 8, C.sub, Enum.Font.Gotham, UDim2.new(1, -22, 0, 0), UDim2.new(0, 14, 1, 0), Enum.TextXAlignment.Center)

	local list = Instance.new("Frame")
	list.Size = UDim2.new(0, 100, 0, #options * 26 + 6)
	list.Position = UDim2.new(1, -112, 0, 46)
	list.BackgroundColor3 = C.box
	list.BorderSizePixel = 0
	list.Visible = false
	list.ZIndex = 5
	list.Parent = row
	corner(list, UDim.new(0, 6))
	stroke(list, C.accent, 1, 0.6)

	for i, opt in ipairs(options) do
		local ob = Instance.new("TextButton")
		ob.Size = UDim2.new(1, -8, 0, 24)
		ob.Position = UDim2.new(0, 4, 0, 3 + (i - 1) * 26)
		ob.BackgroundColor3 = C.row
		ob.BackgroundTransparency = 1
		ob.BorderSizePixel = 0
		ob.Text = opt
		ob.TextSize = 11
		ob.TextColor3 = C.text
		ob.Font = Enum.Font.GothamMedium
		ob.AutoButtonColor = false
		ob.ZIndex = 6
		ob.Parent = list
		corner(ob, UDim.new(0, 5))
		ob.MouseEnter:Connect(function()
			ob.BackgroundTransparency = 0.4
		end)
		ob.MouseLeave:Connect(function()
			ob.BackgroundTransparency = 1
		end)
		ob.MouseButton1Click:Connect(function()
			dropText.Text = opt
			list.Visible = false
			if onPick then
				onPick(opt)
			end
		end)
	end

	drop.MouseButton1Click:Connect(function()
		list.Visible = not list.Visible
	end)

	return {
		set = function(opt)
			dropText.Text = opt
			list.Visible = false
		end,
	}
end

-- Trang Player (Auto Stats + Haki)
local playerPage = pages["Player"]
lbl(playerPage, "Player", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

local statDropdown = makeDropdown(playerPage, 34, "Stat Cộng Điểm", "Chọn chỉ số để cộng điểm", STAT_OPTIONS, selectedStat, function(opt)
	selectedStat = opt
	settings.stat = opt
	saveSettings()
end)

toggles.stats = makeToggle(playerPage, 96, "Auto Stats", "Tự Động Cộng Điểm Chỉ Số", autoStatsEnabled, function(v)
	autoStatsEnabled = v
	settings.autoStats = v
	saveSettings()
end)

toggles.haki = makeToggle(playerPage, 144, "Auto Haki", "Tự Động Bật Haki Vũ Trang", autoHakiEnabled, function(v)
	autoHakiEnabled = v
	settings.autoHaki = v
	saveSettings()
end)

toggles.ken = makeToggle(playerPage, 192, "Auto Observation", "Tự Động Bật Haki Quan Sát", autoKenEnabled, function(v)
	autoKenEnabled = v
	lastKenChar = nil
	settings.autoKen = v
	saveSettings()
end)

-- Trang Bones
local bonePage = pages["Bones"]
lbl(bonePage, "Bones", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

local boneRow = Instance.new("Frame")
boneRow.Size = UDim2.new(1, 0, 0, 30)
boneRow.Position = UDim2.new(0, 0, 0, 34)
boneRow.BackgroundColor3 = C.row
boneRow.BackgroundTransparency = 0.35
boneRow.BorderSizePixel = 0
boneRow.Parent = bonePage
corner(boneRow, UDim.new(0, 10))
lbl(boneRow, "Số xương hiện có", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 0), UDim2.new(0.6, -14, 1, 0))
local boneCountVal = lbl(boneRow, "-", 14, C.accent, Enum.Font.GothamBold, UDim2.new(0.5, 0, 0, 0), UDim2.new(0.5, -14, 1, 0), Enum.TextXAlignment.Right)

toggles.bones = makeToggle(bonePage, 72, "Auto Bones", "Tự Farm Quái Rơi Bone (Sea 3)", autoBonesEnabled, function(v)
	autoBonesEnabled = v
	lockedMob = nil
	resetState()
	settings.autoBones = v
	saveSettings()
end)

toggles.bquest = makeToggle(bonePage, 120, "Auto Quest Bone", "Tự Nhận Nhiệm Vụ Khi Farm Bone", autoBoneQuestEnabled, function(v)
	autoBoneQuestEnabled = v
	lockedMob = nil
	settings.autoBoneQuest = v
	saveSettings()
end)

toggles.trade = makeToggle(bonePage, 168, "Auto Trade Bone", "Tự Đổi Bone (Không Cần Bay Tới NPC)", autoTradeEnabled, function(v)
	autoTradeEnabled = v
	settings.autoTradeBone = v
	saveSettings()
end)

local boneNote = lbl(bonePage, "Auto Bones: farm 4 loại quái ở Haunted Castle, không cần quan tâm level. Bật thêm Auto Quest Bone để nhận quest (cần đủ level quest); tắt thì chỉ farm quái. Auto Trade đổi 1 lần mỗi khi đủ 50 Bone (kết quả ngẫu nhiên).", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 2, 0, 216), UDim2.new(1, -8, 0, 60))
boneNote.TextWrapped = true
boneNote.TextYAlignment = Enum.TextYAlignment.Top

-- Trang Chest
local chestPage = pages["Chest"]
lbl(chestPage, "Chest", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

toggles.chest = makeToggle(chestPage, 34, "Auto Chest", "Tự Nhặt Rương Đang Spawn Quanh Map", autoChestEnabled, function(v)
	autoChestEnabled = v
	settings.autoChest = v
	saveSettings()
end)

toggles.bypass = makeToggle(chestPage, 82, "Bypass Chest", "Nhặt Chậm, An Toàn Hơn (Giảm Rủi Ro)", bypassChestEnabled, function(v)
	bypassChestEnabled = v
	settings.bypassChest = v
	saveSettings()
end)

local chestLabel = lbl(chestPage, "Đã nhặt: 0 rương", 12, C.text, Enum.Font.GothamBold, UDim2.new(0, 2, 0, 134), UDim2.new(1, -8, 0, 20))
local chestNote = lbl(chestPage, "Bypass Chest bật: bay mượt (không teleport), nghỉ ngẫu nhiên 1-2.5 giây giữa các rương, nghỉ dài sau mỗi 15 rương và tạm dừng khi có người chơi khác lại gần. Đây chỉ giảm rủi ro, không đảm bảo không bị ban. Tắt Bypass thì teleport thẳng tới rương (nhanh nhưng dễ bị phát hiện hơn).", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 2, 0, 160), UDim2.new(1, -8, 0, 80))
chestNote.TextWrapped = true
chestNote.TextYAlignment = Enum.TextYAlignment.Top

-- Trang Boss
local bossPage = pages["Boss"]
lbl(bossPage, "Boss", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

local bossRow = Instance.new("Frame")
bossRow.Size = UDim2.new(1, 0, 0, 54)
bossRow.Position = UDim2.new(0, 0, 0, 34)
bossRow.BackgroundColor3 = C.row
bossRow.BackgroundTransparency = 0.35
bossRow.BorderSizePixel = 0
bossRow.ZIndex = 20
bossRow.Parent = bossPage
corner(bossRow, UDim.new(0, 10))
lbl(bossRow, "Select Boss", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 6), UDim2.new(0.4, -14, 0, 16))
local bossDesc = lbl(bossRow, "Chọn boss muốn đánh (có ô tìm kiếm)", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 23), UDim2.new(0.4, -14, 0, 28))
bossDesc.TextWrapped = true
bossDesc.TextYAlignment = Enum.TextYAlignment.Top

local bossBtn = Instance.new("TextButton")
bossBtn.Size = UDim2.new(0.55, 0, 0, 26)
bossBtn.Position = UDim2.new(0.45, -8, 0.5, -13)
bossBtn.BackgroundColor3 = C.box
bossBtn.BorderSizePixel = 0
bossBtn.Text = ""
bossBtn.AutoButtonColor = false
bossBtn.Parent = bossRow
corner(bossBtn, UDim.new(0, 6))
local bossBtnText = lbl(bossBtn, selectedBoss, 11, C.text, Enum.Font.GothamMedium, UDim2.new(0, 10, 0, 0), UDim2.new(1, -30, 1, 0))
bossBtnText.TextTruncate = Enum.TextTruncate.AtEnd
lbl(bossBtn, "▼", 8, C.sub, Enum.Font.Gotham, UDim2.new(1, -22, 0, 0), UDim2.new(0, 14, 1, 0), Enum.TextXAlignment.Center)

-- Bảng chọn boss (ô tìm kiếm ở đầu + danh sách cuộn)
local bossPanel = Instance.new("Frame")
bossPanel.Size = UDim2.new(1, 0, 0, 250)
bossPanel.Position = UDim2.new(0, 0, 0, 94)
bossPanel.BackgroundColor3 = C.box
bossPanel.BorderSizePixel = 0
bossPanel.Visible = false
bossPanel.ZIndex = 30
bossPanel.Parent = bossPage
corner(bossPanel, UDim.new(0, 8))
stroke(bossPanel, C.accent, 1, 0.6)

local bossSearch = Instance.new("TextBox")
bossSearch.Size = UDim2.new(1, -16, 0, 26)
bossSearch.Position = UDim2.new(0, 8, 0, 8)
bossSearch.BackgroundColor3 = C.row
bossSearch.BackgroundTransparency = 0.4
bossSearch.BorderSizePixel = 0
bossSearch.PlaceholderText = "Tìm boss..."
bossSearch.PlaceholderColor3 = C.sub
bossSearch.Text = ""
bossSearch.ClearTextOnFocus = false
bossSearch.TextSize = 11
bossSearch.TextColor3 = C.text
bossSearch.TextXAlignment = Enum.TextXAlignment.Left
bossSearch.Font = Enum.Font.Gotham
bossSearch.Parent = bossPanel
corner(bossSearch, UDim.new(0, 6))
padding(bossSearch, 8, 8)

local bossScroll = Instance.new("ScrollingFrame")
bossScroll.Size = UDim2.new(1, -16, 1, -46)
bossScroll.Position = UDim2.new(0, 8, 0, 40)
bossScroll.BackgroundTransparency = 1
bossScroll.BorderSizePixel = 0
bossScroll.ScrollBarThickness = 3
bossScroll.ScrollBarImageColor3 = C.accent
bossScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
bossScroll.Parent = bossPanel

local bossItems = {}
local function refreshBossList()
	local q = string.lower(bossSearch.Text)
	local y = 0
	for _, def in ipairs(BOSSES) do
		local b = bossItems[def.name]
		local show = q == "" or string.find(string.lower(def.name), q, 1, true) ~= nil
		b.Visible = show
		if show then
			b.Position = UDim2.new(0, 0, 0, y)
			y = y + 26
		end
	end
	bossScroll.CanvasSize = UDim2.new(0, 0, 0, y)
end

for _, def in ipairs(BOSSES) do
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -6, 0, 24)
	b.BackgroundColor3 = C.row
	b.BackgroundTransparency = 1
	b.BorderSizePixel = 0
	b.Text = def.name .. "   (Sea " .. def.sea .. " - Lv " .. def.lv .. ")"
	b.TextSize = 11
	b.TextColor3 = C.text
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Font = Enum.Font.GothamMedium
	b.AutoButtonColor = false
	b.Parent = bossScroll
	padding(b, 8, 4)
	corner(b, UDim.new(0, 5))
	b.MouseEnter:Connect(function()
		b.BackgroundTransparency = 0.4
	end)
	b.MouseLeave:Connect(function()
		b.BackgroundTransparency = 1
	end)
	b.MouseButton1Click:Connect(function()
		selectedBoss = def.name
		bossBtnText.Text = def.name
		bossPanel.Visible = false
		lockedMob = nil
		resetState()
		settings.boss = def.name
		saveSettings()
	end)
	bossItems[def.name] = b
end
refreshBossList()
bossSearch:GetPropertyChangedSignal("Text"):Connect(refreshBossList)

bossBtn.MouseButton1Click:Connect(function()
	bossPanel.Visible = not bossPanel.Visible
end)

toggles.boss = makeToggle(bossPage, 96, "Auto Farm Boss", "Tự Bay Tới Boss Đã Chọn Và Đánh", autoBossEnabled, function(v)
	autoBossEnabled = v
	lockedMob = nil
	resetState()
	settings.autoBoss = v
	saveSettings()
end)

local bossInfo = lbl(bossPage, "-", 11, C.sub, Enum.Font.GothamMedium, UDim2.new(0, 2, 0, 146), UDim2.new(1, -8, 0, 36))
bossInfo.TextWrapped = true
bossInfo.TextYAlignment = Enum.TextYAlignment.Top

-- Trang Raid
do
	local raidPage = pages["Raid"]
	lbl(raidPage, "Raid", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

	local chipRow = Instance.new("Frame")
	chipRow.Size = UDim2.new(1, 0, 0, 54)
	chipRow.Position = UDim2.new(0, 0, 0, 34)
	chipRow.BackgroundColor3 = C.row
	chipRow.BackgroundTransparency = 0.35
	chipRow.BorderSizePixel = 0
	chipRow.ZIndex = 20
	chipRow.Parent = raidPage
	corner(chipRow, UDim.new(0, 10))
	lbl(chipRow, "Select Chip", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 6), UDim2.new(0.4, -14, 0, 16))
	local chipDesc = lbl(chipRow, "Chọn chip muốn mua (chọn được nhiều chip)", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 23), UDim2.new(0.4, -14, 0, 28))
	chipDesc.TextWrapped = true
	chipDesc.TextYAlignment = Enum.TextYAlignment.Top

	local chipBtn = Instance.new("TextButton")
	chipBtn.Size = UDim2.new(0.55, 0, 0, 26)
	chipBtn.Position = UDim2.new(0.45, -8, 0.5, -13)
	chipBtn.BackgroundColor3 = C.box
	chipBtn.BorderSizePixel = 0
	chipBtn.Text = ""
	chipBtn.AutoButtonColor = false
	chipBtn.Parent = chipRow
	corner(chipBtn, UDim.new(0, 6))
	local chipBtnText = lbl(chipBtn, "", 11, C.text, Enum.Font.GothamMedium, UDim2.new(0, 10, 0, 0), UDim2.new(1, -30, 1, 0))
	chipBtnText.TextTruncate = Enum.TextTruncate.AtEnd
	lbl(chipBtn, "▼", 8, C.sub, Enum.Font.Gotham, UDim2.new(1, -22, 0, 0), UDim2.new(0, 14, 1, 0), Enum.TextXAlignment.Center)

	local panel = Instance.new("Frame")
	panel.Size = UDim2.new(1, 0, 0, 226)
	panel.Position = UDim2.new(0, 0, 0, 94)
	panel.BackgroundColor3 = C.box
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.ZIndex = 30
	panel.Parent = raidPage
	corner(panel, UDim.new(0, 8))
	stroke(panel, C.accent, 1, 0.6)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -16, 1, -16)
	scroll.Position = UDim2.new(0, 8, 0, 8)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 3
	scroll.ScrollBarImageColor3 = C.accent
	scroll.Parent = panel

	local marks = {}

	local function isAll()
		for _, nm in ipairs(Raid.CHIPS) do
			if not Raid.chips[nm] then
				return false
			end
		end
		return true
	end

	local function refresh()
		local count, first = 0, nil
		for _, nm in ipairs(Raid.CHIPS) do
			if Raid.chips[nm] then
				count = count + 1
				first = first or nm
			end
		end
		if count == #Raid.CHIPS then
			chipBtnText.Text = "All chips"
		elseif count == 0 then
			chipBtnText.Text = "Chưa chọn"
		elseif count == 1 then
			chipBtnText.Text = first
		else
			chipBtnText.Text = count .. " chip"
		end
		local all = isAll()
		for nm, mk in pairs(marks) do
			local on = false
			if nm == "All" then
				on = all
			else
				on = Raid.chips[nm] == true
			end
			mk.BackgroundColor3 = on and C.on or C.off
		end
	end

	local function persist()
		local t = {}
		for _, nm in ipairs(Raid.CHIPS) do
			if Raid.chips[nm] then
				table.insert(t, nm)
			end
		end
		settings.raidChips = table.concat(t, ",")
		saveSettings()
	end

	local names = { "All" }
	for _, nm in ipairs(Raid.CHIPS) do
		table.insert(names, nm)
	end

	for i, nm in ipairs(names) do
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, -6, 0, 26)
		b.Position = UDim2.new(0, 0, 0, (i - 1) * 28)
		b.BackgroundColor3 = C.row
		b.BackgroundTransparency = 0.5
		b.BorderSizePixel = 0
		b.Text = ""
		b.AutoButtonColor = false
		b.Parent = scroll
		corner(b, UDim.new(0, 6))

		local mk = Instance.new("Frame")
		mk.Size = UDim2.new(0, 14, 0, 14)
		mk.Position = UDim2.new(0, 8, 0.5, -7)
		mk.BackgroundColor3 = C.off
		mk.BorderSizePixel = 0
		mk.Parent = b
		corner(mk, UDim.new(0, 4))
		marks[nm] = mk

		lbl(b, nm, 11, C.text, Enum.Font.GothamMedium, UDim2.new(0, 30, 0, 0), UDim2.new(1, -36, 1, 0))

		b.MouseButton1Click:Connect(function()
			if nm == "All" then
				local turnOn = not isAll()
				for _, chip in ipairs(Raid.CHIPS) do
					Raid.chips[chip] = turnOn or nil
				end
			else
				Raid.chips[nm] = (not Raid.chips[nm]) or nil
			end
			refresh()
			persist()
		end)
	end
	scroll.CanvasSize = UDim2.new(0, 0, 0, #names * 28)

	chipBtn.MouseButton1Click:Connect(function()
		panel.Visible = not panel.Visible
	end)

	function Raid.setChips(str)
		Raid.chips = Raid.parseChips(str)
		refresh()
	end
	refresh()

	toggles.buychip = makeToggle(raidPage, 96, "Auto Buy Chip", "Tự Mua Chip Đã Chọn (Bằng Beli)", Raid.buy, function(v)
		Raid.buy = v
		settings.autoBuyChip = v
		saveSettings()
	end)

	toggles.raid = makeToggle(raidPage, 144, "Start Raid", "Tự Mua Chip, Đặt Vào Máy, Vào Raid Và Đánh", false, function(v)
		Raid.on = v
		Raid.reset()
		lockedMob = nil
		resetState()
		Raid.status.Text = v and "Trạng thái: Đang bắt đầu..." or "Trạng thái: Đang tắt"
	end)

	Raid.status = lbl(raidPage, "Trạng thái: Đang tắt", 11, C.sub, Enum.Font.GothamMedium, UDim2.new(0, 2, 0, 196), UDim2.new(1, -8, 0, 30))
	Raid.status.TextWrapped = true
	Raid.status.TextYAlignment = Enum.TextYAlignment.Top

	local raidNote = lbl(raidPage, "Start Raid: bay tới NPC mua chip (nếu chưa có) → bay tới máy Raid và bấm Start → vào raid, đứng giữa đảo, gom quái và đánh lần lượt đảo 1 → 5, chỉ đánh quái thuộc đảo đang đứng. Máu dưới 30% thì bay sang đảo đã dọn xong (đang ở đảo 1 thì bay lên cao) nghỉ tới 70% rồi đánh tiếp. Xong raid thì đứng im. Chỉ chạy ở Sea 2 / Sea 3.", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 2, 0, 232), UDim2.new(1, -8, 0, 110))
	raidNote.TextWrapped = true
	raidNote.TextYAlignment = Enum.TextYAlignment.Top
end

-- Trang Info And Status
local infoPage = pages["Info And Status"]
lbl(infoPage, "Info And Status", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))
local infoScroll = Instance.new("ScrollingFrame")
infoScroll.Size = UDim2.new(1, 0, 1, -32)
infoScroll.Position = UDim2.new(0, 0, 0, 32)
infoScroll.BackgroundTransparency = 1
infoScroll.BorderSizePixel = 0
infoScroll.ScrollBarThickness = 3
infoScroll.ScrollBarImageColor3 = C.accent
infoScroll.CanvasSize = UDim2.new(0, 0, 0, 490)
infoScroll.Parent = infoPage

local function infoRow(parent, y, key)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -8, 0, 30)
	row.Position = UDim2.new(0, 0, 0, y)
	row.BackgroundColor3 = C.row
	row.BackgroundTransparency = 0.35
	row.BorderSizePixel = 0
	row.Parent = parent
	corner(row, UDim.new(0, 8))
	lbl(row, key, 12, C.sub, Enum.Font.GothamMedium, UDim2.new(0, 12, 0, 0), UDim2.new(0.55, 0, 1, 0))
	return lbl(row, "-", 12, C.text, Enum.Font.GothamBold, UDim2.new(0.5, 0, 0, 0), UDim2.new(0.5, -12, 1, 0), Enum.TextXAlignment.Right)
end

local infoVals = {}
for i, key in ipairs({ "Sea", "Level", "Beli", "Fragments", "Bones", "HP", "Mục tiêu", "Thời gian chạy" }) do
	infoVals[key] = infoRow(infoScroll, (i - 1) * 34, key)
end

lbl(infoScroll, "Đảo / Sự kiện trong server", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 2, 0, 8 * 34 + 6), UDim2.new(1, -8, 0, 20))

-- Tên chuẩn hoá (bỏ khoảng trắng, gạch dưới, chữ thường) dùng để dò trong workspace
local ISLANDS = {
	{ label = "Kitsune Island", key = "kitsuneisland" },
	{ label = "Mirage Island", key = "mirageisland" },
	{ label = "Prehistoric Island", key = "prehistoricisland" },
	{ label = "Frozen Dimension", key = "frozendimension" },
	{
		label = "Factory (Nhà máy)",
		check = function()
			local en = workspace:FindFirstChild("Enemies")
			if not en then
				return nil
			end
			return en:FindFirstChild("Core") ~= nil
		end,
	},
}
local islandVals = {}
for j, def in ipairs(ISLANDS) do
	islandVals[def.label] = infoRow(infoScroll, 8 * 34 + 32 + (j - 1) * 34, def.label)
end

-- Trang Setting
local setPage = pages["Setting"]
lbl(setPage, "Setting", 20, C.text, Enum.Font.GothamBold, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0, 26))

local rRow = Instance.new("Frame")
rRow.Size = UDim2.new(1, 0, 0, 46)
rRow.Position = UDim2.new(0, 0, 0, 34)
rRow.BackgroundColor3 = C.row
rRow.BackgroundTransparency = 0.35
rRow.BorderSizePixel = 0
rRow.Parent = setPage
corner(rRow, UDim.new(0, 10))
lbl(rRow, "Reset All Settings", 13, C.text, Enum.Font.GothamBold, UDim2.new(0, 14, 0, 6), UDim2.new(1, -110, 0, 17))
lbl(rRow, "Đưa mọi cài đặt về mặc định ban đầu", 10, C.sub, Enum.Font.Gotham, UDim2.new(0, 14, 0, 24), UDim2.new(1, -110, 0, 16))

local resetBtn = Instance.new("TextButton")
resetBtn.Size = UDim2.new(0, 76, 0, 26)
resetBtn.Position = UDim2.new(1, -88, 0.5, -13)
resetBtn.BackgroundColor3 = C.danger
resetBtn.BorderSizePixel = 0
resetBtn.Text = "Reset"
resetBtn.TextSize = 12
resetBtn.TextColor3 = C.text
resetBtn.Font = Enum.Font.GothamBold
resetBtn.AutoButtonColor = true
resetBtn.Parent = rRow
corner(resetBtn, UDim.new(0, 6))

local saveInfo = lbl(
	setPage,
	canSave and "Tự động lưu: Bật (mọi thay đổi được lưu cho lần chạy sau)" or "Tự động lưu: Tắt (executor không hỗ trợ writefile/readfile)",
	10,
	C.sub,
	Enum.Font.Gotham,
	UDim2.new(0, 2, 0, 88),
	UDim2.new(1, -8, 0, 30)
)
saveInfo.TextWrapped = true
saveInfo.TextYAlignment = Enum.TextYAlignment.Top

local function resetAllSettings()
	-- Tắt hết công tắc (mỗi công tắc tự cập nhật biến và lưu lại)
	toggles.farm.set(false)
	toggles.quest.set(false)
	toggles.nearest.set(false)
	toggles.factory.set(false)
	toggles.boss.set(false)
	selectedBoss = DEFAULTS.boss
	settings.boss = DEFAULTS.boss
	bossBtnText.Text = selectedBoss
	toggles.stats.set(false)
	toggles.haki.set(DEFAULTS.autoHaki)
	toggles.ken.set(false)
	toggles.bones.set(false)
	toggles.bquest.set(false)
	toggles.trade.set(false)
	toggles.chest.set(false)
	toggles.raid.set(false)
	toggles.buychip.set(DEFAULTS.autoBuyChip)
	Raid.setChips(DEFAULTS.raidChips)
	toggles.bypass.set(DEFAULTS.bypassChest)
	selectedStat = DEFAULTS.stat
	settings.stat = DEFAULTS.stat
	statDropdown.set(selectedStat)

	-- Vũ khí về mặc định
	selectedWeapon = DEFAULTS.weapon
	wDropText.Text = selectedWeapon
	wList.Visible = false

	-- Ghi lại setting mặc định
	for k, v in pairs(DEFAULTS) do
		settings[k] = v
	end
	saveSettings()

	-- Cửa sổ về vị trí / cỡ ban đầu
	main.Position = UDim2.new(0.5, 0, 0.5, 0)
	maximized = false
	uiScale.Scale = baseScale

	lockedMob = nil
	resetState()
end

resetBtn.MouseButton1Click:Connect(function()
	resetAllSettings()
	resetBtn.Text = "Đã reset"
	task.delay(1.5, function()
		if resetBtn and resetBtn.Parent then
			resetBtn.Text = "Reset"
		end
	end)
end)

showTab("Farming")

gui.Parent = guiParent

-- ================= LOGIC =================
local function getLevel()
	local ok, lv = pcall(function()
		local d = lp:FindFirstChild("Data")
		local v = d and d:FindFirstChild("Level")
		return v and tonumber(v.Value)
	end)
	return (ok and lv) or 1
end

local function getSea()
	local sea = SEA_BY_PLACE[game.PlaceId]
	if sea then
		return sea
	end
	local lv = getLevel()
	if lv >= 1500 then
		return 3
	elseif lv >= 700 then
		return 2
	end
	return 1
end

local function getSpot(lv)
	local best
	for _, s in ipairs(MOB_SPOTS[getSea()] or {}) do
		if s.level <= lv and (not best or s.level > best.level) then
			best = s
		end
	end
	return best
end

local function hasQuest()
	local ok, r = pcall(function()
		local pg = lp:FindFirstChild("PlayerGui")
		local m = pg and pg:FindFirstChild("Main")
		local q = m and m:FindFirstChild("Quest")
		return q and q.Visible == true
	end)
	return ok and r or false
end

local function startQuest(spot, force)
	if (not autoQuestEnabled and not force) or not spot or hasQuest() then
		return
	end
	if tick() - lastQuestCheck < 1 then
		return
	end
	lastQuestCheck = tick()
	pcall(function()
		local rem = ReplicatedStorage:FindFirstChild("Remotes")
		local cf = rem and rem:FindFirstChild("CommF_")
		if cf then
			cf:InvokeServer("StartQuest", spot.questNpc, spot.questIndex or 1)
		end
	end)
end

local function ensureBuso()
	if not autoHakiEnabled then
		return
	end
	if tick() - lastAuraCheck < 2 then
		return
	end
	lastAuraCheck = tick()
	local char = lp.Character
	if char and not char:FindFirstChild("HasBuso") then
		pcall(function()
			local rem = ReplicatedStorage:FindFirstChild("Remotes")
			local cf = rem and rem:FindFirstChild("CommF_")
			if cf then
				cf:InvokeServer("Buso")
			end
		end)
	end
end

local MELEE_KEYWORDS = {
	"combat", "dark step", "electric", "water kung fu", "dragon breath",
	"superhuman", "death step", "sharkman", "electric claw", "dragon talon", "godhuman", "sanguine",
}

local function isMelee(tool)
	if not tool or not tool:IsA("Tool") then
		return false
	end
	if tool.ToolTip == "Melee" then
		return true
	end
	local low = string.lower(tool.Name or "")
	for _, kw in ipairs(MELEE_KEYWORDS) do
		if string.find(low, kw, 1, true) then
			return true
		end
	end
	return false
end

-- Tool khớp với loại vũ khí đang chọn trong menu
local function matchesSelected(tool)
	if not tool or not tool:IsA("Tool") then
		return false
	end
	if selectedWeapon == "Melee" then
		return isMelee(tool)
	end
	return tool.ToolTip == selectedWeapon
end

local function findTool(container, pred)
	for _, t in ipairs(container:GetChildren()) do
		if t:IsA("Tool") and pred(t) then
			return t
		end
	end
	return nil
end

local function equipWeapon()
	local char = lp.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local bp = lp:FindFirstChild("Backpack")
	if not char or not hum then
		return nil
	end

	-- 1) Vũ khí đã chọn (đang cầm hoặc trong túi)
	local held = findTool(char, matchesSelected)
	if held then
		return held
	end
	if bp then
		local t = findTool(bp, matchesSelected)
		if t then
			pcall(function() hum:EquipTool(t) end)
			return t
		end
	end

	-- 2) Không có: dùng cận chiến
	local heldMelee = findTool(char, isMelee)
	if heldMelee then
		return heldMelee
	end
	if bp then
		local t = findTool(bp, isMelee)
		if t then
			pcall(function() hum:EquipTool(t) end)
			return t
		end
		-- 3) Vẫn không có: lấy tool bất kỳ (trừ Compass / Den Den Mushi)
		local any = findTool(bp, function(x)
			return x.Name ~= "Compass" and x.Name ~= "Den Den Mushi"
		end)
		if any then
			pcall(function() hum:EquipTool(any) end)
			return any
		end
	end

	return findTool(char, function() return true end)
end

-- Khớp đúng tên quái ("Bandit [Lv. 5]" khớp "Bandit" nhưng không khớp "Desert Bandit")
local function nameMatches(name, key)
	local n = string.lower(name or "")
	key = string.lower(key)
	if n == key then
		return true
	end
	local nx = string.sub(n, #key + 1, #key + 1)
	return string.sub(n, 1, #key) == key and (nx == " " or nx == "[")
end

local function spotKeys(spot)
	return spot.names or { spot.name }
end

local function spotMatches(name, spot)
	for _, nm in ipairs(spotKeys(spot)) do
		if nameMatches(name, nm) then
			return true
		end
	end
	return false
end

local function mobValid(m, spot)
	if not m or not m.Parent then
		return false
	end
	local h = m:FindFirstChildOfClass("Humanoid")
	local r = m:FindFirstChild("HumanoidRootPart")
	if not h or h.Health <= 0 or not r then
		return false
	end
	if spot and not spotMatches(m.Name, spot) then
		return false
	end
	return true
end

local function findTarget(spot)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local enemies = workspace:FindFirstChild("Enemies")
	if not hrp or not enemies or not spot then
		return nil, nil, {}
	end

	if not mobValid(lockedMob, spot) then
		lockedMob = nil
		hoverAnchor = nil
		lockedHoverCF = nil
		local bestDist = SEARCH_RANGE
		for _, m in ipairs(enemies:GetChildren()) do
			if mobValid(m, spot) then
				local r = m:FindFirstChild("HumanoidRootPart")
				local d = (r.Position - hrp.Position).Magnitude
				if d < bestDist then
					bestDist = d
					lockedMob = m
				end
			end
		end
	end

	if not mobValid(lockedMob, spot) then
		return nil, nil, {}
	end

	local mainRoot = lockedMob:FindFirstChild("HumanoidRootPart")
	-- Gom tối đa MAX_BRING con (kể cả quái chính) về đúng chỗ quái chính
	local others = {}
	for _, m in ipairs(enemies:GetChildren()) do
		if m ~= lockedMob and mobValid(m, spot) then
			local r = m:FindFirstChild("HumanoidRootPart")
			local d = (r.Position - mainRoot.Position).Magnitude
			if d <= BRING_RANGE then
				table.insert(others, { m = m, d = d })
			end
		end
	end
	table.sort(others, function(a, b) return a.d < b.d end)

	local list = { lockedMob }
	for i = 1, math.min(MAX_BRING - 1, #others) do
		local m = others[i].m
		local r = m:FindFirstChild("HumanoidRootPart")
		pcall(function()
			r.CFrame = mainRoot.CFrame
			r.CanCollide = false
			r.AssemblyLinearVelocity = Vector3.zero
		end)
		table.insert(list, m)
	end
	return lockedMob, mainRoot, list
end

local CombatFrameworkG = nil
pcall(function()
	local ps = lp:FindFirstChild("PlayerScripts")
	local cf = ps and ps:FindFirstChild("CombatFramework")
	if cf and typeof(getsenv) == "function" then
		local env = getsenv(cf)
		if env and env._G then
			CombatFrameworkG = env._G
		end
	end
end)

local RegisterAttack, RegisterHit
pcall(function()
	local modules = ReplicatedStorage:FindFirstChild("Modules")
	local net = modules and modules:FindFirstChild("Net")
	if net then
		RegisterAttack = net:FindFirstChild("RE/RegisterAttack")
		RegisterHit = net:FindFirstChild("RE/RegisterHit")
	end
end)

local function attackTargets(tool, targets)
	if #targets == 0 then
		return
	end
	if tick() - lastAttackTime < 0.12 then
		return
	end
	lastAttackTime = tick()

	local ctrl = CombatFrameworkG and CombatFrameworkG.activeController
	if ctrl then
		pcall(function()
			ctrl.timeToNextAttack = 0
			ctrl.timeToNextBlock = 0
			ctrl.hitboxMagnitude = ATTACK_RANGE
			if ctrl.blades and #ctrl.blades > 0 then
				ctrl:attack()
			end
		end)
	end

	if tool and tool.Parent == lp.Character then
		pcall(function() tool:Activate() end)
	end

	if RegisterAttack and RegisterHit then
		pcall(function()
			local hitList, mainHead = {}, nil
			local myRoot = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
			for _, m in ipairs(targets) do
				local hd = m:FindFirstChild("Head") or m:FindFirstChild("HumanoidRootPart")
				if hd and (not myRoot or (hd.Position - myRoot.Position).Magnitude <= ATTACK_RANGE) then
					table.insert(hitList, { m, hd })
					mainHead = mainHead or hd
				end
			end
			if mainHead and #hitList > 0 then
				RegisterAttack:FireServer(0)
				RegisterHit:FireServer(mainHead, hitList)
			end
		end)
	end
end

local function stepFlight(targetPos, dt, hoverMode, speedOverride)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hrp then
		return
	end

	-- PlatformStand cả lúc bay: Humanoid không giành lại vật lý (nguyên nhân giật/kéo ngược)
	if hum then
		pcall(function()
			hum.PlatformStand = true
			hum.AutoRotate = false
		end)
	end

	if tick() - lastCollideTick > 0.5 then
		lastCollideTick = tick()
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				p.CanCollide = false
			end
		end
	end
	hrp.AssemblyAngularVelocity = Vector3.zero

	if hoverMode then
		if not hoverAnchor or not lockedHoverCF
			or math.abs(hoverAnchor.Y - targetPos.Y) > 6
			or Vector3.new(hoverAnchor.X - targetPos.X, 0, hoverAnchor.Z - targetPos.Z).Magnitude > 22 then
			hoverAnchor = targetPos
			-- Đứng thẳng, hướng cố định (không nghiêng, không xoay)
			lockedHoverCF = CFrame.new(hoverAnchor)
		end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = lockedHoverCF
		return
	end

	hoverAnchor = nil
	lockedHoverCF = nil

	local horizDist = Vector3.new(targetPos.X - hrp.Position.X, 0, targetPos.Z - hrp.Position.Z).Magnitude
	local goal = targetPos
	if horizDist > 24 then
		local safeY = math.max(targetPos.Y + FARM_HEIGHT + 6, math.min(hrp.Position.Y, targetPos.Y + FARM_HEIGHT + 14))
		goal = Vector3.new(targetPos.X, safeY, targetPos.Z)
	end

	-- Bay bằng vận tốc (vật lý tự di chuyển, replicate mượt) thay vì set CFrame từng frame
	local delta = goal - hrp.Position
	local dist = delta.Magnitude
	if dist > 1 then
		local speed = math.min(speedOverride or FLY_SPEED, dist / math.max(dt, 1 / 120))
		hrp.AssemblyLinearVelocity = delta.Unit * speed
	else
		hrp.AssemblyLinearVelocity = Vector3.zero
	end
end

-- Tìm điểm hồi sinh của quái ngay trong game (workspace._WorldOrigin.EnemySpawns)
-- Điểm quái dự phòng khi workspace._WorldOrigin.EnemySpawns không có (theo trí nhớ, nên kiểm tra lại)
local MOB_SPAWN_FALLBACK = {
	["Ship Deckhand"] = Vector3.new(1212, 150, 33059),
	["Ship Engineer"] = Vector3.new(919, 43, 32779),
}

for _, b in ipairs(BOSSES) do
	MOB_SPAWN_FALLBACK[b.name] = b.pos
end

local spawnCache = { name = nil, list = {}, builtAt = 0 }

local function getSpawnPositions(spot)
	if spawnCache.name == spot.name and (#spawnCache.list > 0 or tick() - spawnCache.builtAt < 3) then
		return spawnCache.list
	end
	local list = {}
	pcall(function()
		local origin = workspace:FindFirstChild("_WorldOrigin")
		local spawns = origin and origin:FindFirstChild("EnemySpawns")
		if not spawns then
			return
		end
		local key = string.lower(spot.name)
		for pass = 1, 2 do
			for _, s in ipairs(spawns:GetChildren()) do
				local hit = false
				for _, nm in ipairs(spotKeys(spot)) do
					if pass == 1 then
						if nameMatches(s.Name, nm) then
							hit = true
						end
					elseif string.find(string.lower(s.Name), string.lower(nm), 1, true) then
						hit = true
					end
				end
				if hit then
					local ok, cf = pcall(function() return s:GetPivot() end)
					if ok and cf then
						table.insert(list, cf.Position)
					end
				end
			end
			if #list > 0 then
				break
			end
		end
	end)
	if #list == 0 then
		for _, nm in ipairs(spotKeys(spot)) do
			if MOB_SPAWN_FALLBACK[nm] then
				table.insert(list, MOB_SPAWN_FALLBACK[nm])
			end
		end
	end
	spawnCache = { name = spot.name, list = list, builtAt = tick() }
	return list
end

local function findSpawnPos(spot, fromPos)
	local best, bestD
	for _, p in ipairs(getSpawnPositions(spot)) do
		local d = (p - fromPos).Magnitude
		if not bestD or d < bestD then
			best, bestD = p, d
		end
	end
	return best
end

-- Tìm vị trí NPC nhận quest (trong workspace.NPCs); không thấy thì dùng điểm hồi sinh quái
local questNpcCache = {}

-- Toạ độ NPC dự phòng khi không tìm thấy trong workspace.NPCs (theo trí nhớ, nên kiểm tra lại)
local QUEST_NPC_FALLBACK = {
	HauntedQuest1 = Vector3.new(-9516, 172, 6078),
	HauntedQuest2 = Vector3.new(-9516, 172, 6078),
	ShipQuest1 = Vector3.new(1037, 125, 32911),
}

local function findQuestNpcPos(spot)
	local c = questNpcCache[spot.questNpc]
	if c and tick() - c.t < 20 then
		return c.pos or nil
	end
	local pos
	pcall(function()
		local npcs = workspace:FindFirstChild("NPCs")
		if not npcs then
			return
		end
		local key = string.lower(spot.questNpc)
		for _, n in ipairs(npcs:GetDescendants()) do
			if (n:IsA("Model") or n:IsA("BasePart")) and string.find(string.lower(n.Name), key, 1, true) then
				local ok, cf = pcall(function() return n:GetPivot() end)
				if ok and cf then
					pos = cf.Position
					return
				end
			end
		end
	end)
	if not pos then
		pos = QUEST_NPC_FALLBACK[spot.questNpc]
	end
	questNpcCache[spot.questNpc] = { t = tick(), pos = pos or false }
	return pos
end

-- Quái rơi Bone ở Haunted Castle (không phụ thuộc level)
local BONE_ALL = {
	name = "Bone Mobs",
	names = { "Reborn Skeleton", "Living Zombie", "Demonic Soul", "Posessed Mummy" },
	level = 0,
}

-- Bật Auto Quest Bone: dùng quest Haunted phù hợp level (quái của quest đó). Tắt: farm cả 4 loại quái.
local function getBoneSpot()
	if not autoBoneQuestEnabled then
		return BONE_ALL
	end
	local lv = getLevel()
	local best, lowest
	for _, s in ipairs(MOB_SPOTS[3]) do
		if string.find(s.questNpc, "HauntedQuest", 1, true) == 1 then
			lowest = lowest or s
			if s.level <= lv then
				best = s
			end
		end
	end
	return best or lowest
end

-- Bay tới NPC rồi nhận quest. Trả về true nếu đang bận việc này (không farm lúc đó)
local function runQuestTravel(spot, dt)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end
	local npcPos = findQuestNpcPos(spot) or findSpawnPos(spot, hrp.Position)
	if not npcPos then
		return false
	end
	local goal = npcPos + Vector3.new(0, 4, 0)
	if (goal - hrp.Position).Magnitude > 12 then
		statusLabel.Text = "Trạng thái: Đang bay tới NPC nhận quest"
		stepFlight(goal, dt, false)
		return true
	end
	statusLabel.Text = "Trạng thái: Đang nhận quest " .. spot.name
	stepFlight(goal, dt, true)
	startQuest(spot, true)
	return true
end

-- Auto Farm Level: tự bay tới chỗ quái, bay lên trên đầu quái và đánh
local function runFarm(spot, dt)
	ensureBuso()
	local tool = equipWeapon()
	local target, root, list = findTarget(spot)

	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return
	end

	-- Chưa thấy quái: bay tới điểm hồi sinh gần nhất của loại quái này
	if not target or not root then
		local spawnPos = findSpawnPos(spot, hrp.Position)
		if spawnPos then
			statusLabel.Text = "Trạng thái: Đang bay tới " .. spot.name
			stepFlight(spawnPos + Vector3.new(0, FARM_HEIGHT, 0), dt, false)
		else
			resetState()
			statusLabel.Text = "Trạng thái: Không thấy " .. spot.name .. " (sai Sea?)"
		end
		return
	end

	statusLabel.Text = "Trạng thái: Đang cày " .. target.Name
	local hoverPos = root.Position + Vector3.new(0, FARM_HEIGHT, 0)
	local toHover = (hoverPos - hrp.Position).Magnitude
	local hovering = (hoverAnchor ~= nil and toHover < 60) or toHover < 8

	stepFlight(hoverPos, dt, hovering)
	if hovering then
		attackTargets(tool, list)
	end
end

-- Auto Farm Nearest: đứng yên, đánh mọi quái trong bán kính NEAREST_RANGE
local function runNearest()
	resetState()

	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local enemies = workspace:FindFirstChild("Enemies")
	if not hrp or not enemies then
		return
	end

	local list = {}
	for _, m in ipairs(enemies:GetChildren()) do
		if mobValid(m, nil) then
			local r = m:FindFirstChild("HumanoidRootPart")
			if (r.Position - hrp.Position).Magnitude <= NEAREST_RANGE then
				table.insert(list, m)
			end
		end
	end

	-- Gom tối đa MAX_BRING con gần nhất về chỗ con gần nhất
	table.sort(list, function(a, b)
		local ra, rb = a:FindFirstChild("HumanoidRootPart"), b:FindFirstChild("HumanoidRootPart")
		return (ra.Position - hrp.Position).Magnitude < (rb.Position - hrp.Position).Magnitude
	end)
	while #list > MAX_BRING do
		table.remove(list)
	end
	if #list > 1 then
		local anchor = list[1]:FindFirstChild("HumanoidRootPart")
		for i = 2, #list do
			local r = list[i]:FindFirstChild("HumanoidRootPart")
			pcall(function()
				r.CFrame = anchor.CFrame
				r.CanCollide = false
				r.AssemblyLinearVelocity = Vector3.zero
			end)
		end
	end

	ensureBuso()
	local tool = equipWeapon()

	if #list > 0 then
		statusLabel.Text = "Trạng thái: Đánh quái xung quanh (" .. #list .. ")"
		attackTargets(tool, list)
	else
		statusLabel.Text = "Trạng thái: Đang chờ quái xung quanh"
	end
end

-- ================= AUTO CHEST =================
local chestVisited = setmetatable({}, { __mode = "k" })
local currentChest, chestStart = nil, 0
local nextChestAt, chestBatch = 0, 0

local function chestPart(c)
	if c:IsA("BasePart") then
		return c
	end
	return c:FindFirstChildWhichIsA("BasePart", true)
end

local function othersNearby(hrp, range)
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= lp and pl.Character then
			local r = pl.Character:FindFirstChild("HumanoidRootPart")
			if r and (r.Position - hrp.Position).Magnitude <= range then
				return true
			end
		end
	end
	return false
end

local function pickChest(hrp)
	local list = {}
	pcall(function()
		list = game:GetService("CollectionService"):GetTagged("_ChestTagged")
	end)
	if #list == 0 then
		for _, c in ipairs(workspace:GetChildren()) do
			if string.find(c.Name, "^Chest%d") then
				table.insert(list, c)
			end
		end
	end
	local best, bestD
	for _, c in ipairs(list) do
		local t = chestVisited[c]
		if c.Parent and (not t or tick() - t > 90) then
			local part = chestPart(c)
			if part then
				local d = (part.Position - hrp.Position).Magnitude
				if not bestD or d < bestD then
					best, bestD = c, d
				end
			end
		end
	end
	return best
end

-- Trả về true nếu đang bận nhặt rương (không chạy farm lúc đó)
local function runChest(dt)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end

	if bypassChestEnabled and othersNearby(hrp, 150) then
		currentChest = nil
		statusLabel.Text = "Trạng thái: Rương - có người chơi gần, tạm dừng"
		return false
	end

	if tick() < nextChestAt then
		statusLabel.Text = "Trạng thái: Rương - nghỉ giữa các lần nhặt"
		stepFlight(hrp.Position, dt, true)
		return true
	end

	if not currentChest or not currentChest.Parent or chestVisited[currentChest] then
		currentChest = pickChest(hrp)
		chestStart = tick()
	end
	if not currentChest then
		statusLabel.Text = "Trạng thái: Không thấy rương nào"
		return false
	end

	local part = chestPart(currentChest)
	if not part or tick() - chestStart > 15 then
		-- Rương lỗi hoặc kẹt quá lâu: bỏ qua
		chestVisited[currentChest] = tick()
		currentChest = nil
		return true
	end

	statusLabel.Text = "Trạng thái: Đang nhặt rương"
	if (part.Position - hrp.Position).Magnitude > 8 then
		if bypassChestEnabled then
			stepFlight(part.Position, dt, false, 170)
		else
			hrp.CFrame = CFrame.new(part.Position)
		end
		return true
	end

	-- Tới nơi: chạm vào rương
	pcall(function()
		if typeof(firetouchinterest) == "function" then
			firetouchinterest(hrp, part, 0)
			firetouchinterest(hrp, part, 1)
		end
		hrp.CFrame = CFrame.new(part.Position)
	end)
	chestVisited[currentChest] = tick()
	currentChest = nil
	chestCollected = chestCollected + 1
	chestBatch = chestBatch + 1
	chestLabel.Text = "Đã nhặt: " .. chestCollected .. " rương"

	if bypassChestEnabled then
		nextChestAt = tick() + math.random(10, 25) / 10
		if chestBatch >= 15 then
			chestBatch = 0
			nextChestAt = tick() + math.random(8, 15)
		end
	else
		nextChestAt = tick() + 0.15
	end
	return true
end

-- ================= AUTO FACTORY =================
local FACTORY_SPOT = { name = "Core", level = 0 }

-- Trả về true nếu server đang có Core của nhà máy và đang đánh nó
local function runFactory(dt)
	if getSea() ~= 2 then
		return false
	end
	local en = workspace:FindFirstChild("Enemies")
	local core = en and en:FindFirstChild("Core")
	if not core or not mobValid(core, FACTORY_SPOT) then
		return false
	end
	runFarm(FACTORY_SPOT, dt)
	statusLabel.Text = "Trạng thái: Đang đánh nhà máy (Core)"
	return true
end

-- ================= AUTO FARM BOSS =================
local bossSpots = {}

local function bossAlive(def)
	local en = workspace:FindFirstChild("Enemies")
	if not en then
		return false
	end
	for _, m in ipairs(en:GetChildren()) do
		if nameMatches(m.Name, def.name) then
			local h = m:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then
				return true
			end
		end
	end
	return false
end

-- Bay tới boss đã chọn và đánh; chưa spawn thì bay tới điểm hồi sinh và chờ
local function runBoss(dt)
	local def = BOSS_BY_NAME[selectedBoss]
	if not def then
		return false
	end
	if getSea() ~= def.sea then
		statusLabel.Text = "Trạng thái: " .. def.name .. " ở Sea " .. def.sea .. " (bạn đang ở Sea " .. getSea() .. ")"
		return false
	end
	local spot = bossSpots[def.name]
	if not spot then
		spot = { name = def.name, level = 0 }
		bossSpots[def.name] = spot
	end
	runFarm(spot, dt)
	if not bossAlive(def) then
		statusLabel.Text = "Trạng thái: " .. def.name .. " chưa spawn - đang chờ ở điểm hồi sinh"
	else
		statusLabel.Text = "Trạng thái: Đang đánh boss " .. def.name
	end
	return true
end

-- Chống AFK
pcall(function()
	sharedEnv.BanhmiHubIdle = lp.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
end)

-- Vòng lặp chính
-- ================= AUTO RAID =================
function Raid.setStatus(txt)
	if Raid.status then
		Raid.status.Text = "Trạng thái: " .. txt
	end
end

function Raid.hrp()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

function Raid.hpRatio()
	local c = lp.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if h and h.MaxHealth > 0 then
		return h.Health / h.MaxHealth
	end
	return 1
end

function Raid.chipTool()
	local c = lp.Character
	local bp = lp:FindFirstChild("Backpack")
	return (c and c:FindFirstChild(Raid.CHIP_TOOL)) or (bp and bp:FindFirstChild(Raid.CHIP_TOOL))
end

-- Tâm các đảo của raid: workspace._WorldOrigin.Locations["Island 1".."Island 5"] (chỉ có khi đang trong raid)
function Raid.islands()
	local out, maxN = {}, 0
	local wo = workspace:FindFirstChild("_WorldOrigin")
	local locs = wo and wo:FindFirstChild("Locations")
	if not locs then
		return out, 0
	end
	for n = 1, Raid.ISLAND_COUNT do
		local inst = locs:FindFirstChild("Island " .. n)
		if inst then
			local ok, cf = pcall(function()
				return inst:GetPivot()
			end)
			if ok and cf then
				out[n] = cf.Position
				maxN = n
			end
		end
	end
	return out, maxN
end

-- Quái còn sống, xếp theo đảo gần nhất (chỉ tính quái trong bán kính ISLAND_RADIUS)
function Raid.mobsByIsland(islands)
	local by = {}
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then
		return by
	end
	for _, m in ipairs(enemies:GetChildren()) do
		local h = m:FindFirstChildOfClass("Humanoid")
		local r = m:FindFirstChild("HumanoidRootPart")
		if h and r and h.Health > 0 then
			local rp = r.Position
			local bestN, bestD = nil, nil
			for n, ip in pairs(islands) do
				local d = Vector3.new(rp.X - ip.X, 0, rp.Z - ip.Z).Magnitude
				if d <= Raid.ISLAND_RADIUS and (not bestD or d < bestD) then
					bestN = n
					bestD = d
				end
			end
			if bestN then
				by[bestN] = by[bestN] or {}
				table.insert(by[bestN], m)
			end
		end
	end
	return by
end

-- Đứng im tại pos (bay tới nếu còn xa)
function Raid.hoverAt(pos, dt)
	local hrp = Raid.hrp()
	if not hrp then
		return
	end
	local dist = (pos - hrp.Position).Magnitude
	local hovering = (hoverAnchor ~= nil and dist < 60) or dist < 8
	stepFlight(pos, dt, hovering)
end

-- Gom quái cùng đảo về một chỗ, đứng trên đầu và đánh
function Raid.fight(mobs, dt)
	ensureBuso()
	local tool = equipWeapon()
	local hrp = Raid.hrp()
	if not hrp then
		return
	end

	local main = nil
	for _, m in ipairs(mobs) do
		if m == Raid.locked then
			main = m
		end
	end
	if not main then
		local bestD = math.huge
		for _, m in ipairs(mobs) do
			local r = m:FindFirstChild("HumanoidRootPart")
			if r then
				local d = (r.Position - hrp.Position).Magnitude
				if d < bestD then
					bestD = d
					main = m
				end
			end
		end
		Raid.locked = main
		hoverAnchor = nil
		lockedHoverCF = nil
	end
	local mainRoot = main and main:FindFirstChild("HumanoidRootPart")
	if not mainRoot then
		Raid.locked = nil
		return
	end

	local list = { main }
	local others = {}
	for _, m in ipairs(mobs) do
		local r = m ~= main and m:FindFirstChild("HumanoidRootPart")
		if r then
			local d = (r.Position - mainRoot.Position).Magnitude
			if d <= BRING_RANGE then
				table.insert(others, { m = m, r = r, d = d })
			end
		end
	end
	table.sort(others, function(a, b)
		return a.d < b.d
	end)
	for i = 1, math.min(Raid.MAX_BRING - 1, #others) do
		local o = others[i]
		pcall(function()
			o.r.CFrame = mainRoot.CFrame
			o.r.CanCollide = false
			o.r.AssemblyLinearVelocity = Vector3.zero
		end)
		table.insert(list, o.m)
	end

	local hoverPos = mainRoot.Position + Vector3.new(0, FARM_HEIGHT, 0)
	local toHover = (hoverPos - hrp.Position).Magnitude
	local hovering = (hoverAnchor ~= nil and toHover < 60) or toHover < 8
	stepFlight(hoverPos, dt, hovering)
	if hovering then
		attackTargets(tool, list)
	end
end

-- Chip kế tiếp trong danh sách đã chọn (xoay vòng)
function Raid.nextChip()
	local n = #Raid.CHIPS
	for _ = 1, n do
		Raid.chipIdx = Raid.chipIdx % n + 1
		local nm = Raid.CHIPS[Raid.chipIdx]
		if Raid.chips[nm] then
			return nm
		end
	end
	return nil
end

function Raid.npcPos()
	local npcs = workspace:FindFirstChild("NPCs")
	if npcs then
		for _, n in ipairs(npcs:GetChildren()) do
			local ln = string.lower(n.Name)
			for _, key in ipairs(Raid.NPC_KEYS) do
				if string.find(ln, key, 1, true) then
					local ok, cf = pcall(function()
						return n:GetPivot()
					end)
					if ok and cf then
						return cf.Position
					end
				end
			end
		end
	end
	return Raid.NPC_POS[getSea()]
end

function Raid.findButton()
	local map = workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	for _, nm in ipairs(Raid.BUTTON_NAMES) do
		local summon = map:FindFirstChild(nm, true)
		local btn = summon and summon:FindFirstChild("Button")
		local main = btn and btn:FindFirstChild("Main")
		local cd = main and main:FindFirstChildWhichIsA("ClickDetector", true)
		if main and cd then
			return main, cd
		end
	end
	return nil
end

function Raid.getButton()
	if Raid.btnMain and Raid.btnMain.Parent then
		return Raid.btnMain, Raid.btnCd
	end
	if tick() - (Raid.btnTick or 0) < 3 then
		return nil
	end
	Raid.btnTick = tick()
	Raid.btnMain, Raid.btnCd = Raid.findButton()
	return Raid.btnMain, Raid.btnCd
end

function Raid.buyChip(chip)
	local rem = ReplicatedStorage:FindFirstChild("Remotes")
	local cf = rem and rem:FindFirstChild("CommF_")
	if not cf then
		Raid.setStatus("Không thấy remote CommF_")
		return
	end
	Raid.busy = true
	task.spawn(function()
		local ok, res = pcall(function()
			return cf:InvokeServer("RaidsNpc", "Select", chip)
		end)
		Raid.busy = false
		print("[BanhmiHub] Mua chip " .. chip .. ": " .. tostring(ok) .. " / " .. tostring(res))
		Raid.setStatus("Đã gọi mua chip " .. chip .. " (kết quả: " .. tostring(res) .. ")")
	end)
end

-- Chưa vào raid: mua chip (nếu chưa có) -> đặt chip vào máy (bấm Start)
function Raid.prepare(hrp, dt)
	if Raid.busy then
		return
	end
	if tick() < Raid.waitUntil then
		resetState()
		Raid.setStatus("Đã bấm Start - chờ vào raid...")
		return
	end

	local chip = Raid.chipTool()
	if not chip then
		if not Raid.buy then
			resetState()
			Raid.setStatus("Chưa có chip (Auto Buy Chip đang tắt)")
			return
		end
		if next(Raid.chips) == nil then
			resetState()
			Raid.setStatus("Chưa chọn chip nào trong Select Chip")
			return
		end
		local npc = Raid.npcPos()
		if npc then
			if (npc - hrp.Position).Magnitude > 35 then
				Raid.setStatus("Đang bay tới NPC bán chip")
				stepFlight(npc + Vector3.new(0, 5, 0), dt, false)
				return
			end
		elseif not Raid.npcWarned then
			Raid.npcWarned = true
			print("[BanhmiHub] Không tìm thấy NPC chip, thử gọi mua trực tiếp (điền Raid.NPC_POS nếu cần bay tới NPC)")
		end
		resetState()
		if tick() - Raid.lastAction < 2 then
			return
		end
		Raid.lastAction = tick()
		local name = Raid.nextChip()
		if name then
			Raid.setStatus("Đang mua chip " .. name)
			Raid.buyChip(name)
		end
		return
	end

	if Raid.tries >= Raid.MAX_TRIES then
		Raid.phase = "failed"
		resetState()
		Raid.setStatus("Bấm Start " .. Raid.tries .. " lần mà không vào được raid - đã dừng")
		return
	end
	local main, cd = Raid.getButton()
	if not main then
		resetState()
		Raid.setStatus("Không thấy nút Start Raid trong workspace.Map (đang ở đúng Sea chưa?)")
		return
	end
	if (main.Position - hrp.Position).Magnitude > Raid.CLICK_RANGE then
		Raid.setStatus("Đang bay tới máy Raid")
		stepFlight(main.Position + Vector3.new(0, 4, 0), dt, false)
		return
	end
	resetState()
	if typeof(fireclickdetector) ~= "function" then
		Raid.phase = "failed"
		Raid.setStatus("Executor không hỗ trợ fireclickdetector")
		return
	end
	Raid.tries = Raid.tries + 1
	Raid.waitUntil = tick() + Raid.START_WAIT
	local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
	if hum and chip.Parent ~= lp.Character then
		pcall(function()
			hum:EquipTool(chip)
		end)
	end
	pcall(function()
		fireclickdetector(cd)
	end)
	Raid.setStatus("Đã bấm Start Raid (lần " .. Raid.tries .. ")")
end

-- Đang trong raid: đánh lần lượt đảo 1 -> 5, máu thấp thì lùi ra nghỉ
function Raid.inRaid(islands, hrp, dt)
	Raid.wasIn = true
	Raid.phase = "fight"
	local by = Raid.mobsByIsland(islands)
	local curN = nil
	for n = 1, Raid.ISLAND_COUNT do
		if by[n] and #by[n] > 0 then
			curN = n
			break
		end
	end
	local hp = Raid.hpRatio()

	if Raid.resting then
		if hp >= Raid.HP_RESUME or tick() - Raid.restSince > Raid.REST_MAX then
			Raid.resting = false
			Raid.locked = nil
			hoverAnchor = nil
			lockedHoverCF = nil
		end
	elseif curN and hp < Raid.HP_LOW then
		Raid.resting = true
		Raid.restSince = tick()
		local prev = islands[curN - 1]
		if prev then
			Raid.restPos = prev + Vector3.new(0, Raid.REST_Y, 0)
		else
			Raid.restPos = (islands[curN] or hrp.Position) + Vector3.new(0, Raid.SAFE_HEIGHT, 0)
		end
		hoverAnchor = nil
		lockedHoverCF = nil
	end

	if Raid.resting then
		Raid.setStatus(string.format("Máu thấp (%d%%) - đang nghỉ, chờ hồi tới %d%%", math.floor(hp * 100), math.floor(Raid.HP_RESUME * 100)))
		Raid.hoverAt(Raid.restPos, dt)
		return
	end

	if curN then
		Raid.progress = math.max(Raid.progress, curN)
		Raid.sawMobs = true
		Raid.lastMobTick = tick()
		Raid.setStatus("Đảo " .. curN .. "/" .. Raid.ISLAND_COUNT .. ": đang đánh " .. #by[curN] .. " quái")
		Raid.fight(by[curN], dt)
		return
	end

	-- Không còn quái trên đảo nào
	Raid.locked = nil
	if Raid.progress >= Raid.ISLAND_COUNT and tick() - Raid.lastMobTick > Raid.DONE_WAIT then
		Raid.phase = "done"
		resetState()
		Raid.setStatus("Hoàn thành raid - đứng im")
		return
	end

	local waitN = 1
	if Raid.sawMobs then
		waitN = math.min(Raid.progress + 1, Raid.ISLAND_COUNT)
	end
	local center = islands[waitN] or islands[Raid.progress]
	if not center then
		for _, p in pairs(islands) do
			center = p
		end
	end
	if not center then
		return
	end
	Raid.setStatus("Đang chờ quái xuất hiện ở đảo " .. waitN)
	Raid.hoverAt(center + Vector3.new(0, Raid.HOVER_Y, 0), dt)
end

function Raid.run(dt)
	if Raid.phase == "done" or Raid.phase == "failed" then
		return
	end
	if getSea() == 1 then
		resetState()
		Raid.setStatus("Raid chỉ có ở Sea 2 và Sea 3")
		return
	end
	local hrp = Raid.hrp()
	if not hrp then
		return
	end
	local islands, maxN = Raid.islands()
	if maxN > 0 then
		Raid.inRaid(islands, hrp, dt)
		return
	end
	if Raid.wasIn then
		-- Đảo raid biến mất: raid đã kết thúc
		Raid.phase = "done"
		resetState()
		Raid.setStatus("Hoàn thành raid - đứng im")
		return
	end
	Raid.prepare(hrp, dt)
end

heartbeatConn = RunService.Heartbeat:Connect(function(dt)
	pcall(function()
		if not autoFarmEnabled and not autoQuestEnabled and not autoNearestEnabled and not autoBonesEnabled and not autoChestEnabled and not autoFactoryEnabled and not autoBossEnabled and not Raid.on then
			resetState()
			statusLabel.Text = "Trạng thái: Đang tắt"
			return
		end

		if Raid.on then
			Raid.run(dt)
			return
		end

		if autoChestEnabled and runChest(dt) then
			return
		end

		if autoFactoryEnabled and runFactory(dt) then
			return
		end

		if autoBossEnabled and runBoss(dt) then
			return
		end

		-- Auto Bones: farm quái Haunted Castle, có/không nhận quest tuỳ công tắc Auto Quest Bone
		if autoBonesEnabled then
			if getSea() ~= 3 then
				resetState()
				statusLabel.Text = "Trạng thái: Auto Bones chỉ chạy ở Sea 3"
				return
			end
			local bspot = getBoneSpot()
			if autoBoneQuestEnabled and bspot and bspot.questNpc and not hasQuest() then
				if runQuestTravel(bspot, dt) then
					return
				end
				startQuest(bspot, true)
			end
			if bspot then
				runFarm(bspot, dt)
			end
			return
		end

		local spot = getSpot(getLevel())
		if autoQuestEnabled and spot and not hasQuest() then
			if runQuestTravel(spot, dt) then
				return
			end
			startQuest(spot) -- không tìm được vị trí NPC: thử gọi thẳng
		end

		if autoFarmEnabled and spot then
			runFarm(spot, dt)
			return
		end

		if autoNearestEnabled then
			runNearest()
			return
		end

		resetState()
		if autoFarmEnabled and autoBonesEnabled then
			statusLabel.Text = "Trạng thái: Auto Bones cần Sea 3 và level 1975+"
		elseif autoFarmEnabled then
			statusLabel.Text = "Trạng thái: Không có quái phù hợp cho level này"
		elseif autoQuestEnabled then
			statusLabel.Text = "Trạng thái: Auto Quest đang bật"
		elseif autoFactoryEnabled then
			statusLabel.Text = "Trạng thái: Auto Factory - chưa có nhà máy trong server"
		elseif autoBossEnabled then
			statusLabel.Text = "Trạng thái: Auto Farm Boss - boss ở Sea khác"
		end
	end)
end)
sharedEnv.BanhmiHubConn = heartbeatConn

-- Khoá vị trí + hướng ngay trước mỗi bước vật lý để nhân vật đứng im, không xoay
steppedConn = RunService.Stepped:Connect(function()
	pcall(function()
		local cf = lockedHoverCF
		if not cf or not (autoFarmEnabled or autoBonesEnabled or autoFactoryEnabled or autoBossEnabled or Raid.on) then
			return
		end
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp then
			hrp.CFrame = cf
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
	end)
end)
sharedEnv.BanhmiHubStepped = steppedConn

-- ================= INFO + AUTO STATS / KEN =================
local startTime = tick()

local function normName(n)
	return (string.lower(n):gsub("[%s_]", ""))
end

-- true = đang spawn, false = không có, nil = không đọc được dữ liệu map
local function islandStatus(def)
	if def.check then
		return def.check()
	end
	local containers = {}
	local origin = workspace:FindFirstChild("_WorldOrigin")
	local locs = origin and origin:FindFirstChild("Locations")
	if locs then
		table.insert(containers, locs)
	end
	local map = workspace:FindFirstChild("Map")
	if map then
		table.insert(containers, map)
	end
	if #containers == 0 then
		return nil
	end
	for _, c in ipairs(containers) do
		for _, ch in ipairs(c:GetChildren()) do
			if normName(ch.Name) == def.key then
				return true
			end
		end
	end
	return false
end

local function fmtNum(n)
	local str = tostring(math.floor(tonumber(n) or 0))
	local k
	repeat
		str, k = string.gsub(str, "^(-?%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return str
end

task.spawn(function()
	while gui.Parent do
		pcall(function()
			local d = lp:FindFirstChild("Data")
			local function dv(name)
				local v = d and d:FindFirstChild(name)
				return v and v.Value or 0
			end
			local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
			local up = math.floor(tick() - startTime)

			infoVals["Sea"].Text = "Sea " .. getSea()
			infoVals["Level"].Text = fmtNum(getLevel())
			infoVals["Beli"].Text = fmtNum(dv("Beli"))
			infoVals["Fragments"].Text = fmtNum(dv("Fragments"))
			infoVals["Bones"].Text = fmtNum(dv("Bones"))
			local boneVal = d and d:FindFirstChild("Bones")
			boneCountVal.Text = boneVal and fmtNum(boneVal.Value) or "-"
			infoVals["HP"].Text = hum and (fmtNum(hum.Health) .. " / " .. fmtNum(hum.MaxHealth)) or "-"
			infoVals["Mục tiêu"].Text = (lockedMob and lockedMob.Parent and lockedMob.Name) or "-"
			infoVals["Thời gian chạy"].Text = string.format("%02d:%02d:%02d", math.floor(up / 3600), math.floor(up / 60) % 60, up % 60)

			local bdef = BOSS_BY_NAME[selectedBoss]
			if bdef then
				bossInfo.Text = string.format("%s - Sea %d, Lv %d\nSpawn trong server: %s", bdef.name, bdef.sea, bdef.lv, bossAlive(bdef) and "Yes" or "No")
			end

			for _, def in ipairs(ISLANDS) do
				local st = islandStatus(def)
				local lab = islandVals[def.label]
				if st == nil then
					lab.Text = "Unknown"
					lab.TextColor3 = C.sub
				elseif st then
					lab.Text = "Status: Yes"
					lab.TextColor3 = C.on
				else
					lab.Text = "Status: No"
					lab.TextColor3 = C.sub
				end
			end
		end)
		task.wait(0.5)
	end
end)

task.spawn(function()
	while gui.Parent do
		pcall(function()
			local rem = ReplicatedStorage:FindFirstChild("Remotes")

			if autoStatsEnabled then
				local d = lp:FindFirstChild("Data")
				local pts = d and d:FindFirstChild("Points")
				local n = pts and tonumber(pts.Value) or 0
				local cf = rem and rem:FindFirstChild("CommF_")
				if n > 0 and cf then
					cf:InvokeServer("AddPoint", selectedStat, n)
				end
			end

			if autoKenEnabled then
				local char = lp.Character
				if char and char ~= lastKenChar then
					local ce = rem and rem:FindFirstChild("CommE")
					if ce then
						ce:FireServer("Ken", true)
						lastKenChar = char
					end
				end
			end
		end)
		task.wait(1)
	end
end)

-- ================= AUTO TRADE BONE =================
task.spawn(function()
	while gui.Parent do
		pcall(function()
			if not autoTradeEnabled then
				return
			end
			local d = lp:FindFirstChild("Data")
			local b = d and d:FindFirstChild("Bones")
			local n = b and tonumber(b.Value)
			-- Có số Bone thì chỉ đổi khi đủ 50; không đọc được thì cứ thử, server sẽ tự từ chối nếu thiếu
			if n == nil or n >= 50 then
				local rem = ReplicatedStorage:FindFirstChild("Remotes")
				local cf = rem and rem:FindFirstChild("CommF_")
				if cf then
					cf:InvokeServer("Bones", "Buy", 1, 1)
				end
			end
		end)
		task.wait(3)
	end
end)
