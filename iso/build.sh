#!/usr/bin/env bash
# Build a minimal CachyOS-based live ISO that boots straight into Cosmalia.
#
# Run as the normal user (makepkg refuses to run as root).  Only mkarchiso is
# invoked through sudo.  Nothing on the host is installed or overwritten:
# packages are built into iso/local-repo and the ISO appears in iso/out/.
set -euo pipefail

ISO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$(cd -- "$ISO_DIR/.." && pwd)"
SOURCE_PROFILE="$ISO_DIR/profile"
REPO_DIR="${ISO_REPO_DIR:-$ISO_DIR/local-repo}"
OUT_DIR="${ISO_OUT_DIR:-$ISO_DIR/out}"
WORK_DIR="${ISO_WORK_DIR:-/tmp/opencode/cosmalia-iso-work}"
# Work on a copy: generated pacman.conf / mirrorlists never touch the source tree.
PROFILE="$WORK_DIR/profile"
COMP_SOURCE="${COMP_SOURCE_DIR:-$ISO_DIR/../../cosmic-comp-traffic}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
SUDO=(); (( EUID == 0 )) || SUDO=(sudo)

command -v makepkg >/dev/null || { echo "makepkg not found" >&2; exit 1; }
command -v repo-add >/dev/null || { echo "repo-add not found (install pacman)" >&2; exit 1; }
command -v mkarchiso >/dev/null || { echo "mkarchiso not found (install archiso)" >&2; exit 1; }
command -v limine >/dev/null || { echo "limine not found (install limine)" >&2; exit 1; }

