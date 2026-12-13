using BusTycoon.Data;
using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// Piksel görünüm (<see cref="ArtStyle.Pixel"/>, Steam sürümü): dünya, ana kameranın gözünden düşük çözünürlüklü bir
    /// dokuya çizilir (ekran yüksekliği ~360 dünya pikseli); ana kamera bu dokuyu kendi ekran alanına (harita kartı) nokta
    /// örnekli büyütür. Harita, hatlar, araçlar ve maketler aynı boyda keskin piksellerle görünür.
    /// <list type="bullet">
    /// <item>Ana kamera konumunu, açısını ve ekran alanını korur: ekrandan dünyaya dönüşümler (dokunma, etiketler) değişmez.</item>
    /// <item>Piksel kamera ana kameranın çocuğudur (konum ve yön kendiliğinden aynı); görüş açısı, kırpma, temizleme rengi
    /// ve görünürlük maskesi her çizimden önce kopyalanır (sayfa açıkken dünyanın gizlenmesi de böylece geçer).</item>
    /// <item>Ana kamera dünyayı ayrıca çizmez: kendi çiziminde maskesi boşaltılır, çizimden sonra geri yazılır.</item>
    /// <item>Arayüz (UI Toolkit) bundan etkilenmez; tam çözünürlükte çizilir.</item>
    /// </list>
    /// </summary>
    [DefaultExecutionOrder(10000)] // MapCamera ve arayüz (harita kartının ekran alanı) bu karede işini bitirmiş olsun
    public sealed class PixelCamera : MonoBehaviour
    {
        /// <summary>Hedef dünya çözünürlüğü (ekran yüksekliği); büyütme oranı buna göre tam sayı seçilir.</summary>
        const float TargetHeight = 360f;

        Camera source, pixel;
        RenderTexture target;
        Material blit;
        int savedMask;
        bool masked;

        /// <summary>Ekranda bir dünya pikselinin kapladığı ekran pikseli (1080p'de 3).</summary>
        public static int Scale => Mathf.Max(2, Mathf.RoundToInt(Screen.height / TargetHeight));

        public static PixelCamera Attach(Camera main)
        {
            Shader shader = Resources.Load<Shader>(DefaultContent.PixelBlitShaderResourcePath);
            if (shader == null) shader = Shader.Find("BusTycoon/PixelBlit");
            if (shader == null || !shader.isSupported)
            {
                Debug.LogWarning("[Bus Tycoon] Piksel görünüm gölgelendiricisi yok; dünya tam çözünürlükte çizilecek.");
                return null;
            }
            var component = main.gameObject.AddComponent<PixelCamera>();
            component.Init(main, shader);
            return component;
        }

        void Init(Camera main, Shader shader)
        {
            source = main;
            blit = new Material(shader) { name = "PixelBlit" };
            var go = new GameObject("PixelWorldCamera");
            go.transform.SetParent(main.transform, false);
            pixel = go.AddComponent<Camera>();
            pixel.CopyFrom(main);
            pixel.depth = main.depth - 1f; // ana kameradan önce çizilir
            pixel.rect = new Rect(0f, 0f, 1f, 1f);
            pixel.allowHDR = false;
            pixel.allowMSAA = false;
            Sync();
            EnsureTarget();
        }

        void OnEnable()
        {
            Camera.onPreCull += PreCull;
            Camera.onPostRender += PostRender;
        }

        void OnDisable()
        {
            Camera.onPreCull -= PreCull;
            Camera.onPostRender -= PostRender;
            if (masked && source != null) source.cullingMask = savedMask;
            masked = false;
        }

        void LateUpdate()
        {
            if (source == null || pixel == null) return;
            // Durağın içi kendi kamerasıyla çizilir: ana kamera kapalıyken piksel kamera da kapalı
            bool on = source.isActiveAndEnabled;
            if (pixel.enabled != on) pixel.enabled = on;
            if (on) EnsureTarget();
        }

        void PreCull(Camera cam)
        {
            if (cam == pixel)
            {
                Sync();
            }
            else if (cam == source && pixel != null && pixel.enabled && target != null)
            {
                savedMask = source.cullingMask;
                source.cullingMask = 0;
                masked = true;
            }
        }

        void PostRender(Camera cam)
        {
            if (cam != source || !masked) return;
            source.cullingMask = savedMask;
            masked = false;
            if (target == null) return;
            // Kameranın ekran alanına (LoadOrtho 0..1) tek dörtgen: dünya dokusu nokta örnekli büyür
            blit.mainTexture = target;
            GL.PushMatrix();
            GL.LoadOrtho();
            blit.SetPass(0);
            GL.Begin(GL.QUADS);
            GL.TexCoord2(0f, 0f); GL.Vertex3(0f, 0f, 0f);
            GL.TexCoord2(0f, 1f); GL.Vertex3(0f, 1f, 0f);
            GL.TexCoord2(1f, 1f); GL.Vertex3(1f, 1f, 0f);
            GL.TexCoord2(1f, 0f); GL.Vertex3(1f, 0f, 0f);
            GL.End();
            GL.PopMatrix();
        }

        /// <summary>Görüş açısı, kırpma, temizleme ve maske ana kameradan (bu karede MapCamera ve arayüz yazdı).</summary>
        void Sync()
        {
            pixel.fieldOfView = source.fieldOfView;
            pixel.nearClipPlane = source.nearClipPlane;
            pixel.farClipPlane = source.farClipPlane;
            pixel.clearFlags = source.clearFlags;
            pixel.backgroundColor = source.backgroundColor;
            pixel.cullingMask = masked ? savedMask : source.cullingMask;
            pixel.aspect = source.aspect;
        }

        /// <summary>Doku boyu ana kameranın ekran alanından: alan değişince (pencere, harita kartı) yeniden kurulur.</summary>
        void EnsureTarget()
        {
            Rect area = source.pixelRect;
            int scale = Scale;
            int width = Mathf.Max(16, Mathf.CeilToInt(area.width / scale));
            int height = Mathf.Max(16, Mathf.CeilToInt(area.height / scale));
            if (target != null && target.width == width && target.height == height) return;
            if (target != null)
            {
                pixel.targetTexture = null;
                target.Release();
                Destroy(target);
            }
            target = new RenderTexture(width, height, 24, RenderTextureFormat.ARGB32)
            {
                name = "PixelWorld",
                filterMode = FilterMode.Point,
                wrapMode = TextureWrapMode.Clamp,
                antiAliasing = 1,
                useMipMap = false
            };
            target.Create();
            pixel.targetTexture = target;
            pixel.aspect = source.aspect;
        }

        void OnDestroy()
        {
            if (pixel != null) pixel.targetTexture = null;
            if (target != null)
            {
                target.Release();
                Destroy(target);
            }
            if (blit != null) Destroy(blit);
        }
    }
}
