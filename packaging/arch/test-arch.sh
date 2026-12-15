#!/usr/bin/env bash
#
# Check the PKGBUILD of the Arch Linux package (task T9.2), as rendered
# by packaging/release/render.sh: build the package with makepkg from
# the release tarball, check it with namcap, install it, play it,
# remove it, in an Arch Linux container.  See "The AUR package" in
# BUILDING.md.
#
# Usage: packaging/arch/test-arch.sh [options] [DIR]
#
#   DIR              the directory with PKGBUILD and .SRCINFO (default:
#                    dist/release/aur of the repository)
#   --tarball FILE   the release tarball (default: the file of the name in
#                    source of the .SRCINFO, in DIR or else in dist/)
#   --delay SECONDS  the --delay of tests/ptyrun.py (default: 0.6 when the
#                    Docker machine is x86_64, 2 under emulation)
#   --keep DIR       keep the logs and the packages in DIR (must not exist)
#   -h, --help       this text
#
# Arch Linux has official Docker images only for x86_64, so the package
# is built and tested for x86_64 only; on Apple silicon through the qemu
# emulation of Colima or Docker Desktop.  aarch64 (Arch Linux ARM) is
# not tested.
#
# The script builds the image angband-ru-aur:x86_64 from
# packaging/arch/Dockerfile (archlinux:latest of linux/amd64 by its
# digest, with base-devel, namcap, python and the Russian locales; the
# first time it downloads Arch packages) and runs the test in a
# container of it, without the network.  The container gets this
# script, the PKGBUILD, the .SRCINFO and the tarball on its standard
# input (a tar archive without directories) and gives the logs and the
# packages back on its standard output; nothing is mounted.  The tools
# of the test (tests/ptyrun.py, tests/birth-keys.txt,
# tests/compare-raw.sh, tests/ref-raw/) and the files that the package
# must install are taken from the tarball.  There:
#
# 1. The PKGBUILD: makepkg --printsrcinfo must give the .SRCINFO; its
#    version is that of the tarball with "_" for "-", its source has the
#    name of the tarball; namcap PKGBUILD finds no error.
# 2. makepkg -s as the user "builder" (sudo for pacman only), with the
#    tarball next to the PKGBUILD: makepkg must find it ("Found"),
#    download nothing, and check its SHA-256 ("Passed").  The qemu 7.0
#    of Colima crashes the compiler of Arch often (cc1, lto1, the gcc
#    driver; once four builds of five in a row, once eight), so under
#    emulation the build runs with a wrapper of gcc that runs it again
#    when it crashes (make_gcc_wrapper), and makepkg runs up to eight
#    times (natively up to three): after a failure with makepkg -e,
#    which goes on in the src/ of the try before (make has deleted the
#    file that it was making, and keeps the objects that it made).  A
#    crash in a test program of configure can change what configure
#    finds without stopping the build, so under emulation configure
#    runs once more (config.status --recheck, with the same options and
#    flags), and a build counts as failed too when that run differs from
#    any run of configure since the last clean src/ (makepkg -C): each
#    try runs configure, and the objects of a try with -e may come from
#    any of them.  The next try then starts from a clean src/.  The
#    compiler warnings are counted over the same tries.
# 3. The package: namcap finds no error (in the debuginfo package, if
#    makepkg made one, only the link of the build-id to the program,
#    which is in the other package); .PKGINFO (name, version,
#    architecture, licenses, the dependencies glibc and ncurses, url);
#    the files: owned by root, directories 755, files 644, the program
#    755, no setuid or setgid; only /usr/bin/angband-ru, the lib folder
#    /usr/share/angband-ru/lib, readme.txt and history.txt in
#    /usr/share/doc/angband-ru, and COPYING.eng, LICENSE-Lua and
#    LICENSE-tolua in /usr/share/licenses/angband-ru.
# 4. pacman -U: the package installs (glibc and ncurses are there
#    already: bash needs them); pacman -Qkk; the lib folder, the
#    documents and COPYING.eng are those of the tarball; the program is
#    for x86_64 and finds its libraries (ldd).
# 5. As the user "player", through tests/ptyrun.py: in a KOI8-R terminal
#    with -du= in the lib copy of ptyrun.py, and in a UTF-8 terminal
#    with the default user directory ~/.angband/Angband-ru, a new
#    character (tests/birth-keys.txt), saved, loaded again and saved.
#    Each user directory must then have save/<uid>.Test,
#    apex/scores.raw, bone/ and the 13 data caches, which
#    tests/compare-raw.sh compares with the reference.  No other file in
#    the container may change (find -newer), the files of the package
#    must not change (pacman -Qkk), and the run with -du= must not make
#    ~/.angband.  Under the qemu of Colima the games get a shim of
#    tcgetattr() with LD_PRELOAD (see make_shim in
#    packaging/fedora/test-rpm.sh: the glibc of Arch is newer than 2.42).
# 6. pacman -R angband-ru: every file and directory of the package is
#    gone, and the user directory with the savefile stays.
#
# Exit status: 0 all checks passed, 1 a check failed, 2 a usage error or
# Docker failed.

