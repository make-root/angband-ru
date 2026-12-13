/* File: main-gcu.c */

/*
 * Copyright (c) 1997 Ben Harrison, and others
 *
 * This software may be copied and distributed for educational, research,
 * and not for profit purposes provided that this copyright and statement
 * are included in all such copies.
 */

/*
 * Установите в 1, если вам кажется (как мне, например :), что цвета
 * слишком яркие.
 */
#define OLD_COLORS 1


/*
 * This file helps Angband run on Unix/Curses machines.
 *
 *
 * To use this file, you must define "USE_GCU" in the Makefile.
 *
 *
 * Note that this file is not "intended" to support non-Unix machines,
 * nor is it intended to support VMS or other bizarre setups.
 *
 * Also, this package assumes that the underlying "curses" handles both
 * the "nonl()" and "cbreak()" commands correctly, see the "OPTION" below.
 *
 * This code should work with most versions of "curses" or "ncurses",
 * and the "main-ncu.c" file (and USE_NCU define) are no longer used.
 *
 * See also "USE_CAP" and "main-cap.c" for code that bypasses "curses"
 * and uses the "termcap" information directly, or even bypasses the
 * "termcap" information and sends direct vt100 escape sequences.
 *
 * This file provides up to 4 term windows.
 *
 * This file will attempt to redefine the screen colors to conform to
 * standard Angband colors.  It will only do so if the terminal type
 * indicates that it can do so.  See the page:
 *
 *     http://www.umr.edu/~keldon/ang-patch/ncurses_color.html
 *
 * for information on this.
 *
 * Consider the use of "savetty()" and "resetty()".  XXX XXX XXX
 */


#include "angband.h"


#ifdef USE_GCU

#include "main.h"
#include "z-koi8.h"

/*
 * Hack -- play games with "bool" and "term"
 */
#undef bool

/* Avoid 'struct term' name conflict with <curses.h> (via <term.h>) on AIX */
#define term System_term

/*
 * Include the proper "header" file
 */
#ifdef USE_NCURSES

/*
 * The wide-character functions (mvwaddnwstr(), get_wch() and others) are
 * declared only with _XOPEN_SOURCE_EXTENDED, at least on macOS; configure
 * checks for them in the same way.  As in Angband 4.2.6.
 */
# ifndef _XOPEN_SOURCE_EXTENDED
#  define _XOPEN_SOURCE_EXTENDED 1
# endif

# include <ncurses.h>
#else
# include <curses.h>
#endif

#undef term

/*
 * Try redefining the colors at startup.
 */
#define REDEFINE_COLORS


/*
 * Hack -- try to guess which systems use what commands
 * Hack -- allow one of the "USE_Txxxxx" flags to be pre-set.
 * Mega-Hack -- try to guess when "POSIX" is available.
 * If the user defines two of these, we will probably crash.
 */
#if !defined(USE_TPOSIX)
# if !defined(USE_TERMIO) && !defined(USE_TCHARS)
#  if defined(_POSIX_VERSION)
#   define USE_TPOSIX
#  else
#   if defined(USG) || defined(linux) || defined(SOLARIS)
#    define USE_TERMIO
#   else
#    define USE_TCHARS
#   endif
#  endif
# endif
#endif

/*
 * Hack -- Amiga uses "fake curses" and cannot do any of this stuff
 */
#if defined(AMIGA)
# undef USE_TPOSIX
# undef USE_TERMIO
# undef USE_TCHARS
#endif




/*
 * select() and FIONREAD (<sys/ioctl.h>, below) for the keyboard input
 */
#include <sys/select.h>

/*
 * POSIX stuff
 */
#ifdef USE_TPOSIX
# include <sys/ioctl.h>
# include <termios.h>
#endif

/*
 * One version needs these files
 */
#ifdef USE_TERMIO
# include <sys/ioctl.h>
# include <termio.h>
#endif

/*
 * The other needs these files
 */
#ifdef USE_TCHARS
# include <sys/ioctl.h>
# include <sys/resource.h>
# include <sys/param.h>
# include <sys/file.h>
# include <sys/types.h>
#endif


/*
 * OPTION: some machines lack "cbreak()"
 * On these machines, we use an older definition
 */
/* #define cbreak() crmode() */


/*
 * OPTION: some machines cannot handle "nonl()" and "nl()"
 * On these machines, we can simply ignore those commands.
 */
/* #define nonl() */
/* #define nl() */


/*
 * Save the "normal" and "angband" terminal settings
 */

#ifdef USE_TPOSIX

static struct termios  norm_termios;

static struct termios  game_termios;

#endif

#ifdef USE_TERMIO

static struct termio  norm_termio;

static struct termio  game_termio;

#endif

#ifdef USE_TCHARS

