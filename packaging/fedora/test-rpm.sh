#!/usr/bin/env bash
#
# Check the Fedora packages made by packaging/fedora/build-rpm.sh (task
# T9.1): install each one in clean Fedora containers, play it, remove
# it.  See "The Fedora packages" in BUILDING.md.
#
# Usage: packaging/fedora/test-rpm.sh [--fedora N]... [--delay SECONDS]
#                                     PACKAGE...
#
#   --fedora N       test on Fedora N, e.g. 44 (repeatable; default: 44
#                    and 45, the releases that Fedora supports now)
#   --delay SECONDS  the --delay of tests/ptyrun.py (default: 0.6 when the
#                    package is for the architecture of the Docker
#                    machine, 2 when it runs through emulation)
#   -h, --help       this text
#
# The architecture of a package comes from its name, angband-ru-<version>-
# <release>.<arch>.rpm, aarch64 or x86_64.  For every package and release
# the script runs a container of the image fedora:N of that architecture
# (docker run --platform; the image is downloaded the first time, see
# base_image in build-rpm.sh), with the network for dnf.  The container
# gets the package, this script, and tests/ptyrun.py,
# tests/birth-keys.txt, tests/compare-raw.sh, tests/ref-raw/, the lib
# files of the tree and the documents (in a tar archive of their own) on
# its standard input, so the files of the tree are those of the working
# tree; nothing is mounted.  There:
#
# 1. rpm -qip, -qlpv: the fields (Name, Version and Release as in the
#    file name, the Version that of the game with "_" for "-",
#    Architecture, License, URL, Packager, Summary), the dependencies
#    (the libraries libc.so.6, libncursesw.so.6 and libtinfo.so.6, and
#    nothing else but versions of libc and of the dynamic linker,
#    rpmlib() and rtld()), no scriptlets or triggers,
#    and the files: owned by root:root, directories 755, files 644, the
#    program 755, no setuid or setgid; only /usr/bin/angband-ru, the lib
#    folder /usr/share/angband-ru/lib, the documents readme.txt and
#    history.txt in /usr/share/doc/angband-ru (%doc), COPYING.eng in
#    /usr/share/licenses/angband-ru (%license) and the build-id link of
#    the program in /usr/lib/.build-id.
# 2. The dependencies: dnf resolves the package in an empty installroot
#    (dnf install --assumeno), which must pull glibc and ncurses-libs
#    from the Fedora repositories.  Then dnf install ./PACKAGE in the
#    container (the image has these libraries already: bash needs them),
#    with the documents (the images set tsflags=nodocs in dnf.conf, which
#    the script removes); rpm -V; the
#    files: the lib folder the same as the lib files of the tree, the
#    documents and the license the same as in the tree; the program is
#    for the architecture and finds its libraries (ldd).
# 3. A user "player" (the tools of the test, python3, diffutils and
#    util-linux, and the locales ru_RU.UTF-8 and ru_RU.KOI8-R from
#    glibc-langpack-ru and glibc-gconv-extra, which has the KOI8-R
#    converter of glibc, are installed before step 1; under the qemu of
#    Colima also gcc for a shim of tcgetattr(), see make_shim).  As that
#    user,
#    through tests/ptyrun.py: in a KOI8-R terminal with -du= in the lib copy of
#    ptyrun.py, and in a UTF-8 terminal with the default user directory
#    ~/.angband/Angband-ru, a new character (tests/birth-keys.txt),
#    saved, loaded again and saved.  Each user directory must then have
#    save/<uid>.Test, apex/scores.raw, bone/ and the 13 data caches,
#    which tests/compare-raw.sh compares with the reference.  No other
#    file in the container may change (find -newer), the files of the
#    package must not change (rpm -V), and the run with -du= must not
#    make ~/.angband.
# 4. dnf remove angband-ru: every file and directory of the package is
#    gone, the package is not installed, and the user directory with the
#    savefile stays.
#
# Exit status: 0 all checks passed, 1 a check failed, 2 a usage error or
# Docker failed.

NAME=angband-ru
LIB_DIRS="edit file help info pref script"

# ---------------------------------------------------------------------------
# Inside the container
# ---------------------------------------------------------------------------

fails=0
bad() {
	echo "  BAD: $*"
	fails=$((fails + 1))
}
step() { echo "test-rpm: $*"; }

