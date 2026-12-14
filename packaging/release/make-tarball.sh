#!/usr/bin/env bash
#
# Make the source tarball of a release (task T9.1):
# dist/angband-ru-<version>.tar.gz, with the files of a git revision in
# the directory angband-ru-<version>/.  The packages for Fedora, Arch
# Linux and Homebrew are built from this file, and their recipes carry
# its SHA-256.  See "The release tarball" in BUILDING.md.
#
# Usage: packaging/release/make-tarball.sh [options]
#
#   --rev REV      the git revision (default HEAD)
#   --outdir DIR   write the tarball into DIR (default: dist/ of the
#                  repository)
#   -h, --help     this text
#
# The version is VERSION_LABEL in src/defines.h of REV (task T6.2).  The
# tarball is made by git archive, so it has exactly the files that git
# tracks in REV, all with the time of the commit, owned by root (uid 0),
# with the modes 644 and 755 (tar.umask=0022), and the commit id in a
# pax header; changes that are not committed are not in it.  git
# compresses it by itself (its internal gzip, which leaves the time and
# the file name out of the gzip header), so the same revision gives the
# same bytes every time with the same git and zlib.  An older tarball of
# that name is replaced.
#
# The script prints the path, the size and the SHA-256 of the tarball,
# and the last line of its standard output is
#   <sha256>  <path>
# as sha256sum prints it.
#
# Exit status: 0 the tarball was written, 1 an error.

NAME=angband-ru

die() {
	echo "make-tarball: $*" >&2
	exit 1
}

opt_rev=HEAD
opt_outdir=
while [ $# -gt 0 ]; do
	case $1 in
	-h | --help)
		sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	--rev | --outdir)
		[ $# -ge 2 ] || die "$1 needs an argument"
		case $1 in
		--rev) opt_rev=$2 ;;
		--outdir) opt_outdir=$2 ;;
		esac
		shift
		;;
	--rev=*) opt_rev=${1#--rev=} ;;
	--outdir=*) opt_outdir=${1#--outdir=} ;;
	*) die "unknown argument $1 (see --help)" ;;
	esac
	shift
done

here=$(cd "$(dirname "$0")" && pwd) || exit 1
top=$(cd "$here/../.." && pwd) || exit 1
git -C "$top" rev-parse --git-dir >/dev/null 2>&1 ||
	die "$top is not a git repository"
commit=$(git -C "$top" rev-parse --verify --quiet "$opt_rev^{commit}") ||
	die "no git revision $opt_rev"

version=$(git -C "$top" show "$commit:src/defines.h" |
	sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p')
[ -n "$version" ] || die "no VERSION_LABEL in src/defines.h of $opt_rev"
case $version in
*[!A-Za-z0-9.+_-]*) die "a strange version in src/defines.h: $version" ;;
esac

outdir=${opt_outdir:-$top/dist}
mkdir -p "$outdir" || exit 1
outdir=$(cd "$outdir" && pwd) || exit 1
base=$NAME-$version
out=$outdir/$base.tar.gz

if [ "$opt_rev" = HEAD ] &&
	[ -n "$(git -C "$top" status --porcelain --untracked-files=no)" ]; then
	echo "make-tarball: note: the working tree has changes that are not" \
		"committed; the tarball is made from HEAD without them" >&2
fi

# Write a temporary file first, so that a failure leaves no half
# tarball.  -c sets the options for this command only: the umask of the
# modes in the tarball, and git's internal gzip (the default, named so
# that a gzip command in the configuration of the user does not change
# the bytes).
tmp=$out.tmp.$$
trap 'rm -f "${tmp:?}"' EXIT
git -C "$top" -c tar.umask=0022 -c tar.tar.gz.command='git archive gzip' \
	archive --format=tar.gz -9 --prefix="$base/" -o "$tmp" "$commit" ||
	die "git archive failed"
gzip -t "$tmp" 2>/dev/null || die "the tarball is broken"
mv -f "$tmp" "$out" || exit 1

sha=$({ shasum -a 256 "$out" 2>/dev/null || sha256sum "$out"; } |
	awk '{ print $1 }')
[ -n "$sha" ] || die "no shasum or sha256sum"
echo "make-tarball: $base.tar.gz of ${commit:0:7}" \
	"($(git -C "$top" log -1 --format=%cd --date=iso-strict "$commit"))"
echo "make-tarball: $(wc -c <"$out" | tr -d ' ') bytes"
echo "$sha  $out"
