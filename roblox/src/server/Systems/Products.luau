--!strict
-- Geliştirici ürünleri (Robux): MarketplaceService.ProcessReceipt'in tek sahibi. Bir sunucuda yalnız bir geri çağırma
-- olabilir: yeni ürünler Products.register ile eklenir (2x gelir biletleri burada kayıtlı).
-- Akış (bir alım asla iki kez verilmez, verilmeden onaylanmaz):
--   1. Oyuncu bu sunucuda değilse ya da kaydı yüklenmediyse NotProcessedYet (Roblox sonra yeniden sorar).
--   2. Alım numarası kayıttaki işlenmiş listede (Profile.receipts, Util/Receipts) yoksa ürün verilir ve numara listeye
--      yazılır (ikisi aynı anda, beklemeden). Varsa yeniden verilmez.
--   3. Kayıt hemen yazılır (PlayerData.saveNow); yazıldıysa PurchaseGranted, yazılamadıysa NotProcessedYet: yeniden
--      sorulduğunda numara listede olduğu için yalnız kayıt yeniden denenir. Sunucu kayıttan önce çökerse bellekteki
--      ürün de numara da gider; Roblox yeniden sorduğunda ürün başka sunucuda bir kez verilir.
-- Aynı alım iki kez aynı anda gelirse ikincisi NotProcessedYet alır.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BoostRules = require(ReplicatedStorage.Shared.Util.Boost)
local Receipts = require(ReplicatedStorage.Shared.Util.Receipts)
local Boost = require(script.Parent.Boost)
local PlayerData = require(script.Parent.PlayerData)

local RULES: BoostRules.Rules = Config :: any
local RECEIPTS: Receipts.Rules = Config :: any

--- Ürünü verir: (oyuncu, ürün numarası) → verildi mi. false: alım onaylanmaz (Roblox yeniden sorar).
export type Grant = (player: Player, productId: number) -> boolean

local Products = {}

local handlers: { Grant } = {}
local inflight: { [string]: boolean } = {}

--- Ürün verici ekler: verici kendi ürünü değilse false döndürmeli (sıradaki denenir).
function Products.register(grant: Grant)
	table.insert(handlers, grant)
end

-- 2x gelir biletleri: Config.DEV_PRODUCTS'taki numarası 0 olmayan bilet
local function grantBoost(player: Player, productId: number): boolean
	local option = BoostRules.option(RULES, productId)
	if not option then
		return false
	end
	return Boost.add(player, option.minutes, true) > 0
end

local function grant(player: Player, productId: number): boolean
	for _, handler in handlers do
		if handler(player, productId) then
			return true
		end
	end
	return false
end

--- ProcessReceipt geri çağırması (denemeler de doğrudan çağırır).
function Products.process(receipt: any): Enum.ProductPurchaseDecision
	local notYet = Enum.ProductPurchaseDecision.NotProcessedYet
	if typeof(receipt) ~= "table" then
		return notYet
	end
	local purchaseId, userId, productId = receipt.PurchaseId, receipt.PlayerId, receipt.ProductId
	if typeof(purchaseId) ~= "string" or typeof(userId) ~= "number" or typeof(productId) ~= "number" then
		return notYet
	end
	if purchaseId == "" then
		return notYet
	end
	purchaseId = Receipts.key(purchaseId)
	local player = Players:GetPlayerByUserId(userId)
	local profile = if player then PlayerData.get(player) else nil
	if not player or not profile or inflight[purchaseId] then
		return notYet
	end
	local buyer: Player = player
	local receipts = profile.receipts
	inflight[purchaseId] = true
	local decision = notYet
	local ok, err = pcall(function(): ()
		local owned = Receipts.has(receipts, purchaseId)
		if not owned then
			owned = grant(buyer, productId)
			if owned then
				Receipts.add(RECEIPTS, receipts, purchaseId)
			else
				warn(`[Products] {userId}: bilinmeyen ya da verilemeyen ürün {productId}`)
			end
		end
		if owned and PlayerData.saveNow(buyer) then
			decision = Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end)
	inflight[purchaseId] = nil
	if not ok then
		warn(`[Products] {purchaseId}: {err}`)
	end
	return decision
end

function Products.init()
	Products.register(grantBoost)
	MarketplaceService.ProcessReceipt = Products.process
end

return Products
