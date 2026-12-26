#!/usr/bin/env bash
# Build a minimal CachyOS-based live ISO that boots straight into Cosmalia.
#
# Run as the normal user (sudo is used for mkarchiso and the pacman keyring) or
# as root. Nothing on the host is installed or overwritten: the Cosmalia
# packages come from the signed repository (https://github.com/grigio/cosmalia-repo),
# the rest from CachyOS/Arch mirrors, and the ISO appears in iso/out/.
set -euo pipefail

ISO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_PROFILE="$ISO_DIR/profile"
OUT_DIR="${ISO_OUT_DIR:-$ISO_DIR/out}"
WORK_DIR="${ISO_WORK_DIR:-/tmp/opencode/cosmalia-iso-work}"
CACHE_DIR="${ISO_CACHE_DIR:-$ISO_DIR/cache}"
# Work on a copy: generated pacman.conf / mirrorlists never touch the source tree.
PROFILE="$WORK_DIR/profile"

REPO_URL="${ISO_COSMALIA_REPO_URL:-https://grigio.github.io/cosmalia-repo/x86_64}"
REPO_KEY_URL="${ISO_COSMALIA_REPO_KEY_URL:-https://grigio.github.io/cosmalia-repo/cosmalia-repo.gpg}"
REPO_KEY_FPR="2CA9C0157338039326B8EBA5F346B6CF0A04CDCF"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
SUDO=(); (( EUID == 0 )) || SUDO=(sudo)

for cmd in mkarchiso limine curl pacman-key gpg; do
  command -v "$cmd" >/dev/null || { echo "$cmd not found" >&2; exit 1; }
done

