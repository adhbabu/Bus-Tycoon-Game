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
--   AutoFleet(lineId: string, confirm: boolean, budget: number?) -- "Otobüsleri ayarla": false → yalnız plan
--                                                       (AutoFleetPlan döner, hiçbir şey değişmez); true → plan sunucuda
--                                                       yeniden kurulur, bedeli budget'ı aşmıyorsa bir kerede uygulanır
--   AutoFleetAll(budget: number)                     -- "Hepsini ayarla": bütün hatların planı sunucuda yeniden kurulur ve
--                                                       en çok budget (oyuncunun gördüğü toplam) harcanarak uygulanır
--   InspectStop(stopId: string)                      -- durak bilgi kartı: bekleyenler, yoğunluk, yükseltme (StopInfo döner)
--   UpgradeStop(stopId: string, level: number)       -- durağı `level` seviyesine yükselt (şimdiki + 1 olmalı; sonra StopInfo)
--   RequestSync()                                    -- açılışta tam durum + bütün araçların ayakları + kendi hat güzergâhları
--   SkipTutorial()                                   -- ilk dakika rehberini atla (argümansız; süren rehber kapanır)
--   ClaimDaily()                                     -- bugünün günlük ödülünü al (argümansız; günde bir kez)
--   ClaimGoal(goalId: string)                        -- tamamlanmış hedefin ödülünü al (her hedef bir kez)
--   SetSetting(key: string, value: boolean)          -- oyuncu ayarı (Util/Settings: "music" | "sfx" | "rush" | "auto"),
--                                                       kayda yazılır
--   ChooseCity(cityId: string)                       -- şehir seçimi: başlangıç şehri, rebirth sonrası sıradaki durak,
--                                                       yolculuk olmadıysa yeniden dene (aynı hedef) ya da burada kal
--   Rebirth()                                        -- eşik aşıldıysa rebirth (argümansız; sunucu denetler)
--   CheckGroup()                                     -- grup üyeliğini yeniden sor ("Katıl"dan sonra; sunucu bekletir)
--   ClaimOffline()                                   -- "sen yokken" kazancını kasaya al (argümansız; bekleyen yoksa yok sayılır)
--   UpgradeLine(lineId: string, level: number)       -- hattı `level` seviyesine yükselt (şimdiki + 1 olmalı; Util/LineLevel)
--   ClaimQuest(questId: string)                      -- tamamlanmış günlük görevin (ya da "bonus"un) ödülünü al (bir kez)
--   RedeemCode(code: string)                         -- kod kutusu (Util/Codes): sonuç CodeResult ile döner
--   TerminalSetColor(color: number)                  -- Terminalim rengi: 0 = otomatik, 1..#COLORS (ücretsiz;
--                                                       Shared/TerminalCatalog)
--   TerminalSetStyle(style: number)                  -- Terminalim cephe stili: 1..#STYLES (ücretsiz)
--   TerminalBuyDecor(key: string)                    -- Terminalim süsü satın al (DECOR anahtarı; bir kez, para önce
--                                                       harcanır; alınmışsa para alınmaz)
--   Cheat(command: string, value: number?)          -- yalnız Studio / oyunun sahibi (Util/Admin; yönetici paneli)
--
-- Sunucu → istemci:
--   State(PlayerState)                               -- yalnız o oyuncuya, her değişimde tam durum
--   BusLeg(BusLeg)                                   -- herkese: bir aracın yeni ayağı
--   BusRemoved(key: string)                          -- herkese: araç dünyadan kalktı
--   Earned(Earned)                                   -- herkese: sefer geliri (+$ yazısı)
--   Notify(text: string, kind: NotifyKind)           -- yalnız o oyuncuya: bildirim
--   LinePreview(LinePreview)                         -- yalnız o oyuncuya: PreviewLine'ın yanıtı
--   AutoFleetPlan(FleetPlanner.Plan)                 -- yalnız o oyuncuya: AutoFleet önizlemesinin yanıtı (hattın planı)
--   StopInfo(StopInfo)                               -- yalnız o oyuncuya: InspectStop / UpgradeStop yanıtı (durak kartı)
--   LineRoute(lineId: string, points: {number}?)     -- yalnız o oyuncuya: kendi hattının güzergâhı (düz XZ dizisi);
--                                                       hat açılınca ve RequestSync'te gelir, hat kapanınca nil
--   CodeResult(status: string, money: number, minutes: number) -- yalnız o oyuncuya: RedeemCode'un sonucu ("ok",
--                                                       "used", "expired", "unknown", "full"; ok ise verilen para/dakika)
--   NotifyOptIn()                                    -- yalnız o oyuncuya: Roblox bildirim iznini bir kez sor (istemci
--                                                       ExperienceNotificationService ile; Systems/Reminders)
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
	| "AutoFleet"
	| "AutoFleetAll"
	| "InspectStop"
	| "UpgradeStop"
	| "RequestSync"
	| "SkipTutorial"
	| "ClaimDaily"
	| "ClaimGoal"
	| "SetSetting"
	| "ChooseCity"
	| "ChooseRegion"
	| "Rebirth"
	| "CheckGroup"
	| "ClaimOffline"
	| "UpgradeLine"
	| "ClaimQuest"
	| "RedeemCode"
	| "TerminalSetColor"
	| "TerminalSetStyle"
	| "TerminalBuyDecor"
	| "Cheat"
	| "State"
	| "BusLeg"
	| "BusRemoved"
	| "Earned"
	| "Notify"
	| "LinePreview"
	| "AutoFleetPlan"
	| "StopInfo"
	| "LineRoute"
	| "LineMap"
	| "CodeResult"
	| "NotifyOptIn"

local NAMES: { Name } = {
	"BuyBus",
	"SellBus",
	"CreateLine",
	"DeleteLine",
	"AssignBus",
	"UpgradeGarage",
	"PreviewLine",
	"AutoFleet",
	"AutoFleetAll",
	"InspectStop",
	"UpgradeStop",
	"RequestSync",
	"SkipTutorial",
	"ClaimDaily",
	"ClaimGoal",
	"SetSetting",
	"ChooseCity",
	"ChooseRegion",
	"Rebirth",
	"CheckGroup",
	"ClaimOffline",
	"UpgradeLine",
	"ClaimQuest",
	"RedeemCode",
	"TerminalSetColor",
	"TerminalSetStyle",
	"TerminalBuyDecor",
	"Cheat",
	"State",
	"BusLeg",
	"BusRemoved",
	"Earned",
	"Notify",
	"LinePreview",
	"AutoFleetPlan",
	"StopInfo",
	"LineRoute",
	"LineMap",
	"CodeResult",
	"NotifyOptIn",
}

return table.freeze(NAMES)