static struct ltchars norm_special_chars;
static struct sgttyb  norm_ttyb;
static struct tchars  norm_tchars;
static int            norm_local_chars;

static struct ltchars game_special_chars;
static struct sgttyb  game_ttyb;
static struct tchars  game_tchars;
static int            game_local_chars;

#endif

/*
 * Information about a term
 */
typedef struct term_data term_data;

struct term_data
{
	term t;                 /* All term info */

	WINDOW *win;            /* Pointer to the curses window */
};

/* Max number of windows on screen */
#define MAX_TERM_DATA 4

/* Information about our windows */
static term_data data[MAX_TERM_DATA];


/*
 * Hack -- Number of initialized "term" structures
 */
static int active = 0;


/*
 * The wide characters of the locale that show the KOI8-R bytes of the
 * game's text, made by koi8_locale_wchars() at start-up.  Curses writes
 * them in the character set of the terminal.  A byte that the terminal
 * cannot show as itself (the box drawing characters in the KOI8-R locale
 * of macOS, say) is a similar ASCII character there, so every byte still
 * takes one cell.
 */
static wchar_t gcu_wchars[KOI8_WCHARS];


#ifdef A_COLOR

/*
 * Hack -- define "A_BRIGHT" to be "A_BOLD", because on many
 * machines, "A_BRIGHT" produces ugly "inverse" video.
 */
#ifndef A_BRIGHT
# define A_BRIGHT A_BOLD
#endif

/*
 * Software flag -- we are allowed to use color
 */
static int can_use_color = FALSE;

/*
 * Software flag -- we are allowed to change the colors
 */
static int can_fix_color = FALSE;

/*
 * Simple Angband to Curses color conversion table
 */
static int colortable[16];

#endif



/*
 * Place the "keymap" into its "normal" state
 */
static void keymap_norm(void)
{

#ifdef USE_TPOSIX

	/* restore the saved values of the special chars */
	(void)tcsetattr(0, TCSAFLUSH, &norm_termios);

#endif

#ifdef USE_TERMIO

	/* restore the saved values of the special chars */
	(void)ioctl(0, TCSETA, (char *)&norm_termio);

#endif

#ifdef USE_TCHARS

	/* restore the saved values of the special chars */
	(void)ioctl(0, TIOCSLTC, (char *)&norm_special_chars);
	(void)ioctl(0, TIOCSETP, (char *)&norm_ttyb);
	(void)ioctl(0, TIOCSETC, (char *)&norm_tchars);
	(void)ioctl(0, TIOCLSET, (char *)&norm_local_chars);

#endif

}


/*
 * Place the "keymap" into the "game" state
 */
static void keymap_game(void)
{

#ifdef USE_TPOSIX

	/* restore the saved values of the special chars */
	(void)tcsetattr(0, TCSAFLUSH, &game_termios);

#endif

#ifdef USE_TERMIO

	/* restore the saved values of the special chars */
	(void)ioctl(0, TCSETA, (char *)&game_termio);

#endif

#ifdef USE_TCHARS

	/* restore the saved values of the special chars */
	(void)ioctl(0, TIOCSLTC, (char *)&game_special_chars);
	(void)ioctl(0, TIOCSETP, (char *)&game_ttyb);
	(void)ioctl(0, TIOCSETC, (char *)&game_tchars);
	(void)ioctl(0, TIOCLSET, (char *)&game_local_chars);

#endif

}


/*
 * Save the normal keymap
 */
static void keymap_norm_prepare(void)
{

#ifdef USE_TPOSIX

	/* Get the normal keymap */
	tcgetattr(0, &norm_termios);

#endif

#ifdef USE_TERMIO

	/* Get the normal keymap */
	(void)ioctl(0, TCGETA, (char *)&norm_termio);

#endif

#ifdef USE_TCHARS

	/* Get the normal keymap */
	(void)ioctl(0, TIOCGETP, (char *)&norm_ttyb);
	(void)ioctl(0, TIOCGLTC, (char *)&norm_special_chars);
	(void)ioctl(0, TIOCGETC, (char *)&norm_tchars);
	(void)ioctl(0, TIOCLGET, (char *)&norm_local_chars);

#endif

}


#if defined(USE_TPOSIX) || defined(USE_TERMIO)

/*
 * The value of an entry of c_cc[] that disables that special character.
 *
 * It is 0xFF on macOS and the BSDs, but 0 on Linux.  The game used to
 * write (char)-1 everywhere, which on Linux made the byte 0xFF, the
 * KOI8-R letter "hard sign", the QUIT character: typing that letter in
 * a KOI8-R terminal sent SIGQUIT and quit the game.
 */
