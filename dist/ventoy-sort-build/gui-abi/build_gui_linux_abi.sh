#!/usr/bin/env bash
# =====================================================================================
#  build_gui_linux_abi.sh — reconstruction de la GUI Qt x86_64 du fork avec l'ABI
#                           exacte du binaire officiel de Ventoy.
#
#  Pourquoi un chroot et pas un build natif : le paquet officiel est compilé dans
#  un conteneur CentOS 7 (c'est le Dockerfile du dépôt amont). Compilé contre le
#  glibc/Qt de l'hôte (Ubuntu 24+, Qt 5.15), le binaire hérite de versions de
#  symboles récentes — GLIBC_2.34 pour __libc_start_main, 2.38 pour fcntl — et
#  relève l'ABI du paquet au-delà de celle de l'officiel (max GLIBC_2.14).
#
#  La chaîne est épinglée par contenu, pas par un tag mouvant :
#    - système   : couche d'image Docker library/centos:7 (7.9.2009, amd64),
#                  sha256 = 2d473b07… (digest du registre) ;
#    - compilateur : gcc 4.8.5 et Qt 5.9.7, installés depuis vault.centos.org
#                  7.9.2009 (dépôt figé) dans ce chroot ;
#    - sources   : LinuxGUI/ du dépôt courant (donc le correctif du fork).
#
#  Aucun démon Docker, aucun root : le rootfs est extrait dans un cache local et
#  le build tourne dans un chroot en user namespace non privilégié
#  (unshare -Urmp --fork --map-root-user).
#
#  Usage :
#      bash dist/ventoy-sort-build/gui-abi/build_gui_linux_abi.sh [options]
#
#  Options :
#      --out PATH        binaire produit (défaut : gui-abi/Ventoy2Disk.qt5)
#      --target-glibc X  ABI maximale acceptée (défaut : 2.14)
#      --cache DIR       cache rootfs/chroot (défaut : ~/.cache/ventoy-gui-abi/…)
#      --clean           efface le cache avant de reconstruire (rootfs + chroot)
#      --no-smoke        saute le test de démarrage offscreen
#
#  Sortie : un ELF x86_64 non strippé (comme l'officiel), puis les contrôles ABI
#  (GLIBC max, NEEDED identiques, symboles du correctif SetVersionLabel) et un
#  démarrage offscreen de 10 s. Code retour 0 = tout est passé.
# =====================================================================================
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd -- "$HERE/../../.." && pwd)

# --- épingles ---------------------------------------------------------------------
# Digest du registre pour library/centos:7, amd64 (7.9.2009) : le sha256 du
# rootfs EST ce digest, il est donc vérifié à chaque exécution.
ROOTFS_IMAGE=library/centos:7
ROOTFS_SHA256=2d473b07cdd5f0912cd6f1a703352c82b512407db6b05b43f2553732b55df3bc

TARGET_GLIBC=${TARGET_GLIBC:-2.14}
OUT=${OUT:-$HERE/Ventoy2Disk.qt5}
CACHE=${GUI_ABI_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/ventoy-gui-abi/centos7-7.9.2009}
NO_SMOKE=0
CLEAN=0

while [ $# -gt 0 ]; do
    case "$1" in
        --out)          OUT=$2; shift 2 ;;
        --target-glibc) TARGET_GLIBC=$2; shift 2 ;;
        --cache)        CACHE=$2; shift 2 ;;
        --clean)        CLEAN=1; shift ;;
        --no-smoke)     NO_SMOKE=1; shift ;;
        -h|--help)      sed -n '2,40p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) echo "argument inconnu : $1" >&2; exit 2 ;;
    esac
done

say()  { printf '[gui-abi] %s\n' "$*"; }
die()  { printf '[gui-abi][erreur] %s\n' "$*" >&2; exit 1; }

# CentOS 7 livre /usr/bin et /usr/sbin en 0555 : rm ne peut pas y supprimer
# d'entrée tant que le répertoire n'est pas rendu inscriptible par son
# propriétaire (nous, hors chroot). D'où le chmod avant le rm.
wipe_tree() {   # wipe_tree <répertoire>
    [ -e "$1" ] || return 0
    chmod -R u+rwX "$1" 2>/dev/null || true
    rm -rf "$1"
}

[ "$(uname -s)" = Linux ] || die "cette chaîne exige Linux/WSL (chroot + unshare) ; hôte : $(uname -s)"
for t in unshare chroot tar sha256sum readelf python3 curl; do
    command -v "$t" >/dev/null 2>&1 || die "outil manquant : $t"
done

if [ "$CLEAN" = 1 ]; then
    say "cache effacé : $CACHE"
    wipe_tree "$CACHE"
fi
mkdir -p "$CACHE"

# --- rootfs épinglé ---------------------------------------------------------------
ROOTFS=$CACHE/rootfs.tar.gz
if [ -f "$ROOTFS" ] && [ "$(sha256sum "$ROOTFS" | cut -d' ' -f1)" = "$ROOTFS_SHA256" ]; then
    say "rootfs en cache, digeste vérifié (${ROOTFS_SHA256:0:16}…)"
else
    say "rootfs absent ou non conforme — téléchargement de $ROOTFS_IMAGE"
    bash "$HERE/fetch_centos7_rootfs.sh" "$ROOTFS" || die "téléchargement du rootfs impossible"
fi
[ "$(sha256sum "$ROOTFS" | cut -d' ' -f1)" = "$ROOTFS_SHA256" ] \
    || die "rootfs non conforme à l'épingle $ROOTFS_SHA256"

