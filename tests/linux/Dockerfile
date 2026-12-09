# Linux environment for building and testing the game: Debian stable with
# the C compiler, ncurses, python3 and the Russian locales.
#
# tests/linux/run.sh builds this image and runs the build and the tests in
# a container; see "Linux container" in tests/README.md.

FROM debian:stable-slim

# - gcc, libc6-dev, make, libncurses-dev: ./configure && make.
# - autoconf, automake: not used by the build.  configure and the
#   Makefile.in files are in the repository, and run.sh checks that make
#   does not remake them.  They are here for trying autotools changes on
#   Linux.
# - git: run.sh copies only the files that git knows (git ls-files).
# - python3: tests/ptyrun.py and tests/compare-raw.sh.
# - locales: see below.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        --no-install-recommends \
        autoconf \
        automake \
        gcc \
        git \
        libc6-dev \
        libncurses-dev \
        locales \
        make \
        python3 \
    && rm -rf /var/lib/apt/lists/*

# The locales of the terminals that the tests emulate.  The unmodified game
# asks for "ru_RU.koi8r" (src/main.c); glibc finds ru_RU.KOI8-R under that
# name too, because it normalizes the codeset part of a locale name.
RUN printf '%s\n' 'ru_RU.UTF-8 UTF-8' 'ru_RU.KOI8-R KOI8-R' >/etc/locale.gen \
    && locale-gen

# The tools in the container (bash, python3) work in UTF-8.  The game does
# not see this: tests/ptyrun.py sets LANG and LC_ALL from its --locale
# option and removes the other LC_* variables.
ENV LANG=C.UTF-8

# run.sh refuses to run its in-container part without this mark.
ENV ANGBAND_TEST_CONTAINER=1
