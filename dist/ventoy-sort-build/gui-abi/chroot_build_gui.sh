#!/bin/bash
# Exécuté DANS le chroot CentOS 7 par build_gui_linux_abi.sh.
# Reprend la recette x86_64 de LinuxGUI/build_qt.sh du dépôt (mêmes drapeaux,
# même découpage d'objets), avec le Qt 5.9 fourni par CentOS au lieu du
# /opt/Qt5.9.0 utilisé par l'amont.
set -euo pipefail

TARGET_GLIBC=${1:-2.14}
cd /build/LinuxGUI

echo "== paquets (dépôt vault 7.9.2009, figé) =="
yum -y -q install gcc gcc-c++ make binutils glibc-devel qt5-qtbase-devel file \
    >>/var/log/vt-gui-yum.log 2>&1 || { tail -30 /var/log/vt-gui-yum.log; exit 1; }
rpm -q qt5-qtbase qt5-qtbase-devel gcc gcc-c++ glibc | sed 's/^/  /'

echo "== environnement =="
cat /etc/redhat-release
# Pas de « | head -1 » ici : sous set -o pipefail, head peut fermer le tube
# avant que le producteur ait fini et le build s'arrête sur SIGPIPE (141).
gcc --version | sed -n '1p'
g++ --version | sed -n '1p'
ldd --version | sed -n '1p'

QT_INC=/usr/include/qt5
QT_LIB=/usr/lib64

compile_file() {
    name=$(basename "$2")
    obj=${name%.*}
    $1 -O2 -Wall -std=gnu99 -Wno-unused-function -DSTATIC=static -DINIT= -D_FILE_OFFSET_BITS=64 \
        -I./Ventoy2Disk \
        -I./Ventoy2Disk/Core \
        -I./Ventoy2Disk/Web \
        -I./Ventoy2Disk/QT \
        -I./Ventoy2Disk/Include \
        -I./Ventoy2Disk/Lib/libhttp/include \
        -I./Ventoy2Disk/Lib/fat_io_lib/include \
        -I./Ventoy2Disk/Lib/xz-embedded/linux/include \
        -I./Ventoy2Disk/Lib/xz-embedded/linux/include/linux \
        -I./Ventoy2Disk/Lib/xz-embedded/userspace \
        -I./Ventoy2Disk/Lib/exfat/src/libexfat \
        -I./Ventoy2Disk/Lib/exfat/src/mkfs \
        -I./Ventoy2Disk/Lib/fat_io_lib \
        -c "$2" -o "${obj}.o"
}

compile_dir() {
    for i in $(ls "$1"/*.c); do compile_file "$2" "$i"; done
}

echo "== compilation (bibliothèque statique du fork) =="
compile_dir ./Ventoy2Disk/Core gcc
compile_dir ./Ventoy2Disk/Web gcc
compile_dir ./Ventoy2Disk/QT gcc
compile_dir ./Ventoy2Disk/Lib/exfat/src/libexfat gcc
compile_dir ./Ventoy2Disk/Lib/exfat/src/mkfs gcc
compile_dir ./Ventoy2Disk/Lib/fat_io_lib gcc
compile_file gcc Ventoy2Disk/Lib/xz-embedded/linux/lib/decompress_unxz.c

rm -f libVentoyQT_x86_64.a
ar -rcs libVentoyQT_x86_64.a ./*.o
rm -f ./*.o

echo "== compilation (frontend Qt, moc versionnés du dépôt) =="
DEFINES="-DQT_CHECK_EUID -DQT_DEPRECATED_WARNINGS -DSTATIC=static -DINIT= -DQT_NO_DEBUG -DQT_WIDGETS_LIB -DQT_GUI_LIB -DQT_CORE_LIB"
CXXFLAGS="-pipe -O2 -std=gnu++11 -Wall -W -D_REENTRANT -fPIC $DEFINES -Wno-deprecated-declarations"
INCPATH="-I./Ventoy2Disk -I. -I./Ventoy2Disk/Core -I./Ventoy2Disk/Web -I./Ventoy2Disk/QT -I./Ventoy2Disk/QT/build -I./Ventoy2Disk/Include -I./Ventoy2Disk/Lib/libhttp/include -I./Ventoy2Disk/Lib/fat_io_lib/include -I./Ventoy2Disk/Lib/xz-embedded/linux/include -I./Ventoy2Disk/Lib/xz-embedded/linux/include/linux -I./Ventoy2Disk/Lib/xz-embedded/userspace -I./Ventoy2Disk/Lib/exfat/src/libexfat -I./Ventoy2Disk/Lib/fat_io_lib -I$QT_INC -I$QT_INC/QtWidgets -I$QT_INC/QtGui -I$QT_INC/QtCore"

for src in main partcfgdialog ventoy2diskwindow; do
    g++ -c $CXXFLAGS $INCPATH -o "${src}.o" "./Ventoy2Disk/QT/${src}.cpp"
done
for src in moc_partcfgdialog moc_ventoy2diskwindow; do
    g++ -c $CXXFLAGS $INCPATH -o "${src}.o" "./Ventoy2Disk/QT/build/${src}.cpp"
done

g++ -Wl,-O1 -Wl,-rpath-link,"$QT_LIB" -L"$QT_LIB" -o Ventoy2Disk.qt5_64 ./*.o \
    ./libVentoyQT_x86_64.a \
    "$QT_LIB/libQt5Widgets.so" "$QT_LIB/libQt5Gui.so" "$QT_LIB/libQt5Core.so" -lpthread

# L'amont ne strippe pas ce binaire (build_qt.sh) : on garde le même profil que
# l'officiel, table de symboles comprise.
rm -f ./*.o

echo "== ABI du binaire produit =="
file Ventoy2Disk.qt5_64
readelf -d Ventoy2Disk.qt5_64 | grep -E 'NEEDED|RUNPATH|RPATH' | sed 's/^/  /'
max=$(readelf --version-info Ventoy2Disk.qt5_64 | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tail -1)
echo "  max GLIBC requis : ${max:-aucun}"
if [ -n "${max:-}" ]; then
    want="GLIBC_$TARGET_GLIBC"
    if [ "$(printf '%s\n%s\n' "$want" "$max" | sort -V | tail -1)" != "$want" ]; then
        echo "  [ECHEC] $max > $want : ABI incompatible"
        exit 3
    fi
    echo "  [ok] $max <= $want"
fi
