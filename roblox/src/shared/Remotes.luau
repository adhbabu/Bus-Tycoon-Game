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
--   PreviewLine(stopA: string, stopB: string)        -- hat açmadan önce güzergâh, uzunluk ve ruhsat (LinePreview döner)
--   RequestSync()                                    -- açılışta tam durum + bütün araçların ayakları + kendi hat güzergâhları
--   SkipTutorial()                                   -- ilk dakika rehberini atla (argümansız; süren rehber kapanır)
--   ClaimDaily()                                     -- bugünün günlük ödülünü al (argümansız; günde bir kez)
--   ClaimGoal(goalId: string)                        -- tamamlanmış hedefin ödülünü al (her hedef bir kez)
--   SetSetting(key: string, value: boolean)          -- oyuncu ayarı (Util/Settings: "music" | "sfx"), kayda yazılır
--   ChooseCity(cityId: string)                       -- şehir seçimi: başlangıç şehri, rebirth sonrası sıradaki durak,
--                                                       yolculuk olmadıysa yeniden dene (aynı hedef) ya da burada kal
--   Rebirth()                                        -- eşik aşıldıysa rebirth (argümansız; sunucu denetler)
--   Cheat(command: string, value: number?)          -- yalnız Studio / oyunun sahibi (Util/Admin; yönetici paneli)
--
-- Sunucu → istemci:
--   State(PlayerState)                               -- yalnız o oyuncuya, her değişimde tam durum
--   BusLeg(BusLeg)                                   -- herkese: bir aracın yeni ayağı
--   BusRemoved(key: string)                          -- herkese: araç dünyadan kalktı
--   Earned(Earned)                                   -- herkese: sefer geliri (+TL yazısı)
--   Notify(text: string, kind: NotifyKind)           -- yalnız o oyuncuya: bildirim
--   LinePreview(LinePreview)                         -- yalnız o oyuncuya: PreviewLine'ın yanıtı
--   LineRoute(lineId: string, points: {number}?)     -- yalnız o oyuncuya: kendi hattının güzergâhı (düz XZ dizisi);
--                                                       hat açılınca ve RequestSync'te gelir, hat kapanınca nil
--   LineMap(buffer)                                  -- yalnız o oyuncuya: BAŞKA oyuncuların hatları (sahip, hat kimliği,
--                                                       renk sırası, güzergâh düğümleri; Util/LineMapCodec). İlk
--                                                       RequestSync'te tam liste, sonra yalnız değişenler; çıkan
--                                                       oyuncunun hatları boş tam listeyle kalkar

export type Name =
	"BuyBus"
	| "SellBus"
	| "CreateLine"
	| "DeleteLine"
	| "AssignBus"
	| "UpgradeGarage"
	| "PreviewLine"
	| "RequestSync"
	| "SkipTutorial"
	| "ClaimDaily"
	| "ClaimGoal"
	| "SetSetting"
	| "ChooseCity"
	| "Rebirth"
	| "Cheat"
	| "State"
	| "BusLeg"
	| "BusRemoved"
	| "Earned"
	| "Notify"
	| "LinePreview"
	| "LineRoute"
	| "LineMap"

local NAMES: { Name } = {
	"BuyBus",
	"SellBus",
	"CreateLine",
	"DeleteLine",
	"AssignBus",
	"UpgradeGarage",
	"PreviewLine",
	"RequestSync",
	"SkipTutorial",
	"ClaimDaily",
	"ClaimGoal",
	"SetSetting",
	"ChooseCity",
	"Rebirth",
	"Cheat",
	"State",
	"BusLeg",
	"BusRemoved",
	"Earned",
	"Notify",
	"LinePreview",
	"LineRoute",
	"LineMap",
}

return table.freeze(NAMES)
