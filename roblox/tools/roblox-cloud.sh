#!/usr/bin/env bash
# Roblox Open Cloud yardımcıları: yer dosyası yayını, ad/açıklama, oyun geçişleri.
# Anahtar ROBLOX_API_KEY ortam değişkeninden okunur (GitHub Actions sırrı). Değişken yoksa istek anahtarsız gider:
# Claude oturumunda anahtarı ağ vekili ekler. Anahtarı asla dosyaya ya da komut satırına yazmayın.
#
#   tools/roblox-cloud.sh publish   <universeId> <placeId> <dosya.rbxl>
#   tools/roblox-cloud.sh place     <universeId> <placeId> <ad> <açıklama>
#   tools/roblox-cloud.sh passes    <universeId>
#   tools/roblox-cloud.sh pass      <universeId> <ad> <açıklama> <simge.png> <fiyatRobux>
#   tools/roblox-cloud.sh pass-icon <universeId> <gamePassId> <simge.png>
#   tools/roblox-cloud.sh description <universeId> <placeId> <metin dosyası>      (izin: universe.place:write)
#   tools/roblox-cloud.sh server-size <universeId> <placeId> <oyuncu sayısı>      (izin: universe.place:write)
#   tools/roblox-cloud.sh l10n-text <universeId> <dil> <ad> <açıklama dosyası>    (izin: legacy-universe:manage; kaynak dil olmaz)
#   tools/roblox-cloud.sh l10n-icon <universeId> <dil> <simge.png>                (izin: legacy-universe:manage; kaynak dil olmaz)
#   tools/roblox-cloud.sh l10n-thumbnail <universeId> <dil> <görsel>              (izin: legacy-universe:manage; kaynak dil olmaz)
#   tools/roblox-cloud.sh audio     <userId> <ad> <ses.ogg|.wav|.mp3>            (izin: asset:write; işlem numarası döner)
#   tools/roblox-cloud.sh operation <işlem numarası>                              (yükleme bitince response.assetId)
#   tools/roblox-cloud.sh asset     <assetId>                                     (izin: asset:read; denetim durumu)
set -euo pipefail

API="https://apis.roblox.com"
auth=()
if [ -n "${ROBLOX_API_KEY:-}" ]; then
	auth=(-H "x-api-key: ${ROBLOX_API_KEY}")
fi

call() {
	# call <beklenen kodlar> curl-argümanları… → gövdeyi yazar, kod beklenmiyorsa hata
	local expect="$1"
	shift
	local body status
	body=$(mktemp)
	status=$(curl -sS -o "$body" -w "%{http_code}" "${auth[@]}" "$@")
	cat "$body"
	echo
	rm -f "$body"
	if [[ " $expect " != *" $status "* ]]; then
		echo "HTTP $status (beklenen: $expect)" >&2
		return 1
	fi
}

cmd="${1:-}"
case "$cmd" in
publish)
	universe="$2" place="$3" file="$4"
	call "200" -X POST "$API/universes/v1/$universe/places/$place/versions?versionType=Published" \
		-H "Content-Type: application/octet-stream" --data-binary "@$file"
	;;
place)
	universe="$2" place="$3" name="$4" description="$5"
	payload=$(python3 -c 'import json,sys; print(json.dumps({"displayName": sys.argv[1], "description": sys.argv[2]}))' "$name" "$description")
	call "200" -X PATCH "$API/cloud/v2/universes/$universe/places/$place?updateMask=displayName,description" \
		-H "Content-Type: application/json" --data "$payload"
	;;
passes)
	universe="$2"
	call "200" "$API/game-passes/v1/universes/$universe/game-passes/creator?pageSize=50"
	;;
pass)
	universe="$2" name="$3" description="$4" icon="$5" price="$6"
	call "200" -X POST "$API/game-passes/v1/universes/$universe/game-passes" \
		--form-string "name=$name" --form-string "description=$description" \
		-F "imageFile=@$icon;type=image/png" \
		--form-string "isForSale=true" --form-string "price=$price"
	;;
pass-icon)
	universe="$2" pass="$3" icon="$4"
	call "200 204" -X PATCH "$API/game-passes/v1/universes/$universe/game-passes/$pass" \
		-F "imageFile=@$icon;type=image/png"
	;;
description)
	universe="$2" place="$3" file="$4"
	payload=$(python3 -c 'import json,sys; print(json.dumps({"description": open(sys.argv[1], encoding="utf-8").read().strip()}))' "$file")
	call "200" -X PATCH "$API/cloud/v2/universes/$universe/places/$place?updateMask=description" \
		-H "Content-Type: application/json" --data "$payload"
	;;
server-size)
	universe="$2" place="$3" size="$4"
	call "200" -X PATCH "$API/cloud/v2/universes/$universe/places/$place?updateMask=serverSize" \
		-H "Content-Type: application/json" --data "{\"serverSize\": $size}"
	;;
l10n-text)
	universe="$2" lang="$3" name="$4" file="$5"
	payload=$(python3 -c 'import json,sys
lang, name, text = sys.argv[1], sys.argv[2], open(sys.argv[3], encoding="utf-8").read().strip()
print(json.dumps({"data": [{"name": name, "updateType": "Name", "languageCode": lang},
                           {"description": text, "updateType": "Description", "languageCode": lang}]}))' "$lang" "$name" "$file")
	call "200" -X PATCH "$API/legacy-game-internationalization/v1/name-description/games/$universe" \
		-H "Content-Type: application/json" --data "$payload"
	;;
l10n-icon)
	universe="$2" lang="$3" icon="$4"
	call "200" -X POST "$API/legacy-game-internationalization/v1/game-icon/games/$universe/language-codes/$lang" \
		-F "Files=@$icon;type=image/png"
	;;
l10n-thumbnail)
	universe="$2" lang="$3" image="$4"
	call "200" -X POST "$API/legacy-game-internationalization/v1/game-thumbnails/games/$universe/language-codes/$lang/image" \
		-F "Files=@$image"
	;;
audio)
	user="$2" name="$3" file="$4"
	case "$file" in
	*.ogg) type="audio/ogg" ;;
	*.wav) type="audio/wav" ;;
	*.mp3) type="audio/mpeg" ;;
	*)
		echo "ses dosyası .ogg, .wav ya da .mp3 olmalı" >&2
		exit 2
		;;
	esac
	payload=$(python3 -c 'import json,sys
print(json.dumps({"assetType": "Audio", "displayName": sys.argv[1], "description": sys.argv[1],
                  "creationContext": {"creator": {"userId": sys.argv[2]}}}))' "$name" "$user")
	call "200" -X POST "$API/assets/v1/assets" --form-string "request=$payload" -F "fileContent=@$file;type=$type"
	;;
operation)
	call "200" "$API/assets/v1/operations/$2"
	;;
asset)
	call "200" "$API/assets/v1/assets/$2?readMask=moderationResult,state,displayName"
	;;
*)
	sed -n '2,19p' "$0"
	exit 2
	;;
esac
