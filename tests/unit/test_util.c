/* File: tests/unit/test_util.c */

/*
 * Unit tests of the character classes and case of src/z-util.c:
 * a_isalpha(), a_isupper(), a_islower(), a_isprint(), a_toupper(),
 * a_tolower(), a_isspace() and a_iscntrl().  Built with src/z-koi8.c and
 * run by tests/unit/run.sh; see "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII: every byte above 0x7F is written as a \x
 * escape (see test_koi8.c).
 *
 * - The first six must give what the koi8_* functions of z-koi8.c give
 *   (test_koi8 checks those against the specification): for every byte,
 *   for a byte above 0x7F in a signed char, and with higher bits set.
 * - a_isspace() and a_iscntrl() are checked against the bytes written
 *   out here.
 * - None of them may depend on the locale.  The last test sets each
 *   locale of locales[] that the system has in turn, checks that all
 *   eight functions give the answers they gave in the C locale, and runs
 *   the tests again (all but the one that compares with <ctype.h>).  For
 *   each locale it also shows for how many bytes <ctype.h> gives other
 *   answers than the a_* functions, which shows that the locale was
 *   really changed.
 * - plog() writes "argv0: message" and a newline to stderr, the message,
 *   KOI8-R, in the character set of the locale (koi8_locale_fputs() of
 *   z-koi8.c): in the C locale with '?' for the Russian letters, in
 *   ru_RU.UTF-8 in UTF-8, in ru_RU.KOI8-R in KOI8-R, if the system has
 *   them.  stderr goes to the file PLOG_FILE in the current directory
 *   for that (tests/unit/run.sh runs the program in its temporary
 *   directory).  With plog_aux set, plog() calls it and writes nothing.
 */

#include <fcntl.h>
#include <locale.h>
#include <unistd.h>

#include "z-util.h"
#include "z-koi8.h"


/**** A small test framework (as in test_koi8.c) ****/

/* All checks, failed checks, failed checks of the current test */
static long checks;
static long failures;
static long test_failures;

/* The failed checks that are shown, in each test */
#define MAX_REPORTS	20

/*
 * Count a check.  If ok is false, count a failure and show it (the
 * first MAX_REPORTS of a test) with the line of the check.
 */
static void check_at(int line, int ok, const char *fmt, ...)
{
	va_list vp;

	checks++;
	if (ok) return;

	failures++;
	test_failures++;
	if (test_failures > MAX_REPORTS) return;

	printf("    line %d: ", line);
	va_start(vp, fmt);
	vprintf(fmt, vp);
	va_end(vp);
	printf("\n");
}

#define CHECK(ok, ...)	check_at(__LINE__, (ok), __VA_ARGS__)


/**** Helpers ****/

/*
 * The arguments that the tests give for the byte b (0-255): the byte
 * itself, the byte as a signed char (-128 to -1 for 0x80-0xFF), and two
 * values with higher bits set.  Only the low 8 bits may count.
 */
#define N_FORMS	4

static int form(int b, int i)
{
	switch (i)
	{
		case 0: return (b);
		case 1: return ((int)(signed char)b);
		case 2: return (b + 0x300);
		default: return (b - 0x200);
	}
}

/* The ASCII white space characters: space, \t \n \v \f \r */
static bool space_byte(int b)
{
	return ((b == 0x20) || ((b >= 0x09) && (b <= 0x0D)));
}

/* The control characters: 0x00-0x1F and 0x7F */
static bool cntrl_byte(int b)
{
	return ((b < 0x20) || (b == 0x7F));
}


/**** The tests ****/

/*
 * The six functions on top of z-koi8.c give what it gives, for every
 * byte in every form
 */
