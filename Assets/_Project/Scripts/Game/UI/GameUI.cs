using System;
using System.Collections.Generic;
using BusTycoon.Core;
using BusTycoon.Data;
using BusTycoon.Economy;
using BusTycoon.Fleet;
using BusTycoon.Progression;
using BusTycoon.Routes;
using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// Oyunun tüm arayüzü (IMGUI). Kurulum gerektirmez: font, prefab, EventSystem veya Input System ayarı yok.
    /// Fare/klavye girdisi de IMGUI olaylarından okunur; bu yüzden projenin girdi ayarından bağımsızdır.
    ///
    /// Dosyalar (partial): GameUI.cs (çekirdek, girdi, harita etiketleri, modallar) · GameUI.Hud.cs ·
    /// GameUI.Menus.cs · GameUI.Planner.cs · GameUI.RoutePanel.cs · GameUI.Panels.cs
    ///
    /// IMGUI kuralı: Layout ve Repaint geçişlerinde aynı GUILayout çağrıları yapılmalıdır. Bu yüzden düzeni
    /// değiştiren tüm eylemler <see cref="Defer"/> ile OnGUI geçişinin sonuna ertelenir.
    /// </summary>
    public sealed partial class GameUI : MonoBehaviour
    {
        /// <summary>Arayüz düzenini zorlamak için (web'de ?profil=telefon, mağaza ekran görüntüleri). Auto = cihaza göre.</summary>
        internal enum DeviceProfile { Auto, Desktop, Phone, Tablet }
        internal static DeviceProfile ProfileOverride = DeviceProfile.Auto;

        enum Mode { MainMenu, NewGame, Playing, Multiplayer }
        enum Panel { None, Planner, Route, RouteList, Fleet, Dealership, Finance, Regions, Goals, Log, Help, Shop, Contracts }
        enum Modal { None, Pause, GameOver, Victory, Confirm, MatchEnd }

        const string SaveSlot = "save1";
        /// <summary>Tek oyunculu oyunda bir oyun günü (gerçek saniye; tek hız).</summary>
        const float DaySeconds = 60f;
        const string AutosaveSlot = "autosave";

        GameSession session;
        WorldRenderer world;
        MapCamera mapCamera;
        GoalTracker goals;
        readonly Notifications notes = new Notifications();
        UIStyles s;
        // Sağdaki paneller haritayı az kapatsın: içerikleri (yazı, düğme, boşluk) kendi, daha küçük ölçeğinde çizilir
        const float PanelScale = 0.8f, PanelScalePhone = 0.9f;
        UIStyles panelStyles;
        float panelU = 1f;
        UIStyles savedStyles;
        float savedU;
        int panelScaleDepth;

        Mode mode = Mode.MainMenu;
        /// <summary>Ana menü ya da çok oyunculu ekranı: arkadaki harita kendi kendine süzülür, tıklanmaz.</summary>
        bool InMenu => mode == Mode.MainMenu || mode == Mode.Multiplayer;
        Panel panel = Panel.None;
        Modal modal = Modal.None;

        // Ölçek: "u" = bir tasarım biriminin gerçek piksel karşılığı. Masaüstünde ekran yüksekliği 1000 birim,
        // tablette kısa kenar 820 birim; telefonda ölçek fiziksel boyuta göredir (1 birim ≈ 0,82 nokta: yazılar
        // ~12 pt, düğmeler ~36 pt). Tüm çizim gerçek piksellerle yapılır.
        float u = 1f;
        bool compact;   // alt menü çubuğu düzeni (telefon, dikey tablet)
        bool phone;     // küçük ekran (telefon): sade üst çubuk, tam boy paneller, kapalı mini harita, görev şeridi
        bool mobile;    // dokunmatik platform: hover yok, kısayol ipuçları yok, parmakla kaydırma
        bool phoneDefaultsApplied;
        const float PhonePointsPerUnit = 0.78f;
        float W = 1920f, H = 1080f;
        float SafeLeft, SafeRight = 1920f, SafeTop, SafeBottom; // çentik/ev çubuğu güvenli alanı (GUI koordinatı)
        readonly List<Rect> uiRects = new List<Rect>();
        readonly List<Action> deferred = new List<Action>();
        readonly HashSet<KeyCode> heldKeys = new HashSet<KeyCode>();
        bool textFieldFocused;

        bool pointerOnMap, dragging;
        Vector2 lastMouseGui, hoverMouseGui;
        int pointerButton;
        Vector2 pointerDownPos, lastPointerPos;
        CityData hoveredCity;

        string confirmTitle, confirmText, confirmYes, confirmNo;
        Action confirmAction, confirmCancel;
        int speedBeforePause = 1;
        int lastEscapeFrame = -1;

        // Dokunmatik: panel içinde parmakla kaydırma ve iki parmakla yakınlaştırma
        bool touchOnPanel, touchScrolling, multiTouch, suppressTap;
        Vector2 touchStart;
        float pendingScroll;
        readonly List<Rect> sliderRects = new List<Rect>();
        readonly List<Rect> sliderRectsNext = new List<Rect>();

        FinanceSystem boundFinance;
        ProgressionSystem boundProgression;
        FleetSystem boundFleet;
        MaintenanceAssistant boundMaintenance;
        RouteSystem boundRoutes;
        BusTycoon.Stations.StationSystem boundStations;
        int warningCount;
        readonly HashSet<string> criticalRoutes = new HashSet<string>();
        readonly HashSet<string> connectedCityIds = new HashSet<string>();
        readonly List<BusInstance> busBuffer = new List<BusInstance>();

        // ------------------------------------------------------------------ kurulum

        public void Init(GameSession gameSession, WorldRenderer worldRenderer, MapCamera camera)
        {
            session = gameSession;
            world = worldRenderer;
            mapCamera = camera;
            goals = new GoalTracker(session);
            goals.Completed += OnGoalCompleted;

            session.SessionStarted += OnSessionStarted;
            session.DayCompleted += OnDayCompleted;
            session.MonthCompleted += OnMonthCompleted;
            session.Bankrupt += OnBankrupt;

            InitToolkit();
            InitCityView();
            InitAds();
            InitShop();
            BindMultiplayer();
            EnterMainMenu();
            OpenInviteIfAny();
        }

        void OnDestroy()
        {
            if (session == null) return;
            session.SessionStarted -= OnSessionStarted;
            session.DayCompleted -= OnDayCompleted;
            session.MonthCompleted -= OnMonthCompleted;
            session.Bankrupt -= OnBankrupt;
            UnbindSystems();
            UnbindMultiplayer();
            UnbindShop();
        }

        void OnApplicationFocus(bool focused)
        {
            if (!focused) heldKeys.Clear();
        }

        void OnApplicationQuit()
        {
            if (session != null && session.IsRunning && !session.IsBankrupt) session.SaveGame(AutosaveSlot);
        }

        /// <summary>Mobilde uygulama arka plana alınınca kapatılabilir; çıkış olayına güvenmeden kaydet.</summary>
        void OnApplicationPause(bool paused)
        {
            if (paused && session != null && session.IsRunning && !session.IsBankrupt) session.SaveGame(AutosaveSlot);
        }

        void BindSystems()
        {
            UnbindSystems();
            boundFinance = session.Finance;
            boundProgression = session.Progression;
            boundFleet = session.Fleet;
            boundRoutes = session.Routes;

            boundProgression.LevelChanged += OnLevelChanged;
            boundProgression.ModelUnlocked += OnModelUnlocked;
            boundProgression.RegionUnlocked += OnRegionUnlocked;
            boundProgression.CityLicensed += OnCityLicensed;
            boundFleet.BusBrokeDown += OnBusBrokeDown;
            boundMaintenance = session.Maintenance;
            boundMaintenance.Completed += OnMaintenance;
            boundFleet.BusAdded += OnFleetChanged;
            boundFleet.BusRemoved += OnFleetChanged;
            boundFleet.BusChanged += OnFleetChanged;
            boundRoutes.RouteOpened += OnRouteSetChanged;
            boundRoutes.RouteClosed += OnRouteSetChanged;
            boundRoutes.RouteChanged += OnRouteChanged;
            boundRoutes.SetupFinished += OnSetupFinished;
            boundFleet.BusDelivered += OnBusDelivered;
            boundStations = session.Stations;
            boundStations.UpgradeCompleted += OnUpgradeCompleted;
            BindContracts();
        }

        void UnbindSystems()
        {
            UnbindContracts();
            if (boundProgression != null)
            {
                boundProgression.LevelChanged -= OnLevelChanged;
                boundProgression.ModelUnlocked -= OnModelUnlocked;
                boundProgression.RegionUnlocked -= OnRegionUnlocked;
                boundProgression.CityLicensed -= OnCityLicensed;
            }
            if (boundMaintenance != null) boundMaintenance.Completed -= OnMaintenance;
            if (boundFleet != null)
            {
                boundFleet.BusBrokeDown -= OnBusBrokeDown;
                boundFleet.BusAdded -= OnFleetChanged;
                boundFleet.BusRemoved -= OnFleetChanged;
                boundFleet.BusChanged -= OnFleetChanged;
                boundFleet.BusDelivered -= OnBusDelivered;
            }
            if (boundStations != null)
            {
                boundStations.UpgradeCompleted -= OnUpgradeCompleted;
                boundStations = null;
            }
            if (boundRoutes != null)
            {
                boundRoutes.RouteOpened -= OnRouteSetChanged;
                boundRoutes.RouteClosed -= OnRouteSetChanged;
                boundRoutes.RouteChanged -= OnRouteChanged;
                boundRoutes.SetupFinished -= OnSetupFinished;
            }
            boundFinance = null;
            boundProgression = null;
            boundFleet = null;
            boundRoutes = null;
        }

        // ------------------------------------------------------------------ oturum olayları

        void OnSessionStarted()
        {
            BindSystems();
            ApplyLivery();
            mode = Mode.Playing;
            modal = Modal.None;
            panel = Panel.None;
            ResetPanelState();
            goals.ResetSessionFlags();
            notes.Clear();
            criticalRoutes.Clear();
            criticalAnnouncedDay.Clear();
            lastToastAt.Clear();
            mapCamera.AutoDrift = false;
            tkHome = true;
            if (Room == null) session.SecondsPerDay = DaySeconds; // yarışta gün süresini oda belirler

            ResetCityMap();
            CityData hq = session.Headquarters;
            if (hq != null) mapCamera.FocusOn(world.GetCityPosition(hq), 34f);
            RefreshRouteIndicators(announce: false);
        }

        void OnDayCompleted(DayReport report)
        {
            MarkDataDirty();
            goals.Evaluate();
            RefreshRouteIndicators(announce: true);
            AnnounceEvents();

            if (session.Finance.Cash < 0 && !session.IsBankrupt)
            {
                int left = session.ProgressionConfig.BankruptcyGraceDays - session.Finance.DaysInDebt;
                if (session.Finance.DaysInDebt == 1 || left % 5 == 0)
                    Toast($"Kasa eksiye düştü! {left} gün içinde toparlanmazsanız iflas edersiniz.", UIStyles.Red, Sfx.Warning, Throttled("borç", 15f));
            }
        }

        void OnMonthCompleted(int month)
        {
            double net = session.Finance.GetNetProfit(SimulationClock.DaysPerMonth);
            // Kârlı ay yalnız günlüğe (Finans'ta da görünür); zararlı ay uyarılır
            Toast($"{month}. ay kapandı · Net {Fmt.Signed(net)}", net >= 0 ? UIStyles.Green : UIStyles.Red, net >= 0 ? Sfx.Coin : Sfx.Warning, quiet: net >= 0);
        }

        void OnBankrupt()
        {
            Toast("Şirket iflas etti.", UIStyles.Red);
            modal = Modal.GameOver;
        }

        void OnGoalCompleted(GoalTracker.Goal goal)
        {
            string reward = goal.Reward > 0f ? $" · Ödül {Fmt.Money(goal.Reward)}" : string.Empty;
            Toast($"Görev tamamlandı: {goal.Title}{reward}", UIStyles.Gold);
            if (goal.IsVictory && !(Multiplayer != null && Multiplayer.InMatch)) modal = Modal.Victory; // yarışta kazananı oda belirler
        }

        void OnLevelChanged(int level)
        {
            Toast($"Şirket seviyesi {level}! Hat limiti: {session.Progression.MaxRoutes}", UIStyles.Gold);
            AdService.TryShowInterstitial(); // seviye atlama sonrası geçiş reklamı (en sık 3 dakikada bir)
        }

        void OnModelUnlocked(BusModelData model) =>
            Toast($"Yeni otobüs açıldı: {model.DisplayName} — Galeri (G)", UIStyles.Blue);

        void OnRegionUnlocked(RegionData region)
        {
            suggestionsDirty = true; // yeni ülkenin şehirleri önerilere girsin
            Toast($"{region.DisplayName} işletme lisansı alındı. Yeni şehirler açıldı!", UIStyles.Green, Sfx.Success);
        }

        // Bakım asistanı açıksa arıza kendiliğinden onarılır: yalnız günlüğe. Kapalıysa uyarı, ama sık değil.
        void OnBusBrokeDown(BusInstance bus) =>
            Toast($"{bus.nickname} arızalandı ({bus.outOfServiceDays} gün servis dışı)", UIStyles.Orange,
                quiet: session.Maintenance.Enabled || Throttled("arıza", 12f));

        /// <summary>Bakım asistanının özeti: "2 revizyon · 1 acil tamir · 3 otobüs hatta ($12 B)".</summary>
        void OnMaintenance(MaintenanceReport report)
        {
            var parts = new List<string>();
            if (report.Overhauled > 0) parts.Add($"{report.Overhauled} revizyon");
            if (report.Repaired > 0) parts.Add($"{report.Repaired} acil tamir");
            if (report.Reassigned > 0) parts.Add($"{report.Reassigned} otobüs hatta");
            string text = parts.Count > 0 ? $"Bakım asistanı: {string.Join(" · ", parts)} ({Fmt.Money(report.Spent)})" : "Bakım asistanı";
            if (report.Postponed > 0) text += $" · {report.Postponed} iş para bekliyor";
            // Günlük özet yalnız günlüğe; yalnız para yetmediği için iş bekliyorsa (oyuncunun yapacağı bir şey var) seyrek uyarı
            bool waitingForCash = report.Postponed > 0 && parts.Count == 0;
            Toast(text, waitingForCash ? UIStyles.Orange : UIStyles.Blue, Sfx.None, quiet: !waitingForCash || Throttled("bakım", 45f));
        }

        void OnFleetChanged(BusInstance _) => MarkDataDirty();

        void OnRouteSetChanged(RouteState _)
        {
            MarkDataDirty();
            suggestionsDirty = true;
            RefreshRouteIndicators(announce: false);
        }

        void OnRouteChanged(RouteState route)
        {
            if (selectedRoute != null && route.routeId == selectedRoute.routeId) routeAnalysisDirty = true;
        }

        void MarkDataDirty()
        {
            routeAnalysisDirty = true;
            historyChartDirty = true;
            financeChartDirty = true;
            quoteDirty = true;
            routeListDirty = true;
            tkSheetDirty = true;
            // Öneriler her gün yeniden hesaplanmaz (pahalı): hat açılıp kapanınca ya da 30 günde bir yenilenir
        }

        /// <summary>Uyarı sayacı, bağlı şehirler ve yeni kritik hat bildirimleri.</summary>
        void RefreshRouteIndicators(bool announce)
        {
            warningCount = 0;
            connectedCityIds.Clear();
            if (!session.IsRunning) return;

            foreach (var route in session.Routes.Routes)
            {
                connectedCityIds.Add(route.cityAId);
                connectedCityIds.Add(route.cityBId);

                RouteInsight insight = RouteAdvisor.GetTopInsight(route, session.Fleet.CountBusesOnRoute(route.routeId));
                if (insight.Severity >= InsightSeverity.Warning) warningCount++;

                if (insight.Severity == InsightSeverity.Critical && route.HasHistory)
                {
                    // Sınırda gidip gelen hat her gün yeniden uyarmasın: aynı hat için en çok 20 günde bir
                    if (criticalRoutes.Add(route.routeId) && announce &&
                        (!criticalAnnouncedDay.TryGetValue(route.routeId, out int lastDay) || session.State.currentDay - lastDay >= 20))
                    {
                        criticalAnnouncedDay[route.routeId] = session.State.currentDay;
                        Toast($"{RouteName(route)}: {insight.Message}", UIStyles.Red, Sfx.Warning, Throttled("hat", 10f));
                    }
                }
                else
                {
                    criticalRoutes.Remove(route.routeId);
                }
            }

            // Kapanan hatların kayıtları atılır
            if (criticalRoutes.Count > session.Routes.Routes.Count)
                criticalRoutes.RemoveWhere(id => session.Routes.GetRoute(id) == null);
        }

        // ------------------------------------------------------------------ kare döngüsü

        void Update()
        {
            if (session == null) return;
            float dt = Time.unscaledDeltaTime;
            WebTap.Pump();
            UpdateCityMap();
            UpdateAds(dt);
            UpdateToolkit();
            UpdateIncomeLabels();
            UpdateShop();

            // Android geri tuşu / Esc (IMGUI olayı da gelirse aynı karede ikinci kez işlenmez)
            bool back = AndroidSystem.TakeBack() | TouchInput.BackPressed();
            if (back && Time.frameCount != lastEscapeFrame)
            {
                lastEscapeFrame = Time.frameCount;
                OnEscape();
            }

            // İki parmakla yakınlaştırma
            int touches = TouchInput.Read(out Vector2 t0, out Vector2 t1, out Vector2 d0, out Vector2 d1);
            if (touches >= 2)
            {
                multiTouch = suppressTap = true;
                float now = (t0 - t1).magnitude;
                float before = ((t0 - d0) - (t1 - d1)).magnitude;
                if (before > 1f && !InMenu && modal == Modal.None && (StationUi || MapAcceptsPointer(new Vector2((t0.x + t1.x) * 0.5f, Screen.height - (t0.y + t1.y) * 0.5f))))
                {
                    if (StationUi) Stations.Zoom((before - now) / (Screen.height * 0.01f) * 0.15f);
                    else mapCamera.Zoom((before - now) / (Screen.height * 0.01f) * 0.15f, (t0 + t1) * 0.5f);
                }
            }
            else if (touches == 0)
            {
                multiTouch = false;
            }

            // Tarayıcıda touchpad: iki parmakla kaydırma haritayı kaydırır, sıkıştırma yakınlaştırır.
            if (WheelInput.TakeWebGesture(out WheelInput.Kind gesture, out Vector2 gesturePixels) &&
                !InMenu && modal == Modal.None && !IsOverUI(lastMouseGui) && (StationUi || MapAcceptsPointer(lastMouseGui)))
            {
                if (StationUi)
                {
                    if (gesture == WheelInput.Kind.Touchpad) Stations.Orbit(-gesturePixels);
                    else if (gesture == WheelInput.Kind.Pinch) Stations.Zoom(Mathf.Clamp(gesturePixels.y, -60f, 60f) * 0.07f);
                }
                else if (!StationBusy) ApplyWheel(gesture, gesturePixels, lastMouseGui);
            }

            if (StationUi && modal == Modal.None && !textFieldFocused)
            {
                // Durak içinde: A/D döndür, W/S eğ, Q/E yakınlaştır
                float turn = 0f, tilt = 0f, zoomIn = 0f;
                if (Held(KeyCode.D) || Held(KeyCode.RightArrow)) turn -= 1f;
                if (Held(KeyCode.A) || Held(KeyCode.LeftArrow)) turn += 1f;
                if (Held(KeyCode.W) || Held(KeyCode.UpArrow)) tilt += 1f;
                if (Held(KeyCode.S) || Held(KeyCode.DownArrow)) tilt -= 1f;
                if (Held(KeyCode.E) || Held(KeyCode.Equals) || Held(KeyCode.KeypadPlus)) zoomIn -= 1f;
                if (Held(KeyCode.Q) || Held(KeyCode.Minus) || Held(KeyCode.KeypadMinus)) zoomIn += 1f;
                if (turn != 0f || tilt != 0f) Stations.Orbit(new Vector2(turn, tilt) * (dt * Screen.height * 0.5f));
                if (zoomIn != 0f) Stations.Zoom(zoomIn * dt * 10f);
            }
            else if (!InMenu && modal == Modal.None && !textFieldFocused && !StationBusy && MapShown)
            {
                Vector2 axis = Vector2.zero;
                if (Held(KeyCode.W) || Held(KeyCode.UpArrow)) axis.y += 1f;
                if (Held(KeyCode.S) || Held(KeyCode.DownArrow)) axis.y -= 1f;
                if (Held(KeyCode.D) || Held(KeyCode.RightArrow)) axis.x += 1f;
                if (Held(KeyCode.A) || Held(KeyCode.LeftArrow)) axis.x -= 1f;
                if (axis != Vector2.zero) mapCamera.PanByAxis(axis.normalized, dt);

                float zoom = 0f;
                if (Held(KeyCode.E) || Held(KeyCode.Equals) || Held(KeyCode.KeypadPlus)) zoom -= 1f;
                if (Held(KeyCode.Q) || Held(KeyCode.Minus) || Held(KeyCode.KeypadMinus)) zoom += 1f;
                if (zoom != 0f) mapCamera.Zoom(zoom * dt * 10f, MapCardCenterScreen);
            }

            SyncWorldSelection();
        }

        bool Held(KeyCode key) => heldKeys.Contains(key);

        CityData lastPreviewFrom, lastPreviewTo;

        void SyncWorldSelection()
        {
            bool playing = mode == Mode.Playing;
            bool planning = playing && panel == Panel.Planner;

            world.ZoomDistance = mapCamera.Distance;
            world.Hovered = hoveredCity;
            world.Headquarters = playing ? session.Headquarters : null;
            world.Origin = mode == Mode.NewGame ? startCity : planning ? plannerOrigin : null;
            world.Destination = planning ? plannerDestination : null;
            world.SelectedRouteId = playing && panel == Panel.Route && selectedRoute != null ? selectedRoute.routeId : null;

            CityData from = planning ? plannerOrigin : null;
            CityData to = planning ? plannerDestination : null;
            if (from != lastPreviewFrom || to != lastPreviewTo)
            {
                lastPreviewFrom = from;
                lastPreviewTo = to;
                world.SetPreview(from, to);
            }
        }

        void OnGUI()
        {
            if (session == null) return;
            if (panelScaleDepth > 0) // önceki karede panel çizimi yarıda kaldıysa genel ölçeğe dön
            {
                panelScaleDepth = 1;
                EndPanelScale();
            }
            ComputeMetrics();
            GUI.skin.settings.cursorColor = UIStyles.Text;

            uiRects.Clear();
            Event e = Event.current;
            textFieldFocused = GUIUtility.keyboardControl != 0 || (toolkit != null && toolkit.TextInputFocused);
            bool repaint = e.type == EventType.Repaint;
            if (repaint)
            {
                sliderRectsNext.Clear();
                WebTap.BeginFrame();
            }

            if (e.isMouse || e.type == EventType.ScrollWheel) lastMouseGui = e.mousePosition;
            TrackHeldKeys(e);
            if (e.type == EventType.KeyDown && e.keyCode != KeyCode.None && !textFieldFocused) HandleShortcut(e);
            HandleTouchScroll(e);
            bool pressEnded = e.type == EventType.MouseUp && e.button == 0; // kaydırma için kullanılmadıysa

            if (!InMenu && e.type == EventType.Repaint && !StationBusy)
            {
                if (CityMapShown)
                {
                    if (MapShown) DrawUrbanLabels();
                }
                else
                {
                    DrawCityLabels();
                    DrawFloatingLabels();
                }
            }

            bool previousEnabled = GUI.enabled;
            GUI.enabled = modal == Modal.None;
            switch (mode)
            {
                case Mode.MainMenu:
                    if (!NewUi) DrawMainMenu();
                    break;
                case Mode.NewGame:
                    if (!ToolkitDrawsNewGame) DrawNewGame();
                    break;
                case Mode.Multiplayer:
                    if (!ToolkitDrawsMultiplayer) DrawMultiplayer();
                    break;
                case Mode.Playing:
                    if (!NewUi) DrawTopBar();
                    if (StationUi)
                    {
                        if (!NewUi) DrawStation(); // yeni arayüzde durak ekranı UI Toolkit'te
                    }
                    else
                    {
                        if (NewUi) { } // yeni arayüz: menü UI Toolkit'te
                        else if (BottomBarVisible) DrawBottomBar();
                        else if (!compact) DrawSideBar();
                        DrawPanel();
                        if (!phone && !NewUi) DrawZoomButtons(); // telefonda iki parmakla yakınlaştırılır
                        if (!NewUi) DrawMinimap(); // yeni arayüzde harita kartı var, mini harita yok
                        if (!NewUi) DrawGoalWidget();
                        if (!NewUi) DrawRaceWidget();
                    }
                    if (!NewUi) DrawToasts();
                    break;
            }
            GUI.enabled = previousEnabled;

            DrawStationFade();
            if (modal != Modal.None && !ToolkitDrawsModal) DrawModal();
            if (pressEnded && e.type == EventType.Used) GameAudio.Play(Sfx.Click); // bir düğme/anahtar basışı aldı

            UpdateHover(e);
            if (repaint)
            {
                if (!NewUi) DrawTooltip(); // yeni arayüzde ipucu UI Toolkit'te
                DrawFpsOverlay();
                sliderRects.Clear();
                sliderRects.AddRange(sliderRectsNext);
                ReportToolkitTapZones();
                WebTap.EndFrame();
            }
            if (!HandleStationInput(e)) HandleMapInput(e);
            RunDeferred();
        }

        // ------------------------------------------------------------------ ölçek, yerleşim ve dokunmatik yardımcılar

        void ComputeMetrics()
        {
            mobile = Application.isMobilePlatform || TouchInput.IsTouchPrimaryBrowser; // masaüstü kimlikli iPad dahil
            float shortSide = Mathf.Min(Screen.width, Screen.height);
            float unit;
            phone = false;
            if (!mobile)
            {
                unit = Screen.height / 1000f;
            }
            else
            {
                // Telefon mu tablet mi: kısa kenarın fiziksel boyuna göre (500 noktadan kısa = telefon)
                float pixelsPerPoint = PixelsPerPoint();
                phone = shortSide / pixelsPerPoint < 500f;
                unit = phone ? pixelsPerPoint * PhonePointsPerUnit : shortSide / 820f;
            }

            switch (ProfileOverride)
            {
                case DeviceProfile.Desktop: mobile = phone = false; unit = Screen.height / 1000f; break;
                case DeviceProfile.Phone: mobile = phone = true; unit = shortSide / 540f; break;    // mağaza görüntüsü: uygulama tam ekran
                case DeviceProfile.Tablet: mobile = true; phone = false; unit = shortSide / 820f; break;
            }
            unit = Mathf.Clamp(Mathf.Round(unit * 20f) / 20f, 0.5f, 4f);

            if (s == null || !Mathf.Approximately(unit, u) || s.Touch != mobile)
            {
                u = unit;
                s?.Dispose();
                s = new UIStyles(u, mobile);
            }
            float panelUnit = Mathf.Clamp(Mathf.Round(u * (phone ? PanelScalePhone : PanelScale) * 20f) / 20f, 0.5f, 4f);
            if (panelStyles == null || !Mathf.Approximately(panelUnit, panelU) || panelStyles.Touch != mobile)
            {
                panelU = panelUnit;
                panelStyles?.Dispose();
                panelStyles = new UIStyles(panelU, mobile);
            }

            // Telefonda harita alanı dar: mini harita kapalı başlar (oyuncu açabilir)
            if (phone && !phoneDefaultsApplied)
            {
                phoneDefaultsApplied = true;
                minimapCollapsed = true;
            }

            W = Screen.width;
            H = Screen.height;
            compact = phone || H / u < 700f || (mobile && H > W); // dikey tablette de alt menü
            Rect safe = Screen.safeArea;
            SafeLeft = safe.xMin;
            SafeRight = safe.xMax;
            SafeTop = H - safe.yMax;
            SafeBottom = safe.yMin;
            // Tarayıcıda Unity güvenli alanı bilmez: Safari'nin çentik/ada ve ana ekran çubuğu payları uygulanır
            SafeLeft = Mathf.Max(SafeLeft, WebScreen.InsetLeft);
            SafeRight = Mathf.Min(SafeRight, W - WebScreen.InsetRight);
            SafeTop = Mathf.Max(SafeTop, WebScreen.InsetTop);
            SafeBottom = Mathf.Max(SafeBottom, WebScreen.InsetBottom);
        }

        /// <summary>Ekran pikseli başına nokta (iOS pt / Android dp; tarayıcıda CSS pikseli).</summary>
        internal static float PixelsPerPoint()
        {
            float css = WebScreen.PixelsPerCssPixel;
            if (css > 0.1f) return css;
            float dpi = Screen.dpi > 1f ? Screen.dpi : 96f;
            return dpi / (Application.platform == RuntimePlatform.WebGLPlayer ? 96f : 160f);
        }

        internal static DeviceProfile ParseProfile(string value)
        {
            switch ((value ?? string.Empty).Trim().ToLowerInvariant())
            {
                case "telefon": case "phone": return DeviceProfile.Phone;
                case "tablet": return DeviceProfile.Tablet;
                case "masaustu": case "masaüstü": case "desktop": return DeviceProfile.Desktop;
                default: return DeviceProfile.Auto;
            }
        }

        float Margin => (phone ? 8f : 12f) * u;
        float TopBarHeight => (NewUi ? 67f : SlimTopBar ? 54f : 70f) * u;
        float BottomBarHeight => (NewUi ? 72f : phone ? 58f : 66f) * u;
        /// <summary>Panel genişliği: panel ölçeğinde 490 birim; telefonda ekranın en çok %42'si (haritanın çoğu görünsün).</summary>
        float PanelWidth => phone ? Mathf.Min(490f * panelU, (SafeRight - SafeLeft) * 0.42f)
            : compact ? Mathf.Min(490f * panelU, (SafeRight - SafeLeft) * 0.48f) : 490f * panelU;

        /// <summary>
        /// Panel içeriğini panel ölçeğinde çizmeye başla: <c>u</c> ve <c>s</c> geçici olarak küçük ölçeğe geçer
        /// (Ht, Wd, Sp, ikonlar, yazılar kendiliğinden küçülür). Her çağrı <see cref="EndPanelScale"/> ile kapanır.
        /// </summary>
        void BeginPanelScale()
        {
            if (panelScaleDepth++ > 0 || panelStyles == null) return;
            savedU = u;
            savedStyles = s;
            u = panelU;
            s = panelStyles;
        }

        void EndPanelScale()
        {
            if (panelScaleDepth == 0 || --panelScaleDepth > 0 || savedStyles == null) return;
            u = savedU;
            s = savedStyles;
            savedStyles = null;
        }
        /// <summary>
        /// Alt menü çubuğu görünür mü? Telefonda bir panel açıkken gizlenir: panel tam boy kullanır, harita solda
        /// görünür kalır; menüye panel kapatılınca dönülür.
        /// </summary>
        bool BottomBarVisible => NewUi ? mode == Mode.Playing && !StationUi : compact && mode == Mode.Playing && !StationUi && !(phone && panel != Panel.None);
        /// <summary>Harita/arayüz için kullanılabilir alanın alt sınırı (alt menü çubuğunun üstü).</summary>
        float ContentBottom => H - SafeBottom - (BottomBarVisible ? BottomBarHeight : 0f);
        /// <summary>Üst çubuk sade mi (telefon, dikey tablet): itibar/hat/filo sütunları gösterilmez.</summary>
        bool SlimTopBar => phone || (SafeRight - SafeLeft) / u < 1000f;

        Rect PanelRect
        {
            get
            {
                if (NewUi) return IsPagePanel(panel) ? ContentRect : SideRect;
                float top = SafeTop + TopBarHeight + Margin;
                float bottom = ContentBottom - Margin;
                return new Rect(SafeRight - PanelWidth - Margin, top, PanelWidth, Mathf.Max(100f * u, bottom - top));
            }
        }

        // GUILayout.Height/Width her çağrıda yeni nesne üretir; aynı ölçek ve boy için önbellekten verilir (kare başına çöp azalır)
        // Piksel boyuna göre saklanır: panel ölçeği ile genel ölçek aynı karede birlikte kullanılabilir
        readonly Dictionary<float, GUILayoutOption> heightOptions = new Dictionary<float, GUILayoutOption>();
        readonly Dictionary<float, GUILayoutOption> widthOptions = new Dictionary<float, GUILayoutOption>();

        GUILayoutOption Ht(float units) => CachedOption(heightOptions, units, true);
        GUILayoutOption Wd(float units) => CachedOption(widthOptions, units, false);

        GUILayoutOption CachedOption(Dictionary<float, GUILayoutOption> cache, float units, bool height)
        {
            float pixels = units * u;
            if (cache.TryGetValue(pixels, out GUILayoutOption option)) return option;
            if (cache.Count > 1024) cache.Clear(); // pencere boyu çok değişti: eski boyları bırak
            option = height ? GUILayout.Height(pixels) : GUILayout.Width(pixels);
            cache[pixels] = option;
            return option;
        }
        void Sp(float units) => GUILayout.Space(units * u);
        /// <summary>Kullanılabilir genişlik dar mı (4:3 tablet, telefon)? Üst çubuk sütunları buna göre daralır.</summary>
        bool Narrow => (SafeRight - SafeLeft) / u < 1300f;
        float N(float wide, float narrow) => Narrow ? narrow : wide;
        /// <summary>Klavye kısayolu ipucu (dokunmatik cihazda gösterilmez).</summary>
        string Key(string label, string key) => mobile ? label : $"{label}  [{key}]";

        /// <summary>Kaydırılabilir alan: yatay kaydırma çubuğu yok; dokunmatik sürükleme miktarı burada uygulanır.</summary>
        Vector2 BeginScroll(Vector2 position)
        {
            if (pendingScroll != 0f)
            {
                position.y = Mathf.Max(0f, position.y + pendingScroll);
                pendingScroll = 0f;
            }
            return GUILayout.BeginScrollView(position, GUIStyle.none, s.VerticalScrollbar, GUILayout.ExpandHeight(true));
        }

        /// <summary>Kalın, dokunmatik dostu kaydırıcı. Konumu kaydedilir ki üzerinde sürükleme panel kaydırması sayılmasın.</summary>
        float Slider(float value, float min, float max)
        {
            float result = GUILayout.HorizontalSlider(value, min, max, s.Slider, s.SliderThumb, GUILayout.ExpandWidth(true));
            if (Event.current.type == EventType.Repaint)
            {
                Rect local = GUILayoutUtility.GetLastRect();
                Vector2 topLeft = GUIUtility.GUIToScreenPoint(new Vector2(local.x, local.y));
                sliderRectsNext.Add(new Rect(topLeft.x, topLeft.y, local.width, local.height));
            }
            return result;
        }

        Rect CurrentScrollArea()
        {
            if (modal != Modal.None) return phone ? ModalRect : default;
            switch (mode)
            {
                case Mode.Playing: return StationUi || panel != Panel.None ? PanelRect : default;
                case Mode.NewGame: return NewGameRect;
                case Mode.Multiplayer: return MultiplayerRect;
                case Mode.MainMenu: return showMenuHelp ? MainMenuRect : default;
                default: return default;
            }
        }

        /// <summary>
        /// IMGUI kaydırma alanları dokunmatik sürüklemeyi desteklemez; panel içinde dikey sürükleme burada
        /// kaydırmaya çevrilir. Sürükleme başlayınca basılı düğme iptal edilir (yanlışlıkla tıklama olmaz).
        /// </summary>
        void HandleTouchScroll(Event e)
        {
            switch (e.type)
            {
                case EventType.MouseDown:
                    Rect area = CurrentScrollArea();
                    touchOnPanel = (mobile || TouchInput.LastPressWasTouch) && area.width > 0f && area.Contains(e.mousePosition) &&
                                   !IsOverSlider(e.mousePosition);
                    touchScrolling = false;
                    touchStart = e.mousePosition;
                    break;

                case EventType.MouseDrag:
                    if (!touchOnPanel) return;
                    if (!touchScrolling && Mathf.Abs(e.mousePosition.y - touchStart.y) > 10f * u)
                    {
                        touchScrolling = true;
                        GUIUtility.hotControl = 0;
                    }
                    if (touchScrolling)
                    {
                        pendingScroll -= e.delta.y;
                        e.Use();
                    }
                    break;

                case EventType.MouseUp:
                    if (touchScrolling) e.Use();
                    touchOnPanel = touchScrolling = false;
                    break;
            }
        }

        bool IsOverSlider(Vector2 point)
        {
            foreach (var rect in sliderRects)
                if (rect.Contains(point)) return true;
            return false;
        }

        void DrawZoomButtons()
        {
            float size = 52f * u;
            float right = panel != Panel.None ? PanelRect.x : SafeRight;
            var zoomIn = new Rect(right - size - Margin, ContentBottom - 2f * size - 2f * Margin - (compact ? 0f : 0f), size, size);
            var zoomOut = new Rect(zoomIn.x, zoomIn.yMax + 6f * u, size, size);
            uiRects.Add(zoomIn);
            uiRects.Add(zoomOut);
            var center = new Vector2(Screen.width * 0.5f, Screen.height * 0.5f);
            if (GUI.Button(zoomIn, "+", s.Button)) mapCamera.Zoom(-4f, center);
            if (GUI.Button(zoomOut, "-", s.Button)) mapCamera.Zoom(4f, center);
        }

        void RunDeferred()
        {
            if (deferred.Count == 0) return;
            var actions = deferred.ToArray();
            deferred.Clear();
            foreach (var action in actions) action();
        }

        void Defer(Action action) => deferred.Add(action);

        /// <summary>
        /// Yazı alanı. Dokunmatik tarayıcıda (iPad, telefon) Unity ekran klavyesini açamadığı için alan düğme gibi
        /// çizilir; dokununca tarayıcının klavyeli penceresi açılır, yazılan değer bir sonraki karede gelir (WebTap).
        /// </summary>
        string TextInput(string id, string value, int maxLength, string title, float height)
        {
            value ??= string.Empty;
            if (!mobile || !WebTap.Available) return GUILayout.TextField(value, maxLength, s.Field, Ht(height));

            if (WebTap.TryTake(id, out string typed))
            {
                value = typed.Trim();
                if (value.Length > maxLength) value = value.Substring(0, maxLength);
            }
            GUILayout.Label(value.Length > 0 ? value : "Yazmak için dokun", s.Field, Ht(height));
            if (Event.current.type == EventType.Repaint && GUI.enabled)
                WebTap.Zone(id, WebTap.PromptKind, GUILayoutUtility.GetLastRect(), title, value);
            return value;
        }

        /// <summary>
        /// Bildirim ve sesi: renk sesi belirler (altın başarı, kırmızı hata, turuncu uyarı, diğerleri zil).
        /// <paramref name="quiet"/>: yalnız Günlük'e yazılır, ekranda görünmez ve ses çıkmaz.
        /// </summary>
        void Toast(string text, Color color, Sfx? sound = null, bool quiet = false)
        {
            // Oyuncunun kendi işleminin onayı (yeşil) kısa görünür; uyarı ve başarılar biraz daha uzun
            float duration = color.Equals(UIStyles.Green) ? (phone ? 2.5f : 3.5f) : (phone ? 4.5f : 5.5f);
            notes.Push(text, color, session.State != null ? session.State.currentDay : 0, quiet, duration);
            if (quiet) return;
            GameAudio.Play(sound ?? (color.Equals(UIStyles.Gold) ? Sfx.Success : color.Equals(UIStyles.Red) ? Sfx.Error
                : color.Equals(UIStyles.Orange) ? Sfx.Warning : Sfx.Notify));
        }

        readonly Dictionary<string, float> lastToastAt = new Dictionary<string, float>();
        readonly Dictionary<string, int> criticalAnnouncedDay = new Dictionary<string, int>();

        /// <summary>
        /// Aynı türden bildirim son <paramref name="seconds"/> saniyede gösterildiyse true (bu sefer yalnız günlüğe).
        /// Hızlı oyunda (4x) tekrar eden uyarılar ekranı doldurmasın diye gerçek zamana göre sayılır.
        /// </summary>
        bool Throttled(string kind, float seconds)
        {
            float now = Time.unscaledTime;
            if (lastToastAt.TryGetValue(kind, out float last) && now - last < seconds) return true;
            lastToastAt[kind] = now;
            return false;
        }

        // ------------------------------------------------------------------ girdi

        void TrackHeldKeys(Event e)
        {
            if (e.type == EventType.KeyDown && e.keyCode != KeyCode.None) heldKeys.Add(e.keyCode);
            else if (e.type == EventType.KeyUp) heldKeys.Remove(e.keyCode);
        }

        void HandleShortcut(Event e)
        {
            KeyCode key = e.keyCode;
            if (key == KeyCode.Escape)
            {
                if (Time.frameCount != lastEscapeFrame)
                {
                    lastEscapeFrame = Time.frameCount;
                    Defer(OnEscape);
                }
                e.Use();
                return;
            }
#if UNITY_EDITOR
            if (key == KeyCode.F12)
            {
                // Mağaza ekran görüntüsü: Game view'ı hedef çözünürlüğe ayarlayın (ör. 2868x1320), F12'ye basın.
                string folder = System.IO.Path.Combine(System.IO.Directory.GetCurrentDirectory(), "Screenshots");
                System.IO.Directory.CreateDirectory(folder);
                string file = System.IO.Path.Combine(folder, $"bus_{Screen.width}x{Screen.height}_{System.DateTime.Now:yyyyMMdd_HHmmss}.png");
                ScreenCapture.CaptureScreenshot(file);
                Toast($"Ekran görüntüsü: Screenshots/{System.IO.Path.GetFileName(file)}", UIStyles.Blue, Sfx.None);
                e.Use();
                return;
            }
#endif
            if (mode != Mode.Playing || modal != Modal.None) return;
            bool panelKey = key == KeyCode.N || key == KeyCode.R || key == KeyCode.F || key == KeyCode.G || key == KeyCode.K ||
                            key == KeyCode.B || key == KeyCode.J || key == KeyCode.L || key == KeyCode.H;
            if (panelKey && StationBusy) Stations.ExitImmediate(); // panel haritada açılır

            bool used = true;
            bool speedKey = key == KeyCode.Space || key == KeyCode.Alpha1 || key == KeyCode.Keypad1;
            if (speedKey && RaceLocked) return; // yarışta hız odaya bağlı
            switch (key)
            {
                case KeyCode.Space: session.Clock.TogglePause(); break;
                case KeyCode.Alpha1: case KeyCode.Keypad1: session.Clock.SetSpeed(1); break;
                case KeyCode.N: Defer(OpenNewRoutePlanner); break;
                case KeyCode.R: Defer(() => OpenPanelNow(Panel.RouteList)); break;
                case KeyCode.F: Defer(() => OpenPanelNow(Panel.Fleet)); break;
                case KeyCode.G: Defer(() => OpenDealershipNow(null)); break;
                case KeyCode.K: Defer(() => OpenPanelNow(Panel.Finance)); break;
                case KeyCode.B: Defer(() => OpenPanelNow(Panel.Regions)); break;
                case KeyCode.J: Defer(() => OpenPanelNow(Panel.Goals)); break;
                case KeyCode.L: Defer(() => OpenPanelNow(Panel.Log)); break;
                case KeyCode.H: Defer(() => OpenPanelNow(Panel.Help)); break;
                case KeyCode.F5: Defer(() => SaveTo(SaveSlot)); break;
                default: used = false; break;
            }
            if (used) e.Use();
        }

        void OnEscape()
        {
            switch (modal)
            {
                case Modal.Confirm:
                    CancelConfirm();
                    return;
                case Modal.Pause:
                    ClosePauseMenu();
                    return;
                case Modal.Victory:
                case Modal.MatchEnd:
                    modal = Modal.None;
                    return;
                case Modal.GameOver:
                    return;
            }

            if (mode == Mode.MainMenu)
            {
                if (showMenuHelp) { showMenuHelp = false; tkMenuDirty = true; }
                else if (AndroidSystem.Available) AskExit();
            }
            else if (mode == Mode.NewGame) EnterMainMenu();
            else if (mode == Mode.Multiplayer) LeaveRoomToMenu();
            else if (mode == Mode.Playing)
            {
                if (StationBusy) ExitStationNow();
                else if (NewUi && IsPagePanel(panel)) SelectTab(Tab.Home);
                else if (panel != Panel.None) ClosePanel();
                else if (NewUi && !tkHome) tkHome = true;
                else if (AndroidSystem.Available) AskExit(); // ana ekranda geri: yanlışlıkla çıkılmasın
                else OpenPauseMenu();
            }
        }

        bool IsOverUI(Vector2 guiPoint)
        {
            foreach (var rect in uiRects)
                if (rect.Contains(guiPoint)) return true;
            return toolkit != null && toolkit.IsOverUi(guiPoint);
        }

        Vector2 GuiToScreen(Vector2 gui) => new Vector2(gui.x, Screen.height - gui.y);
        float PickRadius => (mobile ? 28f : 18f) * u;

        void UpdateHover(Event e)
        {
            if (e.type != EventType.Repaint) return;
            hoveredCity = null;
            hoverMouseGui = e.mousePosition;
            if (InMenu || modal != Modal.None || dragging || mobile || StationBusy) return; // dokunmatikte hover yok
            if (IsOverUI(e.mousePosition) || CityMapShown) return;
            world.TryPickCity(mapCamera.Camera, GuiToScreen(e.mousePosition), PickRadius, out hoveredCity);
        }

        void HandleMapInput(Event e)
        {
            if (InMenu || modal != Modal.None || StationBusy) return;
            Vector2 mouse = e.mousePosition;

            switch (e.type)
            {
                case EventType.MouseDown:
                    if (IsOverUI(mouse) || !MapAcceptsPointer(mouse)) return;
                    pointerOnMap = true;
                    dragging = false;
                    if (!multiTouch) suppressTap = false; // önceki pinch hareketinin kilidi yeni dokunuşu yutmasın
                    pointerButton = e.button;
                    pointerDownPos = lastPointerPos = mouse;
                    mapCamera.BeginDrag(); // süzülen harita parmağa yapışır
                    if (textFieldFocused) GUIUtility.keyboardControl = 0;
                    e.Use();
                    break;

                case EventType.MouseDrag:
                    if (!pointerOnMap) return;
                    if (multiTouch) { e.Use(); return; } // iki parmak: yakınlaştırma Update'te
                    if (!dragging && (mouse - pointerDownPos).sqrMagnitude > 36f * u * u) dragging = true;
                    if (dragging) mapCamera.DragPan(GuiToScreen(lastPointerPos), GuiToScreen(mouse));
                    lastPointerPos = mouse;
                    e.Use();
                    break;

                case EventType.MouseUp:
                    if (!pointerOnMap) return;
                    pointerOnMap = false;
                    mapCamera.EndDrag(); // bırakılan hızla süzülür
                    if (!dragging && !suppressTap)
                    {
                        if (pointerButton == 0) OnMapTap(mouse);
                        else if (pointerButton == 1) OnMapRightClick();
                    }
                    dragging = false;
                    if (!multiTouch) suppressTap = false;
                    e.Use();
                    break;

                case EventType.ScrollWheel:
                    if (IsOverUI(mouse) || !MapAcceptsPointer(mouse)) return;
                    // Web'de touchpad ve sıkıştırma Update'te tarayıcıdan okunur; burada yalnız fare tekerleği kalır.
                    Vector2 pixels = Vector2.zero;
                    WheelInput.Kind kind = WheelInput.BrowserClassifies
                        ? (WheelInput.LastWebKind == WheelInput.Kind.Mouse || WheelInput.LastWebKind == WheelInput.Kind.None ? WheelInput.Kind.Mouse : WheelInput.Kind.None)
                        : WheelInput.Classify(e, out pixels);
                    if (kind == WheelInput.Kind.Mouse) mapCamera.Zoom(Mathf.Clamp(e.delta.y, -6f, 6f) * 0.5f, GuiToScreen(mouse));
                    else if (kind != WheelInput.Kind.None) ApplyWheel(kind, pixels, mouse);
                    e.Use();
                    break;
            }
        }

        /// <summary>Touchpad: kaydırma haritayı parmak yönünde taşır; sıkıştırma imlecin olduğu yere yakınlaştırır.</summary>
        void ApplyWheel(WheelInput.Kind kind, Vector2 pixels, Vector2 guiPoint)
        {
            Vector2 at = GuiToScreen(guiPoint);
            if (kind == WheelInput.Kind.Touchpad)
                mapCamera.DragPan(at, at + new Vector2(-pixels.x, pixels.y)); // ekran y'si yukarı, tarayıcı y'si aşağı
            else if (kind == WheelInput.Kind.Pinch)
                mapCamera.Zoom(Mathf.Clamp(pixels.y, -60f, 60f) * 0.07f, at);
        }

        float lastTapTime = -10f;
        Vector2 lastTapPosition;

        /// <summary>Tek dokunuş/tık şehir veya hat seçer; aynı yere hızlı ikinci dokunuş oraya yakınlaşır.</summary>
        void OnMapTap(Vector2 guiPoint)
        {
            float now = Time.unscaledTime;
            bool second = now - lastTapTime < 0.32f && (guiPoint - lastTapPosition).sqrMagnitude < 28f * u * 28f * u;
            if (second)
            {
                lastTapTime = -10f;
                mapCamera.ZoomInAt(GuiToScreen(guiPoint));
                return;
            }
            lastTapTime = now;
            lastTapPosition = guiPoint;
            OnMapClick(guiPoint);
        }

        void OnMapClick(Vector2 guiPoint)
        {
            if (OnCityMapClick(guiPoint)) return; // şehir haritasında duraklar seçilir
            Vector2 screen = GuiToScreen(guiPoint);
            if (world.TryPickCity(mapCamera.Camera, screen, PickRadius, out CityData city))
            {
                OnCityClicked(city);
                return;
            }

            if (mode == Mode.Playing && panel != Panel.Planner &&
                world.TryPickRoute(mapCamera.Camera, screen, PickRadius * 0.6f, out RouteState route))
            {
                OpenRoutePanelNow(route, RouteTab.Price);
            }
        }

        void OnMapRightClick()
        {
            if (mode != Mode.Playing) return;
            if (panel == Panel.Planner && plannerOrigin != null)
            {
                plannerOrigin = plannerDestination = null;
                plannerQuoteValid = false;
            }
            else if (panel != Panel.None)
            {
                ClosePanel();
            }
        }

        void OnCityClicked(CityData city)
        {
            if (mode == Mode.NewGame)
            {
                SelectStartCity(city);
                return;
            }
            if (mode != Mode.Playing) return;

            if (panel == Panel.Planner) PlannerCityClicked(city);
            else EnterStationNow(city); // durağa gir
        }

        // ------------------------------------------------------------------ panel yönetimi

        void OpenPanelNow(Panel target)
        {
            if (mode != Mode.Playing) return;
            panel = panel == target ? Panel.None : target;
            if (panel == Panel.Finance) financeChartDirty = true;
        }

        void ClosePanel()
        {
            if (urbanPlanning) CloseUrbanPlanner();
            panel = Panel.None;
            plannerOrigin = plannerDestination = null;
            plannerQuoteValid = false;
            dealershipTargetRoute = null;
        }

        void ResetPanelState()
        {
            ClosePanel();
            selectedRoute = null;
            expandedBusId = null;
            MarkDataDirty();
        }

        // ------------------------------------------------------------------ harita etiketleri ve ipucu

        readonly List<Rect> placedLabels = new List<Rect>();
        readonly List<WorldRenderer.CityMarker> labelOrder = new List<WorldRenderer.CityMarker>();
        readonly Dictionary<string, float> labelWidths = new Dictionary<string, float>();
        UIStyles labelWidthStyles;
        static readonly GUIContent LabelContent = new GUIContent(string.Empty);

        /// <summary>
        /// Şehir adları: önce önemli şehirler (seçili, merkez, hat bağlantılı), sonra büyükten küçüğe. Başka bir
        /// adla çakışan ikincil ad çizilmez (ör. birbirine çok yakın Kocaeli ve Sakarya).
        /// </summary>
        void DrawCityLabels()
        {
            Camera cam = mapCamera.Camera;
            float distance = mapCamera.Distance;
            int tierLimit = distance < 22f ? 3 : distance < 38f ? 2 : distance < 62f ? 1 : 0;
            bool playing = mode == Mode.Playing;

            if (labelOrder.Count != world.Markers.Count)
            {
                labelOrder.Clear();
                labelOrder.AddRange(world.Markers);
                labelOrder.Sort((a, b) => a.City.MapTier.CompareTo(b.City.MapTier));
            }
            if (labelWidthStyles != s)
            {
                labelWidthStyles = s;
                labelWidths.Clear();
            }
            placedLabels.Clear();

            for (int pass = 0; pass < 2; pass++)
            {
                foreach (var marker in labelOrder)
                {
                    CityData city = marker.City;
                    bool important = city == hoveredCity || city == world.Origin || city == world.Destination ||
                                     city == world.Headquarters || (playing && connectedCityIds.Contains(city.Id));
                    if (important != (pass == 0)) continue;
                    if (city.MapTier > tierLimit && !important) continue;

                    Vector3 sp = cam.WorldToScreenPoint(world.LabelAnchor(marker, cam));
                    if (sp.z <= 0f) continue;
                    var p = new Vector2(sp.x, Screen.height - sp.y - 2f * u);
                    if (p.x < -100f * u || p.x > W + 100f * u || p.y < -40f * u || p.y > H + 40f * u) continue;
                    // Yeni arayüzde yalnız harita kartının içinde (kartın dışını arayüz kaplar)
                    if (NewUi && mode == Mode.Playing)
                    {
                        Rect card = MapCardRect;
                        if (p.y - 24f * u < card.y || p.y > card.yMax || p.x < card.x + 30f * u || p.x > card.xMax - 30f * u) continue;
                    }
                    else if (p.y - 24f * u < SafeTop + TopBarHeight || p.x < ContentLeft) continue;
                    if (NewUi && ToolkitCovers(new Vector2(p.x, p.y - 12f * u))) continue; // kartın üstündeki düğmelerin altında

                    bool bold = city.MapTier == 0 || important;
                    GUIStyle style = bold ? s.MapLabelBold : s.MapLabel;
                    float width = LabelWidth(city, style, bold);
                    // Şehrin kendine özgü ikonu adın solunda; ikisi birlikte işaretin üstünde ortalanır.
                    bool hasIcon = UICityIcons.Has(city);
                    float icon = hasIcon ? (bold ? 22f : 18f) * u : 0f, gap = hasIcon ? 4f * u : 0f;
                    float left = p.x - (icon + gap + width) * 0.5f;
                    var box = new Rect(left - 3f * u, p.y - 24f * u, icon + gap + width + 6f * u, 22f * u);
                    if (!important && OverlapsPlacedLabel(box)) continue;
                    placedLabels.Add(box);

                    float textCenter = left + icon + gap + width * 0.5f;
                    var rect = new Rect(textCenter - 90f * u, p.y - 24f * u, 180f * u, 22f * u);
                    bool locked = playing && !session.Progression.IsRegionUnlocked(city.Region);
                    if (hasIcon)
                    {
                        Color tint = GUI.color;
                        if (locked) GUI.color = new Color(1f, 1f, 1f, 0.55f);
                        UICityIcons.Draw(new Rect(left, p.y - 24f * u + (22f * u - icon) * 0.5f, icon, icon), city);
                        GUI.color = tint;
                    }
                    // Beyaz hale: adın dört yanına kaydırılmış açık kopya (açık zeminde de, hatların üstünde de okunur)
                    GUIStyle halo = bold ? s.MapLabelBoldShadow : s.MapLabelShadow;
                    Color haloTint = GUI.contentColor;
                    if (locked) GUI.contentColor = new Color(1f, 1f, 1f, 0.5f);
                    GUI.Label(new Rect(rect.x + u, rect.y, rect.width, rect.height), city.DisplayName, halo);
                    GUI.Label(new Rect(rect.x - u, rect.y, rect.width, rect.height), city.DisplayName, halo);
                    GUI.Label(new Rect(rect.x, rect.y + u, rect.width, rect.height), city.DisplayName, halo);
                    GUI.Label(new Rect(rect.x, rect.y - u, rect.width, rect.height), city.DisplayName, halo);
                    GUI.contentColor = haloTint;
                    Color previous = GUI.contentColor;
                    if (locked) GUI.contentColor = new Color(1f, 1f, 1f, 0.5f);
                    GUI.Label(rect, city.DisplayName, style);
                    GUI.contentColor = previous;
                }
            }
        }

        float LabelWidth(CityData city, GUIStyle style, bool bold)
        {
            string key = bold ? "b:" + city.Id : city.Id;
            if (labelWidths.TryGetValue(key, out float width)) return width;
            LabelContent.text = city.DisplayName;
            width = style.CalcSize(LabelContent).x;
            labelWidths[key] = width;
            return width;
        }

        bool OverlapsPlacedLabel(Rect box)
        {
            foreach (var placed in placedLabels)
                if (placed.Overlaps(box)) return true;
            return false;
        }

        void DrawTooltip()
        {
            if (hoveredCity == null || InMenu) return;
            CityData city = hoveredCity;

            var lines = new List<(string text, GUIStyle style, Color color)>
            {
                (city.DisplayName, s.Bold, UIStyles.Text),
                ($"{city.Region.DisplayName} · nüfus {Fmt.Population(city.Population)}", s.Small, UIStyles.DimText)
            };
            string famousFor = UICityIcons.Description(city);
            if (!string.IsNullOrEmpty(famousFor)) lines.Insert(1, (famousFor, s.Small, UIStyles.Gold));

            if (mode == Mode.Playing)
            {
                int routes = 0;
                foreach (var route in session.Routes.Routes)
                    if (route.cityAId == city.Id || route.cityBId == city.Id) routes++;
                if (routes > 0) lines.Add(($"{routes} hattınız var", s.Small, UIStyles.Green));

                if (!session.Progression.IsRegionUnlocked(city.Region))
                    lines.Add(("Kilitli bölge — Bölgeler (B) panelinden lisans alın", s.Small, UIStyles.Orange));
                else if (panel == Panel.Planner && plannerOrigin != null && plannerOrigin != city)
                    lines.Add(($"Tıkla: varış olarak seç · {Fmt.Km(session.World.GetRoadDistanceKm(plannerOrigin, city))}", s.Small, UIStyles.Blue));
                else
                    lines.Add(("Tıkla: durağa gir", s.Small, UIStyles.Blue));
            }
            else if (mode == Mode.NewGame)
            {
                lines.Add(("Tıkla: merkez ofis olarak seç", s.Small, UIStyles.Blue));
            }

            Vector2 mouse = Event.current.mousePosition;
            float line = 21f * u;
            float height = 14f * u + lines.Count * line;
            bool hasIcon = UICityIcons.Has(city);
            float textLeft = hasIcon ? 52f * u : 10f * u;
            var rect = new Rect(mouse.x + 18f * u, mouse.y + 14f * u, (hasIcon ? 372f : 330f) * u, Mathf.Max(height, hasIcon ? 56f * u : 0f));
            if (rect.xMax > W) rect.x = mouse.x - rect.width - 12f * u;
            if (rect.yMax > H) rect.y = mouse.y - rect.height - 12f * u;

            GUI.Box(rect, GUIContent.none, s.Tooltip);
            if (hasIcon) UICityIcons.Draw(new Rect(rect.x + 10f * u, rect.y + 10f * u, 34f * u, 34f * u), city);
            UIIcons.Draw(new Rect(rect.xMax - 32f * u, rect.y + 8f * u, 22f * u, 22f * u), UIIcons.Flag(city.Region.Id));
            for (int i = 0; i < lines.Count; i++)
            {
                Color previous = GUI.contentColor;
                GUI.contentColor = lines[i].color;
                GUI.Label(new Rect(rect.x + textLeft, rect.y + 7f * u + i * line, rect.width - textLeft - 40f * u, line), lines[i].text, lines[i].style);
                GUI.contentColor = previous;
            }
        }

        // ------------------------------------------------------------------ çizim yardımcıları

        static void DrawRect(Rect rect, Color color)
        {
            Color previous = GUI.color;
            GUI.color = color;
            GUI.DrawTexture(rect, Texture2D.whiteTexture);
            GUI.color = previous;
        }

        /// <summary>Yuvarlak uçlu ilerleme çubuğu; dolu kısım en az çubuğun yüksekliği kadardır (küçük değer = nokta).</summary>
        void DrawBar(Rect rect, float value01, Color color)
        {
            Pill(rect, new Color(1f, 1f, 1f, 0.12f));
            float value = Mathf.Clamp01(value01);
            if (value > 0f) Pill(new Rect(rect.x, rect.y, Mathf.Max(rect.height, rect.width * value), rect.height), color);
        }

        void Pill(Rect rect, Color color)
        {
            Color previous = GUI.backgroundColor;
            GUI.backgroundColor = color;
            GUI.Box(rect, GUIContent.none, s.Bar);
            GUI.backgroundColor = previous;
        }

        /// <summary>Düzen içinde şehrin kendine özgü ikonu (yoksa yer ayırmaz).</summary>
        void LayoutCityIcon(CityData city, float size, float topPadding = 0f)
        {
            if (!UICityIcons.Has(city)) return;
            Rect rect = GUILayoutUtility.GetRect(size * u, (size + topPadding) * u, Wd(size), Ht(size + topPadding));
            UICityIcons.Draw(new Rect(rect.x, rect.y + topPadding * u, size * u, size * u), city);
        }

        /// <summary>Renkli daire (bildirimlerin başındaki nokta).</summary>
        void DrawDot(Vector2 center, float radius, Color color)
        {
            Color previous = GUI.backgroundColor;
            GUI.backgroundColor = color;
            GUI.Box(new Rect(center.x - radius, center.y - radius, radius * 2f, radius * 2f), GUIContent.none, s.Dot);
            GUI.backgroundColor = previous;
        }

        /// <summary>Düzen içinde yatay ilerleme çubuğu.</summary>
        void LayoutBar(float value01, Color color, float height = 8f, float width = -1f, float topPadding = 0f)
        {
            if (topPadding > 0f) GUILayout.BeginVertical();
            if (topPadding > 0f) Sp(topPadding);
            Rect rect = width > 0f
                ? GUILayoutUtility.GetRect(width * u, height * u, Wd(width), Ht(height))
                : GUILayoutUtility.GetRect(10f, height * u, GUILayout.ExpandWidth(true), Ht(height));
            if (Event.current.type == EventType.Repaint) DrawBar(rect, value01, color);
            if (topPadding > 0f) GUILayout.EndVertical();
        }

        void Divider()
        {
            Sp(4f);
            Rect rect = GUILayoutUtility.GetRect(10f, 1f, GUILayout.ExpandWidth(true), GUILayout.Height(Mathf.Max(1f, u)));
            if (Event.current.type == EventType.Repaint) DrawRect(rect, new Color(1f, 1f, 1f, 0.1f));
            Sp(4f);
        }

        static void ColorLabel(string text, Color color, GUIStyle style, params GUILayoutOption[] options)
        {
            Color previous = GUI.contentColor;
            GUI.contentColor = color;
            GUILayout.Label(text, style, options);
            GUI.contentColor = previous;
        }

        /// <summary>Anahtar–değer satırı: solda (isteğe bağlı ikon ve) soluk etiket, sağda kalın değer.</summary>
        void KeyValue(string key, string value, Color? color = null, UIIcon? icon = null)
        {
            GUILayout.BeginHorizontal();
            if (icon.HasValue)
            {
                LayoutIcon(icon.Value, 16f, 3f);
                Sp(4f);
            }
            GUILayout.Label(key, s.Dim);
            GUILayout.FlexibleSpace();
            ColorLabel(value, color ?? UIStyles.Text, s.Bold);
            GUILayout.EndHorizontal();
        }

        bool PanelHeader(string title, string subtitle = null)
        {
            GUILayout.BeginHorizontal();
            GUILayout.Label(title, s.H1);
            GUILayout.FlexibleSpace();
            bool close = GUILayout.Button("×", s.Button, Wd(phone ? 52f : 38f), Ht(phone ? 46f : 36f));
            GUILayout.EndHorizontal();
            if (!string.IsNullOrEmpty(subtitle)) GUILayout.Label(subtitle, s.Dim);
            Divider();
            if (close) Defer(ClosePanel);
            return close;
        }

        /// <summary>GUI.enabled'ı geçici olarak koşula bağlar (üst seviyedeki kilit korunur).</summary>
        bool EnabledButton(bool enabled, string text, GUIStyle style, params GUILayoutOption[] options)
        {
            bool previous = GUI.enabled;
            GUI.enabled = previous && enabled;
            bool clicked = GUILayout.Button(text, style, options);
            GUI.enabled = previous;
            return clicked && enabled;
        }

        string RouteName(RouteState route)
        {
            if (route.IsUrban) return $"{route.urbanNameA} – {route.urbanNameB}"; // dolmuş hattı: uç duraklar
            CityData a = session.World.GetCity(route.cityAId);
            CityData b = session.World.GetCity(route.cityBId);
            return $"{(a != null ? a.DisplayName : route.cityAId)} – {(b != null ? b.DisplayName : route.cityBId)}";
        }

        GUIStyle InsightBadge(InsightSeverity severity) => severity switch
        {
            InsightSeverity.Critical => s.BadgeDanger,
            InsightSeverity.Warning => s.BadgeWarning,
            _ => s.BadgeSuccess
        };

        static string InsightTag(InsightSeverity severity) => severity switch
        {
            InsightSeverity.Critical => "Kritik",
            InsightSeverity.Warning => "Dikkat",
            _ => "İyi"
        };

        static Color InsightColor(InsightSeverity severity) => severity switch
        {
            InsightSeverity.Critical => UIStyles.Red,
            InsightSeverity.Warning => UIStyles.Orange,
            _ => UIStyles.Green
        };

        static string SegmentName(BusSegment segment) => segment switch
        {
            BusSegment.Minibus => "Dolmuş",
            BusSegment.CityBus => "Şehir otobüsü",
            BusSegment.Midibus => "Midibüs",
            BusSegment.StandardCoach => "Şehirlerarası",
            BusSegment.ComfortCoach => "Konfor",
            BusSegment.LuxuryCoach => "Lüks VIP 2+1",
            BusSegment.DoubleDecker => "Çift Katlı",
            BusSegment.Service => "Servis aracı",
            _ => segment.ToString()
        };
    }
}
