--!strict
-- Uzak olayların (RemoteEvent) tek listesi. Sunucu açılışta hepsini ReplicatedStorage/Remotes içinde kurar
-- (Net.setup); istemci asla kurmaz. Yeni olay = bu listeye bir satır.
--
-- İstemci → sunucu (sunucu her argümanı doğrular, hız sınırı uygular):
--   BuyBus(modelId: string)
--   SellBus(busId: string)
--   CreateLine(stopA: string, stopB: string)
--   DeleteLine(lineId: string)
--   AssignBus(busId: string, lineId: string)       -- lineId "" → garaja çek
--   UpgradeGarage()
--   RequestSync()                                    -- açılışta tam durum + bütün araçların ayakları
--   Cheat(command: string, value: number?)          -- yalnız Studio / izinli UserId (QA)
--
-- Sunucu → istemci:
--   State(PlayerState)                               -- yalnız o oyuncuya, her değişimde tam durum
--   BusLeg(BusLeg)                                   -- herkese: bir aracın yeni ayağı
--   BusRemoved(key: string)                          -- herkese: araç dünyadan kalktı
--   Earned(Earned)                                   -- herkese: sefer geliri (+TL yazısı)
--   Notify(text: string, kind: NotifyKind)           -- yalnız o oyuncuya: bildirim

export type Name =
	"BuyBus"
	| "SellBus"
	| "CreateLine"
	| "DeleteLine"
	| "AssignBus"
	| "UpgradeGarage"
	| "RequestSync"
	| "Cheat"
	| "State"
	| "BusLeg"
	| "BusRemoved"
	| "Earned"
	| "Notify"

local NAMES: { Name } = {
	"BuyBus",
	"SellBus",
	"CreateLine",
	"DeleteLine",
	"AssignBus",
	"UpgradeGarage",
	"RequestSync",
	"Cheat",
	"State",
	"BusLeg",
	"BusRemoved",
	"Earned",
	"Notify",
}

return table.freeze(NAMES)