# untar ARCHIVE DIR: unpack ARCHIVE into DIR.  Under the qemu 7.0 of
# Colima (x86_64 on Apple silicon) GNU tar 1.35 of Fedora cannot unpack a
# file below a directory ("Cannot open: Function not implemented"), but
# it can write a member to its standard output: then every member is
# unpacked that way.
untar() {
	local archive=$1 dir=$2 f
	mkdir -p "$dir" || return 1
	tar -xf "$archive" -C "$dir" --no-same-owner 2>/dev/null && return 0
	echo "  (GNU tar cannot unpack here, under emulation: member by member)"
	tar -tf "$archive" | while IFS= read -r f; do
		case $f in
		*/) mkdir -p "$dir/$f" ;;
		*)
			mkdir -p "$dir/$(dirname "$f")" &&
				tar -xOf "$archive" "$f" >"$dir/$f"
			;;
		esac || exit 1
	done
}

# make_shim: /test/work/tcattr.so, tcgetattr() and tcsetattr() with the
# ioctls TCGETS and TCSETS*.  The glibc of Fedora 44 and 45 (2.42 and
# newer) uses TCGETS2 and TCSETS2, which the qemu 7.0 of Colima does not
# know: under that emulation (x86_64 on Apple silicon) every tcgetattr()
# fails with ENOSYS, curses cannot switch the terminal to raw mode, and
# the game reads no key.  The games of the test get this shim with
# LD_PRELOAD there, and only there; on a real machine the termios calls
# of glibc work.
make_shim() {
	cat >/test/work/tcattr.c <<'SHIM'
/* tcgetattr() and tcsetattr() with the ioctls TCGETS and TCSETS*, for
 * the test of the x86_64 package under the qemu 7.0 of Colima: the
 * glibc of Fedora 44 (2.42 and newer) uses TCGETS2 and TCSETS2, which
 * that qemu does not know (ENOSYS).  Used only there, by LD_PRELOAD. */
#include <errno.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>

struct kernel_termios {
	unsigned int c_iflag, c_oflag, c_cflag, c_lflag;
	unsigned char c_line;
	unsigned char c_cc[19];
};

int tcgetattr(int fd, struct termios *t)
{
	struct kernel_termios k;

	if (ioctl(fd, TCGETS, &k) < 0)
		return -1;
	memset(t, 0, sizeof *t);
	t->c_iflag = k.c_iflag;
	t->c_oflag = k.c_oflag;
	t->c_cflag = k.c_cflag;
	t->c_lflag = k.c_lflag;
	t->c_line = k.c_line;
	memcpy(t->c_cc, k.c_cc, sizeof k.c_cc);
	t->c_ispeed = t->c_ospeed = B38400;
	return 0;
}

int tcsetattr(int fd, int act, const struct termios *t)
{
	struct kernel_termios k;
	unsigned long req;

	switch (act) {
	case TCSANOW: req = TCSETS; break;
	case TCSADRAIN: req = TCSETSW; break;
	case TCSAFLUSH: req = TCSETSF; break;
	default: errno = EINVAL; return -1;
	}
	memset(&k, 0, sizeof k);
	k.c_iflag = t->c_iflag;
	k.c_oflag = t->c_oflag;
	k.c_cflag = t->c_cflag;
	k.c_lflag = t->c_lflag;
	k.c_line = t->c_line;
	memcpy(k.c_cc, t->c_cc, sizeof k.c_cc);
	return ioctl(fd, req, &k);
}
SHIM
	local try
	for try in 1 2 3; do
		gcc -O2 -Wall -shared -fPIC -o /test/work/tcattr.so /test/work/tcattr.c &&
			return 0
	done
	return 1
}