static unsigned char gcu_vdisable(void)
{
	long v = -1;

#ifdef _POSIX_VDISABLE

	/*
	 * Known at compile time, unless it is -1.  Not a test in #if:
	 * macOS defines it as ((unsigned char)'\377').
	 */
	v = (long)(_POSIX_VDISABLE);

#endif

#ifdef _PC_VDISABLE

	/* Ask the terminal */
	if (v == -1) v = fpathconf(0, _PC_VDISABLE);

#endif

	/* Unknown: keep the old value */
	if (v == -1) return ((unsigned char)-1);

	return ((unsigned char)v);
}

#endif /* USE_TPOSIX || USE_TERMIO */


/*
 * Save the keymaps (normal and game)
 */
static void keymap_game_prepare(void)
{

#if defined(USE_TPOSIX) || defined(USE_TERMIO)

	/* The value that disables a special character */
	unsigned char vdisable = gcu_vdisable();

#endif

#ifdef USE_TPOSIX

	/* Acquire the current mapping */
	tcgetattr(0, &game_termios);

	/* Force "Ctrl-C" to interupt */
	game_termios.c_cc[VINTR] = (char)3;

	/* Force "Ctrl-Z" to suspend */
	game_termios.c_cc[VSUSP] = (char)26;

	/* Hack -- Leave "VSTART/VSTOP" alone */

	/* Disable the standard control characters */
	game_termios.c_cc[VQUIT] = vdisable;
	game_termios.c_cc[VERASE] = vdisable;
	game_termios.c_cc[VKILL] = vdisable;
	game_termios.c_cc[VEOF] = vdisable;
	game_termios.c_cc[VEOL] = vdisable;

	/* Normally, block until a character is read */
	game_termios.c_cc[VMIN] = 1;
	game_termios.c_cc[VTIME] = 0;

#endif

#ifdef USE_TERMIO

	/* Acquire the current mapping */
	(void)ioctl(0, TCGETA, (char *)&game_termio);

	/* Force "Ctrl-C" to interupt */
	game_termio.c_cc[VINTR] = (char)3;

	/* Force "Ctrl-Z" to suspend */
	game_termio.c_cc[VSUSP] = (char)26;

	/* Hack -- Leave "VSTART/VSTOP" alone */

	/* Disable the standard control characters */
	game_termio.c_cc[VQUIT] = vdisable;
	game_termio.c_cc[VERASE] = vdisable;
	game_termio.c_cc[VKILL] = vdisable;
	game_termio.c_cc[VEOF] = vdisable;
	game_termio.c_cc[VEOL] = vdisable;

#if 0
	/* Disable the non-posix control characters */
	game_termio.c_cc[VEOL2] = vdisable;
	game_termio.c_cc[VSWTCH] = vdisable;
	game_termio.c_cc[VDSUSP] = vdisable;
	game_termio.c_cc[VREPRINT] = vdisable;
	game_termio.c_cc[VDISCARD] = vdisable;
	game_termio.c_cc[VWERASE] = vdisable;
	game_termio.c_cc[VLNEXT] = vdisable;
	game_termio.c_cc[VSTATUS] = vdisable;
#endif

	/* Normally, block until a character is read */
	game_termio.c_cc[VMIN] = 1;
	game_termio.c_cc[VTIME] = 0;

#endif

#ifdef USE_TCHARS

	/*
	 * The old BSD interface (sgtty) disables a character with -1, so
	 * (char)-1 below is right.  It is not built on macOS and Linux.
	 */

	/* Get the default game characters */
	(void)ioctl(0, TIOCGETP, (char *)&game_ttyb);
	(void)ioctl(0, TIOCGLTC, (char *)&game_special_chars);
	(void)ioctl(0, TIOCGETC, (char *)&game_tchars);
	(void)ioctl(0, TIOCLGET, (char *)&game_local_chars);

	/* Force suspend (^Z) */
	game_special_chars.t_suspc = (char)26;

	/* Cancel some things */
	game_special_chars.t_dsuspc = (char)-1;
	game_special_chars.t_rprntc = (char)-1;
	game_special_chars.t_flushc = (char)-1;
	game_special_chars.t_werasc = (char)-1;
	game_special_chars.t_lnextc = (char)-1;

	/* Force interupt (^C) */
	game_tchars.t_intrc = (char)3;

	/* Force start/stop (^Q, ^S) */
	game_tchars.t_startc = (char)17;
	game_tchars.t_stopc = (char)19;

	/* Cancel some things */
	game_tchars.t_quitc = (char)-1;
	game_tchars.t_eofc = (char)-1;
	game_tchars.t_brkc = (char)-1;

#endif

}




/*
 * Suspend/Resume
 */
