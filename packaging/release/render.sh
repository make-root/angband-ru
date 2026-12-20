#!/usr/bin/env bash
#
# Render the recipes of the packages that are built from the release
# tarball, for publishing (tasks T9.2, T9.3, T9.4): the templates in git
# carry placeholders (example.invalid) for the address of the tarball,
# the home page and the maintainer, and no SHA-256; this script writes
# the copies to publish, with these filled in, into dist/release/.  See
# "Rendering the recipes" in BUILDING.md.
#
# Usage: packaging/release/render.sh [options]
#
#   --rev REV          make the tarball of this git revision (default HEAD)
#   --tarball FILE     render for this release tarball instead
#                      (angband-ru-<version>.tar.gz)
#   --url-base URL     the tarball is published as URL/<version>/<tarball>
#                      (default https://example.invalid/angband-ru/releases)
#   --homepage URL     the home page of the game
#                      (default https://example.invalid/angband-ru)
#   --maintainer "NAME <ADDRESS>"
#                      the maintainer of the packages (default
#                      "angband-ru packagers <angband-ru@example.invalid>")
#   --outdir DIR       write into DIR (default: dist/release of the
#                      repository)
#   -h, --help         this text
#
# Without --tarball the script first makes the release tarball of REV
# with packaging/release/make-tarball.sh, in dist/ (the same bytes every
# time).  The templates are taken from the tarball, so what is rendered
# belongs to the revision of the tarball; changes that are not committed
# are not in it.  It writes:
#
#   DIR/aur/PKGBUILD   packaging/arch/PKGBUILD with the maintainer, url,
#                      the address of the tarball in source and its
#                      SHA-256 in sha256sums
#   DIR/aur/.SRCINFO   what makepkg --printsrcinfo says of that PKGBUILD
#   DIR/homebrew-tap/Formula/angband-ru.rb
#                      packaging/homebrew/angband-ru.rb with homepage,
#                      the address of the tarball in url and its SHA-256
#                      in sha256 (a formula names no maintainer); the
#                      directory homebrew-tap is the content of the git
#                      repository of the tap
#   DIR/fedora/angband-ru.spec
#                      packaging/fedora/angband-ru.spec with the home page
#                      in URL, the address of the tarball in Source0 and
#                      the maintainer in the head line of the changelog
#                      entry; packaging/fedora/build-rpm.sh --spec builds
#                      the packages with it (packaging/release/
#                      make-release.sh does)
#
# makepkg runs in a container of the image archlinux:latest for
# linux/amd64 (the official images of Arch Linux are only for x86_64; on
# Apple silicon it runs through the qemu emulation of Colima or Docker
# Desktop), without the network; the first time docker build downloads
# the image.  The script checks the .SRCINFO: the address, the SHA-256,
# the home page and the version must be the ones given.
#
# The defaults are the placeholders of the templates, so the files
# rendered without options are for tests, not for publishing.  The
# values must not contain quotes, "$", "`", "\" or spaces (the
# maintainer may have spaces), and the maintainer no "%".
#
# Exit status: 0 the files were written, 1 an error.

NAME=angband-ru
PH_URL_BASE=https://example.invalid/angband-ru/releases
PH_HOMEPAGE=https://example.invalid/angband-ru
PH_MAINTAINER="angband-ru packagers <angband-ru@example.invalid>"

say() { echo "render: $*"; }
die() {
	echo "render: $*" >&2
	exit 1
}

sha256() {
	{ shasum -a 256 "$1" 2>/dev/null || sha256sum "$1"; } | awk '{ print $1 }'
}