NAME=angband-ru
IMAGE=angband-ru-aur:x86_64
LIB_DIRS="edit file help info pref script"

# ---------------------------------------------------------------------------
# Inside the container
# ---------------------------------------------------------------------------

fails=0
bad() {
	echo "  BAD: $*"
	fails=$((fails + 1))
}
step() { echo "test-arch: $*"; }

as_user() {
	local user=$1 home
	shift
	home=$(getent passwd "$user" | cut -d: -f6)
	setpriv --reuid="$user" --regid="$user" --init-groups \
		env HOME="$home" USER="$user" LOGNAME="$user" \
		TMPDIR="/test/work/tmp-$user" PYTHONDONTWRITEBYTECODE=1 \
		PYTHONIOENCODING=utf-8:surrogateescape "$@"
}

# make_shim: /test/work/tcattr.so, tcgetattr() and tcsetattr() with the
# ioctls TCGETS and TCSETS*, as in packaging/fedora/test-rpm.sh: the
# glibc of Arch Linux (2.42 and newer) uses TCGETS2 and TCSETS2, which
# the qemu 7.0 of Colima does not know, so under that emulation every
# tcgetattr() fails with ENOSYS and the game reads no key.  The games of
# the test get this shim with LD_PRELOAD there, and only there.
make_shim() {
	cat >/test/work/tcattr.c <<'SHIM'
/* tcgetattr() and tcsetattr() with the ioctls TCGETS and TCSETS*, for
 * the test of the x86_64 package under the qemu 7.0 of Colima: the
 * glibc of Arch Linux (2.42 and newer) uses TCGETS2 and TCSETS2, which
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

# make_gcc_wrapper: /test/work/wrap/gcc, which runs /usr/bin/gcc again
# (up to five times) when it crashes: when it dies of a signal, or ends
# with the status 4 of an internal compiler error, as cc1 and lto1 do
# when qemu crashes them.  Only under emulation; a real error of the
# compiler ends with the status 1 every time, and is not run again.
make_gcc_wrapper() {
	mkdir -p /test/work/wrap || return 1
	cat >/test/work/wrap/gcc <<'WRAPPER'
#!/bin/bash
# gcc run again when it crashes, for the build under the qemu emulation
# of Colima (packaging/arch/test-arch.sh).
for try in 1 2 3 4 5; do
	/usr/bin/gcc "$@"
	st=$?
	case $st in
	4 | 1[3-9][0-9]) echo "test-arch: gcc crashed (status $st), again" >&2 ;;
	*) exit $st ;;
	esac
done
exit $st
WRAPPER
	chmod 755 /test/work/wrap/gcc
}

# configure_results: the results of configure in a log (standard
# input) that must be the same in every run, as configure_filter in
# packaging/fedora/build-rpm.sh: without the checks that measure time
# and the way to make a ustar tar archive (only for make dist).
configure_results() {
	grep -a -E '^checking .*\.\.\. ' |
		grep -v -e '^checking how to create a ustar tar archive' \
			-e '^checking filesystem timestamp resolution' \
			-e '^checking whether sleep supports fractional seconds'
}

# check_pkgbuild: step 1.
check_pkgbuild() {
	local b=/test/build f
	step "1. the PKGBUILD (makepkg --printsrcinfo, namcap)"
	(cd "$b" && as_user builder makepkg --printsrcinfo) >/test/out/srcinfo.txt 2>&1 ||
		bad "makepkg --printsrcinfo failed: $(tail -n 3 /test/out/srcinfo.txt)"
	if ! diff "$b/.SRCINFO" /test/out/srcinfo.txt >/test/out/srcinfo.diff; then
		sed 's/^/  /' /test/out/srcinfo.diff
		bad ".SRCINFO is not what makepkg --printsrcinfo says (< .SRCINFO)"
	fi
	srcinfo() { sed -n "s/^	$1 = //p" "$b/.SRCINFO"; }
	[ "$(sed -n 's/^pkgname = //p' "$b/.SRCINFO")" = $NAME ] ||
		bad "pkgname: $(sed -n 's/^pkgname = //p' "$b/.SRCINFO" | tr '\n' ' ')"
	pkgver=$(srcinfo pkgver)
	pkgrel=$(srcinfo pkgrel)
	[ "$pkgver" = "${version//-/_}" ] ||
		bad "pkgver: $pkgver, not ${version//-/_} (the version $version)"
	[ "$(srcinfo arch | tr '\n' ' ')" = "x86_64 aarch64 " ] ||
		bad "arch: $(srcinfo arch | tr '\n' ' ')"
	[ "$(srcinfo depends | tr '\n' ' ')" = "glibc ncurses " ] ||
		bad "depends: $(srcinfo depends | tr '\n' ' ')"
	f=$(srcinfo source)
	[ "${f##*/}" = "$tarball" ] || bad "source is $f, not .../$tarball"
	echo "  $NAME $pkgver-$pkgrel, source $f"
	echo "  sha256sums $(srcinfo sha256sums)"
	(cd "$b" && as_user builder namcap PKGBUILD) >/test/out/namcap-PKGBUILD.txt 2>&1
	echo "  namcap PKGBUILD: $(grep -c . /test/out/namcap-PKGBUILD.txt) lines"
	sed 's/^/  | /' /test/out/namcap-PKGBUILD.txt
	grep -q ' E: ' /test/out/namcap-PKGBUILD.txt && bad "namcap PKGBUILD found errors"
}