# check_package RPM ARCH: rpm -qip, -qlpv.
check_package() {
	local rpm=$1 arch=$2 want v n f

	step "1. the package (rpm -qip, -qlpv)"
	rpm -qip "$rpm" >/test/work/info.txt 2>&1 || {
		bad "rpm -qip failed"
		return
	}
	sed 's/^/  | /' /test/work/info.txt
	q() { rpm -qp --qf "$1" "$rpm"; }
	[ "$(q '%{NAME}')" = $NAME ] || bad "Name: $(q '%{NAME}')"
	want=$(q '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}.rpm')
	[ "$want" = "${rpm##*/}" ] || bad "the package is $want, not ${rpm##*/}"
	[ "$(q '%{VERSION}')" = "${version//-/_}" ] ||
		bad "Version: $(q '%{VERSION}'), not ${version//-/_}"
	[ "$(q '%{ARCH}')" = "$arch" ] || bad "Architecture: $(q '%{ARCH}'), not $arch"
	case $(q '%{LICENSE}') in
	LicenseRef-Moria-Angband*) ;;
	*) bad "License: $(q '%{LICENSE}')" ;;
	esac
	for f in URL PACKAGER SUMMARY DESCRIPTION SOURCERPM; do
		[ -n "$(q "%{$f}" | grep -v '^(none)$')" ] || bad "no $f"
	done
	case $(q '%{SUMMARY}') in
	*Angband*) ;;
	*) bad "Summary: $(q '%{SUMMARY}')" ;;
	esac

	# Requires: the three libraries, and nothing else but the symbol
	# versions of libc and of the dynamic linker (ld-linux-aarch64.so.1 on
	# aarch64), rpmlib() and rtld().
	rpm -qp --requires "$rpm" >/test/work/requires.txt
	sed 's/^/  Requires: /' /test/work/requires.txt
	for f in libc.so.6 libncursesw.so.6 libtinfo.so.6; do
		grep -q -x -F "$f()(64bit)" /test/work/requires.txt || bad "no Requires $f"
	done
	v=$(grep -v -E -e '^(libc\.so\.6|libncursesw\.so\.6|libtinfo\.so\.6)\(\)\(64bit\)$' \
		-e '^libc\.so\.6\(GLIBC_[A-Z0-9_.]+\)\(64bit\)$' \
		-e '^ld-linux-[a-z0-9_-]+\.so\.[0-9]+\((GLIBC_[A-Z0-9_.]+)?\)\(64bit\)$' \
		-e '^rpmlib\(' -e '^rtld\(' /test/work/requires.txt)
	[ -z "$v" ] || bad "other Requires: $v"
	[ -z "$(rpm -qp --scripts --triggers "$rpm")" ] ||
		bad "the package has scriptlets or triggers"

	# The files: mode, owner, group, name.
	rpm -qlpv "$rpm" >/test/work/qlpv.txt
	rpm -qp --qf '[%{FILEMODES:perms} %{FILEUSERNAME}:%{FILEGROUPNAME} %{FILENAMES}\n]' \
		"$rpm" >/test/work/modes.txt
	awk -v name=$NAME '
	{
		mode = $1; owner = $2; path = $3
		if (owner != "root:root") { print "  BAD: owner " owner ": " path; n++ }
		if (mode ~ /^d/) want = "drwxr-xr-x"
		else if (mode ~ /^l/ && path ~ "^/usr/lib/\\.build-id/") want = "lrwxrwxrwx"
		else if (path == "/usr/bin/" name) want = "-rwxr-xr-x"
		else want = "-rw-r--r--"
		if (mode != want) { print "  BAD: mode " mode ", not " want ": " path; n++ }
		if (path == "/usr/bin/" name) next
		if (path ~ "^/usr/share/" name "(/lib(/.*)?)?$") next
		if (path ~ "^/usr/share/doc/" name "(/(readme|history)\\.txt)?$") next
		if (path ~ "^/usr/share/licenses/" name "(/COPYING\\.eng)?$") next
		if (path ~ "^/usr/lib/\\.build-id(/[0-9a-f][0-9a-f](/[0-9a-f]+)?)?$") next
		print "  BAD: unexpected file " path; n++
	}
	END { exit n > 0 }' /test/work/modes.txt || fails=$((fails + 1))
	awk '$1 !~ /^d/ { print $3 }' /test/work/modes.txt | LC_ALL=C sort \
		>/test/work/files.txt
	awk '$1 ~ /^d/ { print $3 }' /test/work/modes.txt | LC_ALL=C sort \
		>/test/work/dirs.txt
	echo "  $(wc -l </test/work/files.txt) files and links," \
		"$(wc -l </test/work/dirs.txt) directories (owners, modes; rpm -qlpv" \
		"without the lib folder:)"
	grep -v -E " /usr/share/$NAME/lib/[a-z]+/" /test/work/qlpv.txt | sed 's/^/  | /'
	[ "$(rpm -qdp "$rpm" | LC_ALL=C sort | tr '\n' ' ')" = \
		"/usr/share/doc/$NAME/history.txt /usr/share/doc/$NAME/readme.txt " ] ||
		bad "%doc: $(rpm -qdp "$rpm" | tr '\n' ' ')"
	[ "$(rpm -qLp "$rpm")" = "/usr/share/licenses/$NAME/COPYING.eng" ] ||
		bad "%license: $(rpm -qLp "$rpm" | tr '\n' ' ')"
	n=$(grep -c "^/usr/lib/\.build-id/../" /test/work/files.txt)
	[ "$n" = 1 ] || bad "$n build-id links, not 1"
}

