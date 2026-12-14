# The RPM package of angband-ru for Fedora (task T9.1).
#
# packaging/fedora/build-rpm.sh builds it from the release tarball of
# packaging/release/make-tarball.sh; see "The Fedora packages" in
# BUILDING.md.  This file is a template: Source0, URL and the name in
# the changelog are placeholders (example.invalid) until the release is
# published.  rpmbuild needs only the tarball in SOURCES, under the name
# at the end of Source0.
#
# The version of the game is 3.0.5r-utf8 (VERSION_LABEL in
# src/defines.h).  The Version of an RPM cannot contain "-", so it is
# 3.0.5r_utf8: the same with "_" in place of "-", as in the pkgver of
# the Arch package.  srcversion is the version of the game, in the name
# of the tarball and of its top directory.

%global srcversion 3.0.5r-utf8

Name:           angband-ru
Version:        3.0.5r_utf8
Release:        1%{?dist}
Summary:        Russian translation of the dungeon exploration game Angband 3.0.5

# The game: the Moria/Angband license (COPYING.eng), which allows copying
# and distribution only for educational, research and not for profit
# purposes; SPDX has no identifier for it.  Built into the program: Lua
# 5.0.1 (MIT) and tolua (LicenseRef-Tolua of Fedora), in src/lua.
License:        LicenseRef-Moria-Angband AND MIT AND LicenseRef-Tolua
URL:            https://example.invalid/angband-ru
Source0:        https://example.invalid/angband-ru/releases/%{srcversion}/%{name}-%{srcversion}.tar.gz

BuildRequires:  gcc
BuildRequires:  make
BuildRequires:  ncurses-devel

%description
Angband is a single-player dungeon exploration game for the terminal,
inspired by the works of J. R. R. Tolkien: the player goes down into the
pits of Angband, the fortress of Morgoth, to defeat him.

This is the Russian translation 3.0.5r of Angband 3.0.5, converted from
KOI8-R to UTF-8 (version 3.0.5r-utf8). The game runs in a terminal
(curses) in a UTF-8 or KOI8-R locale. The command is angband-ru. The game
only reads its installed files; every user keeps the saved games, high
scores and settings in ~/.angband/Angband-ru.

%prep
%autosetup -n %{name}-%{srcversion}

%build
# --enable-user-dirs: the game only reads its lib folder and writes into
# the user directory of each user, ~/.angband/Angband-ru; no setgid.
# The lib folder is built into the program.  configure names the
# program angband-ru only when no --program-prefix is given, and
# %%configure gives an empty one, so the name is set here.
%configure --enable-user-dirs --with-libpath=%{_datadir}/%{name}/lib \
    --program-transform-name='s,^angband$,%{name},'
%make_build

%install
%make_install

%files
%license COPYING.eng
%doc readme.txt history.txt
%{_bindir}/%{name}
%{_datadir}/%{name}/

%changelog
* Mon Dec 14 2026 angband-ru packagers <angband-ru@example.invalid> - 3.0.5r_utf8-1
- First package, for Fedora 44 and newer, x86_64 and aarch64
- Angband 3.0.5r (the Russian translation of Angband 3.0.5) converted
  from KOI8-R to UTF-8; installed as /usr/bin/angband-ru without setgid:
  the files that the game writes are kept in the user directory
  ~/.angband/Angband-ru
