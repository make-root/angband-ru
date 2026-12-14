## Makefile.am -- Process this file with automake to process Makefile.in

AUTOMAKE_OPTIONS = foreign

angband_files = \
  dead.txt news.txt

EXTRA_DIST = \
  $(angband_files)

if INSTALL_LIB
angbanddir = @DEFAULT_PATH@file

angband_DATA = \
  $(angband_files)
endif