mkdir -p "$REPO_DIR" "$OUT_DIR"
# mkarchiso uses _run_once markers in the work dir; reuse would silently skip
# the changed profile files.  This directory is build-only scratch space.
"${SUDO[@]}" rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cp -a "$SOURCE_PROFILE" "$PROFILE"
rm -f "$OUT_DIR"/*.iso

# ---------------------------------------------------------------------------
# 0. Boost ABI compatibility for the packaged Calamares.
#    cachyos-calamares-next was built against Boost.Python 1.91 while the
#    current CachyOS repos ship boost-libs 1.92.  Ship the 1.91 shared
#    libraries side by side (different SONAMEs, no pacman conflict) so the
#    installer can actually start.  Remove this once the package is rebuilt.
# ---------------------------------------------------------------------------
BOOST_URL="${ISO_BOOST_URL:-https://archive.archlinux.org/packages/b/boost-libs/boost-libs-1.91.0-1-x86_64.pkg.tar.zst}"
BOOST_CACHE="${ISO_BOOST_CACHE:-$ISO_DIR/local-repo/.boost-libs-1.91.0.pkg.tar.zst}"
if [[ ! -f "$BOOST_CACHE" ]]; then
  log "Downloading boost-libs 1.91 for Calamares ABI compatibility"
  curl -fsSL -o "$BOOST_CACHE" "$BOOST_URL"
fi
mkdir -p "$WORK_DIR/boost191" "$PROFILE/airootfs/usr/lib"
tar --zstd -xf "$BOOST_CACHE" -C "$WORK_DIR/boost191" usr/lib
cp -a "$WORK_DIR/boost191"/usr/lib/libboost_*.so.1.91.0 "$PROFILE/airootfs/usr/lib/"

# ---------------------------------------------------------------------------
# 1. Build cosmalia-session from this source tree (pure file-copy package).
# ---------------------------------------------------------------------------
log "Building cosmalia-session package from $SRC_DIR"
(
  cd "$SRC_DIR"
  # Pure file-copy package: runtime deps are pulled into the ISO by pacstrap,
  # so do not require them on the build host (CI has none of them installed).
  PKGDEST="$REPO_DIR" makepkg --noconfirm --force --nodeps
)

# ---------------------------------------------------------------------------
# 2. Reuse the newest locally built cosmic-comp-traffic package.
#    Set COSMIC_COMP_PKG to override the source.
# ---------------------------------------------------------------------------
if [[ -n "${COSMIC_COMP_PKG:-}" ]]; then
  comp_pkg="$COSMIC_COMP_PKG"
  [[ -f "$comp_pkg" ]] || { echo "COSMIC_COMP_PKG does not exist: $comp_pkg" >&2; exit 1; }
else
  comp_pkg="$(find "$COMP_SOURCE/out" -maxdepth 1 -name 'cosmic-comp-traffic-*.pkg.tar.zst' \
              -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2- || true)"
  [[ -n "$comp_pkg" && -f "$comp_pkg" ]] || {
    echo "No cosmic-comp-traffic package found in $COMP_SOURCE/out" >&2
    echo "Build there first, or set COSMIC_COMP_PKG=/path/to/pkg.tar.zst" >&2
    exit 1
  }
fi
log "Using $comp_pkg"
cp -f "$comp_pkg" "$REPO_DIR/"

# ---------------------------------------------------------------------------
# 3. Generate pacman configs and create a local package repository.
# ---------------------------------------------------------------------------
# Build-time config: host mirrors + our local repo.  Drop host-only options
# (DownloadUser, IgnorePkg, HoldPkg, eye candy) that do not belong in a chroot.
filter_pacman_conf() {
  sed -E \
    -e '/^DownloadUser[[:space:]]*=/d' \
    -e '/^IgnorePkg[[:space:]]*=/d' \
    -e '/^HoldPkg[[:space:]]*=/d' \
    -e '/^ILoveCandy$/d' \
    -e '/^Color$/d' \
    -e '/^VerbosePkgLists$/d' \
    "$1"
}

filter_pacman_conf /etc/pacman.conf > "$PROFILE/pacman.conf"
# No docs/manuals/translations in the live image (saves ~370 MiB installed).
# These must be inside [options]: appended at the end of the file they land in
# the last repository section, where pacman ignores them with a warning.
noextract_tmp="$PROFILE/pacman.conf.noextract"
awk '
  /^\[options\][[:space:]]*$/ {
    print
    print "NoExtract = usr/share/locale/*"
    print "NoExtract = usr/share/man/*"
    print "NoExtract = usr/share/doc/*"
    print "NoExtract = usr/share/help/*"
    print "NoExtract = usr/share/gtk-doc/*"
    next
  }
  { print }
' "$PROFILE/pacman.conf" >"$noextract_tmp"
mv "$noextract_tmp" "$PROFILE/pacman.conf"
grep -q '^NoExtract = usr/share/locale/\*$' "$PROFILE/pacman.conf" || {
  echo "build.sh: failed to add NoExtract to [options] in $PROFILE/pacman.conf" >&2
  exit 1
}
cat >> "$PROFILE/pacman.conf" <<EOF

# Packages that are not in any CachyOS/Arch repository.
[cosmalia]
SigLevel = Optional TrustAll
Server = file://$REPO_DIR
EOF

# Config shipped inside the live image (no local file:// repo).
filter_pacman_conf /etc/pacman.conf > "$PROFILE/airootfs/etc/pacman.conf"
mkdir -p "$PROFILE/airootfs/etc/pacman.d"
cp -f /etc/pacman.d/*mirrorlist "$PROFILE/airootfs/etc/pacman.d/"

# repo-add indexes every *.pkg.tar.zst in the directory, so packages left by
# previous builds would ship in the image and slow down metadata parsing.
# Keep only the most recently built file for each package name.
prune_local_repo() {
  local f name newest
  for f in "$REPO_DIR"/*.pkg.tar.zst; do
    [[ -e $f ]] || continue
    name=$(basename "$f" .pkg.tar.zst | sed -E 's/-[0-9]+:.*$//; s/-[0-9][^-]*-[^-]+-[^-]+$//')
    newest=$(find "$REPO_DIR" -maxdepth 1 -name "${name}-*.pkg.tar.zst" \
      -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
    if [[ -n $newest && $f != "$newest" ]]; then
      log "Pruning $(basename "$f") from the local repo (keeping $(basename "$newest"))"
      rm -f "$f"
    fi
  done
}
prune_local_repo

rm -f "$REPO_DIR/cosmalia.db.tar.gz" "$REPO_DIR/cosmalia.files.tar.gz"
repo-add "$REPO_DIR/cosmalia.db.tar.gz" "$REPO_DIR"/*.pkg.tar.zst >/dev/null
log "Local repository ready:"
find "$REPO_DIR" -maxdepth 1 -name '*.pkg.tar.zst' -printf '    %f\n' | sort

# ---------------------------------------------------------------------------
# 4. Build the ISO.
# ---------------------------------------------------------------------------
log "Running mkarchiso (work: $WORK_DIR, output: $OUT_DIR)"
"${SUDO[@]}" env "PATH=$PATH" mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROFILE"

# ---------------------------------------------------------------------------
# 5. Make the image isohybrid-bootable from USB on BIOS firmware.
#    mkarchiso embeds Limine's BIOS/UEFI El Torito images (see
#    profile/limine/); this writes Limine's MBR stage as well, so the same
#    ISO also boots when written raw to a stick.
# ---------------------------------------------------------------------------
iso="$(find "$OUT_DIR" -maxdepth 1 -name '*.iso' -print -quit)"
[[ -n "$iso" ]] || { echo "mkarchiso produced no ISO in $OUT_DIR" >&2; exit 1; }
log "Installing Limine BIOS stage into $(basename "$iso")"
"${SUDO[@]}" limine bios-install "$iso"

echo
log "Finished. ISO files:"
ls -lh "$OUT_DIR"/*.iso
