// Piksel görünümün şehir haritası (Game/CityView.cs, Steam sürümü): Tools/build_pixel_city.py'nin gündüz (_MainTex) ve
// akşam (_DuskTex) dokuları. Oyun saatine göre ikisi arasında yumuşakça geçilir (_BT_Daylight: 1 gündüz, 0 gece;
// WorldRenderer). Dokular nokta örneklidir (CityView): pikseller keskin kalır. Işıktan etkilenmez.
// Kenarlarda harita kararır: dokunun bittiği yer sert bir çizgi gibi görünmesin.
Shader "BusTycoon/PixelMap"
{
    Properties
    {
        _MainTex ("Day", 2D) = "black" {}
        _DuskTex ("Dusk", 2D) = "black" {}
        _Edge ("Edge fade (uv)", Float) = 0.015
    }
    SubShader
    {
        Tags { "Queue"="Geometry" "RenderType"="Opaque" }
        Lighting Off
        Cull Off
        ZWrite On

        Pass
        {
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"

            sampler2D _MainTex;
            sampler2D _DuskTex;
            float4 _MainTex_ST;
            float _Edge;
            half _BT_Daylight;

            struct appdata
            {
                float4 vertex : POSITION;
                float2 uv : TEXCOORD0;
            };

            struct v2f
            {
                float4 pos : SV_POSITION;
                float2 uv : TEXCOORD0;
            };

            v2f vert (appdata v)
            {
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv = TRANSFORM_TEX(v.uv, _MainTex);
                return o;
            }

            fixed4 frag (v2f i) : SV_Target
            {
                fixed3 day = tex2D(_MainTex, i.uv).rgb;
                fixed3 dusk = tex2D(_DuskTex, i.uv).rgb;
                // Akşam paleti gün batımında gelir, gece yarısı tamdır; gece ayrıca biraz kararır
                half night = 1.0 - saturate(_BT_Daylight);
                fixed3 c = lerp(day, dusk, smoothstep(0.1, 0.75, night));
                c *= lerp(1.0, 0.85, smoothstep(0.75, 1.0, night));
                float2 d = min(i.uv, 1.0 - i.uv);
                float edge = saturate(min(d.x, d.y) / max(_Edge, 1e-4));
                c *= lerp(0.35, 1.0, edge);
                return fixed4(c, 1.0);
            }
            ENDCG
        }
    }
    Fallback Off
}