static void test_same_as_koi8(void)
{
	int b, i;

	for (b = 0; b < 256; b++)
	{
		for (i = 0; i < N_FORMS; i++)
		{
			int v = form(b, i);

			CHECK(!a_isalpha(v) == !koi8_isalpha(v),
			      "a_isalpha(%d) is %d", v, a_isalpha(v));
			CHECK(!a_isupper(v) == !koi8_isupper(v),
			      "a_isupper(%d) is %d", v, a_isupper(v));
			CHECK(!a_islower(v) == !koi8_islower(v),
			      "a_islower(%d) is %d", v, a_islower(v));
			CHECK(!a_isprint(v) == !koi8_isprint(v),
			      "a_isprint(%d) is %d", v, a_isprint(v));
			CHECK(a_toupper(v) == koi8_toupper(v),
			      "a_toupper(%d) is %d, not %d", v, a_toupper(v),
			      koi8_toupper(v));
			CHECK(a_tolower(v) == koi8_tolower(v),
			      "a_tolower(%d) is %d, not %d", v, a_tolower(v),
			      koi8_tolower(v));
		}
	}
}


/*
 * Some bytes by name, as the game passes them: a char constant ('\xC1'
 * is negative where char is signed), or a byte
 */
static void test_by_name(void)
{
	/* The small letter a (0xC1) and the capital A (0xE1) */
	CHECK(a_isalpha('\xC1') && a_islower('\xC1') && !a_isupper('\xC1'),
	      "'\\xC1' (a): classes");
	CHECK(a_isalpha('\xE1') && a_isupper('\xE1') && !a_islower('\xE1'),
	      "'\\xE1' (A): classes");
	CHECK(a_toupper('\xC1') == 0xE1, "a_toupper('\\xC1') is 0x%X",
	      a_toupper('\xC1'));
	CHECK(a_tolower('\xE1') == 0xC1, "a_tolower('\\xE1') is 0x%X",
	      a_tolower('\xE1'));

	/* The case is not turned over (as by a UTF-8 locale of macOS) */
	CHECK(a_tolower(0xC1) == 0xC1, "a_tolower(0xC1) is 0x%X",
	      a_tolower(0xC1));
	CHECK(a_toupper(0xE1) == 0xE1, "a_toupper(0xE1) is 0x%X",
	      a_toupper(0xE1));

	/* io (0xA3) and IO (0xB3) */
	CHECK(a_islower('\xA3') && a_isupper('\xB3'), "io and IO: classes");
	CHECK((a_toupper('\xA3') == 0xB3) && (a_tolower('\xB3') == 0xA3),
	      "io and IO: case");

	/* The capital hard sign 0xFF is also EOF (-1) as a signed char */
	CHECK(a_isupper(-1) && (a_tolower(-1) == 0xDF) && a_isprint(-1),
	      "-1 is not EOF but the capital hard sign 0xFF");

	/*
	 * Box drawing and signs: printable, not letters, not white space:
	 * 0x91 (medium shade, the walls of font-gcu.prf), 0x9A (no-break
	 * space), 0xA0 (double horizontal), 0xBF (copyright sign)
	 */
	CHECK(a_isprint('\x91') && !a_isalpha('\x91') && !a_isspace('\x91') &&
	      !a_iscntrl('\x91') && (a_toupper('\x91') == 0x91),
	      "0x91: classes");
	CHECK(a_isprint('\x9A') && !a_isalpha('\x9A') && !a_isspace('\x9A'),
	      "0x9A: classes");
	CHECK(a_isprint('\xA0') && !a_isalpha('\xA0') && !a_isspace('\xA0'),
	      "0xA0: classes");
	CHECK(a_isprint('\xBF') && !a_isalpha('\xBF'), "0xBF: classes");

	/* ASCII */
	CHECK((a_toupper('a') == 'A') && (a_tolower('Z') == 'z') &&
	      (a_toupper('1') == '1') && a_isprint(' ') && !a_isprint('\t') &&
	      !a_isprint(0x7F) && !a_isalpha('_'), "ASCII");
}


/*
 * a_isspace(): the six ASCII white space characters, nothing else
 */