# check_configure FIRST LAST: under emulation, after try LAST made a
# package: configure once more in the tree that makepkg built, with the
# options and the flags of the build (config.status --recheck), and
# compare its results with those of every try from FIRST (the last
# clean -C) to LAST.  A try with -e runs configure again but keeps the
# objects of the tries before, so the package is made of what all these
# runs of configure found; a crash of qemu in a test program changes the
# results of one of them.  A run of configure that did not finish (no
# "creating ./config.status") wrote nothing that the build uses, and is
# left out.  Fails if a run differs.
check_configure() {
	local first=$1 last=$2 res=/test/work/configure t n=0 st=0
	(cd /test/build/src/"$NAME-$version" &&
		as_user builder "${path[@]}" ./config.status --recheck) \
		>"$res-recheck.log" 2>&1
	configure_results <"$res-recheck.log" >"$res-recheck.txt"
	if [ "$(grep -c . "$res-recheck.txt")" -le 20 ]; then
		echo "  configure again (config.status --recheck) gave" \
			"$(grep -c . "$res-recheck.txt") results:"
		tail -n 5 "$res-recheck.log" | sed 's/^/    /'
		return 1
	fi
	for t in $(seq "$first" "$last"); do
		configure_results </test/out/makepkg-$t.log >"$res-$t.txt"
		if ! grep -a -q '^configure: creating \./config\.status$' \
			/test/out/makepkg-$t.log; then
			[ -s "$res-$t.txt" ] && echo "  (configure of try $t did not" \
				"finish: left out)"
			continue
		fi
		n=$((n + 1))
		diff "$res-$t.txt" "$res-recheck.txt" >"$res-$t.diff" && continue
		echo "  configure of try $t found other things than configure" \
			"again (< try $t, > again):"
		sed 's/^/    /' "$res-$t.diff"
		st=1
	done
	if [ "$n" = 0 ]; then
		echo "  no finished run of configure in the logs of tries $first-$last"
		return 1
	fi
	[ "$st" = 0 ] && echo "  configure again (config.status --recheck): the same" \
		"$(grep -c . "$res-recheck.txt") results as configure of" \
		"$([ "$first" = "$last" ] && echo "try $last" ||
			echo "tries $first-$last ($n finished)")"
	return $st
}

