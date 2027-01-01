using System;
using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// Android'e özel sistem işleri: geri tuşu/hareketi, paylaşma menüsü ve Play mağaza sayfası. Diğer platformlarda
    /// hiçbir şey yapmaz (<see cref="Available"/> false).
    /// </summary>
    public static class AndroidSystem
    {
        static string StorePage => "https://play.google.com/store/apps/details?id=" + Application.identifier;

#if UNITY_ANDROID && !UNITY_EDITOR
        const int OverlayPriority = 1000000; // OnBackInvokedDispatcher.PRIORITY_OVERLAY: Unity'nin dinleyicisinden önce
        static BackListener listener;        // alan olarak tutulur: Java tarafı çağırırken toplanmasın
        static volatile bool backPending;

        public static bool Available => true;

        /// <summary>
        /// Geri hareketini dinler. Android 16'yı (API 36) hedefleyen uygulamaya sistem artık geri tuşu olayı göndermez,
        /// uygulamayı doğrudan kapatır; Android 13+ cihazlarda bunun yerine OnBackInvokedCallback kaydedilir.
        /// Daha eski Android'de <see cref="TouchInput.BackPressed"/> yeterlidir.
        /// </summary>
        public static void ListenBack()
        {
            if (listener != null) return;
            try
            {
                using (var version = new AndroidJavaClass("android.os.Build$VERSION"))
                    if (version.GetStatic<int>("SDK_INT") < 33) return;
                listener = new BackListener();
                AndroidJavaObject activity = Activity();
                activity.Call("runOnUiThread", new AndroidJavaRunnable(() =>
                {
                    try
                    {
                        using (var dispatcher = activity.Call<AndroidJavaObject>("getOnBackInvokedDispatcher"))
                            dispatcher.Call("registerOnBackInvokedCallback", OverlayPriority, listener);
                    }
                    catch (Exception e)
                    {
                        Debug.LogWarning("[Android] Geri hareketi dinlenemedi: " + e.Message);
                    }
                    finally
                    {
                        activity.Dispose();
                    }
                }));
            }
            catch (Exception e)
            {
                Debug.LogWarning("[Android] Geri hareketi dinlenemedi: " + e.Message);
            }
        }

        /// <summary>Son çağrıdan beri geri hareketi yapıldı mı (bir kez okunur).</summary>
        public static bool TakeBack()
        {
            if (!backPending) return false;
            backPending = false;
            return true;
        }

        /// <summary>Sistemin paylaşma menüsünü açar (mesajlaşma ve sosyal uygulamalar).</summary>
        public static bool ShareGame(string message)
        {
            try
            {
                using (var intent = new AndroidJavaObject("android.content.Intent", "android.intent.action.SEND"))
                using (var intentClass = new AndroidJavaClass("android.content.Intent"))
                using (AndroidJavaObject activity = Activity())
                {
                    intent.Call<AndroidJavaObject>("setType", "text/plain").Dispose();
                    intent.Call<AndroidJavaObject>("putExtra", "android.intent.extra.TEXT", message + "\n" + StorePage).Dispose();
                    using (var chooser = intentClass.CallStatic<AndroidJavaObject>("createChooser", intent, "Oyunu paylaş"))
                        activity.Call("startActivity", chooser);
                }
                return true;
            }
            catch (Exception e)
            {
                Debug.LogWarning("[Android] Paylaşma menüsü açılamadı: " + e.Message);
                return false;
            }
        }

        static AndroidJavaObject Activity()
        {
            using (var player = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                return player.GetStatic<AndroidJavaObject>("currentActivity");
        }

        sealed class BackListener : AndroidJavaProxy
        {
            public BackListener() : base("android.window.OnBackInvokedCallback") { }

            // Java'dan, arayüz iş parçacığında çağrılır: yalnız işaret bırakır, oyun bir sonraki karede işler
            [UnityEngine.Scripting.Preserve]
            public void onBackInvoked() => backPending = true;
        }
#else
        public static bool Available => false;
        public static void ListenBack() { }
        public static bool TakeBack() => false;
        public static bool ShareGame(string message) => false;
#endif

        /// <summary>Oyunun Play sayfasını açar (puan ve yorum orada verilir).</summary>
        public static void OpenStorePage() => Application.OpenURL(StorePage);
    }
}
