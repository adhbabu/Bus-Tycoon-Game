#if BT_ADMOB
using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// AdMob reklam birimi kimlikleri (admob.google.com ▸ Uygulamalar ▸ Reklam birimleri). Uygulama kimliği ayrıca
    /// Assets/_Project/Scripts/Editor/StoreBuild.cs içinde (StoreSettings.AdMobAndroidAppId).
    /// Geliştirme derlemelerinde (Development Build) Google'ın test birimleri kullanılır: kendi reklamına tıklamak
    /// AdMob hesabını riske atar.
    /// </summary>
    static class AdMobIds
    {
        // Gerçek kimlikler gelene kadar Google'ın herkese açık test birimleri.
        const string RewardedLive = "ca-app-pub-3940256099942544/5224354917";
        const string InterstitialLive = "ca-app-pub-3940256099942544/1033173712";

        const string RewardedTest = "ca-app-pub-3940256099942544/5224354917";
        const string InterstitialTest = "ca-app-pub-3940256099942544/1033173712";

        public static string Rewarded => Debug.isDebugBuild ? RewardedTest : RewardedLive;
        public static string Interstitial => Debug.isDebugBuild ? InterstitialTest : InterstitialLive;
    }
}
#endif
