using System.Collections.Generic;
using BusTycoon.Data;
using BusTycoon.Urban;
using UnityEngine;
using UnityEngine.Networking;
using UnityEngine.Rendering;

namespace BusTycoon.Game
{
    /// <summary>
    /// Şehir içi harita: seçili şehrin gerçek sokak haritası (StreamingAssets/Cities, Tools/build_city.py), durakları ve
    /// ünlü mekânları. Ülke haritasından uzakta, kendi ölçeğinde bir düzlemdir (1 birim = 100 m); kamera şehir
    /// görünümüne geçince bu alana atlar (<see cref="MapCamera.SetArea"/>).
    /// <list type="bullet">
    /// <item>Harita dokusu ve şehir verisi (durak, mekân, yol ağı) arka planda iner; hazır olunca <see cref="Ready"/>.</item>
    /// <item>Durak ve mekân işaretleri tek örgüde (MapSprites); boyları kamera uzaklığıyla ölçeklenir (ekranda hep aynı boy).</item>
    /// <item>Dosya inemezse <see cref="Failed"/>: oyun ülke haritasıyla devam eder.</item>
    /// </list>
    /// </summary>
    public sealed class CityView : MonoBehaviour
    {
        /// <summary>Şehir haritasının dünyadaki yeri: ülke haritasından (±150 birim) çok uzakta, kamera ikisini birlikte görmez.</summary>
        public static readonly Vector3 Origin = new Vector3(5000f, 0f, 0f);
        /// <summary>1 birim = 100 m.</summary>
        public const float UnitsPerMeter = 0.01f;
        /// <summary>En yakın kamera uzaklığı (~200 m'lik görüş: mekân maketleri seçilir).</summary>
        public const float MinCameraDistance = 2.5f;

        static readonly Color StopFill = new Color(0.945f, 0.957f, 0.961f);       // #F1F4F5
        static readonly Color StopRing = new Color(0.039f, 0.082f, 0.106f);       // #0A151B
        static readonly Color MajorStopFill = new Color(0.961f, 0.769f, 0.318f);  // altın: ilçe merkezleri
        static readonly Color LandmarkFill = new Color(0.62f, 0.67f, 0.69f);      // mat gri (maket rengi)
        static readonly Color LandmarkRing = new Color(0.16f, 0.2f, 0.22f);
        // Piksel görünüm (Steam): krem duraklar, koyu kahve kenar; hatların altında aynı kahve kontur
        static readonly Color PixelStopFill = new Color(1f, 0.973f, 0.91f);        // #FFF8E8
        static readonly Color PixelMajorStopFill = new Color(0.957f, 0.714f, 0.243f); // #F4B63E
        static readonly Color PixelInk = new Color(0.227f, 0.165f, 0.118f);         // #3A2A1E

        MapCamera mapCamera;
        StreamingImage imageLoad, duskLoad;
        UnityWebRequest dataRequest;
        string loadingCityId;
        Texture2D texture, duskTexture;
        Material material;
        GameObject plane;
        Mesh planeMesh;
        MapSprites stopSprites, landmarkSprites, lineSprites, vehicleSprites;
        // Ünlü mekân maketleri: yakınlaşınca belirir (uzakta yerine gri nokta)
        GameObject maquettes;
        Mesh maquetteMesh;
        Material maquetteMaterial;
        MeshRenderer maquetteRenderer;
        static readonly int FadeId = Shader.PropertyToID("_Fade");
        /// <summary>Maketlerin görünmeye başladığı ve tam göründüğü kamera uzaklığı (birim; 1 = 100 m).</summary>
        public const float MaquetteFar = 34f, MaquetteNear = 24f;
        /// <summary>Maketlerin şu anki görünürlüğü (0 gizli … 1 tam).</summary>
        public float MaquetteFade { get; private set; }

