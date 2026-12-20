#!/usr/bin/env bash
#
# Build the Ubuntu packages of the game (task T8.3):
# dist/angband-ru_<version>_arm64.deb and dist/angband-ru_<version>_amd64.deb,
# for Ubuntu 22.04 and newer.  They install the program
# /usr/games/angband-ru, the lib folder /usr/share/games/angband-ru/lib
# and the documents in /usr/share/doc/angband-ru.  See "The Ubuntu
# packages" in BUILDING.md.
#
# Usage: packaging/ubuntu/build-deb.sh [options]
#
#   --arch ARCH    build only for ARCH, arm64 or amd64 (default: both)
#   --rev REV      the git revision to build (default HEAD)
#   --outdir DIR   write the packages into DIR (default: dist/ of the
#                  repository)
#   --maintainer "NAME <ADDRESS>"
#                  the maintainer of the packages, in the Maintainer
#                  field and in the changelog (default: that of
#                  packaging/ubuntu/control, a placeholder)
#   --keep DIR     keep the logs in DIR (must not exist): for every
#                  architecture build-ARCH.log (configure, make, make
#                  install, the package tools) and lintian-ARCH.txt
#   -h, --help     this text
#
# Docker must run (on macOS Colima is enough), with the containerd image
# store (the default of Docker 29).  For every architecture the script
# builds the image angband-ru-deb:ARCH from packaging/ubuntu/Dockerfile
# (Ubuntu 22.04 with the build tools, FROM the ubuntu:22.04 of ARCH by
# its digest) and runs the build in a container of it.  A foreign
# architecture (amd64 on Apple silicon) runs through the qemu emulation
# that Colima and Docker Desktop register: slower, but the same
# compiler, libraries and package tools as on a real machine.  The container gets the files of REV (git archive) and this
# script on its standard input and gives back the package and the logs
# on its standard output (a tar stream), so the repository is not
# mounted and the working tree is not touched; changes that are not
# committed are not in the package.  The packaging files of REV are
# used: packaging/ubuntu/control (the package fields, as in a Debian
# source package), changelog (the version of the package and
# changelog.Debian.gz) and copyright (the head of the copyright file,
# then COPYING.eng).  With --maintainer the copies of control and
# changelog in the container get that maintainer (the files in git keep
# the placeholder angband-ru packagers <angband-ru@example.invalid>).
#
# In the container: ./configure --enable-user-dirs --prefix=/usr
# --bindir=/usr/games --with-libpath=/usr/share/games/angband-ru/lib
# with the flags of dpkg-buildflags (the Ubuntu defaults and
# hardening=+all), make, make install DESTDIR; the program is stripped
# as dh_strip does; the documents are added; dpkg-shlibdeps finds the
# dependencies, dpkg-gencontrol writes DEBIAN/control, and dpkg-deb
# builds the package, owned by root, compressed with xz.  Then lintian
# checks it; the build fails on a lintian error.
#
# Exit status: 0 all packages were written, 1 an error.

NAME=angband-ru
IMAGE=angband-ru-deb
ARCHES="arm64 amd64"

say() { echo "build-deb: $*"; }
die() {
	echo "build-deb: $*" >&2
	exit 1
}

usage() {
	sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
}

# ---------------------------------------------------------------------------
# Inside the container
# ---------------------------------------------------------------------------