# check_url WHAT URL: URL is an address without the characters that a
# PKGBUILD or a Ruby string would take as special.
check_url() {
	case $2 in
	*[!A-Za-z0-9._~:/?#@!\&+,\;=%-]* | "") die "$1: not a plain URL: '$2'" ;;
	[a-z]*://?*) ;;
	*) die "$1: not an absolute URL (scheme://...): '$2'" ;;
	esac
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

# srcinfo PKGBUILD: makepkg --printsrcinfo of PKGBUILD, in a container of
# archlinux, as the user nobody (makepkg does not run as root).  The
# PKGBUILD goes in on the standard input, the .SRCINFO comes out on the
# standard output.
srcinfo() {
	local image
	command -v docker >/dev/null 2>&1 || die "docker not found"
	docker info >/dev/null 2>&1 || die "docker does not run (colima start?)"
	image=$(base_image archlinux:latest amd64) ||
		die "cannot get the image archlinux:latest for linux/amd64"
	docker run --rm -i --platform linux/amd64 --network none "$image" bash -c \
		'mkdir /aur && cat >/aur/PKGBUILD && chown -R nobody: /aur && cd /aur &&
		exec setpriv --reuid=nobody --regid=nobody --clear-groups \
			env HOME=/aur makepkg --printsrcinfo' <"$1"
}

# render_homebrew TEMPLATE: DIR/homebrew-tap/Formula/angband-ru.rb.
render_homebrew() {
	local template=$1 out=$outdir/homebrew-tap/Formula tmp=$WORK/homebrew want
	mkdir -p "$tmp" || exit 1
	# Each of the three lines must be there once.  The address in url
	# keeps its end, /<version>/<tarball>; only the base before it
	# changes.
	HOMEPAGE=$opt_homepage URL_BASE=$opt_url_base SHA=$sha \
		PH_URL_BASE=$PH_URL_BASE awk '
		/^  homepage "/ { $0 = "  homepage \"" ENVIRON["HOMEPAGE"] "\""; u++ }
		/^  url "/ {
			i = index($0, "\"" ENVIRON["PH_URL_BASE"] "/")
			if (i == 0) { print "render: url has no " ENVIRON["PH_URL_BASE"] \
				": " $0 > "/dev/stderr"; bad = 1 }
			else $0 = substr($0, 1, i) ENVIRON["URL_BASE"] \
				substr($0, i + 1 + length(ENVIRON["PH_URL_BASE"]))
			s++
		}
		/^  sha256 "/ { $0 = "  sha256 \"" ENVIRON["SHA"] "\""; h++ }
		{ print }
		END {
			if (u != 1 || s != 1 || h != 1) {
				print "render: the formula has " u + 0 " homepage, " s + 0 \
					" url and " h + 0 " sha256 lines, not one of each" > "/dev/stderr"
				bad = 1
			}
			exit bad
		}' "$template" >"$tmp/$NAME.rb" || die "cannot render the formula"
	# The formula must say what was asked for, and its version must be
	# that of the tarball.
	for want in "homepage \"$opt_homepage\"" \
		"url \"$opt_url_base/$version/$tarname\"" \
		"version \"$version\"" \
		"sha256 \"$sha\""; do
		grep -q -x -F "  $want" "$tmp/$NAME.rb" ||
			die "the formula has no '  $want'"
	done
	if command -v ruby >/dev/null 2>&1; then
		ruby -c "$tmp/$NAME.rb" >/dev/null || die "the formula is not valid Ruby"
	fi
	mkdir -p "$out" || exit 1
	mv -f "$tmp/$NAME.rb" "$out/$NAME.rb" || exit 1
	say "wrote $out/$NAME.rb, SHA-256 $(sha256 "$out/$NAME.rb")"
}

