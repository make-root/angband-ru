#!/usr/bin/env bash
#
# Check the Ubuntu packages made by packaging/ubuntu/build-deb.sh (task
# T8.3): install each one in clean Ubuntu containers, play it, remove it.
# See "The Ubuntu packages" in BUILDING.md.
#
# Usage: packaging/ubuntu/test-deb.sh [--release REL]... [--delay SECONDS]
#                                     PACKAGE...
#
#   --release REL    test on Ubuntu REL, e.g. 22.04 (repeatable; default:
#                    22.04 and 24.04)
#   --delay SECONDS  the --delay of tests/ptyrun.py (default: 0.6 when the
#                    package is for the architecture of the Docker
#                    machine, 2 when it runs through emulation)
#   -h, --help       this text
#
# The architecture of a package comes from its name, angband-ru_<version>_
# <arch>.deb.  For every package and release the script runs a container
# of the image ubuntu:REL of that architecture (docker run --platform;
# the image is downloaded the first time, see base_image in
# build-deb.sh), with the network for apt-get.  The container gets the package, this script,
# tests/ptyrun.py, tests/birth-keys.txt, tests/compare-raw.sh,
# tests/ref-raw/, the lib files of the tree and the documents on its
# standard input (a tar stream), so the files of the tree are those of
# the working tree; nothing is mounted.  There:
#
# 1. dpkg-deb -I and -c: the fields (Package, Version, Architecture,
#    Section games, Priority, Maintainer, Installed-Size, Depends with
#    libc6, libncursesw6 and libtinfo6, Description) and the files:
#    owned by root/root, directories 755, files 644, the program 755,
#    no setuid or setgid; only /usr/games/angband-ru, the lib folder
#    /usr/share/games/angband-ru/lib (the same files and bytes as lib/
#    edit, file, help, info, pref and script of the tree) and
#    /usr/share/doc/angband-ru (copyright, changelog.Debian.gz,
#    changelog.gz = history.txt, readme.txt.gz = readme.txt).
# 2. apt-get install ./PACKAGE: it must install, with the packages it
#    depends on (listed; libncursesw6, and procps that needs it, are
#    removed first, so that there is one to install, and the rule of the
#    minimized Docker images that leaves out /usr/share/doc); dpkg
#    --verify, the documents; the program is for the architecture and
#    finds its libraries (ldd).
# 3. python3 and the locales ru_RU.UTF-8 and ru_RU.KOI8-R (apt-get,
#    localedef), and a user "player".  As that user, through
#    tests/ptyrun.py: in a KOI8-R terminal with -du= in the lib copy of
#    ptyrun.py, and in a UTF-8 terminal with the default user directory
#    ~/.angband/Angband-ru, a new character (tests/birth-keys.txt),
#    saved, loaded again and saved.  Each user directory must then have
#    save/<uid>.Test, apex/scores.raw, bone/ and the 13 data caches,
#    which tests/compare-raw.sh compares with the reference.  No other
#    file in the container may change (find -newer), the files of the
#    package must not change (dpkg --verify), and the run with -du= must
#    not make ~/.angband.
# 4. apt-get remove angband-ru: every file and directory of the package
#    is gone, the package is not installed, and the user directory with
#    the savefile stays.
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
step() { echo "test-deb: $*"; }