# build: step 2.  Sets pkgfile and debugfile.
build() {
	local how=$1 tries=3 try first=1 st log f n
	local -a opt path
	step "2. makepkg -s (the user builder)"
	path=()
	if [ "$how" = emulated ]; then
		tries=8
		make_gcc_wrapper || return 1
		path=(env "PATH=/test/work/wrap:$PATH")
		echo "  under emulation: gcc is run again when it crashes" \
			"(see make_gcc_wrapper)"
	fi
	opt=(-C)
	for try in $(seq 1 "$tries"); do
		log=/test/out/makepkg-$try.log
		[ "${opt[*]}" = -C ] && first=$try
		# -C: unpack the tarball into a clean src/; -e: go on in the src/
		# of the try before, after a crash (make has deleted the file it
		# was making); -f: write the package again.
		(cd /test/build &&
			as_user builder "${path[@]}" makepkg -s "${opt[@]}" -f --noconfirm) \
			>"$log" 2>&1
		st=$?
		if [ "$st" != 0 ]; then
			echo "  makepkg ${opt[*]} failed (try $try of $tries, status $st):"
			grep -a -E 'Error|fault|error:|ERROR' "$log" | tail -n 3 | sed 's/^/    /'
			opt=(-e)
			continue
		fi
		[ "$how" = emulated ] || break
		check_configure "$first" "$try" && break
		echo "  makepkg made a package (try $try of $tries), but it does not" \
			"count: the next try starts from a clean src/ (-C)"
		st=1
		opt=(-C)
	done
	cp "$log" /test/out/makepkg.log
	if [ "$st" != 0 ]; then
		tail -n 30 "$log"
		bad "makepkg failed $tries times"
		return 1
	fi
	# Every try that unpacked the tarball (-C) must have found it and
	# checked it; -e uses the src/ of the try before.
	sed -n '/^==> Retrieving sources/,/^==> Extracting sources/p' \
		/test/out/makepkg-1.log | sed 's/^/  | /'
	for f in /test/out/makepkg-*.log; do
		grep -a -q '^==> Extracting sources' "$f" || continue
		grep -a -q -x "  -> Found $tarball" "$f" ||
			bad "makepkg did not find $tarball (${f##*/})"
		grep -a -q -x "    $tarball ... Passed" "$f" ||
			bad "makepkg did not check the SHA-256 of $tarball (${f##*/})"
		grep -a -q -i 'Downloading' "$f" && bad "makepkg downloaded something (${f##*/})"
	done
	# The compiler warnings of the build: those of every try since the
	# last -C, as the objects of the tries before are used.  (A file whose
	# compiler crashed after its warnings is compiled again, and its
	# warnings count twice.)
	n=0
	for f in $(seq "$first" "$try"); do
		n=$((n + $(grep -a -c ': warning: ' /test/out/makepkg-$f.log)))
	done
	if [ "$first" = "$try" ]; then
		echo "  built (try $try); $n compiler warnings"
	else
		echo "  built (tries $first-$try: -C, then -e); $n compiler warnings" \
			"($(for f in $(seq "$first" "$try"); do
				grep -a -c ': warning: ' /test/out/makepkg-$f.log
			done | paste -s -d + -))"
	fi
	[ "$how" = emulated ] && echo "  gcc crashed and ran again" \
		"$(cat /test/out/makepkg-*.log /test/work/configure-recheck.log |
			grep -a -c '^test-arch: gcc crashed') times in make (configure" \
		"logs its crashes in config.log)"
	pkgfile=/test/build/$NAME-$pkgver-$pkgrel-$arch.pkg.tar.zst
	debugfile=/test/build/$NAME-debug-$pkgver-$pkgrel-$arch.pkg.tar.zst
	[ -f "$pkgfile" ] || {
		bad "no package ${pkgfile##*/}: $(ls /test/build)"
		return 1
	}
	cp "$pkgfile" /test/out/ || return 1
	[ -f "$debugfile" ] && cp "$debugfile" /test/out/
	for f in /test/build/*.pkg.tar.zst; do
		echo "  ${f##*/}: $(stat -c %s "$f") bytes"
	done
}

# check_package: step 3.
check_package() {
	local f n
	step "3. the package (namcap, .PKGINFO, files)"
	(cd /test/build && as_user builder namcap "${pkgfile##*/}") \
		>/test/out/namcap-package.txt 2>&1
	sed 's/^/  | /' /test/out/namcap-package.txt
	grep -q ' E: ' /test/out/namcap-package.txt && bad "namcap found errors in the package"
	if [ -f "$debugfile" ]; then
		(cd /test/build && as_user builder namcap "${debugfile##*/}") \
			>/test/out/namcap-debug.txt 2>&1
		# The debuginfo package links the build-id to the program, which
		# is in the other package: namcap, looking at one package, calls
		# the link broken.
		n=$(grep ' E: ' /test/out/namcap-debug.txt | grep -v -c \
			"^$NAME-debug E: Symlink (usr/lib/debug/\.build-id/[0-9a-f/]*) points to non-existing \.\./\.\./\.\./\.\./bin/$NAME\$")
		echo "  namcap ${debugfile##*/}: $(grep -c ' E: ' /test/out/namcap-debug.txt)" \
			"errors, all the link of the build-id to /usr/bin/$NAME:" \
			"$([ "$n" = 0 ] && echo yes || echo no)"
		[ "$n" = 0 ] || {
			sed 's/^/  | /' /test/out/namcap-debug.txt
			bad "namcap found other errors in the debuginfo package"
		}
	fi

	bsdtar -xOf "$pkgfile" .PKGINFO >/test/work/pkginfo.txt || bad "no .PKGINFO"
	grep -v '^#' /test/work/pkginfo.txt | grep -v -E '^(builddate|size|xdata) ' |
		sed 's/^/  .PKGINFO: /'
	pi() { sed -n "s/^$1 = //p" /test/work/pkginfo.txt | tr '\n' ' ' | sed 's/ $//'; }
	[ "$(pi pkgname)" = $NAME ] || bad "pkgname $(pi pkgname)"
	[ "$(pi pkgver)" = "$pkgver-$pkgrel" ] || bad "pkgver $(pi pkgver)"
	[ "$(pi arch)" = "$arch" ] || bad "arch $(pi arch)"
	[ "$(pi license)" = "LicenseRef-Moria-Angband MIT LicenseRef-Tolua" ] ||
		bad "license $(pi license)"
	[ "$(pi depend)" = "glibc ncurses" ] || bad "depend $(pi depend)"
	[ "$(pi url)" = "$(sed -n 's/^	url = //p' /test/build/.SRCINFO)" ] ||
		bad "url $(pi url)"

	# The files: mode, owner, group, name.
	bsdtar -tvf "$pkgfile" >/test/work/tv.txt || bad "bsdtar -tv failed"
	awk -v name=$NAME '
	$9 ~ /^\./ { next }
	{
		mode = $1; owner = $3 ":" $4; path = "/" $9; sub("/$", "", path)
		if (owner != "root:root") { print "  BAD: owner " owner ": " path; n++ }
		if (mode ~ /^d/) want = "drwxr-xr-x"
		else if (path == "/usr/bin/" name) want = "-rwxr-xr-x"
		else want = "-rw-r--r--"
		if (mode != want) { print "  BAD: mode " mode ", not " want ": " path; n++ }
		print (mode ~ /^d/ ? "d " : "f ") path > "/test/work/paths.txt"
		if (path ~ "^/usr(/bin|/share(/doc|/licenses)?)?$") next
		if (path == "/usr/bin/" name) next
		if (path ~ "^/usr/share/" name "(/lib(/.*)?)?$") next
		if (path ~ "^/usr/share/doc/" name "(/(readme|history)\\.txt)?$") next
		if (path ~ "^/usr/share/licenses/" name "(/(COPYING\\.eng|LICENSE-Lua|LICENSE-tolua))?$") next
		print "  BAD: unexpected file " path; n++
	}
	END { exit n > 0 }' /test/work/tv.txt || fails=$((fails + 1))
	sed -n 's/^f //p' /test/work/paths.txt | LC_ALL=C sort >/test/work/files.txt
	sed -n 's/^d //p' /test/work/paths.txt | LC_ALL=C sort >/test/work/dirs.txt
	echo "  $(wc -l </test/work/files.txt) files, $(wc -l </test/work/dirs.txt)" \
		"directories; without the lib folder:"
	grep -v -E " usr/share/$NAME/lib/[a-z]+/" /test/work/tv.txt | sed 's/^/  | /'
}

