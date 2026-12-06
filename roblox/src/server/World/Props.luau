--!strict
-- Küçük süs eşyaları: ağaç, çalı, bank, saksı, şemsiye ve lambalar. Konumlar dünya koordinatında; `base` her
-- zaman eşyanın durduğu zemin noktasıdır.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(ReplicatedStorage.Shared.Models.Palette)
local Parts = require(script.Parent.Parts)

local Props = {}

--- Yuvarlak taçlı ağaç (gövde + bir ya da iki top).
function Props.tree(parent: Instance, base: Vector3, scale: number, rng: Random)
	local trunkHeight = 4.5 * scale
	Parts.column(parent, base, trunkHeight, 0.9 * scale, Palette.trunk, "solid")
	local crown = Parts.pick(rng, Palette.leaves)
	local size = (5.5 + rng:NextNumber() * 1.5) * scale
	Parts.ball(parent, base + Vector3.new(0, trunkHeight + size * 0.3, 0), size, crown, "soft")
	if rng:NextNumber() < 0.6 then
		local offset = Vector3.new(rng:NextNumber(-1, 1), trunkHeight + size * 0.75, rng:NextNumber(-1, 1))
		Parts.ball(parent, base + offset, size * 0.7, crown, "soft")
	end
end

--- Yere gömülü yuvarlak çalı.
function Props.bush(parent: Instance, base: Vector3, size: number, rng: Random)
	local color = Parts.pick(rng, Palette.leaves)
	Parts.ball(parent, base + Vector3.new(0, size * 0.25, 0), size, color, "soft")
end

--- Bank: `cframe` zemindeki orta nokta, LookVector oturanın baktığı yön.
function Props.bench(parent: Instance, cframe: CFrame)
	Parts.block(parent, Vector3.new(4, 0.3, 1.3), cframe * CFrame.new(0, 1.2, 0), Palette.wood, "solid")
	Parts.block(parent, Vector3.new(4, 1.1, 0.25), cframe * CFrame.new(0, 1.95, 0.55), Palette.wood, "soft")
	Parts.block(parent, Vector3.new(3.4, 1.05, 0.9), cframe * CFrame.new(0, 0.53, 0), Palette.metal, "soft")
end

--- Toprak saksıda çiçekli çalı.
function Props.planter(parent: Instance, base: Vector3, rng: Random)
	local box = CFrame.new(base + Vector3.new(0, 0.5, 0))
	Parts.block(parent, Vector3.new(3.2, 1.0, 3.2), box, Palette.terracotta, "solid")
	Parts.ball(parent, base + Vector3.new(0, 1.6, 0), 2.6, Parts.pick(rng, Palette.leaves), "soft")
	Parts.ball(parent, base + Vector3.new(0.3, 2.6, -0.2), 1.3, Parts.pick(rng, Palette.flowers), "decor")
end

--- Şemsiye (basamaklı külah); renk verilirse yanına havlu.
function Props.umbrella(parent: Instance, base: Vector3, color: Color3, towel: Color3?)
	Parts.column(parent, base, 6.4, 0.25, Palette.trim, "soft")
	Parts.column(parent, base + Vector3.new(0, 5.6, 0), 0.4, 7, color, "soft")
	Parts.column(parent, base + Vector3.new(0, 6.0, 0), 0.4, 4.6, color, "soft")
	Parts.column(parent, base + Vector3.new(0, 6.4, 0), 0.4, 2.2, Palette.trim, "soft")
	if towel then
		local towelCFrame = CFrame.new(base + Vector3.new(3.2, 0.05, 0.5))
		Parts.block(parent, Vector3.new(2.2, 0.1, 4.4), towelCFrame, towel, "decor")
	end
end

--- Yol lambası: direk kaldırımda, kol `toward` (yatay birim vektör) yönünde yola uzanır.
function Props.streetLamp(parent: Instance, base: Vector3, toward: Vector3)
	local height = 11
	local pole = Parts.column(parent, base, height, 0.5, Palette.ink, "solid")
	pole.Name = "LampPole"
	local armMid = base + Vector3.new(0, height - 0.3, 0) + toward * 1.2
	Parts.block(parent, Vector3.new(0.3, 0.3, 2.6), CFrame.lookAt(armMid, armMid + toward), Palette.ink, "decor")
	local headPosition = base + Vector3.new(0, height - 0.8, 0) + toward * 2.4
	local head = Parts.ball(parent, headPosition, 1.3, Palette.lampGlow, "decor")
	head.Name = "LampHead"
	Parts.light(head, 28, 1.6)
end

--- Meydan / park lambası: kısa direk, tepesinde küre.
function Props.postLamp(parent: Instance, base: Vector3)
	local pole = Parts.column(parent, base, 7, 0.45, Palette.ink, "solid")
	pole.Name = "LampPole"
	Parts.column(parent, base + Vector3.new(0, 7, 0), 0.3, 1.1, Palette.ink, "decor")
	local head = Parts.ball(parent, base + Vector3.new(0, 7.9, 0), 1.6, Palette.lampGlow, "decor")
	head.Name = "LampHead"
	Parts.light(head, 22, 1.4)
end

return Props
