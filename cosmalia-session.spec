# Cosmalia session RPM spec file
# Fedora package for Cosmalia: a minimal COSMIC-based Wayland desktop
# built on cosmic-comp-traffic and Noctalia.
#
# Build: rpmbuild -ba cosmalia-session.spec
# Requires: rpmbuild, rpmdevtools, fedora-review

Name:           cosmalia-session
Version:        %{version}
Release:        %{release}%{?dist}
Summary:        Minimal COSMIC desktop with cosmic-comp-traffic and Noctalia

License:        MIT
URL:            https://github.com/grigio/cosmalia-session
Source0:        cosmalia-session-%{version}.tar.gz

BuildArch:      noarch
BuildRequires:  systemd-rpm-macros
Requires:       cosmic-comp-traffic
Requires:       noctalia
Requires:       cosmic-settings-daemon
Requires:       xdg-desktop-portal-wlr
Requires:       xdg-desktop-portal-gtk
Requires:       polkit
Requires:       gnome-keyring
Requires:       wireplumber

# Optional applications / helpers, not needed to start the session.
# Screenshots go through xdg-desktop-portal-wlr, not cosmic-screenshot.
Recommends:     cosmic-settings
Recommends:     cosmic-screenshot
Recommends:     inotify-tools
Recommends:     polkit-gnome
# Enabled by default in the live ISO, optional for package installs.
Recommends:     zram-generator
Recommends:     systemd-oomd

# Obsoletes the old package name
Obsoletes:      cosmic-comp-traffic-session < %{version}
Provides:       cosmic-comp-traffic-session = %{version}
Conflicts:      cosmic-comp-traffic-session

%description
Cosmalia is a minimal COSMIC-based Wayland desktop environment designed to run
in less than 400 MB of RAM. It uses cosmic-comp-traffic (a patched COSMIC compositor
with macOS-style traffic-light decorations, wlr-foreign-toplevel support,
3-finger workspace swipe, and in-process Alt+Tab) together with Noctalia
(shell, bar, dock, launcher, notifications, lock screen, idle/suspend handling,
polkit agent, MPRIS, and screensaver).

Portal backends:
- xdg-desktop-portal-gtk: FileChooser (GTK4/libadwaita picker) and fallback
- xdg-desktop-portal-wlr: ScreenCast and Screenshot
xdg-desktop-portal-cosmic is intentionally not used: it is currently buggy.

This package installs:
- The session launcher (/usr/bin/cosmalia-session)
- The XDG session entry (/usr/share/wayland-sessions/cosmalia.desktop)
- Systemd user units for the session target, Noctalia, and cosmic-settings-daemon
- Drop-ins that stop the portal backends with the session
- Portal configuration for xdg-desktop-portal
- A helper script to make Cosmalia the default in gtkgreet (/usr/bin/cosmalia-session-default)

The package does NOT edit /etc/greetd and does NOT make Cosmalia the default
session; run `sudo cosmalia-session-default` explicitly to do that.

%prep
%autosetup -n cosmalia-session-%{version} -p1

%build
# No build step needed - all files are pre-built in the source tree
# The source is the repo itself, layout mirrors /

%install
rm -rf %{buildroot}

# Install the file tree from files/ (mirrors /)
cp -a files/. %{buildroot}/

# Install the helper script
install -Dm755 scripts/set-default-greetd.sh %{buildroot}/%{_bindir}/cosmalia-session-default

# Install documentation
install -Dm644 README.md %{buildroot}/%{_docdir}/%{name}/README.md
install -Dm644 LICENSE %{buildroot}/%{_licensedir}/%{name}/LICENSE

%files
%{_bindir}/cosmalia-session
%{_bindir}/cosmalia-session-default
%{_datadir}/wayland-sessions/cosmalia.desktop
%{_datadir}/xdg-desktop-portal/cosmalia-portals.conf
%{_prefix}/lib/systemd/user/cosmalia-session.target
%{_prefix}/lib/systemd/user/noctalia.service
%{_prefix}/lib/systemd/user/cosmic-settings-daemon.service
%{_prefix}/lib/systemd/user/xdg-desktop-portal.service.d/cosmalia.conf
%{_prefix}/lib/systemd/user/xdg-desktop-portal-wlr.service.d/cosmalia.conf
%{_prefix}/lib/systemd/user/org.freedesktop.impl.portal.desktop.wlr.service.d/cosmalia.conf
%{_docdir}/%{name}/README.md
%license %{_licensedir}/%{name}/LICENSE

%changelog
* Wed Dec 02 2026 grigio <grigio.org> - %{version}-1
- See https://github.com/grigio/cosmalia-session/releases for changes