static errr Term_xtra_gcu_alive(int v)
{
	int x, y;


	/* Suspend */
	if (!v)
	{
		/* Go to normal keymap mode */
		keymap_norm();

		/* Restore modes */
		nocbreak();
		echo();
		nl();

		/* Hack -- make sure the cursor is visible */
		Term_xtra(TERM_XTRA_SHAPE, 1);

		/* Flush the curses buffer */
		(void)refresh();

		/* Get current cursor position */
		getyx(curscr, y, x);

		/* Move the cursor to bottom right corner */
		mvcur(y, x, LINES - 1, 0);

		/* Exit curses */
		endwin();

		/* Flush the output */
		(void)fflush(stdout);
	}

	/* Resume */
	else
	{
		/* Refresh */
		/* (void)touchwin(curscr); */
		/* (void)wrefresh(curscr); */

		/* Restore the settings */
		cbreak();
		noecho();
		nonl();

		/* Go to angband keymap mode */
		keymap_game();
	}

	/* Success */
	return (0);
}


#ifdef USE_NCURSES
const char help_gcu[] = "NCurses, for terminal console, subopts -b(ig screen)";
#else /* USE_NCURSES */
const char help_gcu[] = "Curses, for terminal console, subopts -b(ig screen)";
#endif /* USE_NCURSES */


/*
 * Init the "curses" system
 */
static void Term_init_gcu(term *t)
{
	term_data *td = (term_data *)(t->data);

	/*
	 * This is necessary to keep the first call to get_wch()
	 * from clearing the screen
	 */
	wrefresh(stdscr);

	/* Count init's, handle first */
	if (active++ != 0) return;

	/* Erase the window */
	(void)wclear(td->win);

	/* Reset the cursor */
	(void)wmove(td->win, 0, 0);

	/* Flush changes */
	(void)wrefresh(td->win);

	/* Game keymap */
	keymap_game();
}


/*
 * Nuke the "curses" system
 */
static void Term_nuke_gcu(term *t)
{
	int x, y;
	term_data *td = (term_data *)(t->data);

	/* Delete this window */
	delwin(td->win);

	/* Count nuke's, handle last */
	if (--active != 0) return;

	/* Hack -- make sure the cursor is visible */
	Term_xtra(TERM_XTRA_SHAPE, 1);

#ifdef A_COLOR
	/* Reset colors to defaults */
	start_color();
#endif

	/* Get current cursor position */
	getyx(curscr, y, x);

	/* Move the cursor to bottom right corner */
	mvcur(y, x, LINES - 1, 0);

	/* Flush the curses buffer */
	(void)refresh();

	/* Exit curses */
	endwin();

	/* Flush the output */
	(void)fflush(stdout);

	/* Normal keymap */
	keymap_norm();
}




/*
 * How long get_wch() waits for the rest of a character that has begun
 * to come, in milliseconds (see gcu_get_key())
 */
#define GCU_CHAR_WAIT	100


/*
 * Wait until the terminal has sent something.  Return 1 if there are
 * bytes to read, 0 if a signal came first (a resize of the window, the
 * game suspended and resumed), and -1 if there is no more input: the end
 * of the file (the terminal has hung up) or an error.
 */
static int gcu_wait_input(void)
{
	fd_set fds;
	int n;

	FD_ZERO(&fds);
	FD_SET(0, &fds);

	/* Wait */
	if (select(1, &fds, NULL, NULL, NULL) < 0)
	{
		return ((errno == EINTR) ? 0 : -1);
	}

	/* Readable without bytes to read is the end of the file */
	if (ioctl(0, FIONREAD, &n) < 0) return (-1);
	return ((n > 0) ? 1 : -1);
}


/*
 * Read a key with get_wch() of curses: return OK (a character in *c),
 * KEY_CODE_YES (a key code of curses in *c) or ERR (no key).
 *
 * Keys come as wide characters of the locale: curses puts the bytes of a
 * character together, the two bytes of a Russian letter in a UTF-8
 * terminal, say.
 *
 * get_wch() never waits here as long as it takes: if it did, bytes that
 * are not a character of the locale (a key sent in KOI8-R to a UTF-8
 * locale, say) would stop it.  It would wait for the rest of the
 * character, swallowing the keys that come after them (ncurses 6.0 of
 * macOS), or give ERR at once and again and again (ncurses 6.5 of
 * Debian), so that the old way of waiting would take the input for
 * broken and end the game.  So, to wait, gcu_wait_input() waits for the
 * terminal, and then get_wch() gets GCU_CHAR_WAIT milliseconds for each
 * byte of a character.  Bytes that make no character give ERR when no
 * more bytes come for that long; they are lost (on macOS with the keys
 * that came right after them, typed ahead or pasted), and the wait goes
 * on.
 *
 * Without waiting (block is FALSE), get_wch() gives a key that is there,
 * or ERR.  With waiting, ERR means that the input is broken: more than
 * ten times the terminal said that there was something to read, and
 * there was nothing.
 */
