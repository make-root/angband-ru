## Makefile.am -- Process this file with automake to process Makefile.in

AUTOMAKE_OPTIONS = foreign

angband_files = \
  help.hlp attack.txt birth.txt command.txt \
  dungeon.txt general.txt option.txt playing.txt \
  version.txt faq.txt

EXTRA_DIST = \
  $(angband_files)

if INSTALL_LIB
angbanddir = @DEFAULT_PATH@help

angband_DATA = \
  $(angband_files)
endif

