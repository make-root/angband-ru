# The build environment of the Fedora packages (task T9.1): Fedora 44,
# the older of the two releases that Fedora supports now (44 and 45),
# with rpm-build, the C compiler, ncurses and rpmlint.
#
# packaging/fedora/build-rpm.sh builds this image once for each
# architecture, aarch64 and x86_64 (a foreign one through the qemu
# emulation of Colima or Docker Desktop), and runs rpmbuild in a
# container of it; see "The Fedora packages" in BUILDING.md.  A package
# built on Fedora 44 asks for the libraries of 44 or newer, so it
# installs on 44 and 45.

# build-rpm.sh passes the image of fedora:44 for the architecture by its
# digest, fedora@sha256:...: the legacy builder of Docker (docker build
# without buildx) runs the RUN steps of a multi-platform image in the
# platform of the machine even with --platform.
ARG BASE=fedora:44
FROM ${BASE}

# - rpm-build: rpmbuild, with redhat-rpm-config (the Fedora macros and
#   compiler flags), find-debuginfo, binutils, tar and gzip.
# - gcc, make, ncurses-devel: the BuildRequires of angband-ru.spec.
# - rpmlint, with the Fedora configuration and the list of licenses that
#   Fedora knows (rpmlint-fedora-license-data); it runs rpmspec in the
#   locale en_US.UTF-8 (glibc-langpack-en).
# - bsdtar: unpacks the tarball in %prep in place of GNU tar where that
#   fails, under the qemu emulation of Colima (see build-rpm.sh).
RUN dnf -y install --setopt=install_weak_deps=False \
        bsdtar \
        gcc \
        glibc-langpack-en \
        make \
        ncurses-devel \
        rpm-build \
        rpmlint \
        rpmlint-fedora-license-data \
    && dnf clean all

ENV LANG=C.UTF-8

# build-rpm.sh refuses to run its in-container part without this mark.
ENV ANGBAND_RPM_CONTAINER=1