static int gcu_get_key(bool block, wint_t *c)
{
	int i, k;

	/* A key that is there already, without waiting */
	nodelay(stdscr, TRUE);
	i = get_wch(c);

	/* Wait for a key */
	for (k = 0; block && (i == ERR); )
	{
		int r = gcu_wait_input();

		/* Mega-Hack -- allow graceful "suspend" */
		if (r < 0)
		{
			/* Broken input */
			if (++k > 10) break;
		}

		/* Read the key, giving its bytes a little time */
		wtimeout(stdscr, GCU_CHAR_WAIT);
		i = get_wch(c);
	}

	/* Wait for it next time */
	nodelay(stdscr, FALSE);

	return (i);
}


/*
 * Process events, with optional wait
 *
 * The game takes keys as KOI8-R bytes, so a character from gcu_get_key()
 * becomes the byte that Term_text_gcu() shows as that character
 * (koi8_from_locale_wchar() of gcu_wchars[]): ASCII and the control
 * characters (Escape, Enter, the Ctrl keys) are themselves, and a
 * character that the table does not have (one that KOI8-R does not have,
 * such as the euro sign, or a Russian letter in the C locale) is dropped.
 * So a Russian letter typed in any terminal that shows the game's text,
 * in UTF-8, KOI8-R, CP1251 ..., gives the same byte.
 *
 * keypad() is off, so curses gives the bytes of the arrow and keypad
 * keys as they come, an escape sequence of ASCII characters, and the
 * game makes them into commands itself (the macros of pref-gcu.prf).
 * A key code of curses (KEY_CODE_YES), such as KEY_RESIZE when the
 * window changes size, has no KOI8-R byte, and is dropped too.
 *
 * Return 0 if a key was read, whether it was dropped or not, and 1 if
 * there was none (only without waiting): TERM_XTRA_FLUSH reads keys
 * until there is none.
 */
static errr Term_xtra_gcu_event(int v)
{
	int i, k;
	wint_t c;

	/* Get a keypress, with or without waiting */
	i = gcu_get_key(v ? TRUE : FALSE, &c);

	/* None ready */
	if (i == ERR)
	{
		/* Broken input is special */
		if (v) exit_game_panic();

		return (1);
	}

	/* Drop the key codes of curses */
	if (i == KEY_CODE_YES) return (0);

	/* The KOI8-R byte of the character */
	k = koi8_from_locale_wchar(gcu_wchars, (wchar_t)c);

	/* Drop a character that KOI8-R does not have */
	if (k < 0) return (0);

	/* Enqueue the keypress (Term_keypress() refuses '\0') */
	Term_keypress(k);

	/* Success */
	return (0);
}

/*
 * React to changes
 */
static errr Term_xtra_gcu_react(void)
{

#ifdef A_COLOR

	int i;

	/* Cannot handle color redefinition */
	if (!can_fix_color) return (0);

	/* Set the colors */
	for (i = 0; i < 16; i++)
	{
		/* Set one color (note scaling) */
		init_color(i,
                           angband_color_table[i][1] * 1000 / 255,
		           angband_color_table[i][2] * 1000 / 255,
		           angband_color_table[i][3] * 1000 / 255);
	}

#endif

	/* Success */
	return (0);
}


/*
 * Handle a "special request"
 */
static errr Term_xtra_gcu(int n, int v)
{
	term_data *td = (term_data *)(Term->data);

	/* Analyze the request */
	switch (n)
	{
		/* Clear screen */
		case TERM_XTRA_CLEAR:
		touchwin(td->win);
		(void)wclear(td->win);
		return (0);

		/* Make a noise */
		case TERM_XTRA_NOISE:
		(void)write(1, "\007", 1);
		return (0);

		/* Flush the Curses buffer */
		case TERM_XTRA_FRESH:
		(void)wrefresh(td->win);
		return (0);

#ifdef USE_CURS_SET

		/* Change the cursor visibility */
		case TERM_XTRA_SHAPE:
		curs_set(v);
		return (0);

#endif

		/* Suspend/Resume curses */
		case TERM_XTRA_ALIVE:
		return (Term_xtra_gcu_alive(v));

		/* Process events */
		case TERM_XTRA_EVENT:
		return (Term_xtra_gcu_event(v));

		/* Flush events */
		case TERM_XTRA_FLUSH:
		while (!Term_xtra_gcu_event(FALSE));
		return (0);

		/* Delay */
		case TERM_XTRA_DELAY:
		if (v > 0) usleep(1000 * v);
		return (0);

		/* React to events */
		case TERM_XTRA_REACT:
		Term_xtra_gcu_react();
		return (0);
	}

	/* Unknown */
	return (1);
}