        // Dolmuşlar: küçük 3D araçlar, tek örgüde (her kare yeniden yerleştirilir); ekranda hep aynı boyda
        Mesh vehicleMesh;
        Material vehicleMaterial;
        MeshRenderer vehicleRenderer;
        readonly List<Vector3> vehicleVertices = new List<Vector3>();
        readonly List<Vector3> vehicleNormals = new List<Vector3>();
        readonly List<Color> vehicleColors = new List<Color>();
        readonly List<int> vehicleTriangles = new List<int>();
        readonly List<Vector3> templateVertices = new List<Vector3>();
        readonly List<Vector3> templateNormals = new List<Vector3>();
        readonly List<Color> templateColors = new List<Color>();
        readonly List<int> templateTriangles = new List<int>();
        int templateBody, vehicleMeshCount = -1;
        /// <summary>Dolmuş tavanının kalıptaki köşeleri ve rengi (şirket rengi; yoksa açık gri, hat renginden ayrılsın).</summary>
        readonly List<int> templateRoof = new List<int>();
        static readonly Color DefaultRoofColor = new Color(0.93f, 0.94f, 0.93f);
        Color roofColor = DefaultRoofColor;
        /// <summary>Haritada çizilen dolmuş sayısı (3D).</summary>
        public int VehicleModelCount { get; private set; }
        float spriteDistance = -1f;
        bool visible, linesDirty = true;

        /// <summary>Haritadaki bir hat: güzergâh noktaları (dünya), rengi ve üstündeki araç sayısı.</summary>
        sealed class Line
        {
            public string Id;
            public readonly List<Vector3> Points = new List<Vector3>();
            public float[] Cumulative;
            public Color Color;
            public int Vehicles;
            public bool Preview;
        }

        readonly Dictionary<string, Line> lines = new Dictionary<string, Line>();
        readonly List<int> pathBuffer = new List<int>();
        Line preview;
        UrbanStop previewOrigin, previewDestination;
        static readonly Color PreviewColor = new Color(0.961f, 0.769f, 0.318f, 0.95f);

        public CityData City { get; private set; }
        public UrbanMap Map { get; private set; }
        /// <summary>Harita ve veri hazır, çizilebilir.</summary>
        public bool Ready => Map != null && plane != null;
        /// <summary>Son yükleme başarısız (dosya yok ya da bozuk).</summary>
        public bool Failed { get; private set; }
        public bool Loading => loadingCityId != null;
        /// <summary>Haritanın dünyadaki alanı (XZ).</summary>
        public Rect WorldBounds { get; private set; }
        public bool Visible => visible;

        public void Init(MapCamera camera)
        {
            mapCamera = camera;
            lineSprites = new MapSprites("CityLines", transform, 0);
            landmarkSprites = new MapSprites("CityLandmarks", transform, 1);
            stopSprites = new MapSprites("CityStops", transform, 2);
            vehicleSprites = new MapSprites("CityVehicles", transform, 3);
            InitVehicleModels();
            SetVisible(false);
        }

        void InitVehicleModels()
        {
            Shader shader = Resources.Load<Shader>(DefaultContent.MaquetteShaderResourcePath);
            if (shader == null) shader = Shader.Find("BusTycoon/Maquette");
            if (shader == null || !shader.isSupported) return; // yoksa dolmuşlar düz kapsül olarak çizilir
            if (!DolmusTemplate()) LandmarkModels.Minibus(templateVertices, templateNormals, templateColors, templateTriangles, out templateBody);
            vehicleMaterial = new Material(shader) { name = "CityVehicles" };
            vehicleMaterial.SetColor("_Color", Color.white);
            vehicleMaterial.SetFloat(FadeId, 1f);
            vehicleMesh = new Mesh { name = "CityVehicles" };
            var go = new GameObject("CityVehicleModels");
            go.transform.SetParent(transform, false);
            go.AddComponent<MeshFilter>().sharedMesh = vehicleMesh;
            vehicleRenderer = go.AddComponent<MeshRenderer>();
            vehicleRenderer.sharedMaterial = vehicleMaterial;
            vehicleRenderer.shadowCastingMode = ShadowCastingMode.Off;
            vehicleRenderer.receiveShadows = false;
            vehicleRenderer.enabled = false;
        }