# check_installed ARCH: the installed files.
check_installed() {
	local arch=$1 prog=/usr/bin/$NAME libdir=/usr/share/$NAME/lib f n machine want

	f=$(rpm -V $NAME) && [ -z "$f" ] || bad "rpm -V: $f"
	while read -r f; do
		[ -e "$f" ] || [ -L "$f" ] || bad "$f is not installed"
	done </test/work/files.txt
	# The lib folder against the lib files of the tree.
	(cd "$libdir" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) \
		>/test/work/lib-have.txt
	(cd /test/tree/lib && find . -type f | sed 's|^\./||' | LC_ALL=C sort) \
		>/test/work/lib-want.txt
	if ! diff /test/work/lib-want.txt /test/work/lib-have.txt >/test/work/lib.diff; then
		sed 's/^/  /' /test/work/lib.diff
		bad "the lib folder has other files than the tree (< tree, > package)"
	fi
	n=0
	while read -r f; do
		[ -f "$libdir/$f" ] || continue
		n=$((n + 1))
		cmp -s "/test/tree/lib/$f" "$libdir/$f" || bad "lib/$f differs from the tree"
	done </test/work/lib-want.txt
	echo "  lib folder: $(wc -l </test/work/lib-have.txt) files, $n the same as in the tree"
	for f in readme.txt history.txt; do
		cmp -s "/usr/share/doc/$NAME/$f" "/test/tree/$f" ||
			bad "/usr/share/doc/$NAME/$f is not installed or not $f of the tree"
	done
	cmp -s "/usr/share/licenses/$NAME/COPYING.eng" /test/tree/COPYING.eng ||
		bad "/usr/share/licenses/$NAME/COPYING.eng is not COPYING.eng of the tree"
	# The lib folder built into the program is not looked for as a string:
	# on x86_64 GCC copies it with two overlapping 16-byte constants, so
	# the whole path is not in the program.  Step 3 shows that the game
	# finds it: it runs in an empty directory of ptyrun.py.

	machine=$(od -An -tx1 -j18 -N2 "$prog" | tr -d ' ')
	case $arch in
	aarch64) want=b700 ;;
	x86_64) want=3e00 ;;
	esac
	[ "$machine" = "$want" ] || bad "$prog: ELF machine $machine, not $want ($arch)"
	ldd "$prog" >/test/work/ldd.txt 2>&1
	sed 's/^/  ldd: /' /test/work/ldd.txt
	grep -q 'not found' /test/work/ldd.txt && bad "ldd: a library is not found"
	for f in libncursesw.so.6 libtinfo.so.6 libc.so.6; do
		grep -q "$f => /" /test/work/ldd.txt || bad "ldd: no $f"
	done
	[ "$(stat -c %a "$prog")" = 755 ] || bad "$prog: mode $(stat -c %a "$prog")"
}