static void test_space(void)
{
	int b, i, n = 0;

	for (b = 0; b < 256; b++)
	{
		bool want = space_byte(b);

		if (want) n++;

		for (i = 0; i < N_FORMS; i++)
		{
			int v = form(b, i);

			CHECK(!a_isspace(v) == !want, "a_isspace(%d) is %d", v,
			      a_isspace(v));
		}
	}
	CHECK(n == 6, "%d white space bytes, not 6", n);

	CHECK(a_isspace(' ') && a_isspace('\t') && a_isspace('\n') &&
	      a_isspace('\v') && a_isspace('\f') && a_isspace('\r'),
	      "the six by name");
}


/*
 * a_iscntrl(): 0x00-0x1F and 0x7F, nothing else; the bytes that are not
 * printable
 */
static void test_cntrl(void)
{
	int b, i, n = 0;

	for (b = 0; b < 256; b++)
	{
		bool want = cntrl_byte(b);

		if (want) n++;

		for (i = 0; i < N_FORMS; i++)
		{
			int v = form(b, i);

			CHECK(!a_iscntrl(v) == !want, "a_iscntrl(%d) is %d", v,
			      a_iscntrl(v));
			CHECK(!a_iscntrl(v) == !!a_isprint(v),
			      "%d: a_iscntrl() %d, a_isprint() %d", v, a_iscntrl(v),
			      a_isprint(v));
		}
	}
	CHECK(n == 33, "%d control bytes, not 33", n);
}


/*
 * ASCII as <ctype.h> in the C locale, where the program starts
 */
static void test_ascii_ctype(void)
{
	int c;

	for (c = 0; c < 128; c++)
	{
		CHECK(!a_isalpha(c) == !isalpha(c), "a_isalpha(%d)", c);
		CHECK(!a_isupper(c) == !isupper(c), "a_isupper(%d)", c);
		CHECK(!a_islower(c) == !islower(c), "a_islower(%d)", c);
		CHECK(!a_isprint(c) == !isprint(c), "a_isprint(%d)", c);
		CHECK(!a_isspace(c) == !isspace(c), "a_isspace(%d)", c);
		CHECK(!a_iscntrl(c) == !iscntrl(c), "a_iscntrl(%d)", c);
		CHECK(a_toupper(c) == toupper(c), "a_toupper(%d)", c);
		CHECK(a_tolower(c) == tolower(c), "a_tolower(%d)", c);
	}
}


/*
 * my_stricmp() and my_strnicmp() of z-util.c, which use a_toupper():
 * Russian letters too are compared without case
 */
static void test_stricmp(void)
{
	/* "abv" and "ABV", "iolka" and "IOLKA" (with io) in KOI8-R */
	CHECK(my_stricmp("\xC1\xC2\xD7", "\xE1\xE2\xF7") == 0, "abv, ABV");
	CHECK(my_stricmp("\xA3\xCC\xCB\xC1", "\xB3\xEC\xEB\xE1") == 0,
	      "iolka, IOLKA");
	CHECK(my_stricmp("Test \xF4\xC5\xD3\xD4", "TEST \xD4\xC5\xD3\xD4") == 0,
	      "Latin and Russian");

	/* Other letters are other */
	CHECK(my_stricmp("\xC1", "\xC2") != 0, "a, be");
	CHECK(my_stricmp("\xC5", "\xA3") != 0, "ie, io");
	CHECK(my_stricmp("\xC1", "\xC1\xC1") != 0, "a, aa");

	CHECK(my_strnicmp("\xC1\xC2x", "\xE1\xE2y", 2) == 0, "strnicmp 2");
	CHECK(my_strnicmp("\xC1\xC2x", "\xE1\xE2y", 3) != 0, "strnicmp 3");
	CHECK(my_strnicmp("\xC1\xC2", "\xE1\xE2", 10) == 0, "strnicmp 10");
}


/*
 * The tests that hold in any locale (all but test_ascii_ctype())
 */
static void (*const locale_free_tests[])(void) =
{
	test_same_as_koi8,
	test_by_name,
	test_space,
	test_cntrl,
	test_stricmp
};

