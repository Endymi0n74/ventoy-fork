#!/usr/bin/env bash
# Récupère la couche racine de library/centos:7 (7.9.2009, amd64) depuis le
# registre Docker Hub — anonymement, sans démon Docker et sans root.
#
# La sortie est la couche d'ORIGINE de l'image : son sha256 est le digest du
# registre, donc le rootfs est épinglé par contenu et non par un tag.
#
# Usage : fetch_centos7_rootfs.sh <sortie.tar.gz>
set -euo pipefail

OUT=${1:?usage: fetch_centos7_rootfs.sh <sortie.tar.gz>}
TAG=${CENTOS_TAG:-7}
mkdir -p "$(dirname -- "$OUT")"

command -v curl >/dev/null || { echo "curl manquant" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 manquant" >&2; exit 1; }

TOKEN=$(curl -s "https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/centos:pull" \
        | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')

MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
    -H 'Accept: application/vnd.docker.distribution.manifest.list.v2+json' \
    "https://registry-1.docker.io/v2/library/centos/manifests/$TAG")
DIGEST=$(printf '%s' "$MANIFEST" | python3 -c '
import sys, json
m = json.load(sys.stdin)
for e in m.get("manifests", []):
    p = e.get("platform", {})
    if p.get("architecture") == "amd64" and p.get("os") == "linux":
        print(e["digest"]); break
else:
    sys.exit("pas de manifest amd64")
')
MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
    -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
    "https://registry-1.docker.io/v2/library/centos/manifests/$DIGEST")

LAYERS=$(printf '%s' "$MANIFEST" | python3 -c '
import sys, json
for l in json.load(sys.stdin)["layers"]:
    print(l["digest"])
')
[ "$(echo "$LAYERS" | wc -l)" -eq 1 ] || { echo "image multi-couches inattendue :" >&2; echo "$LAYERS" >&2; exit 1; }
LAYER=$(echo "$LAYERS" | head -1)

echo "image   : library/centos:$TAG (amd64)"
echo "manifest: $DIGEST"
echo "couche  : $LAYER"

curl -sL -H "Authorization: Bearer $TOKEN" \
    "https://registry-1.docker.io/v2/library/centos/blobs/$LAYER" -o "$OUT"

got=$(sha256sum "$OUT" | cut -d' ' -f1)
want=${LAYER#sha256:}
[ "$got" = "$want" ] || { echo "[ECHEC] sha256 $got != digest $want" >&2; exit 1; }
echo "[ok] $OUT ($(stat -c%s "$OUT") octets, sha256=$got)"
