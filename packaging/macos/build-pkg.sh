#!/usr/bin/env bash
#
# Build the macOS installer package of the game (task T8.2):
# dist/angband-ru-<version>-macos-arm64.pkg, which installs the program
# /usr/local/bin/angband-ru and its files in /usr/local/share/angband-ru
# (the lib folder lib/, readme.txt, history.txt, COPYING.eng and the
# script uninstall.sh).  See "The macOS package" in BUILDING.md.
#
# Usage: packaging/macos/build-pkg.sh [options]
#
#   --prefix DIR   install into DIR instead of /usr/local: the program in
#                  DIR/bin, the lib folder DIR/share/angband-ru/lib (built
#                  into the program).  For tests: such a package can be
#                  tried without installing it (packaging/macos/test-pkg.sh)
#   --output FILE  the package to write (default, and only for the prefix
#                  /usr/local: dist/angband-ru-<version>-macos-arm64.pkg)
#   --rev REV      the git revision to build (default HEAD)
#   --keep DIR     keep the work directory in DIR (must not exist): the
#                  tree, build.log, the staged files and the component
#                  package
#   -h, --help     this text
#
# The game is built from the files of REV (git archive) in a temporary
# directory, never in the working tree, so changes that are not committed
# are not in the package.  It is built with gcc-16 (or $CC) for the
# lowest macOS that Apple silicon runs, 11.0, configured with
# --enable-user-dirs (task T8.1), and installed with make install
# DESTDIR.  pkgbuild makes the component package (all files owned by
# root:wheel) and productbuild the product package with the installer
# pages in Russian.  The package is not signed.
#
# Exit status: 0 the package was written, 1 an error.

IDENTIFIER=local.angband-ru
MIN_MACOS=11.0
DEFAULT_PREFIX=/usr/local
NAME=angband-ru

say() { echo "build-pkg: $*"; }
die() {
	echo "build-pkg: $*" >&2
	exit 1
}

usage() {
	sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
}

opt_prefix=$DEFAULT_PREFIX
opt_output=
opt_rev=HEAD
opt_keep=
while [ $# -gt 0 ]; do
	case $1 in
	-h | --help)
		usage
		exit 0
		;;
	--prefix | --output | --rev | --keep)
		[ $# -ge 2 ] || die "$1 needs an argument"
		case $1 in
		--prefix) opt_prefix=$2 ;;
		--output) opt_output=$2 ;;
		--rev) opt_rev=$2 ;;
		--keep) opt_keep=$2 ;;
		esac
		shift
		;;
	--prefix=*) opt_prefix=${1#--prefix=} ;;
	--output=*) opt_output=${1#--output=} ;;
	--rev=*) opt_rev=${1#--rev=} ;;
	--keep=*) opt_keep=${1#--keep=} ;;
	*)
		usage >&2
		die "unknown argument $1"
		;;
	esac
	shift
done