CHROOT=$CACHE/root
# Extraction de la couche d'origine (jamais d'un dossier repassé par tar sur
# drvfs : les modes y sont synthétiques et les binaires perdraient leur bit x).
if [ ! -x "$CHROOT/bin/bash" ] || [ "$(cat "$CHROOT/.rootfs-sha256" 2>/dev/null)" != "$ROOTFS_SHA256" ]; then
    say "extraction du rootfs vers $CHROOT"
    wipe_tree "$CHROOT"
    mkdir -p "$CHROOT"
    tar -xzf "$ROOTFS" -C "$CHROOT"
    printf '%s\n' "$ROOTFS_SHA256" > "$CHROOT/.rootfs-sha256"
fi

# --- dépôts figés + DNS ------------------------------------------------------------
# L'image pointe encore sur mirror.centos.org (retiré) : vault.centos.org publie
# les mêmes paquets 7.9.2009, donc gcc 4.8.5 et Qt 5.9.7 sont reproductibles.
if ! grep -q vault.centos.org "$CHROOT/etc/yum.repos.d/CentOS-Base.repo" 2>/dev/null; then
    cat > "$CHROOT/etc/yum.repos.d/CentOS-Base.repo" <<'EOF'
[base]
name=CentOS-7 - Base
baseurl=https://vault.centos.org/7.9.2009/os/$basearch/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-7

[updates]
name=CentOS-7 - Updates
baseurl=https://vault.centos.org/7.9.2009/updates/$basearch/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-7
EOF
fi
cp -f /etc/resolv.conf "$CHROOT/etc/resolv.conf"

# --- sources ----------------------------------------------------------------------
say "sources : $REPO/LinuxGUI ($(cd "$REPO" && git rev-parse --short HEAD 2>/dev/null || echo sans-git))"
wipe_tree "$CHROOT/build"
mkdir -p "$CHROOT/build"
cp -a "$REPO/LinuxGUI" "$CHROOT/build/LinuxGUI"
cp -a "$HERE/chroot_build_gui.sh" "$CHROOT/build/chroot_build_gui.sh"

# --- build ------------------------------------------------------------------------
say "compilation dans le chroot CentOS 7 (ABI cible GLIBC_$TARGET_GLIBC)"
unshare -Urmp --fork --map-root-user bash -c '
    set -e
    R="$1"
    mount -t proc proc "$R/proc"
    mount --rbind /dev "$R/dev"
    mount --rbind /sys "$R/sys"
    chroot "$R" /bin/bash /build/chroot_build_gui.sh "$2"
' _ "$CHROOT" "$TARGET_GLIBC" || die "échec de la compilation dans le chroot"

BUILT=$CHROOT/build/LinuxGUI/Ventoy2Disk.qt5_64
[ -f "$BUILT" ] || die "binaire absent après compilation : $BUILT"

mkdir -p "$(dirname -- "$OUT")"
cp -f "$BUILT" "$OUT"
chmod 755 "$OUT"

# --- contrôles ABI ------------------------------------------------------------------
# Référence : le binaire officiel, quand l'archive officielle est disponible
# dans le dépôt (elle l'est pour un checkout du fork). Sinon les contrôles 1 et
# 3 restent bloquants, seul le NEEDED n'est pas comparé.
REF=$REPO/_dl/ventoy-1.1.19-linux.tar.gz
args=( "$OUT" --target-glibc "$TARGET_GLIBC"
       --require-symbol _ZN12QFontMetricsC1ERK5QFont
       --require-symbol _ZN5QFont12setPointSizeEi )
if [ -f "$REF" ]; then
    args+=( --reference-archive "$REF" )
else
    say "archive officielle absente ($REF) : comparaison NEEDED ignorée"
fi
python3 "$HERE/check_gui_abi.py" "${args[@]}" || die "contrôles ABI en échec"

# --- démarrage offscreen ------------------------------------------------------------
if [ "$NO_SMOKE" != 1 ]; then
    say "test de démarrage offscreen (10 s, aucune opération disque)"
    rc=0
    unshare -Urmp --fork --map-root-user bash -c '
        R="$1"; BIN="$2"
        mount -t proc proc "$R/proc"
        mount --rbind /dev "$R/dev"
        cp -f "$BIN" "$R/tmp/Ventoy2Disk.qt5"
        chroot "$R" /bin/bash -c "
            export QT_QPA_PLATFORM=offscreen
            timeout 10 /tmp/Ventoy2Disk.qt5 >/tmp/gui.out 2>/tmp/gui.err
            echo rc=\$?" 
    ' _ "$CHROOT" "$OUT" | tee "$CACHE/smoke.log"
    rc=$(sed -n 's/^rc=//p' "$CACHE/smoke.log" | tail -1)
    # 124 = toujours vivant après 10 s : la fenêtre et le libellé de version
    # (SetVersionLabel) ont été construits sans crash.
    [ "$rc" = 124 ] || { sed -n '1,20p' "$CHROOT/tmp/gui.err" >&2; die "démarrage offscreen en échec (rc=$rc)"; }
    say "démarrage offscreen : OK (rc=124, processus vivant après 10 s)"
fi

# --- résumé -------------------------------------------------------------------------
say "binaire  : $OUT ($(stat -c %s "$OUT") octets)"
say "sha256   : $(sha256sum "$OUT" | cut -d' ' -f1)"
say "ABI      : $(readelf --version-info "$OUT" | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tail -1) max"
