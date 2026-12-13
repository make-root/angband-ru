AC_DEFUN(MY_EXPAND_DIR, [
  $1=$2
  $1=`(
       test "x$prefix" = xNONE && prefix="$ac_default_prefix"
       test "x$exec_prefix" = xNONE && exec_prefix="${prefix}"
       eval echo \""[$]$1"\"
      )`
])


# AM_PATH_NCURSESW below is taken unchanged from acinclude.m4 of
# Angband 4.2.6.  configure.in uses it to find a wide-character ncurses
# through its ncursesw6-config (or ncursesw5-config) script.  "Directly
# above (SDL)" in its credits means the SDL macro of that file, which
# this game does not need.

# Configure paths for ncursesw
# stolen from Sam Lantinga 9/21/99 from directly above (SDL)
# stolen from Manish Singh
# stolen back from Frank Belew
# stolen from Manish Singh
# Shamelessly stolen from Owen Taylor

dnl AM_PATH_NCURSESW([ACTION-IF-FOUND [, ACTION-IF-NOT-FOUND]]])
dnl Test for ncursesw, and define NCURSES_CFLAGS and NCURSES_LIBS
dnl
AC_DEFUN([AM_PATH_NCURSESW],
[dnl 
dnl Get the cflags and libraries from the ncursesw6-config or ncursesw5-config
dnl script.
dnl
AC_ARG_WITH(ncurses-prefix,[AS_HELP_STRING([--with-ncurses-prefix=PFX], [set prefix where ncurses is installed (optional)])],
            ncurses_prefix="$withval", ncurses_prefix="")
AC_ARG_WITH(ncurses-exec-prefix,[AS_HELP_STRING([--with-ncurses-exec-prefix=PFX], [set exec prefix where ncurses is installed (optional)])],
            ncurses_exec_prefix="$withval", ncurses_exec_prefix="")
AC_ARG_ENABLE(ncursestest, [AS_HELP_STRING([--disable-ncursestest], [do not try to compile and run a test ncurses program])],
		    , enable_ncursestest=yes)
AC_ARG_VAR([NCURSES_CONFIG], [full path to the script for querying details about how to compile and link with an installed ncurses library])

# Holds variations of the name of the script used to query the ncurses
# installation.
ncurses_config_progs="ncursesw6-config ncursesw5-config"

  if test x$ncurses_exec_prefix != x ; then
     AC_PATH_PROGS([NCURSES_CONFIG], [$ncurses_config_progs], [no],
        [$ncurses_exec_prefix/bin])
  fi
  if test x$ncurses_prefix != x ; then
     AC_PATH_PROGS([NCURSES_CONFIG], [$ncurses_config_progs], [no],
        [$ncurses_prefix/bin])
  fi

  AC_PATH_PROGS([NCURSES_CONFIG], [$ncurses_config_progs], [no])
  AC_MSG_CHECKING([for ncurses - wide char support])
  no_ncurses=""
  if test "$NCURSES_CONFIG" = "no" ; then
    no_ncurses=yes
  else
    NCURSES_CFLAGS=`$NCURSES_CONFIG --cflags`
    NCURSES_LIBS=`$NCURSES_CONFIG --libs`

    ac_save_CFLAGS="$CFLAGS"
    ac_save_LIBS="$LIBS"
    CFLAGS="$CFLAGS $NCURSES_CFLAGS"
    LIBS="$LIBS $NCURSES_LIBS"
dnl
dnl Now check if the installed ncurses is installed OK. (Also sanity
dnl checks the results of ncursesw6-config/ncursesw5-config to some extent)
dnl
    rm -f conf.ncursestest
    AC_RUN_IFELSE([AC_LANG_SOURCE([[
#include <stdio.h>
#include "ncurses.h"

int main (int argc, char *argv[])
{
  { FILE *fp = fopen("conf.ncursestest", "a"); if ( fp ) fclose(fp); }

  return 0;
}

]])],[],[no_ncurses=yes],[echo $ac_n "cross compiling; assumed OK... $ac_c"])
  	CFLAGS="$ac_save_CFLAGS"
  	LIBS="$ac_save_LIBS"
  fi

  if test "x$no_ncurses" = x ; then
     AC_MSG_RESULT(yes)
     ifelse([$1], , :, [$1])     
  else
     AC_MSG_RESULT(no)
     if test "$NCURSES_CONFIG" = "no" ; then
       echo "*** The ncursesw6-config or ncursesw5-config script installed by"
       echo "*** ncursesw could not be found.  If ncursesw was installed in"
       echo "*** PREFIX, make sure PREFIX/bin is in your path, or set the"
       echo "*** NCURSES_CONFIG environment variable to the full path to"
       echo "*** ncursesw6-config or ncursesw5-config."
     else
       if test -f conf.ncursestest ; then
         :
       else
          echo "*** Could not run ncurses test program, checking why..."
          CFLAGS="$CFLAGS $NCURSES_CFLAGS"
          LIBS="$LIBS $NCURSES_LIBS"
          AC_LINK_IFELSE([AC_LANG_PROGRAM([[
#include <stdio.h>
#include "ncurses.h"
]], [[ return 0; ]])],[ echo "*** The test program compiled, but did not run. This usually means"
          echo "*** that the run-time linker is not finding ncursesw. If it is not finding"
          echo "*** ncursesw, you'll need to set your LD_LIBRARY_PATH environment variable,"
          echo "*** or edit /etc/ld.so.conf to point to the installed location.  Also, make"
          echo "*** sure you have run ldconfig if that is required on your system"
          echo "***"
          echo "*** If you have an old version installed, it is best to remove it, although"
          echo "*** you may also be able to get things to work by modifying LD_LIBRARY_PATH"],[ echo "*** The test program failed to compile or link. See the file config.log for the"
          echo "*** exact error that occured. This usually means ncursesw was incorrectly"
          echo "*** installed or that you have moved ncursesw since it was installed. In the"
          echo "*** latter case, you may want to edit the ncursesw6-config or"
          echo "*** ncursesw5-config script: $NCURSES_CONFIG" ])
          CFLAGS="$ac_save_CFLAGS"
          LIBS="$ac_save_LIBS"
       fi
	 
     fi
     NCURSES_CFLAGS=""
     NCURSES_LIBS=""
     ifelse([$2], , :, [$2])
  fi
  AC_SUBST(NCURSES_CFLAGS)
  AC_SUBST(NCURSES_LIBS)
  rm -f conf.ncursestest
])