# container_build ARCH [MAINTAINER]: build the package for ARCH from
# /work/tree into /work/out, with MAINTAINER in control and changelog if
# it is given.  The log of the tools goes to /work/out/build.log.
container_build() {
	local arch=$1 maintainer=${2-}
	local tree=/work/tree root=/work/root src=/work/src out=/work/out
	local log=/work/out/build.log pkg=$tree/packaging/ubuntu
	local version debver date epoch deb flags warnings f extra

	[ "$(dpkg --print-architecture)" = "$arch" ] ||
		die "the container is $(dpkg --print-architecture), not $arch"
	say "$(. /etc/os-release && echo "$PRETTY_NAME"), $(uname -m)," \
		"$(gcc --version | head -n 1), $(dpkg-deb --version | head -n 1)"
	mkdir -p "$root" "$src/debian" "$out" || exit 1
	umask 022

	# The version of the game: VERSION_LABEL in src/defines.h (task T6.2).
	# The version of the package comes from the changelog and must be
	# that version with a Debian revision.
	version=$(sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p' \
		"$tree/src/defines.h")
	[ -n "$version" ] || die "no VERSION_LABEL in src/defines.h"
	for f in control changelog copyright; do
		[ -f "$pkg/$f" ] || die "no packaging/ubuntu/$f in the tree"
		cp "$pkg/$f" "$src/debian/$f" || exit 1
	done
	if [ -n "$maintainer" ]; then
		set_maintainer "$maintainer" "$src/debian"
	fi
	debver=$(cd "$src" && dpkg-parsechangelog -S Version) ||
		die "cannot read packaging/ubuntu/changelog"
	case $debver in
	"$version"-[0-9]*) ;;
	*) die "the changelog has version $debver, not $version-<revision>" ;;
	esac
	date=$(cd "$src" && dpkg-parsechangelog -S Date)
	epoch=$(cd "$src" && dpkg-parsechangelog -S Timestamp)
	# Reproducible: the date of the changelog for the timestamps that the
	# tools write (gzip -n leaves out its own).
	export SOURCE_DATE_EPOCH=$epoch

	# The compiler flags of Ubuntu packages, with all hardening features.
	export DEB_BUILD_MAINT_OPTIONS="hardening=+all"
	flags=(CFLAGS="$(dpkg-buildflags --get CFLAGS)"
		CPPFLAGS="$(dpkg-buildflags --get CPPFLAGS)"
		LDFLAGS="$(dpkg-buildflags --get LDFLAGS)")
	{
		echo "== dpkg-buildflags (DEB_BUILD_MAINT_OPTIONS=$DEB_BUILD_MAINT_OPTIONS)"
		printf '%s\n' "${flags[@]}"
	} >"$log"
	say "build $NAME $debver for $arch: ./configure --enable-user-dirs" \
		"--prefix=/usr --bindir=/usr/games" \
		"--with-libpath=/usr/share/games/$NAME/lib, make, make install"
	# configure and make run up to three times, the second and third time
	# without -j: under emulation, the qemu 7.0 of Colima now and then
	# crashes the compiler (a segmentation fault of cc1, or configure
	# finding that gcc "cannot compile and link"; two of four amd64
	# builds once).  A real error fails three times.
	local try
	for try in 1 2 3; do
		echo "== build-deb.sh: configure and make, try $try" >>"$log"
		if (cd "$tree" &&
			./configure --enable-user-dirs --prefix=/usr \
				--bindir=/usr/games \
				--with-libpath="/usr/share/games/$NAME/lib" \
				"${flags[@]}" &&
			if [ "$try" = 1 ]; then make -j"$(nproc)"; else make; fi
		) >>"$log" 2>&1; then
			break
		fi
		say "configure or make failed (try $try of 3):"
		grep -E 'Error|fault|error:' "$log" | tail -n 3 | sed 's/^/build-deb:   /'
		if [ "$try" = 3 ]; then
			tail -n 30 "$log" >&2
			die "the build failed"
		fi
	done
	if ! (cd "$tree" && make install DESTDIR="$root") >>"$log" 2>&1; then
		tail -n 30 "$log" >&2
		die "make install failed"
	fi
	warnings=$(grep -c ': warning: ' "$log")
	say "built; $warnings compiler warnings (13 are known with these" \
		"flags, see BUILDING.md)"

	# make install must have put only the program and the lib folder.
	extra=$(cd "$root" && find . ! -type d |
		grep -v -e "^\./usr/games/$NAME\$" \
			-e "^\./usr/share/games/$NAME/lib/")
	[ -z "$extra" ] || die "make install wrote other files: $extra"
	[ -x "$root/usr/games/$NAME" ] || die "make install made no /usr/games/$NAME"
	[ -d "$root/usr/share/games/$NAME/lib/edit" ] ||
		die "make install made no /usr/share/games/$NAME/lib/edit"
	grep -a -q -F "/usr/share/games/$NAME/lib/" "$root/usr/games/$NAME" ||
		die "the lib folder is not built into the program"

	# Stripped as dh_strip strips programs.
	strip --remove-section=.comment --remove-section=.note \
		"$root/usr/games/$NAME" || die "strip failed"

	# The documents: the copyright file (its head, then COPYING.eng), the
	# Debian changelog, and readme.txt and history.txt, the upstream
	# changelog, compressed as Debian policy says (gzip -9n, as
	# dh_compress does).
	local doc=$root/usr/share/doc/$NAME
	mkdir -p "$doc" || exit 1
	cat "$pkg/copyright" "$tree/COPYING.eng" >"$doc/copyright" || exit 1
	gzip -9n <"$src/debian/changelog" >"$doc/changelog.Debian.gz" &&
		gzip -9n <"$tree/history.txt" >"$doc/changelog.gz" &&
		gzip -9n <"$tree/readme.txt" >"$doc/readme.txt.gz" || exit 1

	# Modes: directories 755, files 644, the program 755; no setuid or
	# setgid.  dpkg-deb --root-owner-group makes root the owner.
	find "$root" -type d -exec chmod 755 {} + &&
		find "$root" -type f -exec chmod 644 {} + &&
		chmod 755 "$root/usr/games/$NAME" || exit 1

	# The control files: dpkg-shlibdeps finds the libraries that the
	# program needs and their packages, dpkg-gencontrol writes
	# DEBIAN/control from debian/control and debian/changelog with them
	# (and Installed-Size).
	mkdir -p "$root/DEBIAN" || exit 1
	if ! (cd "$src" &&
		dpkg-shlibdeps -Tdebian/substvars "$root/usr/games/$NAME" &&
		cat debian/substvars &&
		dpkg-gencontrol -p"$NAME" -P"$root" -Tdebian/substvars \
			-fdebian/files) >>"$log" 2>&1; then
		tail -n 10 "$log" >&2
		die "dpkg-shlibdeps or dpkg-gencontrol failed"
	fi
	(cd "$root" && find usr -type f -print0 | LC_ALL=C sort -z |
		xargs -0 md5sum) >"$root/DEBIAN/md5sums" || exit 1
	chmod 644 "$root/DEBIAN/control" "$root/DEBIAN/md5sums" || exit 1

	deb=${NAME}_${debver}_$arch.deb
	if ! dpkg-deb --root-owner-group -Zxz --build "$root" "$out/$deb" \
		>>"$log" 2>&1; then
		tail -n 10 "$log" >&2
		die "dpkg-deb failed"
	fi
	say "$deb: $(wc -c <"$out/$deb") bytes, changelog date $date"
	dpkg-deb --field "$out/$deb" Depends | sed 's/^/build-deb:   Depends: /'

	# lintian: E: errors, W: warnings, I: information, N: notes.  Not as
	# root, which lintian does not recommend.
	chmod 755 "$out" && chmod 644 "$out/$deb" || exit 1
	setpriv --reuid=nobody --regid=nogroup --clear-groups env HOME=/tmp \
		lintian --display-info --tag-display-limit 0 "$out/$deb" \
		>"$out/lintian.txt" 2>&1
	if [ -s "$out/lintian.txt" ]; then
		sed 's/^/build-deb:   lintian: /' "$out/lintian.txt"
	else
		say "  lintian: no tags"
	fi
	if grep -q '^E: ' "$out/lintian.txt"; then
		die "lintian found errors"
	fi
}

