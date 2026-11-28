#!/usr/bin/env bash
# shellcheck disable=SC2154
# Custom mkarchiso boot modes for the Cosmalia live ISO.
#
# archiso has no native Limine mode, so profiledef.sh sources this file and
# mkarchiso picks the functions up by name (just like its own
# _make_bootmode_uefi.grub / _add_xorrisofs_options_uefi.grub).  The layout
# follows Limine's documented BIOS/UEFI hybrid ISO recipe:
#   https://github.com/limine-bootloader/limine/blob/trunk/USAGE.md
#
# build.sh finishes the hybrid image with `limine bios-install <iso>` so the
# same image also boots from a USB stick on BIOS firmware.

# pacstrap_dir is only set by mkarchiso when the boot modes actually run,
# so resolve the Limine data directory at call time, not when sourced.
_limine_data() { printf '%s/usr/share/limine' "${pacstrap_dir}"; }

_limine_msg() {
    if declare -F _msg_info >/dev/null; then
        _msg_info "$*"
    else
        printf '[limine] %s\n' "$*"
    fi
}

# Render the shared menu template into a concrete limine.conf.
_limine_render_conf() {
    sed "s|%ISO_LABEL%|${iso_label}|g;
         s|%INSTALL_DIR%|${install_dir}|g;
         s|%ARCH%|${arch}|g;
         s|%ARCHISO_UUID%|${iso_uuid}|g" \
        "${profile}/limine/limine.conf" >"$1"
    chmod 0644 "$1"
}

_validate_requirements_bootmode_bios.limine() {
    if [[ ! -d "${profile}/limine" || ! -f "${profile}/limine/limine.conf" ]]; then
        _msg_error "Validating '${bootmode}': '${profile}/limine/limine.conf' is missing!" 0
        (( validation_error=validation_error+1 ))
    fi
}

_validate_requirements_bootmode_uefi.limine() {
    _validate_requirements_bootmode_bios.limine
}

_make_bootmode_bios.limine() {
    _limine_msg "Setting up Limine for BIOS booting..."
    install -d -m 0755 -- "${isofs_dir}/boot/limine"
    local data
    data="$(_limine_data)"
    install -m 0644 -- "${data}/limine-bios-cd.bin" "${isofs_dir}/boot/limine/"
    install -m 0644 -- "${data}/limine-bios.sys" "${isofs_dir}/boot/limine/"
    install -m 0644 -- "${data}/limine-uefi-cd.bin" "${isofs_dir}/boot/limine/"
    _limine_render_conf "${isofs_dir}/boot/limine/limine.conf"
    _limine_msg "Done! Limine set up for BIOS booting."
}

_make_bootmode_uefi.limine() {
    _limine_msg "Setting up Limine for UEFI booting..."
    # El Torito UEFI boot image (limine-uefi-cd.bin is added by the matching
    # _add_xorrisofs_options_* function below; the file itself is copied by
    # the BIOS mode, which always runs in this profile).
    local data
    data="$(_limine_data)"
    [[ -f "${isofs_dir}/boot/limine/limine-uefi-cd.bin" ]] || {
        install -d -m 0755 -- "${isofs_dir}/boot/limine"
        install -m 0644 -- "${data}/limine-uefi-cd.bin" "${isofs_dir}/boot/limine/"
    }
    # Also expose the standard EFI fallback path: this makes the ISO bootable
    # after file-system transposition (copying its contents to a FAT USB).
    install -d -m 0755 -- "${isofs_dir}/EFI/BOOT"
    install -m 0644 -- "${data}/BOOTX64.EFI" "${isofs_dir}/EFI/BOOT/BOOTX64.EFI"
    if [[ -f "${data}/BOOTIA32.EFI" ]]; then
        install -m 0644 -- "${data}/BOOTIA32.EFI" "${isofs_dir}/EFI/BOOT/BOOTIA32.EFI"
    fi
    _limine_render_conf "${isofs_dir}/EFI/BOOT/limine.conf"
    _limine_msg "Done! Limine set up for UEFI booting."
}

_add_xorrisofs_options_bios.limine() {
    xorrisofs_options+=(
        '-b' 'boot/limine/limine-bios-cd.bin'
        '-no-emul-boot'
        '-boot-load-size' '4'
        '-boot-info-table'
    )
}

_add_xorrisofs_options_uefi.limine() {
    xorrisofs_options+=(
        '--efi-boot' 'boot/limine/limine-uefi-cd.bin'
        '-efi-boot-part'
        '--efi-boot-image'
        '--protective-msdos-label'
    )
}
