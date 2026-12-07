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
*)
	sed -n '2,11p' "$0"
	exit 2
	;;
esac