#define N_LOCALE_FREE	\
	((int)(sizeof(locale_free_tests) / sizeof(locale_free_tests[0])))


/*
 * The locales to try.  macOS calls the KOI8-R locale "ru_RU.KOI8-R";
 * glibc knows it under both names (src/main.c asked for "ru_RU.koi8r"
 * before it took the locale from the environment).
 */
static const char *const locales[] =
{
	"C",
	"ru_RU.UTF-8",
	"ru_RU.KOI8-R",
	"ru_RU.koi8r"
};

#define N_LOCALES	((int)(sizeof(locales) / sizeof(locales[0])))


/* The results of the eight functions for -128 to 255, in the C locale */
#define RESULT_MIN	(-128)
#define RESULT_N	(256 + 128)
static int results[RESULT_N][8];

/*
 * Fill r with the results of the eight functions for c
 */
static void results_of(int r[8], int c)
{
	r[0] = !!a_isalpha(c);
	r[1] = !!a_isupper(c);
	r[2] = !!a_islower(c);
	r[3] = !!a_isprint(c);
	r[4] = !!a_isspace(c);
	r[5] = !!a_iscntrl(c);
	r[6] = a_toupper(c);
	r[7] = a_tolower(c);
}

/*
 * The number of the bytes 0-255 for which <ctype.h> of the current
 * locale gives another answer than the a_* functions
 */
static int ctype_differs(void)
{
	int c, n = 0;

	for (c = 0; c < 256; c++)
	{
		if ((!isalpha(c) != !a_isalpha(c)) ||
		    (!isupper(c) != !a_isupper(c)) ||
		    (!islower(c) != !a_islower(c)) ||
		    (!isprint(c) != !a_isprint(c)) ||
		    (!isspace(c) != !a_isspace(c)) ||
		    (!iscntrl(c) != !a_iscntrl(c)) ||
		    (toupper(c) != a_toupper(c)) || (tolower(c) != a_tolower(c)))
		{
			n++;
		}
	}

	return (n);
}

/*
 * The same results in every locale: for each locale of locales[] that
 * the system has, the results of all eight functions are the ones of
 * the C locale (taken before), and the other tests pass again
 */
static void test_locales(void)
{
	int i, j, c;

	for (c = 0; c < RESULT_N; c++)
	{
		results_of(results[c], c + RESULT_MIN);
	}

	for (i = 0; i < N_LOCALES; i++)
	{
		long before = test_failures;

		if (!setlocale(LC_ALL, locales[i]))
		{
			printf("    locale %s: not on this system, skipped\n",
			       locales[i]);
			continue;
		}

		printf("    locale %s: <ctype.h> differs from the a_* functions "
		       "for %d of 256 bytes\n", locales[i], ctype_differs());

		for (c = 0; c < RESULT_N; c++)
		{
			int r[8];

			results_of(r, c + RESULT_MIN);
			for (j = 0; j < 8; j++)
			{
				CHECK(r[j] == results[c][j], "locale %s: function %d of "
				      "%d is %d, in the C locale %d", locales[i], j,
				      c + RESULT_MIN, r[j], results[c][j]);
			}
		}

		for (j = 0; j < N_LOCALE_FREE; j++) locale_free_tests[j]();

		if (test_failures > before)
		{
			printf("    locale %s: %ld checks failed\n", locales[i],
			       test_failures - before);
		}
	}

	(void)setlocale(LC_ALL, "C");
}


/**** plog() ****/

/* The file that stderr goes to */
#define PLOG_FILE	"test_util.err"

/* The most bytes that the test reads back */
#define PLOG_MAX	256

/*
 * Call plog(str) with stderr going to PLOG_FILE, and read the file into
 * buf, which has room for PLOG_MAX bytes.  Return the number of bytes, or
 * -1 if the file cannot be read.
 */