/*
 * Actually MOVE the hardware cursor
 */
static errr Term_curs_gcu(int x, int y)
{
	term_data *td = (term_data *)(Term->data);

	/* Literally move the cursor */
	wmove(td->win, y, x);

	/* Success */
	return (0);
}


/*
 * Erase a grid of space
 * Hack -- try to be "semi-efficient".
 */
static errr Term_wipe_gcu(int x, int y, int n)
{
	term_data *td = (term_data *)(Term->data);

	/* Place cursor */
	wmove(td->win, y, x);

	/* Clear to end of line */
	if (x + n >= td->t.wid)
	{
		wclrtoeol(td->win);
	}

	/* Clear some characters */
	else
	{
		while (n-- > 0) waddch(td->win, ' ');
	}

	/* Success */
	return (0);
}


/*
 * The most wide characters that Term_text_gcu() writes at a time
 */
#define GCU_TEXT_MAX	256


/*
 * Place some text on the screen using an attribute
 *
 * The text is KOI8-R: every byte is one character and one cell.  It goes
 * to curses as the wide characters of gcu_wchars[], which also turns the
 * control characters (0x00-0x1F, 0x7F), which should not be there, into
 * '?'.
 *
 * In the pseudo-graphics mode ("-g") the map grids of "graf-gcu.prf" are
 * bytes with the high bit set (0xA3 for walls, 0xA5 for veins), which
 * are also KOI8-R characters (0xA3 is the small letter io).  So only the
 * grids with the graphics flag of the screen image (Term->scr->g, set by
 * the map code through Term_graphics) are drawn as pictures; all other
 * bytes are text.  Term_fresh() passes "s" as the text of the screen
 * image at (x, y), so the flags of "s" start at Term->scr->g[y][x]
 * (see the "graf_text" flag in "z-term.c").
 */
static errr Term_text_gcu(int x, int y, int n, byte a, cptr s)
{
	term_data *td = (term_data *)(Term->data);

	wchar_t buf[GCU_TEXT_MAX];

	int i;

	/* The wide characters in buf, and the column of the first one */
	int len = 0;
	int col = x;

#ifdef USE_GRAPHICS
	/* The graphics flags of the chars, if they are those of the screen */
	const byte *g = NULL;

	if (use_graphics && (s == Term->scr->c[y] + x)) g = Term->scr->g[y] + x;
#endif /* USE_GRAPHICS */

#ifdef A_COLOR
	/* Set the color */
	if (can_use_color) wattrset(td->win, colortable[a & 0x0F]);
#endif

	/* Move the cursor */
	wmove(td->win, y, x);

	/* Draw each character */
	for (i = 0; i < n; i++)
	{
#ifdef USE_GRAPHICS
		int pic;

		/* Special character: a map grid with the high bit set */
		if (g && g[i] && (s[i] & 0x80))
		{
			/* Draw the wide characters before it */
			if (len) mvwaddnwstr(td->win, y, col, buf, len);
			len = 0;
			col = x + i + 1;

			/* Determine picture to use */
			switch (s[i] & 0x7F)
			{

#ifdef ACS_CKBOARD
				/* Wall */
				case '#':
					pic = ACS_CKBOARD;
					break;
#endif /* ACS_CKBOARD */

#ifdef ACS_BOARD
				/* Mineral vein */
				case '%':
					pic = ACS_BOARD;
					break;
#endif /* ACS_BOARD */

				/* XXX */
				default:
					pic = '?';
					break;
			}

			/* Draw the picture */
			mvwaddch(td->win, y, x + i, pic);

			/* Next character */
			continue;
		}
#endif /* USE_GRAPHICS */

		/* A normal character */
		buf[len++] = gcu_wchars[(byte)s[i]];

		/* Draw a full buffer */
		if (len == GCU_TEXT_MAX)
		{
			mvwaddnwstr(td->win, y, col, buf, len);
			len = 0;
			col = x + i + 1;
		}
	}

	/* Draw the rest */
	if (len) mvwaddnwstr(td->win, y, col, buf, len);

	/* Success */
	return (0);
}


/*
 * Create a window for the given "term_data" argument.
 *
 * Assumes legal arguments.
 */
