#!/usr/bin/env bash
#
# Check a macOS installer package made by packaging/macos/build-pkg.sh
# (task T8.2) without installing it.  See "The macOS package" in
# BUILDING.md.
#
# Usage: packaging/macos/test-pkg.sh [--keep DIR] PACKAGE
#
#   --keep DIR   keep the work directory in DIR (must not exist)
#
# Run it from a built tree or not: it needs only python3 and the files
# of the tree (tests/ptyrun.py, tests/birth-keys.txt, lib/).
#
# 1. The package, expanded with pkgutil --expand-full: the distribution
#    (arm64, the minimum macOS, the pages welcome.html and license.txt =
#    COPYING.eng), the component (identifier, version, install location
#    PREFIX), the bill of materials (every file owned by root:wheel,
#    modes 755 and 644, no setuid or setgid, no AppleDouble files), and
#    the payload: bin/angband-ru, share/angband-ru/{readme.txt,
#    history.txt, COPYING.eng, uninstall.sh} and the files of lib/edit,
#    file, help, info, pref and script of the tree (but delete.me), the
#    same bytes as in the tree.  The program: arm64, LC_BUILD_VERSION
#    minos 11.0, only libraries of /usr/lib, the lib folder
#    PREFIX/share/angband-ru/lib/ built in, a valid (ad hoc) signature.
# 2. Only for a package built with --prefix in a directory that does not
#    exist yet (a temporary one): the payload is copied to PREFIX, made
#    read-only, and the program runs through tests/ptyrun.py with -du= in
#    the lib copy of ptyrun.py, in a UTF-8 and a KOI8-R terminal: a new
#    character (tests/birth-keys.txt), saved, loaded again and saved.
#    Everything that the game writes must be in the -du= directory
#    (save/<uid>.Test, apex/scores.raw, the 13 data caches, which
#    tests/compare-raw.sh compares with the reference), PREFIX must not
#    change, and ~/.angband/Angband-ru must not be created.  Then
#    PREFIX/share/angband-ru/uninstall.sh removes the files of the
#    package.  The package of /usr/local is only checked (part 1): the
#    program looks for its files in /usr/local/share/angband-ru/lib.
#
# Exit status: 0 all checks passed, 1 a check failed, 2 a usage error.

IDENTIFIER=local.angband-ru
MIN_MACOS=11.0
NAME=angband-ru
LIB_DIRS="edit file help info pref script"
DOCS="readme.txt history.txt COPYING.eng"

die() {
	echo "test-pkg: $*" >&2
	exit 2
}
fails=0
bad() {
	echo "  BAD: $*"
	fails=$((fails + 1))
}
say() { echo "test-pkg: $*"; }

opt_keep=
pkg=
while [ $# -gt 0 ]; do
	case $1 in
	-h | --help)
		sed -n '/^# Usage:/,/^#   --keep/p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	--keep)
		[ $# -ge 2 ] || die "--keep needs an argument"
		opt_keep=$2
		shift
		;;
	--keep=*) opt_keep=${1#--keep=} ;;
	-*) die "unknown option $1" ;;
	*)
		[ -z "$pkg" ] || die "only one package"
		pkg=$1
		;;
	esac
	shift
done
[ -n "$pkg" ] || die "usage: packaging/macos/test-pkg.sh [--keep DIR] PACKAGE"
[ -f "$pkg" ] || die "no file $pkg"
pkg=$(cd "$(dirname "$pkg")" && pwd)/$(basename "$pkg")
[ "$(uname -s)" = Darwin ] || die "this script runs on macOS only"
if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
	die "--keep $opt_keep already exists"
