--!strict
-- Zemin yedeği: yalnız bu istemcide, haritanın her katmanının altında (deniz levhalarının da altında) krem renkli
-- büyük levhalar. Sunucunun zemini (kara, park, deniz) görünürken bunlar hiç görünmez; zemin herhangi bir nedenle
-- gelmezse ya da çizilmezse ekranda gökyüzü yerine düz bir harita zemini kalır. Şehir klasörü gelince istemci
-- kaydına alınan zemin parçalarının sayısı yazılır (sorun ararken F9 ▸ Client).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared:WaitForChild("City"))
local Style = require(Shared:WaitForChild("Style"))

local Backdrop = {}

local FOLDER_NAME = "ClientBackdrop"
local TILE = 2048 -- Roblox'ta bir parçanın en büyük kenarı
local REACH = 3 * TILE -- harita sınırının dışına taşma (en uzak kamerada da kenar boş görünmesin)
local TOP = City.GROUND_Y - 1.5 -- denizin (GROUND_Y − 0.9) de altında
local THICKNESS = 0.3
local WAIT_CITY = 120 -- sn: şehir klasörünü bu kadar bekler

local folder: Folder? = nil

-- [low, high] aralığını en çok TILE boyunda eş parçalara böler
local function edges(low: number, high: number): { number }
	local pieces = math.max(1, math.ceil((high - low) / TILE))
	local list: { number } = table.create(pieces + 1)
	for k = 0, pieces do
		table.insert(list, low + (high - low) * k / pieces)
	end
	return list
end

local function build(): Folder
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	local xs = edges(City.MIN_X - REACH, City.MAX_X + REACH)
	local zs = edges(City.MIN_Z - REACH, City.MAX_Z + REACH)
	local y = TOP - THICKNESS / 2
	for i = 1, #xs - 1 do
		for j = 1, #zs - 1 do
			local part = Instance.new("Part")
			part.Name = "Zemin"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.TopSurface = Enum.SurfaceType.Smooth
			part.BottomSurface = Enum.SurfaceType.Smooth
			part.Color = Style.map.land
			part.Size = Vector3.new(xs[i + 1] - xs[i], THICKNESS, zs[j + 1] - zs[j])
			part.CFrame = CFrame.new((xs[i] + xs[i + 1]) / 2, y, (zs[j] + zs[j + 1]) / 2)
			part.Parent = created
		end
	end
	created.Parent = workspace
	return created
end

-- Şehir klasörü gelince zemin katmanlarının parça sayısını istemci kaydına yazar
local function report()
	local city = workspace:WaitForChild("City", WAIT_CITY)
	if not city then
		warn("[Harita] şehir klasörü gelmedi")
		return
	end
	local function count(name: string): number
		local layer = city:WaitForChild(name, 10)
		local total = 0
		if layer then
			for _, descendant in layer:GetDescendants() do
				if descendant:IsA("BasePart") then
					total += 1
				end
			end
		end
		return total
	end
	print(`[Harita] alınan zemin: {count("Sea")} deniz, {count("Ground")} kara/yeşil parça`)
end

function Backdrop.init()
	folder = build()
end

function Backdrop.start()
	report()
end

function Backdrop.destroy()
	local current = folder
	if current then
		current:Destroy()
		folder = nil
	end
end

return Backdrop
