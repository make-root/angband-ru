/* File: tests/unit/test_locale.c */

/*
 * Unit tests of koi8_codeset_has_cyrillic() and koi8_locale_has_cyrillic()
 * of src/z-koi8.c: whether the character set of the locale has the
 * Russian letters.  When it has not, the game warns before it sets up
 * the screen (src/main.c).  Run by tests/unit/run.sh; see
 * "tests/unit/run.sh" in tests/README.md.
 *
 * This file is plain ASCII.
 *
 * - koi8_codeset_has_cyrillic() with the names of character sets that
 *   nl_langinfo(CODESET) gives on macOS and with glibc, other spellings
 *   of them, and names that are not in its list.
 * - koi8_locale_has_cyrillic() in each locale of locales[] that the
 *   system has; the C and POSIX locales must be there.  For each locale
 *   the test also prints nl_langinfo(CODESET) and what wctomb() makes of
 *   U+0430, which shows what the C library does (see z-koi8.h).
 */

#include <locale.h>
#include <langinfo.h>
#include <limits.h>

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

#define N_OF(a)	((int)(sizeof(a) / sizeof((a)[0])))


/**** The names of character sets ****/

/* Names of character sets that have the Russian letters */
static const char *const cyrillic_names[] =
{
	/* nl_langinfo(CODESET) of macOS */
	"UTF-8", "KOI8-R", "KOI8-U", "CP1251", "ISO8859-5", "CP866",
	"CP1131", "PT154",

	/* nl_langinfo(CODESET) of glibc (where not the same) */
	"ISO-8859-5", "IBM866",

	/* Other spellings */
	"utf-8", "utf8", "UTF8", "koi8-r", "koi8r", "KOI8_R", "koi8-u",
	"cp1251", "WINDOWS-1251", "windows-1251", "ISO_8859-5", "iso88595",
	"ibm866", "pt154",

	/* A modifier (sr_RS.UTF-8@latin of macOS) */
	"UTF-8@latin"
};

/*
 * Names that are not in the list: character sets without the Russian
 * letters, CJK character sets, near misses, no name
 */
static const char *const other_names[] =
{
	/* nl_langinfo(CODESET) of the C locale: macOS, glibc */
	"US-ASCII", "ANSI_X3.4-1968",

	/* Single-byte, without the Russian letters */
	"ASCII", "ISO8859-1", "ISO-8859-1", "ISO8859-15", "ISO-8859-15",
	"ISO8859-2", "ISO8859-7", "CP1252", "WINDOWS-1252", "ARMSCII-8",
	"ISCII-DEV",

	/* CJK */
	"SJIS", "eucJP", "GBK", "GB18030", "Big5", "CP949",

	/* Near misses */
	"UTF", "UTF-16", "UTF-8X", "KOI8", "KOI8-RR", "CP125", "CP12511",
	"8859-5", "ISO8859-55", "ISO8859", "@UTF-8",

	/* No name */
	"", "C", "POSIX"
};

/*
 * koi8_codeset_has_cyrillic(): the names of the list in their spellings;
 * other names; NULL
 */
static void test_codeset_names(void)
{
	int i;

	for (i = 0; i < N_OF(cyrillic_names); i++)
	{
		CHECK(koi8_codeset_has_cyrillic(cyrillic_names[i]),
		      "\"%s\": not taken", cyrillic_names[i]);
	}

	for (i = 0; i < N_OF(other_names); i++)
	{
		CHECK(!koi8_codeset_has_cyrillic(other_names[i]),
		      "\"%s\": taken", other_names[i]);
	}

	CHECK(!koi8_codeset_has_cyrillic(NULL), "NULL: taken");
}


/**** The locales ****/

/*
 * The locales to try, and whether their character sets have the
 * Russian letters.  A locale that the system does not have is skipped,
 * but C and POSIX must be there.
 */