# The prefix: an absolute path without a trailing slash, and characters
# that are safe in the files where it is put (configure, sed, XML, HTML).
case $opt_prefix in
/*) ;;
*) die "--prefix must be an absolute path: $opt_prefix" ;;
esac
while [ "$opt_prefix" != / ] && [ "${opt_prefix%/}" != "$opt_prefix" ]; do
	opt_prefix=${opt_prefix%/}
done
case $opt_prefix in
/ | *[!A-Za-z0-9/._+-]*)
	die "--prefix may have only letters, digits and / . _ + -: $opt_prefix"
	;;
esac
PREFIX=$opt_prefix
BINDIR=$PREFIX/bin
DATADIR=$PREFIX/share/$NAME
LIBDIR=$DATADIR/lib

top=$(cd "$(dirname "$0")/../.." && pwd) || exit 1
git -C "$top" rev-parse --git-dir >/dev/null 2>&1 ||
	die "$top is not a git repository"
commit=$(git -C "$top" rev-parse --verify --quiet "$opt_rev^{commit}") ||
	die "no git revision $opt_rev"

[ "$(uname -s)" = Darwin ] || die "this script runs on macOS only"
[ "$(uname -m)" = arm64 ] || die "this script builds for arm64 on arm64 only"
for t in pkgbuild productbuild pkgutil lsbom mkbom cpio gzip otool lipo shasum; do
	command -v "$t" >/dev/null 2>&1 || die "$t not found"
done
: "${CC:=gcc-16}"
command -v "${CC%% *}" >/dev/null 2>&1 ||
	die "$CC not found (brew install gcc, or set CC)"

if [ -z "$opt_output" ]; then
	[ "$PREFIX" = "$DEFAULT_PREFIX" ] ||
		die "with --prefix other than $DEFAULT_PREFIX give --output"
fi
if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
	die "--keep $opt_keep already exists"
fi

# ---------------------------------------------------------------------------
# The work directory and the tree
# ---------------------------------------------------------------------------

umask 022
if [ -n "$opt_keep" ]; then
	mkdir -p -- "$opt_keep" || exit 1
	WORK=$(cd "$opt_keep" && pwd) || exit 1
else
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/build-pkg.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT
fi
trap 'echo; die "interrupted"' INT TERM

tree=$WORK/tree
stage=$WORK/stage
log=$WORK/build.log
mkdir "$tree" "$stage" "$WORK/res" "$WORK/component" || exit 1

if [ "$opt_rev" = HEAD ] &&
	[ -n "$(git -C "$top" status --porcelain --untracked-files=no)" ]; then
	say "note: the working tree has changes that are not committed;" \
		"the package is made from HEAD without them"
fi
say "the tree of $opt_rev (${commit:0:7}) in $tree"
git -C "$top" archive --format=tar "$commit" | tar -xf - -C "$tree" ||
	die "git archive failed"

# The version of the game: VERSION_LABEL in src/defines.h (task T6.2).
VERSION=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
	"$tree/src/defines.h")
[ -n "$VERSION" ] || die "no VERSION_LABEL in src/defines.h"
[ -n "$opt_output" ] ||
	opt_output=$top/dist/$NAME-$VERSION-macos-arm64.pkg
case $opt_output in
*.pkg) ;;
*) die "--output must end in .pkg: $opt_output" ;;
esac
mkdir -p "$(dirname "$opt_output")" || exit 1
output=$(cd "$(dirname "$opt_output")" && pwd)/$(basename "$opt_output")

# ---------------------------------------------------------------------------
# Build and install into the staging directory
# ---------------------------------------------------------------------------

# The lowest macOS: MACOSX_DEPLOYMENT_TARGET reaches every run of the
# compiler and the linker, and CFLAGS and LDFLAGS (which src/lua gets
# too) say it again.  A check below reads it in the program.
export MACOSX_DEPLOYMENT_TARGET=$MIN_MACOS
export CC
say "build: CC=$CC ./configure --enable-user-dirs --prefix=$PREFIX" \
	"--with-libpath=$LIBDIR, make, make install DESTDIR (log: build.log)"
if ! (cd "$tree" &&
	./configure --enable-user-dirs --prefix="$PREFIX" \
		--with-libpath="$LIBDIR" \
		CFLAGS="-O2 -mmacosx-version-min=$MIN_MACOS" \
		LDFLAGS="-mmacosx-version-min=$MIN_MACOS" &&
	make -j4 &&
	make install DESTDIR="$stage") >"$log" 2>&1; then
	tail -n 25 "$log"
	die "the build or make install failed (log: $log)"
fi
if LC_ALL=C grep -a -i 'built for newer' "$log"; then
	die "objects for a newer macOS than $MIN_MACOS (above)"
fi
warnings=$(LC_ALL=C grep -a -c ': warning: ' "$log")
say "built; $warnings compiler warnings (9 are known, see BUILDING.md)"

root=$stage$PREFIX
if [ -n "$(find "$stage" ! -type d ! -path "$root/*")" ]; then
	find "$stage" ! -type d ! -path "$root/*"
	die "make install wrote files outside $PREFIX (above)"
fi
prog=$root/bin/$NAME
[ -f "$prog" ] && [ -x "$prog" ] || die "make install made no bin/$NAME"
[ -d "$root/share/$NAME/lib/edit" ] ||
	die "make install made no share/$NAME/lib/edit"

# The documents for the players and the script that removes the game.
subst() {
	sed -e "s|@VERSION@|$VERSION|g" -e "s|@IDENTIFIER@|$IDENTIFIER|g" \
		-e "s|@MIN_MACOS@|$MIN_MACOS|g" -e "s|@BINDIR@|$BINDIR|g" \
		-e "s|@DATADIR@|$DATADIR|g" -e "s|@LIBDIR@|$LIBDIR|g" "$1"
}
for f in readme.txt history.txt COPYING.eng; do
	install -m 644 "$tree/$f" "$root/share/$NAME/$f" || exit 1
done
subst "$tree/packaging/macos/uninstall.sh" >"$root/share/$NAME/uninstall.sh" &&
	chmod 755 "$root/share/$NAME/uninstall.sh" || exit 1

# Modes: readable by all, nothing writable but by the owner, no setuid
# or setgid.  No file name may start with "._" (see the payload below).
chmod -R u+rwX,go+rX,go-w,ug-s "$root" || exit 1
if [ -n "$(find "$root" -name '._*')" ]; then
	find "$root" -name '._*'
	die "files named ._* (above)"
fi

# ---------------------------------------------------------------------------
# Check the program
# ---------------------------------------------------------------------------

[ "$(lipo -archs "$prog")" = arm64 ] ||
	die "bin/$NAME is not an arm64 program: $(lipo -archs "$prog")"
minos=$(otool -l "$prog" | awk '$1 == "cmd" { c = $2 }
	c == "LC_BUILD_VERSION" && $1 == "minos" { print $2 }')
[ "$minos" = "$MIN_MACOS" ] ||
	die "bin/$NAME: minimum macOS (LC_BUILD_VERSION minos) is '$minos'," \
		"not $MIN_MACOS"
libs=$(otool -L "$prog" | sed 1d | awk '{ print $1 }')
other=$(echo "$libs" | LC_ALL=C grep -v '^/usr/lib/')
[ -z "$other" ] || die "bin/$NAME uses libraries outside /usr/lib: $other"
LC_ALL=C grep -a -q -F "$LIBDIR/" "$prog" ||
	die "bin/$NAME: the lib folder $LIBDIR/ is not in the program"
say "bin/$NAME: arm64, macOS $minos or newer, libraries:" $libs

# ---------------------------------------------------------------------------
# The packages
# ---------------------------------------------------------------------------

# The component package: the files under PREFIX, owned by root:wheel
# (--ownership recommended), installed at PREFIX.
if ! pkgbuild --root "$root" --install-location "$PREFIX" \
	--identifier "$IDENTIFIER" --version "$VERSION" \
	--ownership recommended "$WORK/component/$NAME.pkg" >>"$log" 2>&1; then
	tail -n 10 "$log"
	die "pkgbuild failed"
fi

# pkgbuild puts the extended attributes of the files into the payload, as
# AppleDouble files "._<name>", and Installer would set them on the
# installed files.  The attribute com.apple.provenance cannot be removed
# (xattr -c leaves it), and macOS adds it to every file that some
# programs make, so the payload is made again here without the
# attributes: a cpio archive (odc, the format of pkgbuild) of the same
# files, owned by root:wheel, and the bill of materials of pkgbuild
# without the "._" entries.
exp=$WORK/expanded
if ! { pkgutil --expand "$WORK/component/$NAME.pkg" "$exp" &&
	lsbom "$exp/Bom" | awk -F'\t' '$1 !~ /\/\._[^\/]*$/' >"$WORK/bom.txt" &&
	rm "$exp/Bom" && mkbom -i "$WORK/bom.txt" "$exp/Bom" &&
	(cd "$root" && find . | LC_ALL=C sort |
		cpio -o --format odc -R 0:0 2>>"$log" | gzip -9 -n) >"$exp/Payload" &&
	n=$(wc -l <"$WORK/bom.txt" | tr -d ' ') &&
	sed "s/numberOfFiles=\"[0-9]*\"/numberOfFiles=\"$n\"/" \
		"$exp/PackageInfo" >"$WORK/PackageInfo" &&
	mv "$WORK/PackageInfo" "$exp/PackageInfo" &&
	rm "$WORK/component/$NAME.pkg" &&
	pkgutil --flatten "$exp" "$WORK/component/$NAME.pkg"; } >>"$log" 2>&1; then
	tail -n 10 "$log"
	die "making the payload again failed"
fi
if pkgutil --payload-files "$WORK/component/$NAME.pkg" | LC_ALL=C grep '/\._'; then
	die "the payload has AppleDouble files (above)"
fi

# The product package: the distribution file and the installer pages.
subst "$tree/packaging/macos/distribution.xml" >"$WORK/distribution.xml" &&
	subst "$tree/packaging/macos/welcome.html" >"$WORK/res/welcome.html" &&
	cp "$tree/COPYING.eng" "$WORK/res/license.txt" || exit 1
rm -f "$output"
if ! productbuild --distribution "$WORK/distribution.xml" \
	--resources "$WORK/res" --package-path "$WORK/component" \
	"$output" >>"$log" 2>&1; then
	tail -n 10 "$log"
	die "productbuild failed"
fi

size=$(wc -c <"$output" | tr -d ' ')
sum=$(shasum -a 256 "$output" | awk '{ print $1 }')
say "wrote $output"
say "  identifier $IDENTIFIER, version $VERSION, prefix $PREFIX," \
	"$(find "$root" ! -type d | wc -l | tr -d ' ') files"
say "  $size bytes, SHA-256 $sum"