        /// <summary>
        /// Dolmuş kalıbı SketchUp modelinden (VehicleMeshes, KARTAL_M16): birim boya indirgenir (+z ileri, taban y=0),
        /// yukarıdan okunsun diye biraz geniş. Gövdenin yanları başta (hat rengine boyanır); tavan açık renk, şerit beyaz:
        /// yukarıdan bakınca araç aynı renkteki hat çizgisinin üstünde seçilir.
        /// </summary>
        bool DolmusTemplate()
        {
            VehicleMeshes.Model model = VehicleMeshes.Get("KARTAL_M16");
            if (model == null) return false;
            float s = 1f / Mathf.Max(model.Bounds.size.z, 0.01f), sx = s * 1.2f;
            var inverse = new Vector3(1f / sx, 1f / s, 1f / s);
            int count = model.Positions.Length;
            var order = new List<int>(count);
            var isRoof = new bool[count];
            for (int i = 0; i < model.BodyVertexCount; i++)
                isRoof[i] = model.Normals[i].y > 0.75f && model.Positions[i].y > model.Bounds.max.y * 0.5f;
            for (int i = 0; i < model.BodyVertexCount; i++) if (!isRoof[i]) order.Add(i);
            int sides = order.Count;
            for (int i = 0; i < count; i++) if (i >= model.BodyVertexCount || isRoof[i]) order.Add(i);
            var remap = new int[count];
            foreach (int i in order)
            {
                remap[i] = templateVertices.Count;
                Vector3 p = model.Positions[i];
                templateVertices.Add(new Vector3(p.x * sx, p.y * s, (p.z - model.Bounds.center.z) * s));
                templateNormals.Add(Vector3.Scale(model.Normals[i], inverse).normalized);
                if (isRoof[i]) templateRoof.Add(templateColors.Count);
                templateColors.Add(isRoof[i] ? roofColor : VehicleMeshes.SlotColor(model.Slots[i]));
            }
            foreach (int t in model.Triangles) templateTriangles.Add(remap[t]);
            templateBody = sides;
            return true;
        }

        /// <summary>Dolmuşların tavan rengi (şirket rengi, görünüm paketi). null: açık gri.</summary>
        public void SetRoofColor(Color? color)
        {
            roofColor = color ?? DefaultRoofColor;
            foreach (int i in templateRoof) templateColors[i] = roofColor;
        }

        public static bool Supports(CityData city) => city != null && UrbanCatalog.Has(city.Id);

        /// <summary>Şehri yükler (zaten yüklüyse ya da yükleniyorsa bir şey yapmaz).</summary>
        public void Load(CityData city)
        {
            if (!Supports(city)) return;
            if (City == city && (Ready || Loading)) return;
            Unload();
            City = city;
            Failed = false;
            loadingCityId = city.Id;
            if (ArtStyle.Pixel)
            {
                // Piksel harita: gündüz ve akşam dokusu (Tools/build_pixel_city.py); oyun saatine göre karışır
                imageLoad = new StreamingImage(UrbanCatalog.PixelFilePath(city.Id, "day.png"), "PixelMap " + city.Id, 0);
                duskLoad = new StreamingImage(UrbanCatalog.PixelFilePath(city.Id, "dusk.png"), "PixelMapDusk " + city.Id, 0);
            }
            else
            {
                imageLoad = new StreamingImage(UrbanCatalog.FilePath(city.Id, "map.jpg"), "CityMap " + city.Id, 8);
            }
            dataRequest = UnityWebRequest.Get(StreamingImage.Root + "/" + UrbanCatalog.FilePath(city.Id, "city.bytes"));
            dataRequest.SendWebRequest();
        }

        void Unload()
        {
            imageLoad?.Cancel();
            imageLoad = null;
            duskLoad?.Cancel();
            duskLoad = null;
            dataRequest?.Dispose();
            dataRequest = null;
            loadingCityId = null;
            Map = null;
            if (plane != null) Destroy(plane);
            if (planeMesh != null) Destroy(planeMesh);
            if (maquettes != null) Destroy(maquettes);
            if (maquetteMesh != null) Destroy(maquetteMesh);
            if (maquetteMaterial != null) Destroy(maquetteMaterial);
            maquettes = null;
            maquetteMesh = null;
            maquetteMaterial = null;
            maquetteRenderer = null;
            MaquetteFade = 0f;
            if (material != null) Destroy(material);
            WebImage.Release(texture); // tarayıcıda çözüldüyse WebGL dokusu da silinir
            WebImage.Release(duskTexture);
            plane = null;
            planeMesh = null;
            material = null;
            texture = null;
            duskTexture = null;
            foreach (MapSprites sprites in new[] { stopSprites, landmarkSprites, lineSprites, vehicleSprites })
            {
                sprites?.Clear();
                sprites?.Apply(0f);
            }
            lines.Clear();
            LinesVersion++;
            if (vehicleMesh != null)
            {
                vehicleMesh.Clear();
                vehicleMeshCount = 0;
                VehicleModelCount = 0;
            }
            preview = null;
            previewOrigin = previewDestination = null;
            spriteDistance = -1f;
        }

