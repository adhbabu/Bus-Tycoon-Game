using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// Oyunun görünümü. Steam (bilgisayar) sürümü piksel-art: şehir haritası piksel çizimdir (gündüz ve akşam paleti
    /// oyun saatine göre karışır), dünya düşük çözünürlükte çizilip ekrana keskin büyütülür (<see cref="PixelCamera"/>).
    /// Telefon ve web sürümü klasik (koyu tema) görünümde kalır.
    /// <list type="bullet">
    /// <item>Bilgisayar oyuncusunda (Windows, macOS, Linux) varsayılan piksel; <c>-stil klasik</c> klasik görünümü açar.</item>
    /// <item>Web ve telefonda varsayılan klasik; <c>?stil=piksel</c> piksel görünümü açar (deneme ve mağaza görselleri).</item>
    /// </list>
    /// </summary>
    public static class ArtStyle
    {
        static bool? pixel;

        public static bool Pixel => pixel ??= Resolve();

        static readonly int PixelId = Shader.PropertyToID("_BT_Pixel");

        static bool Resolve()
        {
            string value = (LaunchOptions.Get("stil") ?? LaunchOptions.Get("style") ?? string.Empty).Trim().ToLowerInvariant();
            if (value == "piksel" || value == "pixel") return true;
            if (value == "klasik" || value == "classic") return false;
            return Application.platform == RuntimePlatform.WindowsPlayer || Application.platform == RuntimePlatform.OSXPlayer ||
                   Application.platform == RuntimePlatform.LinuxPlayer;
        }

        /// <summary>Gölgelendiricilere bildirir: işaretlerin kenarları yumuşatılmaz (piksel görünümde keskin).</summary>
        public static void ApplyShaderGlobals() => Shader.SetGlobalFloat(PixelId, Pixel ? 1f : 0f);
    }
}