static const struct
{
	const char *name;
	bool cyrillic;
} locales[] =
{
	/* Never: the game must warn here, on every system */
	{ "C", FALSE },
	{ "POSIX", FALSE },

	/* UTF-8 */
	{ "C.UTF-8", TRUE },
	{ "ru_RU.UTF-8", TRUE },
	{ "en_US.UTF-8", TRUE },

	/* KOI8-R: macOS knows only the first name, glibc both */
	{ "ru_RU.KOI8-R", TRUE },
	{ "ru_RU.koi8r", TRUE },

	/*
	 * The other single-byte Cyrillic character sets of macOS: there
	 * wctomb() fails for U+0430, and the name of the character set
	 * tells
	 */
	{ "ru_RU.CP1251", TRUE },
	{ "ru_RU.ISO8859-5", TRUE },
	{ "ru_RU.CP866", TRUE },
	{ "uk_UA.KOI8-U", TRUE },
	{ "be_BY.CP1131", TRUE },
	{ "kk_KZ.PT154", TRUE },

	/* No character set in the name: UTF-8 on macOS, ISO-8859-5 in glibc */
	{ "ru_RU", TRUE },

	/* No Russian letters */
	{ "en_US.ISO8859-1", FALSE },
	{ "en_US.ISO8859-15", FALSE },
	{ "en_US.US-ASCII", FALSE },
	{ "el_GR.ISO8859-7", FALSE },

#ifdef __APPLE__
	/*
	 * macOS: wctomb() writes other bytes for U+0430 instead of failing
	 * (in glibc these character sets have the Russian letters)
	 */
	{ "ja_JP.SJIS", FALSE },
	{ "zh_CN.GBK", FALSE },
	{ "zh_TW.Big5", FALSE },

	/* macOS: UTF-8, but nl_langinfo(CODESET) is "" (ISO-8859-1 in glibc) */
	{ "en_US", TRUE },
#endif /* __APPLE__ */
};

/*
 * koi8_locale_has_cyrillic() in each locale of locales[] that the
 * system has
 */
static void test_locales(void)
{
	int i, k, tried = 0;

	for (i = 0; i < N_OF(locales); i++)
	{
		const char *name = locales[i].name;
		char buf[MB_LEN_MAX];
		char bytes[4 * MB_LEN_MAX + 8];
		bool got;
		int n;

		if (!setlocale(LC_CTYPE, name))
		{
			CHECK(strcmp(name, "C") && strcmp(name, "POSIX"),
			      "locale %s: not on this system", name);
			printf("    locale %-16s not on this system, skipped\n", name);
			continue;
		}

		tried++;
		got = koi8_locale_has_cyrillic();

		/* What wctomb() makes of U+0430, for the record */
		(void)wctomb(NULL, 0);
		n = wctomb(buf, (wchar_t)0x0430);
		strcpy(bytes, (n < 0) ? "fails" : "gives");
		for (k = 0; k < n; k++)
		{
			sprintf(bytes + strlen(bytes), " %02X", (unsigned)(byte)buf[k]);
		}

		printf("    locale %-16s CODESET \"%s\", wctomb(U+0430) %s: %s\n",
		       name, nl_langinfo(CODESET), bytes,
		       got ? "Cyrillic" : "no Cyrillic");

		CHECK(!got == !locales[i].cyrillic, "locale %s: %s, not %s", name,
		      got ? "Cyrillic" : "no Cyrillic",
		      locales[i].cyrillic ? "Cyrillic" : "no Cyrillic");
	}

	printf("    %d of %d locales on this system\n", tried, N_OF(locales));

	(void)setlocale(LC_CTYPE, "C");
}


/**** Main ****/

static const struct
{
	void (*func)(void);
	const char *name;
} tests[] =
{
	{ test_codeset_names, "koi8_codeset_has_cyrillic(): names" },
	{ test_locales, "koi8_locale_has_cyrillic(): the locales of this system" }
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
			printf("test_locale: FAILED %2d. %s (%ld of %ld checks failed)\n",
			       i + 1, tests[i].name, test_failures, checks - before);
		}
		else
		{
			printf("test_locale: ok     %2d. %s (%ld checks)\n", i + 1,
			       tests[i].name, checks - before);
		}
	}

	if (failed)
	{
		printf("test_locale: FAIL: %d of %d tests failed (%ld of %ld checks)\n",
		       failed, n, failures, checks);
		return (1);
	}

	printf("test_locale: OK: %d tests passed (%ld checks)\n", n, checks);
	return (0);
}