# check_installed: step 4.
check_installed() {
	local prog=/usr/bin/$NAME libdir=/usr/share/$NAME/lib lic=/usr/share/licenses/$NAME
	local f n machine
	step "4. pacman -U ${pkgfile##*/}"
	pacman -Q | LC_ALL=C sort >/test/work/pkgs.before
	if ! pacman -U --noconfirm "$pkgfile" >/test/out/pacman-U.log 2>&1; then
		sed 's/^/  | /' /test/out/pacman-U.log
		bad "pacman -U failed"
		return 1
	fi
	pacman -Q | LC_ALL=C sort >/test/work/pkgs.after
	echo "  installed: $(comm -13 /test/work/pkgs.before /test/work/pkgs.after |
		tr '\n' ' ')(glibc and ncurses are there: bash needs them)"
	pacman -Qi $NAME | grep -E '^(Name|Version|Licenses|Depends On|Architecture) ' |
		sed 's/^/  | /'
	pacman -Qkk $NAME >/test/work/qkk.txt 2>&1 || {
		sed 's/^/  /' /test/work/qkk.txt
		bad "pacman -Qkk $NAME"
	}
	echo "  pacman -Qkk: $(tail -n 1 /test/work/qkk.txt)"
	while read -r f; do
		[ -e "$f" ] || bad "$f is not installed"
	done </test/work/files.txt
	# The lib folder against the lib files of the tarball.
	(cd "$libdir" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) \
		>/test/work/lib-have.txt
	(cd /test/tree && for d in $LIB_DIRS; do
		find "lib/$d" -mindepth 1 -maxdepth 1 -type f ! -name delete.me \
			! -name Makefile.am ! -name Makefile.in
	done) | sed 's|^lib/||' | LC_ALL=C sort >/test/work/lib-want.txt
	if ! diff /test/work/lib-want.txt /test/work/lib-have.txt >/test/work/lib.diff; then
		sed 's/^/  /' /test/work/lib.diff
		bad "the lib folder has other files than the tarball (< tarball, > package)"
	fi
	n=0
	while read -r f; do
		[ -f "$libdir/$f" ] || continue
		n=$((n + 1))
		cmp -s "/test/tree/lib/$f" "$libdir/$f" || bad "lib/$f differs from the tarball"
	done </test/work/lib-want.txt
	echo "  lib folder: $(wc -l </test/work/lib-have.txt) files, $n the same as in the tarball"
	for f in readme.txt history.txt; do
		cmp -s "/usr/share/doc/$NAME/$f" "/test/tree/$f" ||
			bad "/usr/share/doc/$NAME/$f is not installed or not $f of the tarball"
	done
	cmp -s "$lic/COPYING.eng" /test/tree/COPYING.eng ||
		bad "$lic/COPYING.eng is not COPYING.eng of the tarball"
	grep -q '^Copyright (C) 1994-2003 Tecgraf' "$lic/LICENSE-Lua" &&
		grep -q 'SOFTWARE OR THE USE OR OTHER DEALINGS' "$lic/LICENSE-Lua" ||
		bad "$lic/LICENSE-Lua is not the notice of Lua"
	grep -q 'This code is free software' "$lic/LICENSE-tolua" ||
		bad "$lic/LICENSE-tolua is not the notice of tolua"
	echo "  $lic: $(ls "$lic" | tr '\n' ' ')"

	machine=$(od -An -tx1 -j18 -N2 "$prog" | tr -d ' ')
	[ "$machine" = 3e00 ] || bad "$prog: ELF machine $machine, not x86_64"
	ldd "$prog" >/test/work/ldd.txt 2>&1
	sed 's/^/  ldd: /' /test/work/ldd.txt
	grep -q 'not found' /test/work/ldd.txt && bad "ldd: a library is not found"
	grep -q "libncursesw.so.6 => /" /test/work/ldd.txt || bad "ldd: no libncursesw.so.6"
	[ "$(stat -c %a "$prog")" = 755 ] || bad "$prog: mode $(stat -c %a "$prog")"
}