        public void SetVisible(bool show)
        {
            visible = show;
            if (plane != null) plane.SetActive(show);
            foreach (MapSprites sprites in new[] { stopSprites, landmarkSprites, lineSprites, vehicleSprites })
                if (sprites != null) sprites.Renderer.enabled = show;
            if (vehicleRenderer != null) vehicleRenderer.enabled = show;
            UpdateMaquettes();
        }

        /// <summary>Maketler kamera yakınlaştıkça belirir; tam görününce mekânların gri noktaları gizlenir.</summary>
        void UpdateMaquettes()
        {
            float fade = visible && Ready && mapCamera != null
                ? Mathf.Clamp01(Mathf.InverseLerp(MaquetteFar, MaquetteNear, mapCamera.Distance))
                : 0f;
            MaquetteFade = maquetteRenderer != null ? fade : 0f;
            if (maquetteRenderer != null)
            {
                maquetteRenderer.enabled = fade > 0.01f;
                maquetteMaterial.SetFloat(FadeId, fade);
            }
            if (landmarkSprites != null) landmarkSprites.Renderer.enabled = visible && MaquetteFade < 0.6f;
        }

        void Update()
        {
            if (loadingCityId != null) PollLoad();
            if (!Ready || !visible || mapCamera == null) return;
            float distance = mapCamera.Distance;
            UpdateMaquettes();
            if (linesDirty || spriteDistance < 0f || Mathf.Abs(distance - spriteDistance) > spriteDistance * 0.03f) RebuildSprites(distance);
            UpdateVehicles(distance);
        }

        void PollLoad()
        {
            bool imageDone = imageLoad == null || imageLoad.Poll();
            bool duskDone = duskLoad == null || duskLoad.Poll();
            bool dataDone = dataRequest == null || dataRequest.isDone;
            if (!imageDone || !duskDone || !dataDone) return;

            UrbanMap map = null;
            if (dataRequest != null && dataRequest.result == UnityWebRequest.Result.Success)
            {
                try
                {
                    map = UrbanMap.Read(City.Id, dataRequest.downloadHandler.data);
                }
                catch (System.Exception e)
                {
                    Debug.LogWarning($"[Bus Tycoon] Şehir verisi okunamadı ({City.Id}): {e.Message}");
                }
            }
            texture = imageLoad != null ? imageLoad.Texture : null;
            duskTexture = duskLoad != null ? duskLoad.Texture : null; // yoksa gündüz haritası akşam da kullanılır
            dataRequest?.Dispose();
            dataRequest = null;
            imageLoad = null;
            duskLoad = null;
            loadingCityId = null;

            if (map == null || texture == null)
            {
                Failed = true;
                WebImage.Release(texture);
                WebImage.Release(duskTexture);
                texture = null;
                duskTexture = null;
                Debug.LogWarning($"[Bus Tycoon] Şehir haritası yüklenemedi: {City.Id}");
                return;
            }
            Map = map;
            BuildPlane();
            BuildMaquettes();
            SetVisible(visible);
        }

        void BuildMaquettes()
        {
            if (Map.Landmarks.Count == 0) return;
            Shader shader = Resources.Load<Shader>(DefaultContent.MaquetteShaderResourcePath);
            if (shader == null) shader = Shader.Find("BusTycoon/Maquette");
            if (shader == null || !shader.isSupported) return; // maket yoksa uzaktaki gri noktalar kalır
            maquetteMesh = LandmarkModels.Build(Map.Landmarks, ToWorld, UnitsPerMeter);
            maquetteMaterial = new Material(shader) { name = "Maquette" };
            maquettes = new GameObject("LandmarkMaquettes");
            maquettes.transform.SetParent(transform, false);
            maquettes.AddComponent<MeshFilter>().sharedMesh = maquetteMesh;
            maquetteRenderer = maquettes.AddComponent<MeshRenderer>();
            maquetteRenderer.sharedMaterial = maquetteMaterial;
            maquetteRenderer.shadowCastingMode = ShadowCastingMode.Off;
            maquetteRenderer.receiveShadows = false;
            maquetteRenderer.enabled = false;
        }

