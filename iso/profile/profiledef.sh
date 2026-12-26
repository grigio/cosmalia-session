#!/usr/bin/env bash
# shellcheck disable=SC2034

# Custom mkarchiso boot modes (must be sourced before mkarchiso validates the
# bootmodes array above).
# shellcheck source=limine/mkarchiso-limine.sh
# shellcheck disable=SC1091
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/limine/mkarchiso-limine.sh"

# Cosmalia live ISO — CachyOS base, minimal COSMIC/Noctalia desktop.
iso_name="cosmalia-cachyos"
iso_label="COSMALIA_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="Cosmalia <https://github.com/grigio/cosmalia-session>"
iso_application="Cosmalia Live (CachyOS)"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="cosmalia"
# archiso has no built-in Limine mode; these are defined in
# limine/mkarchiso-limine.sh (sourced above).  The same Limine menu and
# bootloader files serve both firmware types.
bootmodes=('bios.limine' 'uefi.limine')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
# Level 9 instead of 15: with copytoram=n the kernel decompresses every read
# from the ISO on demand, and zstd's smaller window at level 9 means less
# memory and noticeably faster first access. The size difference is modest.
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '9' '-b' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  # Pre-seeded pacman keyring (copied without modes by mkarchiso).
  ["/etc/pacman.d/gnupg/"]="0:0:700"
  ["/root"]="0:0:700"
  # /home/liveuser is created by mkarchiso from passwd + skel.
  ["/etc/sudoers.d/99-liveuser"]="0:0:440"
  ["/usr/local/bin/cosmalia-keyboard-detect"]="0:0:755"
  ["/usr/local/bin/cosmalia-installer"]="0:0:755"
  ["/usr/local/bin/cosmalia-postinstall"]="0:0:755"
  ["/usr/local/bin/cosmalia-limine-entries"]="0:0:755"
  ["/usr/local/bin/limine-install"]="0:0:755"
)