# set_maintainer MAINTAINER DIR: MAINTAINER in the Maintainer field of
# DIR/control and in the trailer line of every entry of DIR/changelog
# (" -- NAME <ADDRESS>  DATE"); the date stays.
set_maintainer() {
	local f
	MAINTAINER=$1 awk '
		/^Maintainer: / { $0 = "Maintainer: " ENVIRON["MAINTAINER"]; n++ }
		{ print }
		END { exit n != 1 }' "$2/control" >"$2/control.new" &&
		mv "$2/control.new" "$2/control" ||
		die "packaging/ubuntu/control has no single Maintainer field"
	MAINTAINER=$1 awk '
		/^ -- .*>  [A-Z][a-z][a-z], / {
			i = index($0, ">  ")
			$0 = " -- " ENVIRON["MAINTAINER"] substr($0, i + 1); n++
		}
		{ print }
		END { exit n == 0 }' "$2/changelog" >"$2/changelog.new" &&
		mv "$2/changelog.new" "$2/changelog" ||
		die "packaging/ubuntu/changelog has no trailer line"
	f=$(cd "$2/.." && dpkg-parsechangelog -S Maintainer) &&
		[ "$f" = "$1" ] ||
		die "the changelog has the maintainer '$f', not '$1'"
	say "maintainer: $1"
}