static errr term_data_init_gcu(term_data *td, int rows, int cols, int y, int x)
{
	term *t = &td->t;

	/* Create new window */
	td->win = newwin(rows, cols, y, x);

	/* Check for failure */
	if (!td->win)
	{
		/* Error */
		quit("Failed to setup curses window.");
	}

	/* Initialize the term */
	term_init(t, cols, rows, 256);

	/* Avoid bottom right corner */
	t->icky_corner = TRUE;

	/* Erase with "white space" */
	t->attr_blank = TERM_WHITE;
	t->char_blank = ' ';

#ifdef USE_GRAPHICS
	/* Draw the grids with the graphics flag as pictures */
	if (use_graphics) t->graf_text = TRUE;
#endif /* USE_GRAPHICS */

	/* Set some hooks */
	t->init_hook = Term_init_gcu;
	t->nuke_hook = Term_nuke_gcu;

	/* Set some more hooks */
	t->text_hook = Term_text_gcu;
	t->wipe_hook = Term_wipe_gcu;
	t->curs_hook = Term_curs_gcu;
	t->xtra_hook = Term_xtra_gcu;

	/* Save the data */
	t->data = td;

	/* Activate it */
	Term_activate(t);

	/* Success */
	return (0);
}


static void hook_quit(cptr str)
{
	/* Unused */
	(void)str;

	/* Exit curses */
	endwin();
}


/*
 * Prepare "curses" for use by the file "z-term.c"
 *
 * Installs the "hook" functions defined above, and then activates
 * the main screen "term", which clears the screen and such things.
 *
 * Someone should really check the semantics of "initscr()"
 */