        void BuildPlane()
        {
            Rect m = Map.Bounds;
            Vector3 a = ToWorld(new Vector2(m.xMin, m.yMin)), b = ToWorld(new Vector2(m.xMax, m.yMax));
            WorldBounds = Rect.MinMaxRect(a.x, a.z, b.x, b.z);

            planeMesh = new Mesh { name = "CityMap" };
            planeMesh.vertices = new[]
            {
                new Vector3(a.x, 0f, a.z), new Vector3(b.x, 0f, a.z), new Vector3(b.x, 0f, b.z), new Vector3(a.x, 0f, b.z)
            };
            // Doku: v=0 resmin altı (güney), v=1 üstü (kuzey) — build_city.py'nin resmiyle aynı yön
            planeMesh.uv = new[] { new Vector2(0f, 0f), new Vector2(1f, 0f), new Vector2(1f, 1f), new Vector2(0f, 1f) };
            planeMesh.triangles = new[] { 0, 3, 2, 0, 2, 1 };
            planeMesh.RecalculateNormals();
            planeMesh.RecalculateBounds();

            bool pixel = ArtStyle.Pixel;
            Shader shader = Resources.Load<Shader>(pixel ? DefaultContent.PixelMapShaderResourcePath : DefaultContent.CityMapShaderResourcePath);
            if (shader == null) shader = Shader.Find(pixel ? "BusTycoon/PixelMap" : "BusTycoon/CityMap");
            material = shader != null && shader.isSupported ? new Material(shader) : MaterialFactory.CreateUnlitTexture(texture);
            material.name = "CityMap";
            material.mainTexture = texture;
            if (pixel)
            {
                // Piksel harita keskin kalsın (mipmap'ler uzaklaşınca kırpışmayı önler)
                texture.filterMode = FilterMode.Point;
                texture.anisoLevel = 0;
                if (duskTexture != null)
                {
                    duskTexture.filterMode = FilterMode.Point;
                    duskTexture.anisoLevel = 0;
                }
                if (material.HasProperty("_DuskTex")) material.SetTexture("_DuskTex", duskTexture != null ? duskTexture : texture);
            }

            plane = new GameObject("CityMap");
            plane.transform.SetParent(transform, false);
            plane.AddComponent<MeshFilter>().sharedMesh = planeMesh;
            var renderer = plane.AddComponent<MeshRenderer>();
            renderer.sharedMaterial = material;
            renderer.shadowCastingMode = ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            spriteDistance = -1f;
        }

        /// <summary>İşaretler kamera uzaklığıyla ölçeklenir: ekranda hep yaklaşık aynı boyda.</summary>
        void RebuildSprites(float distance)
        {
            spriteDistance = distance;
            linesDirty = false;
            float unit = distance * 0.0105f; // ~7 piksellik daire (masaüstü)
            bool pixel = ArtStyle.Pixel;
            stopSprites.Clear();
            foreach (UrbanStop stop in Map.Stops)
            {
                bool major = stop.Weight >= 0.75f;
                bool picked = stop == previewOrigin || stop == previewDestination;
                float radius = unit * (picked ? 1.6f : Mathf.Lerp(0.75f, 1.15f, stop.Weight));
                Color fill = picked ? PreviewColor : major ? (pixel ? PixelMajorStopFill : MajorStopFill) : pixel ? PixelStopFill : StopFill;
                stopSprites.AddCircle(ToWorld(stop.Position) + Vector3.up * 0.02f, radius, fill, pixel ? PixelInk : StopRing, picked ? 0.7f : 0.62f);
            }
            stopSprites.Apply(unit * 2f);

            // Hatlar: güzergâh boyunca uç uca kapsüller (yuvarlak uçlar köşeleri kapatır); önizleme en üstte.
            // Piksel görünümde hat biraz kalın ve altında koyu kahve kontur (piksel haritada seçilsin).
            lineSprites.Clear();
            float width = unit * (pixel ? 0.8f : 0.55f); // ince çizgi: sokaklar ve duraklar seçilsin
            if (pixel)
            {
                foreach (Line line in lines.Values) AddLine(line, width * 1.9f, PixelInk);
                if (preview != null) AddLine(preview, width * 1.15f * 1.9f, PixelInk);
            }
            foreach (Line line in lines.Values) AddLine(line, width, line.Color);
            if (preview != null) AddLine(preview, width * 1.15f, preview.Color);
            lineSprites.Apply(width * 4f);

            landmarkSprites.Clear();
            foreach (UrbanLandmark landmark in Map.Landmarks)
                landmarkSprites.AddCircle(ToWorld(landmark.Position) + Vector3.up * 0.01f, unit * 0.8f, LandmarkFill, LandmarkRing, 0.55f);
            landmarkSprites.Apply(unit * 2f);
        }