# check_package DEB ARCH: dpkg-deb -I and -c.
check_package() {
	local deb=$1 arch=$2 want f v dep listing
	local -a fields

	step "1. the package (dpkg-deb -I, -c)"
	dpkg-deb --info "$deb" >/test/work/info.txt || {
		bad "dpkg-deb --info failed"
		return
	}
	sed 's/^/  | /' /test/work/info.txt
	field() { dpkg-deb --field "$deb" "$1"; }
	[ "$(field Package)" = $NAME ] || bad "Package: $(field Package)"
	want=${deb##*/}
	want=${want#"$NAME"_}
	want=${want%_*}
	[ "$(field Version)" = "$want" ] || bad "Version: $(field Version), not $want"
	[ "$(field Architecture)" = "$arch" ] ||
		bad "Architecture: $(field Architecture), not $arch"
	[ "$(field Section)" = games ] || bad "Section: $(field Section)"
	[ "$(field Priority)" = optional ] || bad "Priority: $(field Priority)"
	[ -n "$(field Maintainer)" ] || bad "no Maintainer"
	case $(field Installed-Size) in
	[1-9]*) ;;
	*) bad "Installed-Size: $(field Installed-Size)" ;;
	esac
	case $(field Description) in
	*Angband*) ;;
	*) bad "Description: $(field Description)" ;;
	esac
	# Depends: exactly the libraries, each with a version.
	v=$(field Depends)
	dep=$(echo "$v" | tr ',' '\n' | sed 's/^ *//; s/ *(.*//' | LC_ALL=C sort | tr '\n' ' ')
	[ "$dep" = "libc6 libncursesw6 libtinfo6 " ] ||
		bad "Depends: $v (want libc6, libncursesw6, libtinfo6)"
	echo "$v" | tr ',' '\n' | grep -v -q '(>= ' &&
		bad "Depends without a version: $v"
	for f in control md5sums; do
		dpkg-deb --info "$deb" | grep -q "^ *[0-9]* bytes, *[0-9]* lines *$f" ||
			bad "no control file $f"
	done
	if dpkg-deb --info "$deb" |
		grep -E -q ' (preinst|postinst|prerm|postrm|config|conffiles|triggers)( |$)'; then
		bad "the package has maintainer scripts or conffiles"
	fi

	# The files: owner, mode, name (tar tv format of dpkg-deb -c).
	dpkg-deb --contents "$deb" >/test/work/contents.txt || {
		bad "dpkg-deb --contents failed"
		return
	}
	awk -v name=$NAME '
	{
		mode = $1; owner = $2; path = $6
		if (owner != "root/root") { print "  BAD: owner " owner ": " path; n++ }
		if (mode ~ /^d/) want = "drwxr-xr-x"
		else if (path == "./usr/games/" name) want = "-rwxr-xr-x"
		else want = "-rw-r--r--"
		if (mode != want) { print "  BAD: mode " mode ", not " want ": " path; n++ }
		if (mode ~ /^d/) next
		if (path == "./usr/games/" name) next
		if (index(path, "./usr/share/games/" name "/lib/") == 1) next
		if (path ~ "^\\./usr/share/doc/" name "/(copyright|changelog\\.Debian\\.gz|changelog\\.gz|readme\\.txt\\.gz)$") next
		print "  BAD: unexpected file " path; n++
	}
	END { exit n > 0 }' /test/work/contents.txt || fails=$((fails + 1))
	awk '$1 !~ /^d/ { print $6 }' /test/work/contents.txt | LC_ALL=C sort \
		>/test/work/files.txt
	echo "  $(wc -l </test/work/files.txt) files," \
		"$(awk '$1 ~ /^d/' /test/work/contents.txt | wc -l) directories" \
		"(owners, modes)"

	# The lib folder against the lib files of the tree, and the documents.
	mkdir /test/work/x && dpkg-deb --extract "$deb" /test/work/x || {
		bad "dpkg-deb --extract failed"
		return
	}
	local libdir=/test/work/x/usr/share/games/$NAME/lib
	(cd "$libdir" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) \
		>/test/work/lib-have.txt
	(cd /test/tree/lib && find . -type f | sed 's|^\./||' | LC_ALL=C sort) \
		>/test/work/lib-want.txt
	if ! diff /test/work/lib-want.txt /test/work/lib-have.txt >/test/work/lib.diff; then
		sed 's/^/  /' /test/work/lib.diff
		bad "the lib folder has other files than the tree (< tree, > package)"
	fi
	local n=0
	while read -r f; do
		[ -f "$libdir/$f" ] || continue
		n=$((n + 1))
		cmp -s "/test/tree/lib/$f" "$libdir/$f" || bad "lib/$f differs from the tree"
	done </test/work/lib-want.txt
	echo "  lib folder: $(wc -l </test/work/lib-have.txt) files, $n compared with the tree"
	local doc=/test/work/x/usr/share/doc/$NAME
	zcat "$doc/readme.txt.gz" | cmp -s - /test/tree/readme.txt ||
		bad "readme.txt.gz is not readme.txt"
	zcat "$doc/changelog.gz" | cmp -s - /test/tree/history.txt ||
		bad "changelog.gz is not history.txt"
	tail -c "$(wc -c </test/tree/COPYING.eng)" "$doc/copyright" |
		cmp -s - /test/tree/COPYING.eng ||
		bad "copyright does not end with COPYING.eng"
	zcat "$doc/changelog.Debian.gz" | head -n 1 |
		grep -q "^$NAME ($(field Version)) " ||
		bad "changelog.Debian.gz: not version $(field Version)"
	grep -a -q -F "/usr/share/games/$NAME/lib/" /test/work/x/usr/games/$NAME ||
		bad "the program has not the lib folder /usr/share/games/$NAME/lib/"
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
	as_player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" --strict \
		--game /usr/games/$NAME --lib /test/work/empty --delay "$delay" \
		--timeout 400 --keys-file /test/tree/tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect "$version" \
		--expect '▒▒▒▒▒' --expect 'Сохранение... сделано.' \
		--keep-lib "/test/work/play/$t-1" -- -mgcu -n -uTest \
		>"/test/work/$t-birth.report" 2>&1 || st=1
	# The savefile loads: the character sheet (C), then Ctrl-X saves and
	# Escape quits.  With -du= the user directory is in the lib copy of
	# the first run.
	as_player python3 /test/tree/tests/ptyrun.py "${term[@]}" "${udir[@]}" --strict \
		--game /usr/games/$NAME --lib "/test/work/play/$t-1" --delay "$delay" \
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
	local deb=$1 arch=$2 rel new f left
	export DEBIAN_FRONTEND=noninteractive
	deb=/test/tree/$deb
	rel=$(. /etc/os-release && echo "$VERSION_ID")
	step "$(. /etc/os-release && echo "$PRETTY_NAME"), $(dpkg --print-architecture)," \
		"$(uname -m), package ${deb##*/}"
	[ "$(dpkg --print-architecture)" = "$arch" ] ||
		bad "the container is $(dpkg --print-architecture), not $arch"
	mkdir -p /test/work || return 1
	version=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
		/test/tree/src/defines.h)

	check_package "$deb" "$arch"

	step "2. apt-get install ./${deb##*/} (Ubuntu $rel)"
	# The Docker images of Ubuntu are minimized: dpkg leaves out the
	# files of /usr/share/doc but the copyright files (path-exclude in
	# /etc/dpkg/dpkg.cfg.d/excludes).  An installed system has them all.
	if [ -f /etc/dpkg/dpkg.cfg.d/excludes ]; then
		echo "  the minimized image: /etc/dpkg/dpkg.cfg.d/excludes removed"
		rm -f /etc/dpkg/dpkg.cfg.d/excludes
	fi
	# The images have all the libraries of the package; procps needs
	# libncursesw6.  So that apt-get has a dependency to install, both
	# are removed first (nothing else in the images needs them).
	local pulled=
	if dpkg --remove procps libncursesw6 >>/test/work/apt.log 2>&1; then
		pulled=libncursesw6
		echo "  procps and libncursesw6 removed first"
	else
		echo "  note: cannot remove libncursesw6 (see apt.log), it stays"
	fi
	dpkg-query -W -f '${Package}\n' | LC_ALL=C sort >/test/work/pkgs.before
	if ! apt-get update -qq >>/test/work/apt.log 2>&1; then
		tail -n 20 /test/work/apt.log
		bad "apt-get update failed"
		return 1
	fi
	if ! apt-get install -y --no-install-recommends "$deb" \
		>>/test/work/apt.log 2>&1; then
		tail -n 20 /test/work/apt.log
		bad "apt-get install failed"
		return 1
	fi
	dpkg-query -W -f '${Package}\n' | LC_ALL=C sort >/test/work/pkgs.after
	new=$(comm -13 /test/work/pkgs.before /test/work/pkgs.after | tr '\n' ' ')
	echo "  installed: $new"
	for f in $NAME $pulled; do
		case " $new" in
		*" $f "*) ;;
		*) bad "$f is not among the installed packages" ;;
		esac
	done
	[ "$(dpkg-query -W -f '${Status}' $NAME)" = "install ok installed" ] ||
		bad "dpkg status: $(dpkg-query -W -f '${Status}' $NAME)"
	f=$(dpkg --verify $NAME) && [ -z "$f" ] || bad "dpkg --verify: $f"
	for f in copyright changelog.Debian.gz changelog.gz readme.txt.gz; do
		[ -f "/usr/share/doc/$NAME/$f" ] || bad "/usr/share/doc/$NAME/$f not installed"
	done
	local prog=/usr/games/$NAME machine want
	machine=$(od -An -tx1 -j18 -N2 "$prog" | tr -d ' ')
	case $arch in
	arm64) want=b700 ;;
	amd64) want=3e00 ;;
	esac
	[ "$machine" = "$want" ] || bad "$prog: ELF machine $machine, not $want ($arch)"
	ldd "$prog" >/test/work/ldd.txt 2>&1
	sed 's/^/  ldd: /' /test/work/ldd.txt
	grep -q 'not found' /test/work/ldd.txt && bad "ldd: a library is not found"
	for f in libncursesw.so.6 libtinfo.so.6 libc.so.6; do
		grep -q "$f => /" /test/work/ldd.txt || bad "ldd: no $f"
	done
	[ "$(stat -c %a "$prog")" = 755 ] || bad "$prog: mode $(stat -c %a "$prog")"

	step "3. play (python3, locales, the user player; ptyrun --delay $delay)"
	if ! apt-get install -y --no-install-recommends python3 locales \
		>>/test/work/apt.log 2>&1; then
		tail -n 20 /test/work/apt.log
		bad "apt-get install python3 locales failed"
		return 1
	fi
	localedef -i ru_RU -f UTF-8 ru_RU.UTF-8 &&
		localedef -i ru_RU -f KOI8-R ru_RU.KOI8-R || {
		bad "localedef failed"
		return 1
	}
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
	f=$(dpkg --verify $NAME) && [ -z "$f" ] || bad "dpkg --verify after the games: $f"

	step "4. apt-get remove $NAME"
	if ! apt-get remove -y $NAME >>/test/work/apt.log 2>&1; then
		tail -n 20 /test/work/apt.log
		bad "apt-get remove failed"
		return 1
	fi
	case $(dpkg-query -W -f '${Status}' $NAME 2>/dev/null) in
	*not-installed | "") ;;
	*) bad "dpkg status after remove: $(dpkg-query -W -f '${Status}' $NAME)" ;;
	esac
	left=
	while read -r f; do
		f=${f#.}
		[ -e "$f" ] && left="$left $f"
	done </test/work/files.txt
	for f in /usr/share/games/$NAME /usr/share/doc/$NAME; do
		[ -e "$f" ] && left="$left $f"
	done
	[ -z "$left" ] || bad "left after remove:$left"
	[ -f "$player_home/.angband/Angband-ru/save/$player_uid.Test" ] ||
		bad "the user directory did not stay"
	echo "  removed $(wc -l </test/work/files.txt) files; the user directory stays"
}

