## Makefile.am -- Process this file with automake to process Makefile.in

AUTOMAKE_OPTIONS = foreign

## delete.me only keeps the directory in archives: it is not installed.
angband_files = \
  RusSyntax.txt

EXTRA_DIST = \
  delete.me \
  $(angband_files)

if INSTALL_LIB
angbanddir = @DEFAULT_PATH@info

angband_DATA = \
  $(angband_files)
endif