        void AddLine(Line line, float width, Color color)
        {
            var points = line.Points;
            if (points.Count < 2) return;
            float minStep = width * 0.6f; // çok sık noktalar seyreltilir (uzakta yüzlerce kapsül olmasın)
            Vector3 from = points[0];
            for (int i = 1; i < points.Count; i++)
            {
                Vector3 to = points[i];
                float length = Vector3.Distance(from, to);
                if (length < minStep && i < points.Count - 1) continue;
                if (length < 1e-4f) continue;
                lineSprites.AddCapsule((from + to) * 0.5f + Vector3.up * 0.015f, to - from, length + width, width, color, color, 1f);
                from = to;
            }
        }

        // ------------------------------------------------------------------ hatlar ve araçlar

        /// <summary>Hat güzergâhı: uç durakların konumuna (metre) en yakın duraklar arasında en kısa yol.</summary>
        bool BuildPath(Vector2 a, Vector2 b, List<Vector3> points)
        {
            points.Clear();
            UrbanStop from = UrbanPlanner.NearestStop(Map, a), to = UrbanPlanner.NearestStop(Map, b);
            if (from == null || to == null || !Map.FindPath(from.Node, to.Node, pathBuffer, out _)) return false;
            foreach (int node in pathBuffer) points.Add(ToWorld(Map.NodePosition(node)));
            return points.Count >= 2;
        }

        static float[] Cumulative(List<Vector3> points)
        {
            var result = new float[points.Count];
            for (int i = 1; i < points.Count; i++) result[i] = result[i - 1] + Vector3.Distance(points[i - 1], points[i]);
            return result;
        }

        /// <summary>
        /// Şehrin hatlarını eşitler (kimlik, uçlar, renk, araç sayısı). Yeni hatların güzergâhı bir kez hesaplanır;
        /// kapanan hatlar silinir. Çağıran yalnız hat/filo değişince çağırır.
        /// </summary>
        public void SetRoutes(IReadOnlyList<(string id, Vector2 a, Vector2 b, Color color, int vehicles)> routes)
        {
            if (!Ready) return;
            var alive = new HashSet<string>();
            foreach (var route in routes)
            {
                alive.Add(route.id);
                if (!lines.TryGetValue(route.id, out Line line))
                {
                    line = new Line { Id = route.id };
                    if (!BuildPath(route.a, route.b, line.Points)) continue;
                    line.Cumulative = Cumulative(line.Points);
                    lines[route.id] = line;
                }
                line.Color = route.color;
                line.Vehicles = route.vehicles;
            }
            var stale = new List<string>();
            foreach (string id in lines.Keys) if (!alive.Contains(id)) stale.Add(id);
            foreach (string id in stale) lines.Remove(id);
            linesDirty = true;
            LinesVersion++;
        }

        /// <summary>Planlayıcı önizlemesi: seçilen duraklar ve (varsa) güzergâh. null: önizleme yok.</summary>
        public void SetPreview(UrbanStop origin, UrbanStop destination, IReadOnlyList<int> path)
        {
            previewOrigin = origin;
            previewDestination = destination;
            preview = null;
            if (Ready && path != null && path.Count >= 2)
            {
                preview = new Line { Id = "preview", Color = PreviewColor, Preview = true };
                foreach (int node in path) preview.Points.Add(ToWorld(Map.NodePosition(node)));
                preview.Cumulative = Cumulative(preview.Points);
            }
            linesDirty = true;
        }

        public int LineCount => lines.Count;
        /// <summary>Oyun duraklatılınca dolmuşlar da durur.</summary>
        public bool Paused { get; set; }
        float animationTime;