container_main() {
	if [ "${ANGBAND_DEB_TEST-}" != 1 ]; then
		echo "test-deb: --in-container works only in the container of test-deb.sh" >&2
		return 2
	fi
	[ $# = 3 ] || return 2
	delay=$3
	exec 2>&1
	# The temporary files of the commands here go to /test/work/roottmp,
	# not /tmp, which the check of what the games wrote looks at.  Under
	# qemu even grep and sed make some: qemu opens a file of its own in
	# $TMPDIR or /tmp (and removes it at once) when a program reads files
	# such as /proc/self/maps that qemu has to fake.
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
	echo "test-deb: $*" >&2
	exit 2
}

# base_image IMAGE ARCH: the image IMAGE of ARCH by its digest; downloads
# it if it is not there (see base_image in build-deb.sh).
base_image() {
	local image=$1 arch=$2 id
	# The local index may list the platform without its content: build
	# every time (fast when the content is there).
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
	local pkg=$1 rel=$2 base arch image d st
	local -a pst
	base=${pkg##*/}
	arch=${base%.deb}
	arch=${arch##*_}
	if [ -n "$opt_delay" ]; then
		d=$opt_delay
	elif [ "$arch" = "$docker_arch" ]; then
		d=0.6
	else
		d=2
	fi
	echo
	echo "test-deb: === $base on Ubuntu $rel ($arch) ==="
	# docker run takes the image of the platform from the local copy of
	# the index ubuntu:REL; base_image downloads it the first time.
	if ! image=$(base_image "ubuntu:$rel" "$arch"); then
		echo "test-deb: cannot get the image ubuntu:$rel for linux/$arch" >&2
		return 2
	fi
	echo "test-deb: image ubuntu:$rel, linux/$arch: $image"
	# The input: this script, the files of the tree and the package, three
	# tar archives one after the other (tar -i reads them all) that land
	# in /test/tree.  COPYFILE_DISABLE and --no-xattrs keep the tar of
	# macOS from adding ._ files and extended attributes.
	{
		COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$here" test-deb.sh &&
			(cd "$top" && COPYFILE_DISABLE=1 tar --no-xattrs -cf - "${tree_files[@]}") &&
			COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$(dirname "$pkg")" "$base"
	} | docker run --rm -i --init --platform "linux/$arch" \
		--env ANGBAND_DEB_TEST=1 "ubuntu:$rel" bash -c \
		'mkdir -p /test/tree && tar -xif - -C /test/tree --no-same-owner &&
		exec bash /test/tree/test-deb.sh --in-container "$@"' bash \
		"$base" "$arch" "$d"
	pst=("${PIPESTATUS[@]}")
	st=${pst[1]}
	[ "${pst[0]}" = 0 ] || {
		echo "test-deb: could not send the files to the container" >&2
		return 2
	}
	return "$st"
}

host_main() {
	local -a rels pkgs summary
	local pkg rel st status=0 start t
	opt_delay=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		--release | --delay)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--release) rels+=("$2") ;;
			--delay) opt_delay=$2 ;;
			esac
			shift
			;;
		--release=*) rels+=("${1#--release=}") ;;
		--delay=*) opt_delay=${1#--delay=} ;;
		-*) die "unknown option $1" ;;
		*) pkgs+=("$1") ;;
		esac
		shift
	done
	[ ${#pkgs[@]} -gt 0 ] ||
		die "usage: packaging/ubuntu/test-deb.sh [--release REL]... PACKAGE..."
	[ ${#rels[@]} -gt 0 ] || rels=(22.04 24.04)
	for pkg in "${pkgs[@]}"; do
		[ -f "$pkg" ] || die "no file $pkg"
		case ${pkg##*/} in
		"${NAME}"_*_arm64.deb | "${NAME}"_*_amd64.deb) ;;
		*) die "not a package name ${NAME}_<version>_<arm64|amd64>.deb: $pkg" ;;
		esac
	done
	for rel in "${rels[@]}"; do
		case $rel in
		[0-9][0-9].[0-9][0-9]) ;;
		*) die "--release must look like 24.04: $rel" ;;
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
	start=$SECONDS
	for pkg in "${pkgs[@]}"; do
		for rel in "${rels[@]}"; do
			t=$SECONDS
			test_one "$pkg" "$rel"
			st=$?
			case $st in
			0) summary+=("$(printf 'ok        %4d s  %s on Ubuntu %s' \
				$((SECONDS - t)) "${pkg##*/}" "$rel")") ;;
			*)
				summary+=("$(printf 'FAILED(%d) %4d s  %s on Ubuntu %s' \
					"$st" $((SECONDS - t)) "${pkg##*/}" "$rel")")
				status=1
				;;
			esac
		done
	done
	echo
	echo "test-deb: summary"
	printf '  %s\n' "${summary[@]}"
	echo "test-deb: finished in $((SECONDS - start)) s"
	return $status
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