# play TERM: a new character and its savefile loaded again, as "player",
# in a KOI8-R terminal with -du= (koi8) or in a UTF-8 terminal with the
# default user directory (utf8); as play in packaging/fedora/test-rpm.sh.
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
	as_user player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" \
		--strict "${game_env[@]}" \
		--game /usr/bin/$NAME --lib /test/work/empty --delay "$delay" \
		--timeout 400 --keys-file /test/tree/tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect "$version" \
		--expect '▒▒▒▒▒' --expect 'Сохранение... сделано.' \
		--keep-lib "/test/work/play/$t-1" -- -mgcu -n -uTest \
		>"/test/out/$t-birth.report" 2>&1 || st=1
	# The savefile loads: the character sheet (C), then Ctrl-X saves and
	# Escape quits.  With -du= the user directory is in the lib copy of
	# the first run.
	as_user player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" \
		--strict "${game_env[@]}" \
		--game /usr/bin/$NAME --lib "/test/work/play/$t-1" --delay "$delay" \
		--timeout 400 \
		--keys '\p{3}\s' --keys C --keys '\e' --keys '^x' --keys '\p{2}\e' \
		--expect 'Имя    Test' --expect 'Класс  Маг' --expect '▒▒▒▒▒' \
		--expect 'Сохранение... сделано.' \
		--keep-lib "/test/work/play/$t-2" -- -mgcu -uTest \
		>"/test/out/$t-load.report" 2>&1 || st=1
	for r in birth load; do
		grep -a -E '^ptyrun: (game|timeout|MISSING|OK|FAIL|[0-9]+ key|.*expected)' \
			"/test/out/$t-$r.report" | sed "s/^ptyrun:/  $t-$r:/"
		grep -a -q '^ptyrun: game exited with status 0 ' "/test/out/$t-$r.report" || {
			echo "  BAD: $t-$r: the game did not quit with status 0"
			sed 's/^/    | /' "/test/out/$t-$r.report" | tail -n 40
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
		/test/tree/tests/ref-raw >"/test/out/$t-raw.log" 2>&1; then
		echo "  $t: data caches in $user/data: $(tail -n 1 "/test/out/$t-raw.log")"
	else
		cat "/test/out/$t-raw.log"
		st=1
	fi
	return $st
}

