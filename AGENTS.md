# AGENTS.md

## What this project is

Cosmalia is an opinionated, minimal Wayland desktop session. It starts exactly
three things: the `cosmic-comp` compositor (from the `cosmic-comp-traffic`
fork), the Noctalia shell and `cosmic-settings-daemon`. Portals, PipeWire and
the rest come up on demand. The goal is a small, fast desktop under 400 MB RAM.

This repository contains:

- `files/` and `scripts/`: the session launcher, XDG session entry, systemd
  user units, portal configuration and the opt-in greeter helper.
- `PKGBUILD`, `cosmalia-session.spec`, `flake.nix`/`packages/`: Arch, Fedora
  and Nix packaging. The session files themselves are architecture-independent.
- `iso/`: an archiso-based CachyOS live ISO that boots straight into the
  desktop, ships the offline Calamares installer, and uses Limine on both UEFI
  and BIOS. `iso/build.sh` builds it; the `iso/*.sh` and `iso/*-probe.py`
  scripts test it in QEMU.
- `.github/workflows/`: lint, package and release automation. Tag pushes
  (`v<version>`) publish packages and attach the ISO to the GitHub release.

## Invariants to respect

- `cosmic-comp-traffic` is init-agnostic: it ships no systemd units, session
  launcher or desktop entry. This repository owns the systemd session launch
  path (`files/usr/bin/cosmalia-session`), the user units and the environment
  import (`systemctl --user import-environment`); the dinit variant owns the
  equivalent on systemd-free systems. Do not push any of that back into the
  compositor package.
- `VERSION` is the single source of truth for releases. The PKGBUILD fallback,
  Nix version and release tag must match it.
- Keep the session minimal — do not add always-running services or pull the
  buggy `xdg-desktop-portal-cosmic` backend back in.
- Installing the package must not silently change the user's greeter config;
  `cosmalia-session-default` is the explicit opt-in.
- The ISO is a CachyOS x86-64-v3 image; its kernel and userland require AVX2.
  See the compatibility notes in `README.md` before changing the base.
- The ISO installs `cosmalia-session` and `cosmic-comp-traffic` from the
  signed [cosmalia-repo](https://github.com/grigio/cosmalia-repo) repository
  (`https://grigio.github.io/cosmalia-repo/x86_64`), and the installed system
  keeps that repository configured for updates. Do not build those packages
  into the ISO from local source trees or use a local file repository.
- The ISO build must be self-contained: never rely on host pacman config,
  keyring or cached state. `pacman -r`/`pacstrap` uses the host `GPGDir`
  unless the build-time `pacman.conf` pins it to the seeded keyring; verify
  in the minimal CI container, not only on a host already using `[cosmalia]`.
- Generated outputs under `iso/out/`, `iso/cache/` and `iso/test-results/`
  are build/test artifacts, not source.