fi
# An absolute path: the script changes to the top of the tree below, so
# a relative one would be taken from there (task T9.4).
case $opt_keep in
"" | /*) ;;
*) opt_keep=$PWD/$opt_keep ;;
esac

top=$(cd "$(dirname "$0")/../.." && pwd) || exit 2
cd "$top" || exit 2

umask 022
if [ -n "$opt_keep" ]; then
	mkdir -p -- "$opt_keep" || exit 2
	WORK=$(cd "$opt_keep" && pwd) || exit 2
else
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/test-pkg.XXXXXX") ||
		die "cannot make a temporary directory"
fi
prefix_made=
cleanup() {
	# The prefix of the test is read-only during the games.
	if [ -n "$prefix_made" ] && [ -d "$prefix_made" ]; then
		chmod -R u+w "${prefix_made:?}" && rm -rf "${prefix_made:?}"
	fi
	if [ -z "$opt_keep" ]; then
		chmod -R u+w "${WORK:?}" 2>/dev/null
		rm -rf "${WORK:?}"
	fi
}
trap cleanup EXIT
trap 'echo; echo "test-pkg: interrupted"; exit 2' INT TERM
mkdir -p "$WORK/tmp" || exit 2
export TMPDIR=$WORK/tmp PYTHONDONTWRITEBYTECODE=1
export PYTHONIOENCODING=utf-8:surrogateescape

# ---------------------------------------------------------------------------
# 1. The package
# ---------------------------------------------------------------------------

say "package $pkg"
full=$WORK/full
pkgutil --expand-full "$pkg" "$full" >/dev/null || die "pkgutil --expand-full failed"
comp=$full/$NAME.pkg
[ -f "$comp/PackageInfo" ] && [ -d "$comp/Payload" ] ||
	die "no component $NAME.pkg in the package"
payload=$comp/Payload

# The distribution and the installer pages.
dist=$full/Distribution
LC_ALL=C grep -a -q 'hostArchitectures="arm64"' "$dist" ||
	bad "Distribution: not for arm64 only"
LC_ALL=C grep -a -q "<os-version min=\"$MIN_MACOS\"/>" "$dist" ||
	bad "Distribution: no minimum macOS $MIN_MACOS"
for f in welcome.html license.txt; do
	LC_ALL=C grep -a -q "file=\"$f\"" "$dist" || bad "Distribution: no $f"
	[ -f "$full/Resources/$f" ] || bad "Resources/$f missing"
done
cmp -s "$full/Resources/license.txt" COPYING.eng ||
	bad "Resources/license.txt is not COPYING.eng"

# The component.
info=$comp/PackageInfo
attr() {
	sed -n "s/.*<pkg-info .* $1=\"\([^\"]*\)\".*/\1/p" "$info"
}
[ "$(attr identifier)" = $IDENTIFIER ] ||
	bad "identifier: $(attr identifier), not $IDENTIFIER"
version=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
	src/defines.h)
[ "$(attr version)" = "$version" ] ||
	bad "version: $(attr version), not $version"
PREFIX=$(attr install-location)
case $PREFIX in
/?*) ;;
*) die "no install location in PackageInfo" ;;
esac
DATADIR=$PREFIX/share/$NAME
LIBDIR=$DATADIR/lib
LC_ALL=C grep -a -q "$DATADIR" "$full/Resources/welcome.html" ||
	bad "welcome.html: no $DATADIR"
say "identifier $(attr identifier), version $(attr version)," \
	"install location $PREFIX"

# The bill of materials: owners, modes, names.
lsbom -p MUGf "$comp/Bom" >"$WORK/bom.txt" || die "lsbom failed"
awk -F'\t' '
	$2 != "root" || $3 != "wheel" { print "  BAD: owner " $2 ":" $3 ": " $4; n++ }
	$4 ~ /\/\._/ { print "  BAD: AppleDouble file: " $4; n++ }
	{
		m = $1; sub(/ +$/, "", m)
		want = "-rw-r--r--"
		if (m ~ /^d/) want = "drwxr-xr-x"
		else if ($4 == "./bin/'$NAME'" ||
			$4 == "./share/'$NAME'/uninstall.sh") want = "-rwxr-xr-x"
		if (m != want) { print "  BAD: mode " m ", not " want ": " $4; n++ }
	}
	END { exit n > 0 }' "$WORK/bom.txt" || fails=$((fails + 1))
echo "  bill of materials: $(wc -l <"$WORK/bom.txt" | tr -d ' ') entries" \
	"(owners, modes)"

# The files of the payload against the tree.
(cd "$payload" && find . ! -type d | sed 's|^\./||' | LC_ALL=C sort) \
	>"$WORK/have.txt"
{
	echo "bin/$NAME"
	for f in $DOCS uninstall.sh; do echo "share/$NAME/$f"; done
	for d in $LIB_DIRS; do
		git ls-files "lib/$d" | awk -F/ 'NF == 3 && $3 != "delete.me" &&
			$3 != "Makefile.am" && $3 != "Makefile.in"' |
			sed "s|^|share/$NAME/|"
	done
} | LC_ALL=C sort >"$WORK/want.txt"
if ! diff "$WORK/want.txt" "$WORK/have.txt" >"$WORK/files.diff"; then
	sed 's/^/  /' "$WORK/files.diff"
	bad "the payload has other files than expected (< expected, > payload)"
