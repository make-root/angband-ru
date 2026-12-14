# The build environment of the Ubuntu packages (task T8.3): Ubuntu 22.04,
# the oldest release that the packages are for, with the C compiler,
# ncurses, the Debian package tools and lintian.
#
# packaging/ubuntu/build-deb.sh builds this image once for each
# architecture, arm64 and amd64 (a foreign one through the qemu emulation
# of Colima or Docker Desktop), and runs the build in a container of it;
# see "The Ubuntu packages" in BUILDING.md.  A package built on 22.04
# asks for the versions of libc6 and ncurses of 22.04 or newer, so it
# installs on 22.04 and later.

# build-deb.sh passes the image of ubuntu:22.04 for the architecture by
# its digest, ubuntu@sha256:...: the legacy builder of Docker (docker
# build without buildx) runs the RUN steps of a multi-platform image in
# the platform of the machine even with --platform.
ARG BASE=ubuntu:22.04
FROM ${BASE}

# - gcc, libc6-dev, make, libncurses-dev: ./configure && make
#   (libncurses-dev has ncursesw and ncursesw6-config).
# - dpkg-dev: dpkg-buildflags, dpkg-shlibdeps, dpkg-gencontrol; binutils
#   (strip) comes with gcc.
# - lintian: checks the packages.
# - xz-utils: dpkg-deb compresses the packages with xz.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        --no-install-recommends \
        dpkg-dev \
        gcc \
        libc6-dev \
        libncurses-dev \
        lintian \
        make \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

ENV LANG=C.UTF-8

# build-deb.sh refuses to run its in-container part without this mark.
ENV ANGBAND_DEB_CONTAINER=1
