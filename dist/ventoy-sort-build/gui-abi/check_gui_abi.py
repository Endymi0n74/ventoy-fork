#!/usr/bin/env python3
"""Contrôle l'ABI d'un frontend Qt construit localement contre le binaire officiel.

Trois vérifications, toutes bloquantes :

  1. aucune version GLIBC supérieure à la cible (défaut 2.14) n'est référencée ;
  2. l'ensemble des bibliothèques NEEDED est identique à celui de l'officiel ;
  3. les symboles exigés (ceux du correctif du fork) sont bien importés.

Usage :
  check_gui_abi.py BINAIRE [--target-glibc 2.14]
                            [--reference BINAIRE_OFFICIEL | --reference-archive TAR.GZ]
                            [--require-symbol MANGLED]...

Code retour : 0 si tout passe, 1 sinon.
"""
import argparse
import os
import re
import subprocess
import sys
import tarfile
import tempfile

REF_MEMBER = "ventoy-1.1.19/tool/x86_64/Ventoy2Disk.qt5"
GLIBC_RE = re.compile(r"GLIBC_(\d+)\.(\d+)")


def vtuple(v):
    m = GLIBC_RE.search(v)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)


def readelf(*args):
    return subprocess.run(["readelf", *args], capture_output=True, text=True, check=True).stdout


def glibc_versions(path):
    return {m.group(0) for m in GLIBC_RE.finditer(readelf("--version-info", path))}


def needed(path):
    return sorted(set(re.findall(r"\(NEEDED\)\s+Shared library: \[([^\]]+)\]",
                                 readelf("-d", path))))


def imported_symbols(path):
    return readelf("-sW", "--dyn-syms", path)


def extract_reference(archive):
    with tarfile.open(archive, "r:gz") as tf:
        try:
            member = tf.getmember(REF_MEMBER)
        except KeyError:
            member = tf.getmember("./" + REF_MEMBER)
        tmp = tempfile.NamedTemporaryFile(delete=False, suffix=".qt5")
        tmp.write(tf.extractfile(member).read())
        tmp.close()
        return tmp.name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("binary")
    ap.add_argument("--target-glibc", default="2.14")
    ap.add_argument("--reference", help="binaire officiel de référence")
    ap.add_argument("--reference-archive", help="archive officielle contenant la référence")
    ap.add_argument("--require-symbol", action="append", default=[],
                    help="symbole importé (nom mangled) qui doit être présent")
    a = ap.parse_args()

    ok = True
    target = vtuple("GLIBC_" + a.target_glibc)

    print(f"  1. ABI de {os.path.basename(a.binary)}")
    vers = glibc_versions(a.binary)
    over = sorted((v for v in vers if vtuple(v) > target), key=vtuple)
    if over:
        print(f"    [FAIL] versions > GLIBC_{a.target_glibc} : {over}")
        ok = False
    else:
        print(f"    [ok] max GLIBC_{a.target_glibc} respecté "
              f"(référencées : {', '.join(sorted(vers, key=vtuple))})")

    ref, tmp = a.reference, None
    if not ref and a.reference_archive and os.path.isfile(a.reference_archive):
        ref = tmp = extract_reference(a.reference_archive)
    if ref and os.path.isfile(ref):
        print("  2. comparaison au binaire officiel")
        rv = glibc_versions(ref)
        print(f"    officiel : max {max(rv, key=vtuple)} | local : "
              f"{max(vers, key=vtuple) if vers else 'aucune'}")
        rn, ln = needed(ref), needed(a.binary)
        if rn == ln:
            print(f"    [ok] NEEDED identiques : {', '.join(rn)}")
        else:
            print(f"    [FAIL] NEEDED différents\n           officiel : {rn}\n           local    : {ln}")
            ok = False
    else:
        print("  2. [skip] pas de binaire de référence fourni")

    if a.require_symbol:
        print("  3. symboles du correctif du fork")
        syms = imported_symbols(a.binary)
        for want in a.require_symbol:
            if want in syms:
                print(f"    [ok] {want} importé")
            else:
                print(f"    [FAIL] {want} absent")
                ok = False

    if tmp:
        os.unlink(tmp)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