static long plog_to_file(cptr str, char *buf)
{
	FILE *fp;
	long len;
	int saved, fd;

	/* The descriptor of stderr to the file, for a while */
	fflush(stderr);
	saved = dup(2);
	fd = open(PLOG_FILE, O_WRONLY | O_CREAT | O_TRUNC, 0644);
	if ((saved < 0) || (fd < 0) || (dup2(fd, 2) < 0))
	{
		printf("test_util: cannot send stderr to %s\n", PLOG_FILE);
		exit(2);
	}
	close(fd);

	plog(str);

	/* stderr back to where it went */
	fflush(stderr);
	(void)dup2(saved, 2);
	close(saved);

	fp = fopen(PLOG_FILE, "rb");
	if (!fp) return (-1);
	len = (long)fread(buf, 1, PLOG_MAX, fp);
	if (ferror(fp) || (getc(fp) != EOF)) len = -1;
	fclose(fp);

	return (len);
}

/* What the hook got */
static cptr plog_hook_got;

static void plog_hook(cptr str)
{
	plog_hook_got = str;
}

/*
 * plog() of a message ("Oshibka: 1" in KOI8-R) in some locales: the
 * locale and the bytes expected after "test: "
 */
static void test_plog(void)
{
	static const char msg[] = "\xEF\xDB\xC9\xC2\xCB\xC1: 1";
	static const struct
	{
		const char *locale;
		const char *want;
	} cases[] =
	{
		{ "C", "??????: 1" },
		{ "ru_RU.UTF-8",
		  "\xD0\x9E\xD1\x88\xD0\xB8\xD0\xB1\xD0\xBA\xD0\xB0: 1" },
		{ "ru_RU.KOI8-R", "\xEF\xDB\xC9\xC2\xCB\xC1: 1" }
	};
	char buf[PLOG_MAX];
	char want[PLOG_MAX];
	cptr old_argv0 = argv0;
	long len;
	int i;

	argv0 = "test";

	for (i = 0; i < (int)(sizeof(cases) / sizeof(cases[0])); i++)
	{
		if (!setlocale(LC_CTYPE, cases[i].locale))
		{
			printf("    locale %s: not on this system, skipped\n",
			       cases[i].locale);
			continue;
		}

		len = plog_to_file(msg, buf);
		snprintf(want, sizeof(want), "test: %s\n", cases[i].want);
		CHECK((len == (long)strlen(want)) && !memcmp(buf, want, strlen(want)),
		      "locale %s: plog() wrote %ld bytes, not as expected",
		      cases[i].locale, len);
	}

	(void)setlocale(LC_CTYPE, "C");

	/* The hook, and nothing on stderr */
	plog_aux = plog_hook;
	plog_hook_got = NULL;
	len = plog_to_file(msg, buf);
	plog_aux = NULL;
	CHECK(plog_hook_got == msg, "plog_aux was not called with the message");
	CHECK(len == 0, "plog() with plog_aux wrote %ld bytes", len);

	argv0 = old_argv0;
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_same_as_koi8, "a_isalpha() ... a_tolower() give what koi8_*() give" },
	{ test_by_name, "a_*() of some bytes by name, as char constants" },
	{ test_space, "a_isspace(): the six ASCII white space characters" },
	{ test_cntrl, "a_iscntrl(): 0x00-0x1F and 0x7F" },
	{ test_ascii_ctype, "a_*() of ASCII as <ctype.h> in the C locale" },
	{ test_stricmp, "my_stricmp() and my_strnicmp() of Russian letters" },
	{ test_locales, "the same answers in other locales; tests 1-4 and 6 again" },
	{ test_plog, "plog(): the message on stderr in the character set of the locale" }
};

int main(void)
{
	int n = (int)(sizeof(tests) / sizeof(tests[0]));
	int i, failed = 0;

	for (i = 0; i < n; i++)
	{
		long before = checks;

		test_failures = 0;
		tests[i].func();

		if (test_failures)
		{
			failed++;
			printf("test_util: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_util: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	if (failed)
	{
		printf("test_util: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_util: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