container_main() {
	local status

	if [ "${ANGBAND_DEB_CONTAINER-}" != 1 ]; then
		die "--in-container works only in the container of build-deb.sh"
	fi
	[ $# = 1 ] || [ $# = 2 ] ||
		die "--in-container needs the architecture (and the maintainer)"
	# stdout carries the tar of /work/out; the messages go to stderr.
	exec 3>&1 1>&2
	(container_build "$@")
	status=$?
	tar -C /work/out -cf - . >&3 || status=1
	return "$status"
}

# ---------------------------------------------------------------------------
# On the host
# ---------------------------------------------------------------------------

# base_image IMAGE ARCH: the image IMAGE of ARCH by its digest,
# NAME@sha256:...; downloads it if it is not there.  docker run and the
# legacy builder of docker build take the platform of the machine from a
# multi-platform image (an index) whatever --platform says, so the image
# of ARCH is named by its own digest.  docker pull is not used: it fails
# where ~/.docker/config.json names the credential helper of Docker
# Desktop that is not installed (as on a Mac where Colima replaced
# Docker Desktop); FROM in docker build downloads the image.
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

# build_one ARCH: the image and the package of ARCH.
build_one() {
	local arch=$1 res st blog base
	local -a pst

	base=$(base_image ubuntu:22.04 "$arch") ||
		die "[$arch] cannot get the image ubuntu:22.04 for linux/$arch"
	say "[$arch] the image $IMAGE:$arch from $base (docker build; the" \
		"first time it downloads Ubuntu packages, a few minutes, more" \
		"for a foreign architecture)"
	if ! blog=$(docker build --platform "linux/$arch" --build-arg "BASE=$base" \
		-t "$IMAGE:$arch" "$here" 2>&1); then
		printf '%s\n' "$blog" >&2
		die "[$arch] docker build failed"
	fi
	st=$(docker image inspect --format '{{.Architecture}}' "$IMAGE:$arch")
	[ "$st" = "$arch" ] ||
		die "[$arch] the image $IMAGE:$arch is for $st, not $arch"
	res=$WORK/$arch
	mkdir "$res" || exit 1
	say "[$arch] the build in a container (git archive of" \
		"${commit:0:7}; for a foreign architecture through emulation," \
		"a few minutes)"
	# The input: the tree of REV in tree/ and this script, two tar
	# archives one after the other (tar -i reads both).  COPYFILE_DISABLE
	# and --no-xattrs keep the tar of macOS from adding ._ files and
	# extended attributes.
	{
		git -C "$top" archive --format=tar --prefix=tree/ "$commit" &&
			COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C "$here" build-deb.sh
	} | docker run --rm -i --init --platform "linux/$arch" \
		--network none "$IMAGE:$arch" bash -c \
		'mkdir -p /work && tar -xif - -C /work &&
		exec bash /work/build-deb.sh --in-container "$@"' bash "$arch" \
		${opt_maintainer:+"$opt_maintainer"} |
		tar -xf - -C "$res"
	pst=("${PIPESTATUS[@]}")
	st=${pst[1]}
	if [ -n "$opt_keep" ]; then
		[ -f "$res/build.log" ] && cp "$res/build.log" "$keep/build-$arch.log"
		[ -f "$res/lintian.txt" ] && cp "$res/lintian.txt" "$keep/lintian-$arch.txt"
	fi
	[ "${pst[0]}" = 0 ] || die "[$arch] git archive or tar failed"
	[ "$st" = 0 ] || die "[$arch] the build failed (status $st)"
	[ "${pst[2]}" = 0 ] || die "[$arch] could not unpack the results"
	local deb
	deb=$(cd "$res" && ls -- *.deb 2>/dev/null)
	[ -n "$deb" ] && [ "$(echo "$deb" | wc -l | tr -d ' ')" = 1 ] ||
		die "[$arch] no package came back"
	case $deb in
	"${NAME}_"*"_$arch.deb") ;;
	*) die "[$arch] the package has a wrong name: $deb" ;;
	esac
	mv -f "$res/$deb" "$outdir/$deb" || exit 1
	say "[$arch] wrote $outdir/$deb"
	say "[$arch]   $(wc -c <"$outdir/$deb" | tr -d ' ') bytes, SHA-256" \
		"$({ shasum -a 256 "$outdir/$deb" 2>/dev/null ||
			sha256sum "$outdir/$deb"; } | awk '{ print $1 }')"
}

