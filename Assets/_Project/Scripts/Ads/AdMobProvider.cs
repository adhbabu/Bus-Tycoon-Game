#if BT_ADMOB
using System;
using GoogleMobileAds.Api;
using GoogleMobileAds.Ump.Api;
using UnityEngine;

namespace BusTycoon.Game
{
    /// <summary>
    /// Android mağaza derlemesinde gerçek reklamlar (Google AdMob): ödüllü ve geçiş reklamı. Açılışta önce kullanıcı
    /// izni sorulur (Google UMP; Avrupa'da ve gereken ülkelerde izin penceresi çıkar), izin alınınca AdMob başlar ve iki
    /// reklam önceden yüklenir; gösterilen reklam kapanınca yenisi yüklenir.
    /// <para>Kendi derlemesinde (BusTycoon.Ads): yalnız Android'de ve com.google.ads.mobile paketi kuruluyken derlenir.
    /// Web ve iOS derlemelerinde paket çıkarılır (CI). Açılışta kendini <see cref="AdService.ProviderFactory"/>'ye kaydeder.</para>
    /// </summary>
    public sealed class AdMobProvider : AdService.IProvider, AdService.IPrivacyOptions
    {
        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.SubsystemRegistration)]
        static void Register() => AdService.ProviderFactory = () => new AdMobProvider();

        RewardedAd rewarded;
        InterstitialAd interstitial;
        bool started;
        bool loadingRewarded;
        bool loadingInterstitial;
        float retryRewardedAt;
        float retryInterstitialAt;

        public AdMobProvider()
        {
            MobileAds.RaiseAdEventsOnUnityMainThread = true;
            var parameters = new ConsentRequestParameters();
            ConsentInformation.Update(parameters, updateError =>
            {
                if (updateError != null) Debug.LogWarning("[Reklam] İzin bilgisi alınamadı: " + updateError.Message);
                if (ConsentInformation.CanRequestAds()) Start();
                ConsentForm.LoadAndShowConsentFormIfRequired(formError =>
                {
                    if (formError != null) Debug.LogWarning("[Reklam] İzin penceresi: " + formError.Message);
                    if (ConsentInformation.CanRequestAds()) Start();
                });
            });
        }

        void Start()
        {
            if (started) return;
            started = true;
            MobileAds.Initialize(_ =>
            {
                LoadRewarded();
                LoadInterstitial();
            });
        }

        public bool RewardedReady
        {
            get
            {
                if (rewarded != null && rewarded.CanShowAd()) return true;
                if (started && !loadingRewarded && Time.unscaledTime >= retryRewardedAt) LoadRewarded();
                return false;
            }
        }

        public bool InterstitialReady
        {
            get
            {
                if (interstitial != null && interstitial.CanShowAd()) return true;
                if (started && !loadingInterstitial && Time.unscaledTime >= retryInterstitialAt) LoadInterstitial();
                return false;
            }
        }

        public void ShowRewarded(Action<bool> done)
        {
            RewardedAd ad = rewarded;
            rewarded = null;
            if (ad == null || !ad.CanShowAd()) { done?.Invoke(false); return; }
            bool earned = false;
            bool finished = false;
            void Finish()
            {
                if (finished) return;
                finished = true;
                ad.Destroy();
                done?.Invoke(earned);
                LoadRewarded();
            }
            ad.OnAdFullScreenContentClosed += Finish;
            ad.OnAdFullScreenContentFailed += _ => Finish();
            ad.Show(_ => earned = true);
        }

        public void ShowInterstitial(Action done)
        {
            InterstitialAd ad = interstitial;
            interstitial = null;
            if (ad == null || !ad.CanShowAd()) { done?.Invoke(); return; }
            bool finished = false;
            void Finish()
            {
                if (finished) return;
                finished = true;
                ad.Destroy();
                done?.Invoke();
                LoadInterstitial();
            }
            ad.OnAdFullScreenContentClosed += Finish;
            ad.OnAdFullScreenContentFailed += _ => Finish();
            ad.Show();
        }

        void LoadRewarded()
        {
            if (loadingRewarded || rewarded != null) return;
            loadingRewarded = true;
            RewardedAd.Load(AdMobIds.Rewarded, new AdRequest(), (ad, error) =>
            {
                loadingRewarded = false;
                if (error != null || ad == null)
                {
                    retryRewardedAt = Time.unscaledTime + 30f;
                    Debug.LogWarning("[Reklam] Ödüllü reklam yüklenemedi: " + error?.GetMessage());
                    return;
                }
                rewarded = ad;
            });
        }

        void LoadInterstitial()
        {
            if (loadingInterstitial || interstitial != null) return;
            loadingInterstitial = true;
            InterstitialAd.Load(AdMobIds.Interstitial, new AdRequest(), (ad, error) =>
            {
                loadingInterstitial = false;
                if (error != null || ad == null)
                {
                    retryInterstitialAt = Time.unscaledTime + 60f;
                    Debug.LogWarning("[Reklam] Geçiş reklamı yüklenemedi: " + error?.GetMessage());
                    return;
                }
                interstitial = ad;
            });
        }

        public bool PrivacyOptionsRequired =>
            ConsentInformation.PrivacyOptionsRequirementStatus == PrivacyOptionsRequirementStatus.Required;

        public void ShowPrivacyOptions(Action done) =>
            ConsentForm.ShowPrivacyOptionsForm(error =>
            {
                if (error != null) Debug.LogWarning("[Reklam] Gizlilik seçenekleri: " + error.Message);
                if (ConsentInformation.CanRequestAds()) Start();
                done?.Invoke();
            });
    }
}
#endif