        /// <summary>Dolmuşlar hat boyunca gidip gelir (görsel; hızı gerçek sefer süresinden bağımsız, akıcı).</summary>
        void UpdateVehicles(float distance)
        {
            vehicleSprites.Clear();
            float unit = distance * 0.0105f;
            if (vehicleRenderer != null)
            {
                vehicleSprites.Apply(0f);
                UpdateVehicleModels(unit);
                return;
            }
            foreach (Line line in lines.Values)
                for (int i = 0; i < line.Vehicles; i++)
                    if (VehicleAt(line, i, out Vector3 position, out Vector3 forward))
                        vehicleSprites.AddCapsule(position + Vector3.up * 0.03f, forward, unit * 2.2f, unit * 1.1f, Color.white, line.Color, 0.55f);
            vehicleSprites.Apply(unit * 3f);
        }

        /// <summary>Dolmuş örgüsü: her araç için kalıp, konuma ve yöne göre yerleşir; gövde hat renginde.</summary>
        void UpdateVehicleModels(float unit)
        {
            vehicleVertices.Clear();
            vehicleNormals.Clear();
            vehicleColors.Clear();
            int count = 0;
            float length = unit * (ArtStyle.Pixel ? 3.2f : 2.6f); // uzakta da seçilir; en yakında gerçek boyuna (~7 m) iner
            foreach (Line line in lines.Values)
                for (int i = 0; i < line.Vehicles; i++)
                {
                    if (!VehicleAt(line, i, out Vector3 position, out Vector3 forward)) continue;
                    forward.y = 0f;
                    if (forward.sqrMagnitude < 1e-10f) forward = Vector3.forward;
                    Quaternion rotation = Quaternion.LookRotation(forward.normalized, Vector3.up);
                    Vector3 offset = rotation * new Vector3(length * 0.28f, 0f, 0f); // sağdan gider: gidiş ve dönüş yan yana
                    Color body = line.Color;
                    body.a = 1f;
                    for (int v = 0; v < templateVertices.Count; v++)
                    {
                        vehicleVertices.Add(position + offset + rotation * (templateVertices[v] * length));
                        vehicleNormals.Add(rotation * templateNormals[v]);
                        vehicleColors.Add(v < templateBody ? body : templateColors[v]);
                    }
                    count++;
                }

            VehicleModelCount = count;
            if (count != vehicleMeshCount)
            {
                vehicleMesh.Clear();
                vehicleTriangles.Clear();
                for (int k = 0; k < count; k++)
                {
                    int baseIndex = k * templateVertices.Count;
                    foreach (int t in templateTriangles) vehicleTriangles.Add(baseIndex + t);
                }
                vehicleMesh.indexFormat = vehicleVertices.Count > 65000 ? UnityEngine.Rendering.IndexFormat.UInt32 : UnityEngine.Rendering.IndexFormat.UInt16;
                vehicleMesh.SetVertices(vehicleVertices);
                vehicleMesh.SetNormals(vehicleNormals);
                vehicleMesh.SetColors(vehicleColors);
                vehicleMesh.SetTriangles(vehicleTriangles, 0);
                vehicleMeshCount = count;
            }
            else
            {
                vehicleMesh.SetVertices(vehicleVertices);
                vehicleMesh.SetNormals(vehicleNormals);
                vehicleMesh.SetColors(vehicleColors);
            }
            vehicleMesh.RecalculateBounds();
        }

        /// <summary>Haritada ya da ana ekranda dolmuşların ortak saati (oyun duraklayınca durur).</summary>
        void LateUpdate()
        {
            if (!Paused) animationTime += Mathf.Min(Time.unscaledDeltaTime, 0.1f);
        }

        bool VehicleAt(Line line, int index, out Vector3 position, out Vector3 forward)
        {
            position = forward = Vector3.zero;
            if (line.Vehicles <= 0 || line.Cumulative == null || line.Cumulative.Length < 2) return false;
            float total = line.Cumulative[line.Cumulative.Length - 1];
            if (total <= 0f) return false;
            float tripSeconds = Mathf.Clamp(total * 0.35f, 8f, 40f); // birim/sn: uzun hat daha uzun sürer
            float phase = Mathf.Repeat(animationTime / tripSeconds + index / (float)line.Vehicles, 2f);
            float along = (phase <= 1f ? phase : 2f - phase) * total;
            Sample(line, along, out position, out forward);
            if (phase > 1f) forward = -forward;
            return true;
        }