host_main() {
	local arch
	opt_arches=
	opt_rev=HEAD
	opt_outdir=
	opt_keep=
	opt_maintainer=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			usage
			exit 0
			;;
		--arch | --rev | --outdir | --keep | --maintainer)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--maintainer) opt_maintainer=$2 ;;
			--arch) opt_arches=$2 ;;
			--rev) opt_rev=$2 ;;
			--outdir) opt_outdir=$2 ;;
			--keep) opt_keep=$2 ;;
			esac
			shift
			;;
		--arch=*) opt_arches=${1#--arch=} ;;
		--rev=*) opt_rev=${1#--rev=} ;;
		--outdir=*) opt_outdir=${1#--outdir=} ;;
		--keep=*) opt_keep=${1#--keep=} ;;
		--maintainer=*) opt_maintainer=${1#--maintainer=} ;;
		*)
			usage >&2
			die "unknown argument $1"
			;;
		esac
		shift
	done
	case ${opt_arches:-all} in
	all) opt_arches=$ARCHES ;;
	arm64 | amd64) ;;
	*) die "--arch must be arm64 or amd64: $opt_arches" ;;
	esac
	# The maintainer: "NAME <ADDRESS>" (Debian policy 5.6.2), without the
	# characters that the other recipes of the release cannot take (see
	# packaging/release/render.sh).
	case $opt_maintainer in
	"") ;;
	*[\"\'\$\`\\]* | *[[:cntrl:]]*)
		die "--maintainer: no quotes, \$, \`, \\ or control characters: $opt_maintainer" ;;
	?*" <"?*@?*">") ;;
	*) die "--maintainer must be \"NAME <ADDRESS>\": $opt_maintainer" ;;
	esac

	here=$(cd "$(dirname "$0")" && pwd) || exit 1
	top=$(cd "$here/../.." && pwd) || exit 1
	git -C "$top" rev-parse --git-dir >/dev/null 2>&1 ||
		die "$top is not a git repository"
	commit=$(git -C "$top" rev-parse --verify --quiet "$opt_rev^{commit}") ||
		die "no git revision $opt_rev"
	command -v docker >/dev/null 2>&1 || die "docker not found"
	docker info >/dev/null 2>&1 || die "docker does not run (colima start?)"
	if [ -n "$opt_keep" ] && { [ -e "$opt_keep" ] || [ -L "$opt_keep" ]; }; then
		die "--keep $opt_keep already exists"
	fi

	outdir=${opt_outdir:-$top/dist}
	mkdir -p "$outdir" || exit 1
	outdir=$(cd "$outdir" && pwd) || exit 1
	if [ -n "$opt_keep" ]; then
		mkdir -p -- "$opt_keep" || exit 1
		keep=$(cd "$opt_keep" && pwd) || exit 1
	fi
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/build-deb.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT
	trap 'echo; die "interrupted"' INT TERM

	if [ "$opt_rev" = HEAD ] &&
		[ -n "$(git -C "$top" status --porcelain --untracked-files=no)" ]; then
		say "note: the working tree has changes that are not committed;" \
			"the packages are made from HEAD without them"
	fi
	start=$SECONDS
	for arch in $opt_arches; do
		build_one "$arch"
	done
	say "done in $((SECONDS - start)) s"
}

if [ "${1-}" = --in-container ]; then
	shift
	container_main "$@"
else
	host_main "$@"
fi