container_test() {
	local how=$2 f left
	delay=$3
	tarball=$1
	arch=$(uname -m)
	step "$(. /etc/os-release && echo "$PRETTY_NAME"), $arch ($how)," \
		"$(pacman -Q pacman glibc gcc ncurses namcap | tr '\n' ' ')"
	[ "$arch" = x86_64 ] || bad "the container is $arch, not x86_64"

	step "0. users builder and player; the tarball unpacked for the checks"
	useradd -m builder && useradd -m player || return 1
	# makepkg -s installs missing dependencies with sudo pacman; here
	# there are none to install (and no network).
	echo 'builder ALL=(root) NOPASSWD: /usr/bin/pacman' >/etc/sudoers.d/builder &&
		chmod 440 /etc/sudoers.d/builder || return 1
	mkdir -p /test/build /test/tree /test/work/tmp-builder /test/work/tmp-player \
		/test/work/play /test/work/empty || return 1
	cp /test/in/PKGBUILD /test/in/.SRCINFO "/test/in/$tarball" /test/build/ || return 1
	chown -R builder:builder /test/build || return 1
	chown builder:builder /test/work/tmp-builder
	chown player:player /test/work/tmp-player /test/work/play /test/work/empty
	# bsdtar: the GNU tar of Arch cannot unpack a file below a directory
	# under the qemu 7.0 of Colima (see packaging/fedora/build-rpm.sh).
	bsdtar -xf "/test/in/$tarball" -C /test/tree --strip-components 1 || {
		bad "cannot unpack $tarball"
		return 1
	}
	version=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
		/test/tree/src/defines.h)
	[ "$tarball" = "$NAME-$version.tar.gz" ] ||
		bad "the tarball $tarball has the version $version"

	check_pkgbuild
	build "$how" || return 1
	check_package
	check_installed || return 1

	step "5. play (the user player; ptyrun --delay $delay)"
	for f in ru_RU.utf8 ru_RU.koi8r; do
		locale -a | grep -q -x "$f" || {
			bad "no locale $f"
			return 1
		}
	done
	game_env=()
	if ! python3 -c 'import os, termios; termios.tcgetattr(os.openpty()[1])' \
		2>/dev/null; then
		echo "  tcgetattr() fails here (ENOSYS: TCGETS2 under the qemu of" \
			"Colima): the games get a shim with LD_PRELOAD (see make_shim)"
		make_shim || {
			bad "cannot build the shim for tcgetattr()"
			return 1
		}
		game_env=(--env LD_PRELOAD=/test/work/tcattr.so)
	fi
	player_uid=$(id -u player)
	player_home=$(getent passwd player | cut -d: -f6)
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
	[ -z "$(ls -A /test/work/tmp-player)" ] ||
		bad "files left in the TMPDIR of the games: $(ls -A /test/work/tmp-player)"
	pacman -Qkk $NAME >/test/work/qkk.txt 2>&1 ||
		bad "pacman -Qkk after the games: $(cat /test/work/qkk.txt)"

	step "6. pacman -R $NAME"
	if ! pacman -R --noconfirm $NAME >/test/out/pacman-R.log 2>&1; then
		sed 's/^/  | /' /test/out/pacman-R.log
		bad "pacman -R failed"
		return 1
	fi
	pacman -Q $NAME >/dev/null 2>&1 && bad "pacman -Q $NAME: still installed"
	left=
	while read -r f; do
		{ [ -e "$f" ] || [ -L "$f" ]; } && left="$left $f"
	done </test/work/files.txt
	for f in /usr/share/$NAME /usr/share/doc/$NAME /usr/share/licenses/$NAME; do
		[ -e "$f" ] && left="$left $f"
	done
	[ -z "$left" ] || bad "left after remove:$left"
	[ -f "$player_home/.angband/Angband-ru/save/$player_uid.Test" ] ||
		bad "the user directory did not stay"
	echo "  removed $(wc -l </test/work/files.txt) files and the directories" \
		"of the package; the user directory stays"
}