        // ------------------------------------------------------------------ ana ekran mini haritası

        public Texture2D Texture => texture;

        /// <summary>Dünya noktası → harita dokusu UV'si (0..1, v yukarı).</summary>
        public Vector2 ToUv(Vector3 world)
        {
            Rect r = WorldBounds;
            return new Vector2((world.x - r.xMin) / Mathf.Max(1e-4f, r.width), (world.z - r.yMin) / Mathf.Max(1e-4f, r.height));
        }

        /// <summary>Hatların seyreltilmiş UV çizgileri (mini harita için; hat değişince istenir).</summary>
        public void GetMinimapLines(List<(Vector2[] points, Color color)> result)
        {
            result.Clear();
            foreach (Line line in lines.Values)
            {
                int count = line.Points.Count;
                if (count < 2) continue;
                int step = Mathf.Max(1, count / 80);
                var points = new List<Vector2>();
                for (int i = 0; i < count; i += step) points.Add(ToUv(line.Points[i]));
                points.Add(ToUv(line.Points[count - 1]));
                result.Add((points.ToArray(), line.Color));
            }
        }

        /// <summary>Dolmuşların şu anki UV konumları.</summary>
        public void GetMinimapVehicles(List<(Vector2 uv, Color color)> result)
        {
            result.Clear();
            foreach (Line line in lines.Values)
                for (int i = 0; i < line.Vehicles; i++)
                    if (VehicleAt(line, i, out Vector3 position, out _)) result.Add((ToUv(position), line.Color));
        }

        /// <summary>Hatlar değişince artar (mini harita çizgilerini yeniden ister).</summary>
        public int LinesVersion { get; private set; }

        static void Sample(Line line, float along, out Vector3 position, out Vector3 forward)
        {
            float[] c = line.Cumulative;
            int lo = 0, hi = c.Length - 1;
            while (hi - lo > 1)
            {
                int mid = (lo + hi) / 2;
                if (c[mid] <= along) lo = mid;
                else hi = mid;
            }
            float span = Mathf.Max(1e-5f, c[hi] - c[lo]);
            position = Vector3.Lerp(line.Points[lo], line.Points[hi], (along - c[lo]) / span);
            forward = line.Points[hi] - line.Points[lo];
        }

        public Vector3 ToWorld(Vector2 meters) =>
            Origin + new Vector3(meters.x * UnitsPerMeter, 0f, meters.y * UnitsPerMeter);

        public Vector2 ToMeters(Vector3 world) =>
            new Vector2((world.x - Origin.x) / UnitsPerMeter, (world.z - Origin.z) / UnitsPerMeter);

        /// <summary>Şehrin ortası (dünya).</summary>
        public Vector3 Center => Ready ? ToWorld(Map.Bounds.center) : Origin;

        /// <summary>Haritanın tamamının görüneceği kamera uzaklığı (görüntü en/boy oranına göre).</summary>
        public float FitDistance(float aspect)
        {
            Rect r = WorldBounds;
            // Uzakta görüş açısı 40°: görünen yükseklik ≈ 0,73 × uzaklık
            float byHeight = r.height / 0.73f;
            float byWidth = r.width / (0.73f * Mathf.Max(0.5f, aspect));
            return Mathf.Max(byHeight, byWidth) * 1.02f;
        }

        /// <summary>Ekran noktasına (sol alt başlangıç) en yakın durak.</summary>
        public bool TryPickStop(Camera camera, Vector2 screenPoint, float radiusPixels, out UrbanStop stop)
        {
            stop = null;
            if (!Ready || camera == null) return false;
            float best = radiusPixels * radiusPixels;
            foreach (UrbanStop candidate in Map.Stops)
            {
                Vector3 sp = camera.WorldToScreenPoint(ToWorld(candidate.Position));
                if (sp.z <= 0f) continue;
                float d = ((Vector2)sp - screenPoint).sqrMagnitude;
                if (d < best)
                {
                    best = d;
                    stop = candidate;
                }
            }
            return stop != null;
        }

        void OnDestroy() => Unload();
    }
}
