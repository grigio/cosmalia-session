#!/usr/bin/env bash
# Measure the Cosmalia session's real memory use. RSS counts shared libraries
# in every process; PSS (proportional set size) is the useful number for a
# "under 400 MB" budget. Linux-only: reads /proc/<pid>/smaps_rollup.
set -euo pipefail

usage() {
    sed -n '2,7p' "$0"
}

show_all=0
while (( $# > 0 )); do
    case $1 in
        --all) show_all=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "usage: $0 [--all]" >&2; exit 1 ;;
    esac
    shift
done

core=(cosmic-comp noctalia cosmic-settings-daemon)
stack=(xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr
    wireplumber pipewire pipewire-pulse gnome-keyring
    gvfs gvfsd xdg-document-portal dbus-broker)

rss_of() { awk '/^VmRSS:/ { print $2 }' "/proc/$1/status" 2>/dev/null || echo 0; }
pss_of() { awk '/^Pss:/ { print $2 }' "/proc/$1/smaps_rollup" 2>/dev/null || echo 0; }
comm_of() { cat "/proc/$1/comm" 2>/dev/null || echo '?'; }

# Match an executable basename in /proc/<pid>/cmdline. Anchoring on a path
# separator (or start of string) keeps this script's own command line out.
pids_matching() {
    pgrep -f -- "(^|/)$1( |-|\$)" 2>/dev/null || true
}

collect() {
    local -A seen=()
    local name pid
    for name in "$@"; do
        while IFS= read -r pid; do
            [[ -n $pid ]] || continue
            [[ -n ${seen[$pid]:-} ]] && continue
            seen[$pid]=1
            printf '%s\n' "$pid"
        done < <(pids_matching "$name")
    done
}

report() {
    local label=$1 pid rss pss count=0 sum_rss=0 sum_pss=0
    shift
    printf '\n%s\n' "$label"
    printf '%-10s %-28s %10s %10s\n' PID PROCESS RSS_KB PSS_KB
    while IFS= read -r pid; do
        [[ -n $pid ]] || continue
        rss=$(rss_of "$pid")
        pss=$(pss_of "$pid")
        printf '%-10s %-28s %10s %10s\n' "$pid" "$(comm_of "$pid")" "$rss" "$pss"
        sum_rss=$((sum_rss + rss))
        sum_pss=$((sum_pss + pss))
        count=$((count + 1))
    done < <(collect "$@")
    printf '%-39s %10s %10s  (%d processes)\n' TOTAL "$sum_rss" "$sum_pss" "$count"
    printf 'Total: %s MiB RSS, %s MiB PSS\n' "$((sum_rss / 1024))" "$((sum_pss / 1024))"
}

report "Core session (compositor + shell + settings daemon)" "${core[@]}"
if (( show_all )); then
    report "On-demand session stack (portals, audio, gvfs, keyring, D-Bus)" \
        "${core[@]}" "${stack[@]}"
fi