container_main() {
	local status
	if [ "${ANGBAND_AUR_TEST-}" != 1 ]; then
		echo "test-arch: --in-container works only in the container of test-arch.sh" >&2
		return 2
	fi
	[ $# = 3 ] || return 2
	# stdout carries the tar of /test/out; the messages go to stderr.
	exec 3>&1 1>&2
	mkdir -p /test/out /test/work/roottmp || return 2
	# The temporary files of the commands here go to /test/work/roottmp,
	# not /tmp, which the check of what the games wrote looks at.
	export TMPDIR=/test/work/roottmp
	container_test "$@"
	if [ $fails = 0 ]; then
		step "all checks passed"
		status=0
	else
		step "$fails check(s) failed"
		status=1
	fi
	bsdtar -C /test/out -cf - . >&3 || status=2
	return $status
}

# ---------------------------------------------------------------------------
# On the host
# ---------------------------------------------------------------------------

die() {
	echo "test-arch: $*" >&2
	exit 2
}

sha256() {
	{ shasum -a 256 "$1" 2>/dev/null || sha256sum "$1"; } | awk '{ print $1 }'
}

# base_image IMAGE ARCH: the image IMAGE of the Docker platform ARCH by
# its digest; downloads it if it is not there (see base_image in
# packaging/fedora/build-rpm.sh).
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

host_main() {
	local dir src name want have base blog how delay st start keep f
	local -a pst
	opt_tarball=
	opt_delay=
	opt_keep=
	dir=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		--tarball | --delay | --keep)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--tarball) opt_tarball=$2 ;;
			--delay) opt_delay=$2 ;;
			--keep) opt_keep=$2 ;;
			esac
			shift
			;;
		--tarball=*) opt_tarball=${1#--tarball=} ;;
		--delay=*) opt_delay=${1#--delay=} ;;
		--keep=*) opt_keep=${1#--keep=} ;;
		-*) die "unknown option $1" ;;
		*)
			[ -z "$dir" ] || die "only one directory, please"
			dir=$1
			;;
		esac
		shift
	done

	here=$(cd "$(dirname "$0")" && pwd) || exit 2
	top=$(cd "$here/../.." && pwd) || exit 2
	dir=${dir:-$top/dist/release/aur}
	[ -f "$dir/PKGBUILD" ] && [ -f "$dir/.SRCINFO" ] ||
		die "no PKGBUILD and .SRCINFO in $dir (packaging/release/render.sh writes them)"
	dir=$(cd "$dir" && pwd) || exit 2

	# The tarball: the name at the end of the source of the .SRCINFO.
	src=$(sed -n 's/^	source = //p' "$dir/.SRCINFO")
	[ -n "$src" ] && [ "$(printf '%s\n' "$src" | grep -c .)" = 1 ] ||
		die "$dir/.SRCINFO has no single source"
	name=${src##*/}
	case $name in
	"$NAME"-*.tar.gz) ;;
	*) die "the source of the PKGBUILD is not a release tarball: $src" ;;
	esac
	if [ -n "$opt_tarball" ]; then
		[ -f "$opt_tarball" ] || die "no file $opt_tarball"
		[ "${opt_tarball##*/}" = "$name" ] ||
			die "the PKGBUILD wants $name, not ${opt_tarball##*/}"
		tarball=$(cd "$(dirname "$opt_tarball")" && pwd)/$name
	elif [ -f "$dir/$name" ]; then
		tarball=$dir/$name
	elif [ -f "$top/dist/$name" ]; then
		tarball=$top/dist/$name
	else
		die "no $name in $dir or $top/dist (--tarball FILE)"
	fi
	want=$(sed -n 's/^	sha256sums = //p' "$dir/.SRCINFO")
	have=$(sha256 "$tarball")
	[ "$want" = "$have" ] ||
		die "the SHA-256 of $tarball is $have, the PKGBUILD wants $want" \
			"(render the PKGBUILD for this tarball: packaging/release/render.sh)"
	if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
		die "--keep $opt_keep already exists"
	fi

	command -v docker >/dev/null 2>&1 || die "docker not found"
	docker_arch=$(docker info --format '{{.Architecture}}' 2>/dev/null) ||
		die "docker does not run (colima start?)"
	case $docker_arch in
	x86_64 | amd64) how=native ;;
	*) how=emulated ;;
	esac
	if [ -n "$opt_delay" ]; then
		delay=$opt_delay
	elif [ "$how" = native ]; then
		delay=0.6
	else
		delay=2
	fi
	if [ -n "$opt_keep" ]; then
		mkdir -p -- "$opt_keep" || exit 2
		keep=$(cd "$opt_keep" && pwd) || exit 2
	fi
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/test-arch.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT
	start=$SECONDS

	echo "test-arch: $dir/PKGBUILD with $tarball"
	echo "test-arch:   SHA-256 $have"
	base=$(base_image archlinux:latest amd64) ||
		die "cannot get the image archlinux:latest for linux/amd64"
	echo "test-arch: the image $IMAGE from $base (docker build; the first" \
		"time it downloads Arch packages, a few minutes)"
	if ! blog=$(docker build --platform linux/amd64 --build-arg "BASE=$base" \
		-t "$IMAGE" "$here" 2>&1); then
		printf '%s\n' "$blog" >&2
		die "docker build failed"
	fi
	st=$(docker image inspect --format '{{.Architecture}}' "$IMAGE")
	[ "$st" = amd64 ] || die "the image $IMAGE is for $st, not amd64"
	echo "test-arch: the test in a container ($how; under emulation about" \
		"twenty minutes)"
	# The input: this script, the PKGBUILD, the .SRCINFO and the tarball,
	# one tar archive without directories.  COPYFILE_DISABLE and
	# --no-xattrs keep the tar of macOS from adding ._ files and extended
	# attributes.
	mkdir "$WORK/out" || exit 2
	COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$here" test-arch.sh \
		-C "$dir" PKGBUILD .SRCINFO -C "$(dirname "$tarball")" "$name" |
		docker run --rm -i --init --platform linux/amd64 --network none \
			"$IMAGE" bash -c \
			'mkdir -p /test/in && cd /test/in && bsdtar -xf - &&
			exec bash /test/in/test-arch.sh --in-container "$@"' bash \
			"$name" "$how" "$delay" |
		tar -xf - -C "$WORK/out"
	pst=("${PIPESTATUS[@]}")
	st=${pst[1]}
	[ "${pst[0]}" = 0 ] || die "could not send the files to the container"
	[ "${pst[2]}" = 0 ] || echo "test-arch: could not unpack the results" >&2
	if [ -n "$opt_keep" ]; then
		cp -R "$WORK/out/." "$keep/" && echo "test-arch: kept the logs and" \
			"the packages in $keep"
	fi
	for f in "$WORK/out"/*.pkg.tar.zst; do
		[ -f "$f" ] || continue
		echo "test-arch: ${f##*/}: $(wc -c <"$f" | tr -d ' ') bytes," \
			"SHA-256 $(sha256 "$f")"
	done
	echo "test-arch: finished in $((SECONDS - start)) s"
	case $st in
	0) echo "test-arch: ok" ;;
	1) echo "test-arch: FAILED" ;;
	*) echo "test-arch: FAILED (status $st)" ;;
	esac
	[ "$st" = 0 ] || [ "$st" = 1 ] || st=2
	return "$st"
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
