# Cosmalia live ISO (CachyOS base)

A minimal, CachyOS-based live ISO that boots straight into the Cosmalia
desktop (`cosmic-comp-traffic` compositor + Noctalia shell).

> This image requires a CPU with **x86-64-v3 (AVX2)**. On older CPUs Limine
> starts, the kernel loads, and init then dies with `SIGILL`, so the machine
> reboots with no visible error. See the
> [CPU compatibility section](../README.md#cpu-compatibility--x86-64-v3--avx2-required)
> for how to check your hardware.

## What is in it

- Mainline CachyOS kernel (`linux-cachyos`) with an archiso initramfs and CPU microcode
- **Limine** boots the live ISO on both UEFI and BIOS (El Torito plus an
  isohybrid MBR for USB sticks); the installed system uses Limine too
- CachyOS/Arch repos configured in the live system
- `cosmalia-session`, `cosmic-comp-traffic` and `tinyasr-blood` installed from
  the signed
  [Cosmalia package repository](https://github.com/grigio/cosmalia-repo)
  (`https://grigio.github.io/cosmalia-repo/x86_64`). `build.sh` verifies and
  imports the repository signing key at build time; `[cosmalia]` is configured
  with `SigLevel = Required` and stays in the installed system, so `pacman -Syu`
  updates those packages from the repository
- Noctalia, portals, pipewire/wireplumber, polkit, NetworkManager, Alacritty,
  Nautilus (file manager), Brave, `wtype` (global typing for `tinyasr-blood`)
- zram swap (`zram-size = min(ram/2, 4096)`, zstd) with `systemd-oomd` enabled
  in both the live and installed system
- greetd + gtkgreet (in `cage`) as the login manager: `initial_session`
  autologins `liveuser` into Cosmalia, logging out returns to the GTK greeter
  with Cosmalia preselected (`/etc/greetd/config.toml`)
- **CachyOS installer**: Calamares (`cachyos-calamares-next`) in offline mode
  installs this exact live environment to disk. Launch **Install Cosmalia**
  from the app menu, or run `cosmalia-installer`. Bootloader is **Limine**
  (UEFI and BIOS), with a normal non-archiso initramfs generated on install
- No KDE/GNOME; Noctalia settings are sanitised (no user paths or plugins) and
  the current user's cosmic-comp shortcuts are shipped in skel
- Trimmed: no `foot` (Alacritty is the terminal), no remote-fs or p11-kit
  socket; the buggy cosmic portal backend and the keyring prompter are
  disabled via D-Bus stubs. AT-SPI is off in the live kiosk via
  `environment.d/00-cosmalia-live.conf`. Docs, man pages and translations
  are excluded with `NoExtract` in `[options]` (saves ~370 MiB installed;
  the old placement in a repository section was silently ignored). The
  live-only keyboard-layout detector and these overrides are removed by
  `cosmalia-postinstall` when installing to disk.

The Limine menu has four entries. The default three read the squashfs from the
medium with `copytoram=n cow_spacesize=1G`; **Cosmalia Live (copy to RAM,
faster USB)** uses `copytoram=auto cow_spacesize=2G` for slow media. The
default keeps live RAM modest — copying the 1.7 GB image into RAM needs far
more memory than the session itself. The kernel cmdline for all entries is in
`profile/limine/limine.conf`.

## Build

```sh
# host needs: archiso mkinitcpio-archiso squashfs-tools limine curl
./build.sh
```

`build.sh` fetches the Cosmalia repository signing key and fails if its
fingerprint does not match `2CA9C0157338039326B8EBA5F346B6CF0A04CDCF`. Override
the repository or key URL with `ISO_COSMALIA_REPO_URL` /
`ISO_COSMALIA_REPO_KEY_URL` if needed.

It also fetches Boost 1.91 libraries from the Arch package archive: the
packaged `cachyos-calamares-next` is still built against that ABI while
CachyOS currently ships Boost 1.92. They are added side by side in the image.
Set `ISO_BOOST_URL` / `ISO_BOOST_CACHE` to override the source; the cache
lives in `cache/` by default.

Outputs:

- `out/cosmalia-cachyos-<version>-x86_64.iso`

Nothing is installed on the host; only `mkarchiso` (and the pacman keyring
seeding) runs via `sudo`.

## Test in QEMU

```sh
./test.sh              # verify the live desktop and greeter
./test-installer.sh    # boot with a blank disk and exercise the installer
```

Both boot the ISO with KVM, OVMF (UEFI), QXL graphics and a serial console.
`test.sh` uses QEMU's guest agent to verify packages/services inside the VM and
captures screenshots of the desktop and the greetd greeter. It also checks
memory: the probe sums the PSS of `cosmic-comp`, `noctalia` and
`cosmic-settings-daemon` and fails the test if they exceed
`COSMALIA_MEMORY_LIMIT_MIB` (default 400 MiB, raised to 600 MiB by `test.sh`
because QXL software rendering inflates PSS). Measure the real-hardware
figure with `../scripts/measure-memory.sh`.

`test-installer.sh` attaches an empty 40 GiB virtio disk, checks that
Calamares/Limine and the custom configuration are present, then starts
Calamares in the live Wayland session and captures a screenshot. Evidence is
written under `test-results/installer/`.

For a full interactive installation, leave the VM running with
`./run-installer-vm.sh` and drive the wizard with
`python3 installer-drive.py test-results/installer`. Afterwards boot the
installed disk with `./test-installed.sh`. Helper tools: `qga.py` (run
commands in the guest via QEMU Guest Agent), `vmctl.py` (keyboard, mouse,
screenshots), e.g.:

```sh
python3 vmctl.py test-results/installer screenshot welcome
python3 vmctl.py test-results/installer click 500 400
python3 vmctl.py test-results/installer shell 'lsblk /dev/vda'
```

`./run-installed-vm.sh` boots the installed disk in a persistent GTK window
(using the native Wayland backend, no XWayland). It reuses
`test-results/installer/disk.qcow2` and the OVMF variables containing Limine's
EFI entry; the monitor/QMP/serial/guest-agent sockets stay available for the
helpers above.