mkdir -p "$OUT_DIR" "$CACHE_DIR"
# mkarchiso uses _run_once markers in the work dir; reuse would silently skip
# the changed profile files.  This directory is build-only scratch space.
"${SUDO[@]}" rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cp -a "$SOURCE_PROFILE" "$PROFILE"
# Ignored build artifacts can linger in the source profile; never let an old
# keyring, mirrorlists or pacman.conf leak into the ISO.
rm -rf "$PROFILE/airootfs/etc/pacman.d"
rm -f "$OUT_DIR"/*.iso

# ---------------------------------------------------------------------------
# 0. Boost ABI compatibility for the packaged Calamares.
#    cachyos-calamares-next was built against Boost.Python 1.91 while the
#    current CachyOS repos ship boost-libs 1.92.  Ship the 1.91 shared
#    libraries side by side (different SONAMEs, no pacman conflict) so the
#    installer can actually start.  Remove this once the package is rebuilt.
# ---------------------------------------------------------------------------
BOOST_URL="${ISO_BOOST_URL:-https://archive.archlinux.org/packages/b/boost-libs/boost-libs-1.91.0-1-x86_64.pkg.tar.zst}"
BOOST_CACHE="${ISO_BOOST_CACHE:-$CACHE_DIR/boost-libs-1.91.0.pkg.tar.zst}"
if [[ ! -f "$BOOST_CACHE" ]]; then
  log "Downloading boost-libs 1.91 for Calamares ABI compatibility"
  curl -fsSL -o "$BOOST_CACHE" "$BOOST_URL"
fi
mkdir -p "$WORK_DIR/boost191" "$PROFILE/airootfs/usr/lib"
tar --zstd -xf "$BOOST_CACHE" -C "$WORK_DIR/boost191" usr/lib
cp -a "$WORK_DIR/boost191"/usr/lib/libboost_*.so.1.91.0 "$PROFILE/airootfs/usr/lib/"

# ---------------------------------------------------------------------------
# 1. Trust the signed Cosmalia package repository.
#    Seed the airootfs pacman keyring before mkarchiso runs pacstrap so both
#    the CachyOS/Arch packages and [cosmalia] are signature-checked during the
#    build.  The same keyring and pacman.conf ship in the live image and are
#    copied to disk by the installer, so pacman keeps updating
#    cosmalia-session and cosmic-comp-traffic from [cosmalia] after install.
# ---------------------------------------------------------------------------
log "Fetching Cosmalia repository key"
KEY_FILE="$WORK_DIR/cosmalia-repo.gpg"
curl -fsSL -o "$KEY_FILE" "$REPO_KEY_URL"
key_fpr="$(gpg --batch --with-colons --show-keys "$KEY_FILE" 2>/dev/null \
  | awk -F: '$1 == "fpr" { print $10; exit }')"
if [[ "$key_fpr" != "$REPO_KEY_FPR" ]]; then
  echo "unexpected Cosmalia repository key fingerprint: ${key_fpr:-none} (expected $REPO_KEY_FPR)" >&2
  exit 1
fi

mkdir -p "$PROFILE/airootfs/etc/pacman.d"
cp -f "$KEY_FILE" "$PROFILE/airootfs/etc/pacman.d/cosmalia-repo.gpg"

KEYRING="$PROFILE/airootfs/etc/pacman.d/gnupg"
"${SUDO[@]}" install -d -m 700 "$KEYRING"
"${SUDO[@]}" pacman-key --gpgdir "$KEYRING" --init
"${SUDO[@]}" pacman-key --gpgdir "$KEYRING" --populate archlinux cachyos
"${SUDO[@]}" pacman-key --gpgdir "$KEYRING" --add "$KEY_FILE"
"${SUDO[@]}" pacman-key --gpgdir "$KEYRING" --lsign-key "$REPO_KEY_FPR"
"${SUDO[@]}" gpgconf --homedir "$KEYRING" --kill all >/dev/null 2>&1 || true
"${SUDO[@]}" find "$KEYRING" -type s -delete
"${SUDO[@]}" chown -R "$(id -u):$(id -g)" "$KEYRING"

# ---------------------------------------------------------------------------
# 2. Generate pacman configs and expose the [cosmalia] repository.
# ---------------------------------------------------------------------------
# Build-time config: host mirrors + the signed Cosmalia repository.  Drop
# host-only options (DownloadUser, IgnorePkg, HoldPkg, eye candy) that do not
# belong in a chroot, and drop any existing [cosmalia] section so it can be
# replaced with the canonical repository below.
filter_pacman_conf() {
  sed -E \
    -e '/^DownloadUser[[:space:]]*=/d' \
    -e '/^IgnorePkg[[:space:]]*=/d' \
    -e '/^HoldPkg[[:space:]]*=/d' \
    -e '/^GPGDir[[:space:]]*=/d' \
    -e '/^ILoveCandy$/d' \
    -e '/^Color$/d' \
    -e '/^VerbosePkgLists$/d' \
    "$1" | awk '
      /^\[cosmalia\][[:space:]]*$/ { skip = 1; next }
      skip && /^\[/ { skip = 0 }
      !skip { print }
    '
}

append_cosmalia_repo() {
  cat >>"$1" <<EOF

# Signed Cosmalia packages (https://github.com/grigio/cosmalia-repo).
[cosmalia]
SigLevel = Required
Server = $REPO_URL
EOF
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
append_cosmalia_repo "$PROFILE/pacman.conf"

# `pacman -r`/pacstrap reads /etc/pacman.d/gnupg on the build host by default,
# even with -G and a pre-seeded airootfs keyring. Pin the build-time config to
# the seeded keyring so the build works without host keyring state.
awk -v gpgdir="$KEYRING" '
  /^\[options\][[:space:]]*$/ {
    print
    print "GPGDir = " gpgdir
    next
  }
  { print }
' "$PROFILE/pacman.conf" >"$PROFILE/pacman.conf.gpgdir"
mv "$PROFILE/pacman.conf.gpgdir" "$PROFILE/pacman.conf"
grep -q "^GPGDir = $KEYRING$" "$PROFILE/pacman.conf" || {
  echo "build.sh: failed to set GPGDir in $PROFILE/pacman.conf" >&2
  exit 1
}

# Config shipped inside the live image and inherited by the installed system.
filter_pacman_conf /etc/pacman.conf > "$PROFILE/airootfs/etc/pacman.conf"
append_cosmalia_repo "$PROFILE/airootfs/etc/pacman.conf"
mkdir -p "$PROFILE/airootfs/etc/pacman.d"
cp -f /etc/pacman.d/*mirrorlist "$PROFILE/airootfs/etc/pacman.d/"

# ---------------------------------------------------------------------------
# 3. Build the ISO.
# ---------------------------------------------------------------------------
log "Running mkarchiso (work: $WORK_DIR, output: $OUT_DIR)"
"${SUDO[@]}" env "PATH=$PATH" mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROFILE"

# ---------------------------------------------------------------------------
# 4. Make the image isohybrid-bootable from USB on BIOS firmware.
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
