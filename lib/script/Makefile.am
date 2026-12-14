## Makefile.am -- Process this file with automake to process Makefile.in

AUTOMAKE_OPTIONS = foreign

angband_files = \
  birth.lua event.lua init.lua object.lua spell.lua store.lua \
  test.lua trace.lua player.lua

EXTRA_DIST = \
  $(angband_files)

if INSTALL_LIB
angbanddir = @DEFAULT_PATH@script

angband_DATA = \
  $(angband_files)
endif