# play TERM: a new character and its savefile loaded again, as "player",
# in a KOI8-R terminal with -du= (koi8) or in a UTF-8 terminal with the
# default user directory (utf8).
play() {
	local t=$1 st=0 r user lib
	local -a term udir
	case $t in
	koi8)
		term=(--locale ru_RU.KOI8-R --encoding koi8-r)
		udir=()
		;;
	utf8)
		term=(--locale ru_RU.UTF-8 --encoding utf-8)
		udir=(--no-user-dir)
		;;
	esac
	# --lib /test/work/empty: the current directory of the game has an
	# empty lib/, so the game must find its files in the lib folder built
	# into it, /usr/share/angband-ru/lib.
	as_player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" --strict \
		"${game_env[@]}" \
		--game /usr/bin/$NAME --lib /test/work/empty --delay "$delay" \
		--timeout 400 --keys-file /test/tree/tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect "$version" \
		--expect '▒▒▒▒▒' --expect 'Сохранение... сделано.' \
		--keep-lib "/test/work/play/$t-1" -- -mgcu -n -uTest \
		>"/test/work/$t-birth.report" 2>&1 || st=1
	# The savefile loads: the character sheet (C), then Ctrl-X saves and
	# Escape quits.  With -du= the user directory is in the lib copy of
	# the first run.
	as_player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" --strict \
		"${game_env[@]}" \
		--game /usr/bin/$NAME --lib "/test/work/play/$t-1" --delay "$delay" \
		--timeout 400 \
		--keys '\p{3}\s' --keys C --keys '\e' --keys '^x' --keys '\p{2}\e' \
		--expect 'Имя    Test' --expect 'Класс  Маг' --expect '▒▒▒▒▒' \
		--expect 'Сохранение... сделано.' \
		--keep-lib "/test/work/play/$t-2" -- -mgcu -uTest \
		>"/test/work/$t-load.report" 2>&1 || st=1
	for r in birth load; do
		grep -a -E '^ptyrun: (game|timeout|MISSING|OK|FAIL|[0-9]+ key|.*expected)' \
			"/test/work/$t-$r.report" | sed "s/^ptyrun:/  $t-$r:/"
		grep -a -q '^ptyrun: game exited with status 0 ' "/test/work/$t-$r.report" || {
			echo "  BAD: $t-$r: the game did not quit with status 0"
			sed 's/^/    | /' "/test/work/$t-$r.report" | tail -n 40
			st=1
		}
	done
	# Where the game wrote: the user directory, and nothing in the lib
	# copy of ptyrun.py (the current directory of the game) but user/.
	if [ "$t" = koi8 ]; then
		user=/test/work/play/$t-2/user
		[ -e "$player_home/.angband" ] && {
			echo "  BAD: the run with -du= made $player_home/.angband"
			st=1
		}
	else
		user=$player_home/.angband/Angband-ru
	fi
	for lib in "/test/work/play/$t-1" "/test/work/play/$t-2"; do
		[ "$(ls -A "$lib" 2>/dev/null)" = user ] || {
			echo "  BAD: $lib has $(ls -A "$lib" | tr '\n' ' '), not only user/"
			st=1
		}
		if [ "$t" = utf8 ] && [ -n "$(ls -A "$lib/user" 2>/dev/null)" ]; then
			echo "  BAD: $lib/user is not empty: the game used it without -du="
			st=1
		fi
	done
	[ -f "$user/save/$player_uid.Test" ] && [ -f "$user/apex/scores.raw" ] &&
		[ -d "$user/bone" ] || {
		echo "  BAD: $user: no save/$player_uid.Test, apex/scores.raw or bone/"
		st=1
	}
	if bash /test/tree/tests/compare-raw.sh "$user/data" \
		/test/tree/tests/ref-raw >"/test/work/$t-raw.log" 2>&1; then
		echo "  $t: data caches in $user/data: $(tail -n 1 "/test/work/$t-raw.log")"
	else
		cat "/test/work/$t-raw.log"
		st=1
	fi
	return $st
}

as_player() {
	setpriv --reuid=player --regid=player --init-groups \
		env HOME="$player_home" USER=player LOGNAME=player \
		TMPDIR=/test/work/tmp PYTHONDONTWRITEBYTECODE=1 \
		PYTHONIOENCODING=utf-8:surrogateescape "$@"
}

