# GUI Qt x86_64 du fork, reconstruite avec l'ABI de l'officiel

Le paquet Linux du fork embarque par défaut le runtime de l'archive officielle,
GUI comprise. Or le correctif du fork (`SetVersionLabel`, taille de police
calculée pour que `1.1.19-Fork` tienne dans le libellé) n'existe que dans nos
sources : sans reconstruction, c'est le binaire officiel qui est livré.

Reconstruire sur l'hôte de build ne convient pas — un binaire compilé contre
glibc 2.39/Qt 5.15 hérite de `GLIBC_2.34+` (`__libc_start_main`) et relève
l'ABI du paquet. Cette chaîne reconstruit donc dans un **chroot CentOS 7
épinglé**, l'environnement du `Dockerfile` amont : gcc 4.8.5, Qt 5.9.7,
max `GLIBC_2.14`, mêmes `NEEDED` que l'officiel.

## Commande

```sh
bash dist/ventoy-sort-build/gui-abi/build_gui_linux_abi.sh
```

Elle produit `gui-abi/Ventoy2Disk.qt5` (ignoré par git) après avoir vérifié
l'ABI, la présence des symboles du correctif et un démarrage offscreen de 10 s.
`build_ventoy_sort_linux.sh` l'appelle à l'étape 5b et remplace
`tool/x86_64/Ventoy2Disk.qt5` dans le paquet ; `GUI_REBUILD=0` conserve les
binaires officiels.

## Ce qui est épinglé

| élément | épingle |
| --- | --- |
| système | couche Docker `library/centos:7` amd64 (7.9.2009), sha256 `2d473b07…` |
| paquets | `vault.centos.org/7.9.2009` (dépôt figé) : gcc 4.8.5, Qt 5.9.7 |
| ABI cible | `GLIBC_2.14` max, `NEEDED` identiques à `tool/x86_64/Ventoy2Disk.qt5` officiel |
| sources | `LinuxGUI/` du dépôt courant (le correctif du fork est donc inclus) |

## Prérequis et cache

Linux ou WSL : `unshare`, `chroot`, `tar`, `readelf`, `python3`, `curl` — pas de
démon Docker, pas de root (chroot en user namespace non privilégié). Le rootfs
et les paquets sont mis en cache dans `~/.cache/ventoy-gui-abi/centos7-7.9.2009`
(`--cache DIR` pour ailleurs, `--clean` pour repartir du rootfs épinglé). Le
premier appel télécharge ~73 Mo et installe les paquets ; les suivants réutilisent
le chroot.

Options : `--out PATH`, `--target-glibc X`, `--cache DIR`, `--clean`, `--no-smoke`.

## Vérifications faites par la chaîne

1. sha256 du rootfs comparé au digest de l'image avant toute compilation ;
2. `readelf` : max `GLIBC` ≤ cible, `NEEDED` identiques à l'officiel ;
3. symboles importés `_ZN12QFontMetricsC1ERK5QFont` et
   `_ZN5QFont12setPointSizeEi` (le correctif est bien compilé) ;
4. `QT_QPA_PLATFORM=offscreen` pendant 10 s : le processus doit être encore
   vivant (la fenêtre et le libellé sont construits).

Deux exécutions complètes produisent le même sha256
(`cbc5fdd475bd1cdf518aa3a102e2dd5a00def692d1a95cf6f63bbd7de10271f1` avec la
chaîne actuelle) ; la chaîne est déterministe parce que le rootfs, les paquets,
les sources et les drapeaux sont figés.