errr init_gcu(int argc, char **argv)
{
	int i;

	int num_term = MAX_TERM_DATA, next_win = 0;

	bool use_big_screen = FALSE;

	
	/* Parse args */
	for (i = 1; i < argc; i++)
	{
		if (prefix(argv[i], "-b"))
		{
			use_big_screen = TRUE;
			continue;
		}

		plog_fmt("Ignoring option: %s", argv[i]);
	}


	/*
	 * The wide characters of the KOI8-R bytes in the locale, which
	 * main.c has taken from the environment
	 */
	(void)koi8_locale_wchars(gcu_wchars);

	/* Extract the normal keymap */
	keymap_norm_prepare();

	/* Initialize */
	if (initscr() == NULL) return (-1);

	/* Activate hooks */
	quit_aux = hook_quit;
	core_aux = hook_quit;

	/* Require standard size screen */
	if ((LINES < 24) || (COLS < 80))
	{
		quit("Angband needs at least an 80x24 'curses' screen");
	}

#ifdef USE_GRAPHICS

	/* Set graphics */
	if (arg_graphics)
	{
		use_graphics = GRAPHICS_PSEUDO;
		ANGBAND_GRAF = "pseudo";
	}

#endif /* USE_GRAPHICS */

#ifdef A_COLOR

	/*** Init the Color-pairs and set up a translation table ***/

	/* Do we have color, and enough color, available? */
	can_use_color = ((start_color() != ERR) && has_colors() &&
	                 (COLORS >= 8) && (COLOR_PAIRS >= 8));

#ifdef REDEFINE_COLORS

	/* Can we change colors? */
	can_fix_color = (can_use_color && can_change_color() &&
	                 (COLORS >= 16) && (COLOR_PAIRS > 8));

#endif

	/* Attempt to use customized colors */
	if (can_fix_color)
	{
		/* Prepare the color pairs */
		for (i = 1; i <= 8; i++)
		{
			/* Reset the color */
			if (init_pair(i, i - 1, 0) == ERR)
			{
				quit("Color pair init failed");
			}

			/* Set up the colormap */
			colortable[i - 1] = (COLOR_PAIR(i) | A_NORMAL);
			colortable[i + 7] = (COLOR_PAIR(i) | A_BRIGHT);
		}

		/* Take account of "gamma correction" XXX XXX XXX */

		/* Prepare the "Angband Colors" */
		Term_xtra_gcu_react();
	}

	/* Attempt to use colors */
	else if (can_use_color)
	{
		/* Color-pair 0 is *always* WHITE on BLACK */

		/* Prepare the color pairs */
		init_pair(1, COLOR_RED,     COLOR_BLACK);
		init_pair(2, COLOR_GREEN,   COLOR_BLACK);
		init_pair(3, COLOR_YELLOW,  COLOR_BLACK);
		init_pair(4, COLOR_BLUE,    COLOR_BLACK);
		init_pair(5, COLOR_MAGENTA, COLOR_BLACK);
		init_pair(6, COLOR_CYAN,    COLOR_BLACK);
		init_pair(7, COLOR_BLACK,   COLOR_BLACK);

		/* Prepare the colors */
#if OLD_COLORS
		colortable[0] = (COLOR_PAIR(7) | A_NORMAL);	/* Black */
		colortable[1] = (COLOR_PAIR(0) | A_NORMAL);	/* White */
		colortable[2] = (COLOR_PAIR(6) | A_NORMAL);	/* Grey XXX */
		colortable[3] = (COLOR_PAIR(1) | A_BRIGHT);	/* Orange XXX */
		colortable[4] = (COLOR_PAIR(1) | A_NORMAL);	/* Red */
		colortable[5] = (COLOR_PAIR(2) | A_NORMAL);	/* Green */
		colortable[6] = (COLOR_PAIR(4) | A_NORMAL);	/* Blue */
		colortable[7] = (COLOR_PAIR(3) | A_NORMAL);	/* Umber */
		colortable[8] = (COLOR_PAIR(7) | A_BRIGHT);	/* Dark-grey XXX */
		colortable[9] = (COLOR_PAIR(6) | A_BRIGHT);	/* Light-grey XXX */
		colortable[10] = (COLOR_PAIR(5) | A_NORMAL);	/* Purple */
		colortable[11] = (COLOR_PAIR(3) | A_BRIGHT);	/* Yellow */
		colortable[12] = (COLOR_PAIR(5) | A_BRIGHT);	/* Light Red XXX */
		colortable[13] = (COLOR_PAIR(2) | A_BRIGHT);	/* Light Green */
		colortable[14] = (COLOR_PAIR(4) | A_BRIGHT);	/* Light Blue */
		colortable[15] = (COLOR_PAIR(3) | A_NORMAL);	/* Light Umber XXX */
#else /* OLD_COLORS */
		colortable[0] = (COLOR_PAIR(7) | A_NORMAL);	/* Black */
		colortable[1] = (COLOR_PAIR(0) | A_BRIGHT);	/* White */
		colortable[2] = (COLOR_PAIR(0) | A_NORMAL);	/* Grey XXX */
		colortable[3] = (COLOR_PAIR(1) | A_BRIGHT);	/* Orange XXX */
		colortable[4] = (COLOR_PAIR(1) | A_NORMAL);	/* Red */
		colortable[5] = (COLOR_PAIR(2) | A_NORMAL);	/* Green */
		colortable[6] = (COLOR_PAIR(4) | A_NORMAL);	/* Blue */
		colortable[7] = (COLOR_PAIR(3) | A_NORMAL);	/* Umber */
		colortable[8] = (COLOR_PAIR(7) | A_BRIGHT);	/* Dark-grey XXX */
		colortable[9] = (COLOR_PAIR(0) | A_NORMAL);	/* Light-grey XXX */
		colortable[10] = (COLOR_PAIR(5) | A_NORMAL);	/* Purple */
		colortable[11] = (COLOR_PAIR(3) | A_BRIGHT);	/* Yellow */
		colortable[12] = (COLOR_PAIR(5) | A_BRIGHT);	/* Light Red XXX */
		colortable[13] = (COLOR_PAIR(2) | A_BRIGHT);	/* Light Green */
		colortable[14] = (COLOR_PAIR(4) | A_BRIGHT);	/* Light Blue */
		colortable[15] = (COLOR_PAIR(3) | A_NORMAL);	/* Light Umber XXX */
#endif /* OLD_COLORS */
	}

#endif


	/*** Low level preparation ***/

	/* Paranoia -- Assume no waiting */
	nodelay(stdscr, FALSE);

	/* Prepare */
	cbreak();
	noecho();
	nonl();

	/* Extract the game keymap */
	keymap_game_prepare();


	/*** Now prepare the term(s) ***/

	/* Big screen -- one big term */
	if (use_big_screen)
	{
		/* Create a term */
		term_data_init_gcu(&data[0], LINES, COLS, 0, 0);

		/* Remember the term */
		angband_term[0] = &data[0].t;
	}

	/* No big screen -- create as many term windows as possible */
	else
	{
		/* Create several terms */
		for (i = 0; i < num_term; i++)
		{
			int rows, cols, y, x;

			/* Decide on size and position */
			switch (i)
			{
				/* Upper left */
				case 0:
				{
					rows = 24;
					cols = 80;
					y = x = 0;
					break;
				}

				/* Lower left */
				case 1:
				{
					rows = LINES - 25;
					cols = 80;
					y = 25;
					x = 0;
					break;
				}

				/* Upper right */
				case 2:
				{
					rows = 24;
					cols = COLS - 81;
					y = 0;
					x = 81;
					break;
				}

				/* Lower right */
				case 3:
				{
					rows = LINES - 25;
					cols = COLS - 81;
					y = 25;
					x = 81;
					break;
				}

				/* XXX */
				default:
				{
					rows = cols = y = x = 0;
					break;
				}
			}

			/* Skip non-existant windows */
			if (rows <= 0 || cols <= 0) continue;

			/* Create a term */
			term_data_init_gcu(&data[next_win], rows, cols, y, x);

			/* Remember the term */
			angband_term[next_win] = &data[next_win].t;

			/* One more window */
			next_win++;
		}
	}

	/* Activate the "Angband" window screen */
	Term_activate(&data[0].t);

	/* Remember the active screen */
	term_screen = &data[0].t;

	/* Success */
	return (0);
}


#endif /* USE_GCU */