container_test() {
	local rpm=$1 arch=$2 rel new f left
	rel=$(. /etc/os-release && echo "$VERSION_ID")
	step "$(. /etc/os-release && echo "$PRETTY_NAME"), $(uname -m)," \
		"$(rpm --version), package $rpm"
	[ "$(uname -m)" = "$arch" ] || bad "the container is $(uname -m), not $arch"
	step "0. unpack the files of the tree; the tools of the test"
	untar /test/in/tree.tar /test/tree || {
		bad "cannot unpack the files of the tree"
		return 1
	}
	# The tools and the locales of the test, before the package, so that
	# dnf install of the package shows only what that pulls.  A KOI8-R
	# terminal needs glibc-gconv-extra: without its KOI8-R converter the
	# C library cannot write a character in that locale, and the game
	# shows "?" for every Russian letter (so does any program).
	if ! dnf install -y --setopt=install_weak_deps=False python3 diffutils \
		util-linux glibc-langpack-ru glibc-gconv-extra >>/test/work/dnf.log 2>&1; then
		tail -n 20 /test/work/dnf.log
		bad "dnf install python3 diffutils util-linux glibc-langpack-ru" \
			"glibc-gconv-extra failed"
		return 1
	fi
	game_env=()
	if ! python3 -c 'import os, termios; termios.tcgetattr(os.openpty()[1])' \
		2>/dev/null; then
		echo "  tcgetattr() fails here (ENOSYS: TCGETS2 under the qemu of" \
			"Colima): the games get a shim with LD_PRELOAD (see make_shim)"
		if ! dnf install -y --setopt=install_weak_deps=False gcc \
			>>/test/work/dnf.log 2>&1 || ! make_shim; then
			bad "cannot build the shim for tcgetattr()"
			return 1
		fi
		game_env=(--env LD_PRELOAD=/test/work/tcattr.so)
	fi
	rpm=/test/in/$rpm
	version=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
		/test/tree/src/defines.h)

	check_package "$rpm" "$arch"

	step "2. dnf install ./${rpm##*/} (Fedora $rel)"
	# dnf must find the libraries that the package needs in the Fedora
	# repositories: in an empty installroot it has to pull them.
	dnf install --assumeno --installroot=/test/work/root --use-host-config \
		--setopt=install_weak_deps=False "$rpm" >/test/work/resolve.txt 2>&1
	sed -n '/^Installing dependencies:/,/^$/p' /test/work/resolve.txt |
		awk 'NR > 1 && NF { printf "%s ", $1 } END { print "" }' >/test/work/deps.txt
	echo "  in an empty installroot dnf would install with it:" \
		"$(cat /test/work/deps.txt)"
	for f in glibc ncurses-libs; do
		grep -q -w "$f" /test/work/deps.txt ||
			bad "dnf does not pull $f into an empty installroot (resolve.txt:" \
				"$(tail -n 5 /test/work/resolve.txt))"
	done
	rm -rf /test/work/root
	rpm -qa --qf '%{NAME}\n' | LC_ALL=C sort >/test/work/pkgs.before
	# The Fedora images set tsflags=nodocs in /etc/dnf/dnf.conf, which
	# leaves out the %doc files; an installed system has them.
	if grep -q '^tsflags=nodocs' /etc/dnf/dnf.conf; then
		echo "  the container image: tsflags=nodocs removed from /etc/dnf/dnf.conf"
		sed -i '/^tsflags=nodocs/d' /etc/dnf/dnf.conf
	fi
	if ! dnf install -y --setopt=install_weak_deps=False \
		"$rpm" >>/test/work/dnf.log 2>&1; then
		tail -n 20 /test/work/dnf.log
		bad "dnf install failed"
		return 1
	fi
	rpm -qa --qf '%{NAME}\n' | LC_ALL=C sort >/test/work/pkgs.after
	new=$(comm -13 /test/work/pkgs.before /test/work/pkgs.after | tr '\n' ' ')
	echo "  installed: $new(the image has glibc and ncurses-libs)"
	rpm -q $NAME >/dev/null || bad "rpm -q $NAME: not installed"
	check_installed "$arch"

	step "3. play (the user player; ptyrun --delay $delay)"
	for f in ru_RU.utf8 ru_RU.koi8r; do
		locale -a | grep -q -x "$f" || {
			bad "no locale $f"
			return 1
		}
	done
	useradd -m -s /bin/bash player || return 1
	player_uid=$(id -u player)
	player_home=$(getent passwd player | cut -d: -f6)
	mkdir -p /test/work/tmp /test/work/play /test/work/empty &&
		chown -R player:player /test/work/tmp /test/work/play /test/work/empty ||
		return 1
	# Every file that changes from here on must be in a user directory.
	touch /test/work/marker
	sleep 1
	play koi8 || bad "the game in the KOI8-R terminal (with -du=)"
	play utf8 || bad "the game in the UTF-8 terminal (~/.angband/Angband-ru)"
	find / -xdev \( -path /proc -o -path /sys -o -path /dev -o -path /test \) \
		-prune -o -newer /test/work/marker -print | LC_ALL=C sort \
		>/test/work/changed.txt
	left=$(grep -v -x -e "$player_home" -e "$player_home/\.angband" \
		-e "$player_home/\.angband/Angband-ru" \
		-e "$player_home/\.angband/Angband-ru/.*" /test/work/changed.txt)
	echo "  written outside /test: $(grep -c . /test/work/changed.txt) paths," \
		"all in $player_home/.angband/Angband-ru:" \
		"$(cd "$player_home/.angband/Angband-ru" 2>/dev/null &&
			find . -type f | sed 's|^\./||' | grep -v '^data/' | tr '\n' ' ')data/*.raw"
	if [ -n "$left" ]; then
		bad "files changed outside the user directory: $left"
		for f in $left; do
			[ -d "$f" ] && echo "    $f: $(stat -c %y "$f"), has: $(ls -A "$f" | tr '\n' ' ')"
		done
		echo "    marker: $(stat -c %y /test/work/marker)"
	fi
	[ -z "$(ls -A /test/work/tmp)" ] ||
		bad "files left in the TMPDIR of the games: $(ls -A /test/work/tmp)"
	f=$(rpm -V $NAME) && [ -z "$f" ] || bad "rpm -V after the games: $f"

	step "4. dnf remove $NAME"
	if ! dnf remove -y $NAME >>/test/work/dnf.log 2>&1; then
		tail -n 20 /test/work/dnf.log
		bad "dnf remove failed"
		return 1
	fi
	rpm -q $NAME >/dev/null 2>&1 && bad "rpm -q $NAME: still installed"
	left=
	while read -r f; do
		{ [ -e "$f" ] || [ -L "$f" ]; } && left="$left $f"
	done </test/work/files.txt
	# A directory may stay if it is not empty: /usr/lib/.build-id/xx can
	# have the links of other packages too.
	while read -r f; do
		[ -d "$f" ] && [ -z "$(ls -A "$f")" ] && left="$left $f"
		[ -e "$f" ] && [ ! -d "$f" ] && left="$left $f"
	done </test/work/dirs.txt
	for f in /usr/share/$NAME /usr/share/doc/$NAME /usr/share/licenses/$NAME; do
		[ -e "$f" ] && left="$left $f"
	done
	[ -z "$left" ] || bad "left after remove:$left"
	[ -f "$player_home/.angband/Angband-ru/save/$player_uid.Test" ] ||
		bad "the user directory did not stay"
	echo "  removed $(wc -l </test/work/files.txt) files and" \
		"$(wc -l </test/work/dirs.txt) directories; the user directory stays"
}

container_main() {
	if [ "${ANGBAND_RPM_TEST-}" != 1 ]; then
		echo "test-rpm: --in-container works only in the container of test-rpm.sh" >&2
		return 2
	fi
	[ $# = 3 ] || return 2
	delay=$3
	exec 2>&1
	# The temporary files of the commands here go to /test/work/roottmp,
	# not /tmp, which the check of what the games wrote looks at.  Under
	# qemu even grep and sed make some (see test-deb.sh).
	mkdir -p /test/work/roottmp || return 2
	export TMPDIR=/test/work/roottmp
	container_test "$1" "$2"
	if [ $fails = 0 ]; then
		step "all checks passed"
		return 0
	fi
	step "$fails check(s) failed"
	return 1
}

# ---------------------------------------------------------------------------
# On the host
# ---------------------------------------------------------------------------

die() {
	echo "test-rpm: $*" >&2
	exit 2
}

# base_image IMAGE ARCH: the image IMAGE of the Docker platform ARCH by
# its digest; downloads it if it is not there (see base_image in
# build-rpm.sh).
base_image() {
	local image=$1 arch=$2 id
	printf 'FROM %s\n' "$image" |
		docker build --platform "linux/$arch" -q - >/dev/null 2>&1
	id=$(docker image inspect --platform "linux/$arch" --format '{{.Id}}' \
		"$image" 2>/dev/null)
	case $id in
	sha256:*) echo "${image%%:*}@$id" ;;
	*) return 1 ;;
	esac
}

# test_one PACKAGE RELEASE: one container.  Prints its log; returns its
# status.
test_one() {
	local pkg=$1 rel=$2 base arch darch image d st
	local -a pst
	base=${pkg##*/}
	arch=${base%.rpm}
	arch=${arch##*.}
	case $arch in
	aarch64) darch=arm64 ;;
	x86_64) darch=amd64 ;;
	esac
	if [ -n "$opt_delay" ]; then
		d=$opt_delay
	elif [ "$darch" = "$docker_arch" ]; then
		d=0.6
	else
		d=2
	fi
	echo
	echo "test-rpm: === $base on Fedora $rel ($arch) ==="
	# docker run takes the image of the platform from the local copy of
	# the index fedora:N; base_image downloads it the first time.
	if ! image=$(base_image "fedora:$rel" "$darch"); then
		echo "test-rpm: cannot get the image fedora:$rel for linux/$darch" >&2
		return 2
	fi
	echo "test-rpm: image fedora:$rel, linux/$darch: $image"
	# The input: this script, the package and tree.tar, one tar archive
	# without directories (under emulation GNU tar cannot unpack a file
	# below a directory; see untar).  COPYFILE_DISABLE and --no-xattrs
	# keep the tar of macOS from adding ._ files and extended attributes.
	COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$here" test-rpm.sh \
		-C "$WORK" tree.tar -C "$(dirname "$pkg")" "$base" |
		docker run --rm -i --init --platform "linux/$darch" \
			--env ANGBAND_RPM_TEST=1 "fedora:$rel" bash -c \
			'mkdir -p /test/in && cd /test/in && tar -xf - --no-same-owner &&
			exec bash /test/in/test-rpm.sh --in-container "$@"' bash \
			"$base" "$arch" "$d"
	pst=("${PIPESTATUS[@]}")
	st=${pst[1]}
	[ "${pst[0]}" = 0 ] || {
		echo "test-rpm: could not send the files to the container" >&2
		return 2
	}
	return "$st"
}

