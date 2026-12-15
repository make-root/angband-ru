# The test environment of the Arch Linux package (task T9.2): Arch
# Linux with the tools to build a package from a PKGBUILD (base-devel:
# makepkg, GCC, make, fakeroot, sudo), namcap, and what the test of the
# game needs: python (tests/ptyrun.py), diffutils and the locales
# ru_RU.UTF-8 and ru_RU.KOI8-R.
#
# packaging/arch/test-arch.sh builds this image as angband-ru-aur:x86_64
# and runs its test in a container of it, without the network: the
# PKGBUILD must build from the release tarball next to it, and every
# package it needs is here already.  Arch Linux has official images only
# for x86_64, so on Apple silicon the image and the test run through the
# qemu emulation of Colima or Docker Desktop.  See "The AUR package" in
# BUILDING.md.

# test-arch.sh passes the image of archlinux:latest for linux/amd64 by
# its digest, archlinux@sha256:...: the legacy builder of Docker (docker
# build without buildx) takes the platform of the machine from a
# multi-platform image even with --platform (see the Ubuntu packages in
# BUILDING.md).
ARG BASE=archlinux:latest
FROM ${BASE}

# The image leaves out documents, manual pages and most locale data
# (NoExtract in /etc/pacman.conf), which an installed Arch Linux has:
# without those lines pacman installs the documents of the package, as
# on a real system, and glibc, installed again, brings the locale
# sources for locale-gen.  A full upgrade (-Syu) first: Arch Linux does
# not support partial upgrades.
#
# - base-devel: makepkg and the tools that a PKGBUILD may take for
#   granted (GCC, make, fakeroot, sudo for makepkg -s, ...).
# - namcap: checks the PKGBUILD and the package.
# - python, diffutils: tests/ptyrun.py, cmp and diff of the test.
#
# --disable-sandbox: pacman downloads as the user alpm in a sandbox that
# restricts the system calls with seccomp, which the qemu emulation does
# not support ("error restricting syscalls via seccomp: 22!", then
# "switching to sandbox user 'alpm' failed!").  It is only for this
# build of the image.
RUN sed -i '/^NoExtract/d' /etc/pacman.conf \
    && pacman -Syu --noconfirm --needed --disable-sandbox \
        base-devel \
        diffutils \
        namcap \
        python \
    && pacman -S --noconfirm --disable-sandbox glibc \
    && sed -i -e 's/^#\(ru_RU\.UTF-8 UTF-8\)/\1/' \
        -e 's/^#\(ru_RU\.KOI8-R KOI8-R\)/\1/' /etc/locale.gen \
    && locale-gen \
    && rm -f /var/cache/pacman/pkg/*

ENV LANG=C.UTF-8

# test-arch.sh refuses to run its in-container part without this mark.
ENV ANGBAND_AUR_TEST=1
