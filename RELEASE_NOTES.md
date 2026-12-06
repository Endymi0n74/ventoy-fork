# Notes de version — v1.1.19-Fork

Release stable du fork **ventoy-fork**
(<https://github.com/Endymi0n74/ventoy-fork>), basée sur **Ventoy upstream
v1.1.19** (`ddea24e`, « 1.1.19 release », publié le 2026-12-04).

Tag annoté **`v1.1.19-Fork`**, sur la branche `master` synchronisée le
2026-12-06. Release précédente : `v1.1.18-Fork` (2026-10-09), toujours
téléchargeable ; son contenu détaillé est archivé dans
`RELEASE_NOTES-v1.1.18-Fork.md`.

Cette release apporte deux choses : la **synchronisation complète de l'amont
1.1.19** (sans toucher au tri fusion du fork) et la **GUI Qt du fork enfin
livrée dans le paquet Linux**, avec l'ABI de l'officiel.

## 1. Synchronisation amont : v1.1.19

Les 21 commits de `upstream/master` postérieurs à `v1.1.18` (`6116894a`),
jusqu'à `532782e`, ont été cherry-pickés dans `master` du fork. **Aucun
conflit** : aucun fichier modifié des deux côtés ne se recouvre — le tri
fusion du fork (`ventoy_cmd.c`) reste intact, et le fork ne diffère de
`upstream/master` que par ses 73 fichiers propres.

### Nouveautés officielles de v1.1.19

- Correctif de la régression du **mode grub2** introduite en 1.1.18
  (#3772, #3817).
- Correctif de la sonde de stockage pour **Ubuntu Server 22.04/24.04/26.04**
  (#3810).
- Correctif de la synchronisation des données dans `Ventoy2Disk.sh`
  (#3806).
- **Service de nettoyage** des fichiers de règles udev de VentoyPart.
- Correctif de démarrage pour **NixOS 2605+** (#3813) et pour le dernier
  **CoreOS** (#3797).
- Correctif du contrôle Plugson des entrées *Boot Conf Replace* (#3793).

### Également fusionné (au-delà du changelog)

- **Images MODS** : prise en charge expérimentale (`FUSEISO/vtoy_fuse_iso.c`,
  `IMG/cpio/ventoy/loop/mods/`, `INSTALL/grub/grub.cfg`), #3771.
- **Nettoyage udev** : service dédié sous systemd, équivalents
  sysvinit/openrc/runit, hooks arch/debian/nixos remaniés.
- **zstdcat 1.6.0** construit depuis les sources et livré dans
  `ventoy_arm64.cpio` (#3825).
- **Binaires générés retirés du dépôt** : les artefacts de build
  (`INSTALL/grub/*`, `INSTALL/EFI/BOOT/*.EFI`, cpio, `7za`, `zstdcat`) ne
  sont plus committés ; ils sont produits par `INSTALL/docker_ci_build.sh`,
  `INSTALL/ventoy_pack.sh` et `IMG/mkcpio.sh`.
- Scripts de build/CI optimisés, `grub-2.04/install.sh` mis à jour, chemin
  racine absolu dans `ventoy-hook-lib.sh`, garde-fou avant libération de
  pointeur dans `gfxmenu.c`.

## 2. Baseline officielle ré-épinglée sur 1.1.19

URL + SHA-256 de l'archive officielle sont épinglés partout où elle sert de
référence :

| où | fichier |
|---|---|
| workflow de paquet Windows | `.github/workflows/build-package.yml` |
| workflow de paquet Linux | `.github/workflows/build-package-linux.yml` |
| scripts de build | `BASE_ZIP` / `BASE_LINUX` (+ `BASE_LINUX_URL`, `BASE_LINUX_PIN`) |
| contrôles de paquet | `dist/check_release_pkg.py` (table `BASELINES`) |

- `ventoy-1.1.19-windows.zip` → `08c5b2ffabcb81da89eb24fc3607842cb58ada3ee67579f16682208aef685b00`
- `ventoy-1.1.19-linux.tar.gz` → `7eaa775fc5ecaef75ee81b5f0e98c976560db8e1d4032190ea8d70144da1e4a9`

Les inventaires sont **identiques** à ceux de 1.1.18 — 45 fichiers pour le zip
Windows, 137 pour le tar.gz Linux, mêmes noms — donc les garde-fous ne
changent pas : 5 contenus modifiés côté Windows (`Ventoy2Disk.exe`,
`altexe/Ventoy2Disk_X64.exe`, `boot/core.img.xz`,
`ventoy/ventoy.disk.img.xz`, `ventoy/version`) et 4 côté Linux, dont la GUI
reconstruite décrite ci-dessous. Le `grub.cfg` de 1.1.19 appelle
`vt_timeout_lock` / `vt_theme_lock` / `terminal_lock` / `lockfont` : les
chargeurs sont bien recompilés depuis les sources 1.1.19 assorties.

## 3. La GUI Qt du fork, enfin dans le paquet Linux

Le correctif du fork (`Ventoy2DiskWindow::SetVersionLabel`, taille de police
calculée pour que `1.1.19-Fork` tienne dans le libellé) n'existait jusqu'ici
que dans les sources : le paquet reprenait le binaire Qt de l'archive
officielle. Compiler sur l'hôte de build ne convient pas — un binaire lié à
glibc 2.39/Qt 5.15 relève l'ABI du paquet (`GLIBC_2.34` pour
`__libc_start_main`) alors que l'officiel plafonne à `GLIBC_2.14`.

La chaîne versionnée `dist/ventoy-sort-build/gui-abi/` reconstruit donc dans
un **chroot CentOS 7 épinglé** — l'environnement du `Dockerfile` amont :

- système : couche Docker `library/centos:7` amd64 (7.9.2009), épinglée par
  son digest `sha256:2d473b07…` ;
- compilateur : gcc 4.8.5 et Qt 5.9.7, installés depuis
  `vault.centos.org/7.9.2009` (dépôt figé) ;
- sources : `LinuxGUI/` du dépôt courant, donc le correctif du fork ;
- exécution : chroot dans un user namespace non privilégié
  (`unshare -Urmp --fork --map-root-user`) — ni démon Docker, ni root.

La chaîne vérifie le digest du rootfs avant toute compilation, puis l'ABI du
binaire produit contre la GUI officielle de `BASE_LINUX` : max `GLIBC_2.14`,
`NEEDED` identiques, symboles `_ZN12QFontMetricsC1ERK5QFont` et
`_ZN5QFont12setPointSizeEi` présents (le correctif est bien compilé), et
démarrage `QT_QPA_PLATFORM=offscreen` de 10 s (rc=124, processus vivant).
Deux exécutions complètes produisent le **même sha256**
(`cbc5fdd475bd1cdf518aa3a102e2dd5a00def692d1a95cf6f63bbd7de10271f1`,
281 040 octets).

Le binaire reconstruit a également été lancé dans une session graphique WSLg
(WSLg 1.0.79, XWayland) et vérifié à l'écran : le libellé « 1.1.19-Fork » y est
rendu en 169 px dans un cadre de 301 px, sans débordement.

Côté empaquetage, `GUI_REBUILD` passe à **1 par défaut** : l'étape 5b appelle
la chaîne, re-vérifie l'ABI contre le binaire officiel, puis remplace
`tool/x86_64/Ventoy2Disk.qt5` (mtime officiel restauré) avant l'assemblage.
`GUI_REBUILD=0` conserve les binaires officiels. Seule la cible x86_64 est
remplacée : les GUI i386, aarch64 et mips64el viennent de toolchains
distinctes et restent celles de l'officiel, comme la GUI Windows.

Chaîne de build et cache :

```sh
bash dist/ventoy-sort-build/gui-abi/build_gui_linux_abi.sh   # la chaîne seule
bash dist/ventoy-sort-build/build_ventoy_sort_linux.sh  # paquet complet (GUI incluse)
```

Le rootfs et les paquets CentOS sont mis en cache dans
`~/.cache/ventoy-gui-abi/centos7-7.9.2009` (`--cache DIR`, `--clean`).

## 4. Validation

- Harnais de tri autonome (`ventoy_sort_test.c` à la racine, 25
  régressions, `-Wall -Wextra -Werror`, sans Docker, WSL ni VM) :
  `python build_sort_test.py`, en mode normal et `--perf`.
- Mise en page de la version : `dist/tests/test_gui_version_layout.py`
  (largeur réelle du texte vs cadre déclaré, Qt/GTK/WebUI) et
  `dist/tests/test_gui_render.sh` (la vraie fenêtre Qt rendue hors écran,
  capture PNG).
- Contrôles de paquet `dist/check_release_pkg.py` : empreinte, marqueur du
  fork dans les trois chargeurs EFI, inventaire et contenus vs baseline
  1.1.19 — quatre contenus modifiés côté Linux, dont
  `tool/x86_64/Ventoy2Disk.qt5`.
- Republication depuis un clone propre : deux exécutions complètes de la
  chaîne GUI donnent le même binaire, et le paquet produit le contient.
- Reproductibilité du paquet Linux :
  `dist/tests/test_linux_reproducibility.sh` construit deux fois dans deux
  racines isolées et compare octet à octet.

## Assets

| asset | taille | sha256 |
|---|---|---|
| `Ventoy-v1.1.19-Fork.zip` | 69 263 479 o | `86f8385dd0d6d4f42276c1db5576b6193d54b4a0c4011173a7c84808aec1ec55` |
| `Ventoy-v1.1.19-Fork.tar.gz` | 68 093 483 o | `e35734684d19048e6c30a02cdc604608b0386e982d78a3819114e1468dab7d70` |
| `ventoy-1.1.19-Fork-windows.zip` | 17 248 543 o | `85ba30c2b7934e6e3abc0c655bcbee3b9b9b43103ae4d0dc149f9fb9ec0effbd` |
| `ventoy-1.1.19-Fork-linux.tar.gz` | 20 879 227 o | `92febf0deed868fe20dbb6e5accd69d6b3852fc43dc6ab670814130c4ecaa38a` |
| `SHA256SUMS` | 183 o | `15e8b9bc843aafc404ba2c2de225bb0af344efea4838b5eb8a3d78c988e13136` |
| `SHA256SUMS-Fork-windows.txt` | 1 070 o | `87a231cc9fe12c6d79850fa278c7d99e3f21519e97ebddd26a57d84c6ce49b77` |
| `SHA256SUMS-Fork-linux.txt` | 868 o | `908d2a1a2427a7b33ee4b86c1f9ef3a87b519ecd3613646cb534cbffb544f358` |

Le paquet Linux contient bien le binaire GUI reconstruit :
`tool/x86_64/Ventoy2Disk.qt5` a le sha256
`cbc5fdd475bd1cdf518aa3a102e2dd5a00def692d1a95cf6f63bbd7de10271f1`, pour un
maximum `GLIBC_2.14` et les mêmes `NEEDED` que l'officiel — identique aux deux
exécutions de la chaîne locale. `dist/check_release_pkg.py` y voit 137 fichiers
et exactement quatre contenus modifiés.

Les deux premiers sont des **archives sources**, à compiler soi-même. Les deux
paquets binaires sont prêts à copier sur une clé USB ; les deux workflows
*Release package* et *Release package (Linux)* les construisent depuis ce tag
et les attachent à la release après les contrôles de paquet et la comparaison
du certificat MOK.

## Certificat Secure Boot

Empreinte du certificat MOK embarqué (secret du dépôt, inchangé) :

    8A:78:E8:AC:D9:88:D6:1E:ED:FF:97:64:8A:82:0A:F1:87:E0:10:CA:83:E5:27:B9:FA:6C:E2:06:DF:25:AA:89

Le certificat est à la racine de la partition `ventoy/`, sous le nom
`ENROLL_THIS_KEY_IN_MOKMANAGER.cer`. Sans enrôlement, avec Secure Boot actif
et la clé absente du store, le démarrage est **refusé**
(`Verification failed: (0x1A) Security Violation`). Procédure complète :
`dist/ventoy-sort-build/PROCEDURE-SECURE-BOOT.md`.

## Périmètre et limites

Validé : la synchro amont sans conflit, l'inventaire et les contenus des
paquets face à la baseline officielle 1.1.19, la reconstruction déterministe
de la GUI avec l'ABI de l'officiel, et sa présence dans le paquet Linux.

Non validé : un boot réel sur clé USB avec ce code ; les tests QEMU tournent
des ISO factices (menu et tri) et Secure Boot n'est pas enrôlé dans ces VM —
la validité des signatures y est vérifiée par `sbverify`. La GUI a été vue hors
écran et dans une session WSLg, mais pas sur un bureau X11/Wayland physique, et
la GUI Windows n'est pas modifiée.
