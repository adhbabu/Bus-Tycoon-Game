--!strict
-- Sıcak, yumuşak renk paleti (dünya kurucusu ve otobüs modelleri ortak kullanır). Steam sürümündeki
-- "cozy pixel-art" renkleriyle aynı aile: krem toprak, pastel duvar, kiremit çatı, altın, mürekkep kahvesi.

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local Palette = {
	-- zemin ve doğa
	grass = hex("#9CC873"),
	grassLight = hex("#AED67F"),
	grassDark = hex("#84B65F"),
	hill = hex("#8DBF68"),
	sand = hex("#EFE0A6"),
	sandWet = hex("#DCC98C"),
	sea = hex("#5EA6C4"),
	seaLight = hex("#6CB6D0"),
	seabed = hex("#3F7F9C"),
	seabedShallow = hex("#8CC6C4"),
	rock = hex("#9C8E7E"),
	trunk = hex("#8B5E3C"),
	leaves = {
		hex("#7DB85A"),
		hex("#6FAE4F"),
		hex("#8CC66A"),
		hex("#5E9E48"),
		hex("#E0A14A"), -- sonbahar dokunuşu
	} :: { Color3 },
	flowers = { hex("#F28C8C"), hex("#F7C948"), hex("#F2A65A"), hex("#C9A0DC"), hex("#FFFFFF") } :: { Color3 },

	-- yol ve kaldırım
	asphalt = hex("#5B5660"),
	yard = hex("#6B6670"),
	sidewalk = hex("#E3D6BC"),
	curb = hex("#CDBFA4"),
	paving = hex("#EADBB9"),
	pavingDark = hex("#D8C49C"),
	path = hex("#E6CF9E"),
	marking = hex("#F6F1E4"),
	markingYellow = hex("#F4C548"),

	-- yapı
	wall = hex("#F7EBD0"),
	walls = {
		hex("#F7EBD0"), -- krem
		hex("#F6C9A8"), -- şeftali
		hex("#BFE3C8"), -- nane
		hex("#BFDCEB"), -- gök
		hex("#F8E3A1"), -- tereyağı
		hex("#F2C1C6"), -- gül
		hex("#D9CDEB"), -- lavanta
		hex("#EBD8B7"), -- kum
	} :: { Color3 },
	roofs = {
		hex("#D46A4C"), -- kiremit
		hex("#C9573F"),
		hex("#E08A50"),
		hex("#3F8F8C"), -- deniz yeşili
		hex("#4E9F9A"),
	} :: { Color3 },
	awnings = { hex("#D46A4C"), hex("#3F8F8C"), hex("#F4B63E"), hex("#E07A7A") } :: { Color3 },
	terracotta = hex("#D46A4C"),
	terracottaDark = hex("#C9573F"),
	orange = hex("#E08A50"),
	teal = hex("#3F8F8C"),
	trim = hex("#FFF7E6"),
	stone = hex("#D9CBB0"),
	wood = hex("#B98552"),
	woodDark = hex("#8A5A3C"),
	glass = hex("#8DB6C7"), -- gündüz pencere camı (gece istemci yakar)
	glassBright = hex("#BFE3EE"),
	metal = hex("#4A4448"),

	-- vurgu
	gold = hex("#F4B63E"),
	ink = hex("#3A2A1E"),
	cream = hex("#FFF3D6"),
	lampGlow = hex("#FFE2A8"),
	lightWarm = Color3.fromRGB(255, 204, 140),
	vacant = hex("#BDB3A2"), -- boş garaj vurgusu

	-- otobüs ayrıntıları
	busGlass = hex("#2E3A44"),
	busDoor = hex("#24303A"),
	tire = hex("#2A2624"),
	hub = hex("#C9C4BC"),
	bumper = hex("#3A3A40"),
	headlight = hex("#FFF4D6"),
	taillight = hex("#E0453A"),
	display = hex("#FFB347"),
	battery = hex("#E6EEEC"),
}

return table.freeze(Palette)