# render_fedora TEMPLATE: DIR/fedora/angband-ru.spec.
render_fedora() {
	local template=$1 out=$outdir/fedora tmp=$WORK/fedora want
	local url_base=${opt_url_base//%/%%} homepage=${opt_homepage//%/%%}
	mkdir -p "$tmp" || exit 1
	# URL and Source0 must be there once, and the placeholder of the
	# maintainer in the head line of a changelog entry ("* DATE NAME
	# <ADDRESS> - VERSION-RELEASE") at least once.  The address in Source0
	# keeps its end, /%{srcversion}/%{name}-%{srcversion}.tar.gz; only the
	# base before it changes.  A "%" in an address is "%%" in a spec file.
	MAINTAINER=$opt_maintainer HOMEPAGE=$homepage URL_BASE=$url_base \
		PH_URL_BASE=$PH_URL_BASE PH_MAINTAINER=$PH_MAINTAINER awk '
		/^URL:[ \t]/ {
			match($0, /^URL:[ \t]+/)
			$0 = substr($0, 1, RLENGTH) ENVIRON["HOMEPAGE"]; u++
		}
		/^Source0:[ \t]/ {
			match($0, /^Source0:[ \t]+/)
			rest = substr($0, RLENGTH + 1)
			if (index(rest, ENVIRON["PH_URL_BASE"] "/") != 1) {
				print "render: Source0 has no " ENVIRON["PH_URL_BASE"] ": " \
					$0 > "/dev/stderr"; bad = 1
			} else $0 = substr($0, 1, RLENGTH) ENVIRON["URL_BASE"] \
				substr(rest, length(ENVIRON["PH_URL_BASE"]) + 1)
			s++
		}
		/^%changelog/ { c = 1 }
		c && /^\* / && (i = index($0, " " ENVIRON["PH_MAINTAINER"] " - ")) {
			$0 = substr($0, 1, i) ENVIRON["MAINTAINER"] \
				substr($0, i + 1 + length(ENVIRON["PH_MAINTAINER"])); m++
		}
		{ print }
		END {
			if (u != 1 || s != 1 || m < 1) {
				print "render: the spec file has " u + 0 " URL, " s + 0 \
					" Source0 and " m + 0 " changelog lines of the" \
					" maintainer, not one of each" > "/dev/stderr"
				bad = 1
			}
			exit bad
		}' "$template" >"$tmp/$NAME.spec" || die "cannot render the spec file"
	# The spec file must say what was asked for, and its version must be
	# that of the tarball.
	want="%global srcversion $version"
	grep -q -x -F "$want" "$tmp/$NAME.spec" || die "the spec file has no '$want'"
	grep -q -E "^URL:[[:space:]]+$(ere "$homepage")\$" "$tmp/$NAME.spec" ||
		die "the spec file has no URL $homepage"
	grep -q -E "^Source0:[[:space:]]+$(ere "$url_base/%{srcversion}/%{name}-%{srcversion}.tar.gz")\$" \
		"$tmp/$NAME.spec" || die "the spec file has no Source0 $url_base/..."
	grep -q -F "$opt_maintainer - ${version//-/_}-" "$tmp/$NAME.spec" ||
		die "the changelog of the spec file has no '$opt_maintainer'"
	mkdir -p "$out" || exit 1
	mv -f "$tmp/$NAME.spec" "$out/$NAME.spec" || exit 1
	say "wrote $out/$NAME.spec, SHA-256 $(sha256 "$out/$NAME.spec")"
}

# ere STRING: STRING with the special characters of an extended regular
# expression escaped.
ere() {
	printf '%s\n' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'
}

# render_aur TEMPLATE: DIR/aur/PKGBUILD and .SRCINFO.
render_aur() {
	local template=$1 out=$outdir/aur tmp=$WORK/aur f want have
	mkdir -p "$tmp" || exit 1
	# Each of the four lines must be there once.  The address in source
	# keeps its end, /${_srcver}/${pkgname}-${_srcver}.tar.gz; only the
	# base before it changes.
	MAINTAINER=$opt_maintainer HOMEPAGE=$opt_homepage URL_BASE=$opt_url_base \
		SHA=$sha PH_URL_BASE=$PH_URL_BASE awk '
		/^# Maintainer: / { $0 = "# Maintainer: " ENVIRON["MAINTAINER"]; m++ }
		/^url=/ { $0 = "url=\047" ENVIRON["HOMEPAGE"] "\047"; u++ }
		/^source=\(/ {
			i = index($0, "\"" ENVIRON["PH_URL_BASE"] "/")
			if (i == 0) { print "render: source has no " ENVIRON["PH_URL_BASE"] \
				": " $0 > "/dev/stderr"; bad = 1 }
			else $0 = substr($0, 1, i) ENVIRON["URL_BASE"] \
				substr($0, i + 1 + length(ENVIRON["PH_URL_BASE"]))
			s++
		}
		/^sha256sums=\(/ { $0 = "sha256sums=(\047" ENVIRON["SHA"] "\047)"; h++ }
		{ print }
		END {
			if (m != 1 || u != 1 || s != 1 || h != 1) {
				print "render: the template has " m + 0 " Maintainer, " \
					u + 0 " url, " s + 0 " source and " h + 0 \
					" sha256sums lines, not one of each" > "/dev/stderr"
				bad = 1
			}
			exit bad
		}' "$template" >"$tmp/PKGBUILD" || die "cannot render the PKGBUILD"

	say "makepkg --printsrcinfo in a container of archlinux (linux/amd64)"
	srcinfo "$tmp/PKGBUILD" >"$tmp/.SRCINFO" ||
		die "makepkg --printsrcinfo failed"
	# The .SRCINFO must say what was asked for.
	for want in "pkgver = ${version//-/_}" \
		"url = $opt_homepage" \
		"source = $opt_url_base/$version/$tarname" \
		"sha256sums = $sha"; do
		grep -q -x -F "	$want" "$tmp/.SRCINFO" || {
			sed 's/^/render:   /' "$tmp/.SRCINFO" >&2
			die ".SRCINFO has no '$want'"
		}
	done
	have=$(grep -c '^	source = ' "$tmp/.SRCINFO")
	[ "$have" = 1 ] || die ".SRCINFO has $have sources, not 1"

	mkdir -p "$out" || exit 1
	for f in PKGBUILD .SRCINFO; do
		mv -f "$tmp/$f" "$out/$f" || exit 1
		say "wrote $out/$f, SHA-256 $(sha256 "$out/$f")"
	done
}

main() {
	local line template
	opt_rev=
	opt_tarball=
	opt_url_base=$PH_URL_BASE
	opt_homepage=$PH_HOMEPAGE
	opt_maintainer=$PH_MAINTAINER
	opt_outdir=
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help)
			sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		--rev | --tarball | --url-base | --homepage | --maintainer | --outdir)
			[ $# -ge 2 ] || die "$1 needs an argument"
			case $1 in
			--rev) opt_rev=$2 ;;
			--tarball) opt_tarball=$2 ;;
			--url-base) opt_url_base=$2 ;;
			--homepage) opt_homepage=$2 ;;
			--maintainer) opt_maintainer=$2 ;;
			--outdir) opt_outdir=$2 ;;
			esac
			shift
			;;
		--rev=*) opt_rev=${1#--rev=} ;;
		--tarball=*) opt_tarball=${1#--tarball=} ;;
		--url-base=*) opt_url_base=${1#--url-base=} ;;
		--homepage=*) opt_homepage=${1#--homepage=} ;;
		--maintainer=*) opt_maintainer=${1#--maintainer=} ;;
		--outdir=*) opt_outdir=${1#--outdir=} ;;
		*) die "unknown argument $1 (see --help)" ;;
		esac
		shift
	done
	[ -z "$opt_rev" ] || [ -z "$opt_tarball" ] ||
		die "--rev and --tarball do not go together"
	opt_url_base=${opt_url_base%/}
	check_url --url-base "$opt_url_base"
	check_url --homepage "$opt_homepage"
	case $opt_maintainer in
	*[\"\'\$\`\\%]* | *[[:cntrl:]]*)
		die "--maintainer: no quotes, %, \$, \`, \\ or control characters: $opt_maintainer" ;;
	?*" <"?*@?*">") ;;
	*) die "--maintainer must be \"NAME <ADDRESS>\": $opt_maintainer" ;;
	esac

	here=$(cd "$(dirname "$0")" && pwd) || exit 1
	top=$(cd "$here/../.." && pwd) || exit 1
	outdir=${opt_outdir:-$top/dist/release}
	mkdir -p "$outdir" || exit 1
	outdir=$(cd "$outdir" && pwd) || exit 1
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/render.XXXXXX") ||
		die "cannot make a temporary directory"
	trap 'rm -rf "${WORK:?}"' EXIT

	if [ -n "$opt_tarball" ]; then
		[ -f "$opt_tarball" ] || die "no file $opt_tarball"
		tarball=$(cd "$(dirname "$opt_tarball")" && pwd)/${opt_tarball##*/}
	else
		line=$("$here/make-tarball.sh" --rev "${opt_rev:-HEAD}") ||
			die "make-tarball.sh failed"
		printf '%s\n' "$line" | sed 's/^make-tarball: /render: /'
		line=$(printf '%s\n' "$line" | tail -n 1)
		tarball=${line#*  }
		[ -f "$tarball" ] || die "make-tarball.sh wrote no tarball"
	fi
	tarname=${tarball##*/}
	case $tarname in
	"$NAME"-*.tar.gz) ;;
	*) die "not a release tarball $NAME-<version>.tar.gz: $tarball" ;;
	esac
	base=${tarname%.tar.gz}
	version=${base#"$NAME"-}
	# The version of the game in the tarball must be that of its name.
	line=$(tar -xzOf "$tarball" "$base/src/defines.h" 2>/dev/null |
		sed -n 's/^#define VERSION_LABEL[[:space:]]*"\([^"]*\)".*/\1/p')
	[ "$line" = "$version" ] ||
		die "$tarname: VERSION_LABEL in src/defines.h is '$line', not $version"
	sha=$(sha256 "$tarball")
	[ ${#sha} = 64 ] || die "no shasum or sha256sum"
	say "the tarball $tarball, SHA-256 $sha"
	say "  published as $opt_url_base/$version/$tarname"
	say "  home page $opt_homepage, maintainer $opt_maintainer"
	case "$opt_url_base $opt_homepage $opt_maintainer" in
	*example.invalid*)
		say "note: placeholders (example.invalid): not for publishing" ;;
	esac

	template=$WORK/$NAME.rb.in
	tar -xzOf "$tarball" "$base/packaging/homebrew/$NAME.rb" >"$template" 2>/dev/null &&
		[ -s "$template" ] ||
		die "$tarname has no $base/packaging/homebrew/$NAME.rb"
	render_homebrew "$template"

	template=$WORK/$NAME.spec.in
	tar -xzOf "$tarball" "$base/packaging/fedora/$NAME.spec" >"$template" 2>/dev/null &&
		[ -s "$template" ] ||
		die "$tarname has no $base/packaging/fedora/$NAME.spec"
	render_fedora "$template"

	template=$WORK/PKGBUILD.in
	tar -xzOf "$tarball" "$base/packaging/arch/PKGBUILD" >"$template" 2>/dev/null &&
		[ -s "$template" ] ||
		die "$tarname has no $base/packaging/arch/PKGBUILD"
	render_aur "$template"
}

main "$@"