host_main() {
	local -a rels pkgs summary tree_files
	local pkg rel st status=0 start t f i
	opt_delay=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		--fedora | --delay)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--fedora) rels+=("$2") ;;
			--delay) opt_delay=$2 ;;
			esac
			shift
			;;
		--fedora=*) rels+=("${1#--fedora=}") ;;
		--delay=*) opt_delay=${1#--delay=} ;;
		-*) die "unknown option $1" ;;
		*) pkgs+=("$1") ;;
		esac
		shift
	done
	[ ${#pkgs[@]} -gt 0 ] ||
		die "usage: packaging/fedora/test-rpm.sh [--fedora N]... PACKAGE..."
	[ ${#rels[@]} -gt 0 ] || rels=(44 45)
	for i in "${!pkgs[@]}"; do
		pkg=${pkgs[$i]}
		[ -f "$pkg" ] || die "no file $pkg"
		case ${pkg##*/} in
		"$NAME"-*.aarch64.rpm | "$NAME"-*.x86_64.rpm) ;;
		*) die "not a package name $NAME-<version>-<release>.<aarch64|x86_64>.rpm: $pkg" ;;
		esac
		# An absolute path: test_one packs the package after tar -C
		# "$WORK", so a relative one would be taken from $WORK.
		pkgs[i]=$(cd "$(dirname "$pkg")" && pwd)/${pkg##*/} ||
			die "cannot find the directory of $pkg"
	done
	for rel in "${rels[@]}"; do
		case $rel in
		[1-9][0-9]) ;;
		*) die "--fedora must be a release number such as 44: $rel" ;;
		esac
	done

	here=$(cd "$(dirname "$0")" && pwd) || exit 2
	top=$(cd "$here/../.." && pwd) || exit 2
	command -v docker >/dev/null 2>&1 || die "docker not found"
	docker_arch=$(docker info --format '{{.Architecture}}' 2>/dev/null) ||
		die "docker does not run (colima start?)"
	case $docker_arch in
	aarch64 | arm64) docker_arch=arm64 ;;
	x86_64 | amd64) docker_arch=amd64 ;;
	esac
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/test-rpm.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT

	# The files of the tree that the container needs: the test tools, the
	# reference data caches, the lib files that the package must have,
	# the documents and the version.
	tree_files=(tests/ptyrun.py tests/birth-keys.txt tests/compare-raw.sh
		src/defines.h readme.txt history.txt COPYING.eng)
	while IFS= read -r f; do
		tree_files+=("$f")
	done < <(cd "$top" && git ls-files tests/ref-raw &&
		for d in $LIB_DIRS; do
			git ls-files "lib/$d" | awk -F/ 'NF == 3 && $3 != "delete.me" &&
				$3 != "Makefile.am" && $3 != "Makefile.in"'
		done)
	(cd "$top" && COPYFILE_DISABLE=1 tar --no-xattrs -cf "$WORK/tree.tar" \
		"${tree_files[@]}") || die "cannot pack the files of the tree"
	start=$SECONDS
	for pkg in "${pkgs[@]}"; do
		for rel in "${rels[@]}"; do
			t=$SECONDS
			test_one "$pkg" "$rel"
			st=$?
			case $st in
			0) summary+=("$(printf 'ok        %4d s  %s on Fedora %s' \
				$((SECONDS - t)) "${pkg##*/}" "$rel")") ;;
			*)
				summary+=("$(printf 'FAILED(%d) %4d s  %s on Fedora %s' \
					"$st" $((SECONDS - t)) "${pkg##*/}" "$rel")")
				status=1
				;;
			esac
		done
	done
	echo
	echo "test-rpm: summary"
	printf '  %s\n' "${summary[@]}"
	echo "test-rpm: finished in $((SECONDS - start)) s"
	return $status
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