fi
n=0
for f in $DOCS; do
	cmp -s "$payload/share/$NAME/$f" "$f" || bad "share/$NAME/$f differs from $f"
done
while read -r f; do
	case $f in
	share/$NAME/lib/*)
		n=$((n + 1))
		cmp -s "$payload/$f" "lib/${f#share/"$NAME"/lib/}" ||
			bad "$f differs from the tree"
		;;
	esac
done <"$WORK/have.txt"
echo "  payload: $(wc -l <"$WORK/have.txt" | tr -d ' ') files," \
	"$n of lib/ the same as in the tree"

# The program.
prog=$payload/bin/$NAME
[ "$(lipo -archs "$prog" 2>/dev/null)" = arm64 ] || bad "bin/$NAME: not arm64"
minos=$(otool -l "$prog" | awk '$1 == "cmd" { c = $2 }
	c == "LC_BUILD_VERSION" && $1 == "minos" { print $2 }')
[ "$minos" = "$MIN_MACOS" ] || bad "bin/$NAME: minos '$minos', not $MIN_MACOS"
libs=$(otool -L "$prog" | sed 1d | awk '{ print $1 }')
for l in $libs; do
	case $l in
	/usr/lib/*) ;;
	*) bad "bin/$NAME uses $l" ;;
	esac
done
LC_ALL=C grep -a -q -F "$LIBDIR/" "$prog" ||
	bad "bin/$NAME: the lib folder $LIBDIR/ is not in the program"
codesign -v "$prog" 2>/dev/null || bad "bin/$NAME: no valid signature"
echo "  bin/$NAME: arm64, minos $minos, libraries:" $libs
echo "  lib folder in the program: $LIBDIR/"

# The uninstall script.
un=$payload/share/$NAME/uninstall.sh
sh -n "$un" || bad "uninstall.sh: syntax error"
LC_ALL=C grep -a -q "^prog='$PREFIX/bin/$NAME'\$" "$un" &&
	LC_ALL=C grep -a -q "^data='$DATADIR'\$" "$un" &&
	LC_ALL=C grep -a -q "^id='$IDENTIFIER'\$" "$un" ||
	bad "uninstall.sh: not the paths of the package"

# ---------------------------------------------------------------------------
# 2. The game from the package
# ---------------------------------------------------------------------------

if [ -e "$PREFIX" ] || [ -L "$PREFIX" ]; then
	say "$PREFIX exists: the game is not run (build the package with" \
		"--prefix in a directory that does not exist to run it)"
	[ $fails = 0 ] && say "all checks passed" && exit 0
	say "$fails check(s) failed"
	exit 1
fi
for loc in ru_RU.UTF-8 ru_RU.KOI8-R; do
	python3 -c 'import locale, sys
locale.setlocale(locale.LC_CTYPE, sys.argv[1])' "$loc" 2>/dev/null ||
		die "the system has no locale $loc"
done

say "the payload copied to $PREFIX, read-only"
mkdir -p "$PREFIX" || die "cannot make $PREFIX"
prefix_made=$PREFIX
cp -Rp "$payload/." "$PREFIX/" || die "cannot copy the payload"
chmod -R a-w "$PREFIX" || exit 2
snapshot() {
	(cd "$PREFIX" && find . | LC_ALL=C sort | while read -r f; do
		stat -f '%Sp %z %m %c %N' "$f"
	done)
}
snapshot >"$WORK/prefix.before"
home=$(python3 -c 'import os, pwd
print(pwd.getpwuid(os.getuid()).pw_dir)')/.angband/Angband-ru
[ -e "$home" ] && home=
mkdir "$WORK/empty" || exit 2

# run_one TERM: a new character and its savefile loaded again, in a
# UTF-8 (utf8) or KOI8-R (koi8) terminal.
run_one() {
	local t=$1 term walls st=0 lib
	case $t in
	utf8)
		term="--locale ru_RU.UTF-8 --encoding utf-8"
		walls='▒▒▒▒▒'
		;;
	koi8)
		# The KOI8-R locale of macOS has no box drawing characters: the
		# game draws the walls as "#" there (see tests/README.md).
		term="--locale ru_RU.KOI8-R --encoding koi8-r"
		walls='#####'
		;;
	esac
	# shellcheck disable=SC2086
	python3 tests/ptyrun.py $term --strict --game "$PREFIX/bin/$NAME" \
		--lib "$WORK/empty" --timeout 150 \
		--keys-file tests/birth-keys.txt \
		--expect 'Провалы Ангбэнда' --expect "$version" \
		--expect "$walls" --expect 'Сохранение... сделано.' \
		--keep-lib "$WORK/$t-1" -- -mgcu -n -uTest \
		>"$WORK/$t-birth.report" 2>&1 || st=1
	# The savefile loads: the character sheet (C), then Ctrl-X saves, and
	# Escape quits (see tests/birth-keys.txt).
	# shellcheck disable=SC2086
	python3 tests/ptyrun.py $term --strict --game "$PREFIX/bin/$NAME" \
		--lib "$WORK/$t-1" --timeout 150 \
		--keys '\p{3}\s' --keys C --keys '\e' --keys '^x' --keys '\p{2}\e' \
		--expect 'Имя    Test' --expect 'Класс  Маг' --expect "$walls" \
		--expect 'Сохранение... сделано.' \
		--keep-lib "$WORK/$t-2" -- -mgcu -uTest \
		>"$WORK/$t-load.report" 2>&1 || st=1
	for r in birth load; do
		LC_ALL=C grep -a -E '^ptyrun: (game|timeout|MISSING|OK|FAIL|[0-9]+ key|.*expected)' \
			"$WORK/$t-$r.report" | sed "s/^ptyrun:/  $t-$r:/"
		# The game must have quit by itself (ptyrun.py kills it after
		# --timeout, and that alone is not a failure there).
		LC_ALL=C grep -a -q '^ptyrun: game exited with status 0 ' \
			"$WORK/$t-$r.report" || {
			echo "  BAD: $t-$r: the game did not quit with status 0"
			st=1
		}
	done
	# Everything that the game wrote is in user/ (-du=) of the lib copy.
	for lib in "$WORK/$t-1" "$WORK/$t-2"; do
		[ -d "$lib" ] || { st=1; continue; }
		if [ "$(ls -A "$lib")" != user ]; then
			echo "  BAD: $lib has $(ls -A "$lib" | tr '\n' ' '), not only user/"
			st=1
		fi
		[ -f "$lib/user/save/$(id -u).Test" ] &&
			[ -f "$lib/user/apex/scores.raw" ] && [ -d "$lib/user/bone" ] || {
			echo "  BAD: $lib/user: no save/$(id -u).Test, apex/scores.raw or bone/"
			st=1
		}
	done
	if [ -d "$WORK/$t-2/user/data" ]; then
		tests/compare-raw.sh "$WORK/$t-2/user/data" >"$WORK/$t-raw.log" 2>&1 ||
			{ cat "$WORK/$t-raw.log"; st=1; }
		echo "  $t: $(tail -n 1 "$WORK/$t-raw.log")"
	fi
	return $st
}
for t in utf8 koi8; do
	run_one $t || bad "the game in the $t terminal (reports in the work directory)"
done

if ! snapshot | diff "$WORK/prefix.before" - >"$WORK/prefix.diff"; then
	sed 's/^/  /' "$WORK/prefix.diff"
	bad "the files in $PREFIX changed (above)"
else
	echo "  the files in $PREFIX did not change"
fi
if [ -n "$home" ] && [ -e "$home" ]; then
	bad "the game created $home"
fi

# The uninstall script removes the files of the package, and only them.
chmod -R u+w "$PREFIX" || exit 2
mkdir -p "$PREFIX/share/other" && touch "$PREFIX/bin/other" || exit 2
if "$PREFIX/share/$NAME/uninstall.sh" >"$WORK/uninstall.log" 2>&1; then
	sed 's/^/  uninstall.sh: /' "$WORK/uninstall.log"
else
	sed 's/^/  uninstall.sh: /' "$WORK/uninstall.log"
	bad "uninstall.sh failed"
fi
left=$(cd "$PREFIX" && find . | LC_ALL=C sort | tr '\n' ' ')
[ "$left" = ". ./bin ./bin/other ./share ./share/other " ] ||
	bad "after uninstall.sh $PREFIX has: $left"

if [ $fails = 0 ]; then
	say "all checks passed"
	exit 0
fi
say "$fails check(s) failed"
exit 1
