/* File z-util.h */

/*
 * Copyright (c) 1997 Ben Harrison
 *
 * This software may be copied and distributed for educational, research,
 * and not for profit purposes provided that this copyright and statement
 * are included in all such copies.
 */

#ifndef INCLUDED_Z_UTIL_H
#define INCLUDED_Z_UTIL_H

#include "h-basic.h"


/*
 * Extremely basic stuff, like global temp and constant variables.
 * Also, some very useful low level functions, such as "streq()".
 * All variables and functions in this file are "addressable".
 */


/**** Available variables ****/

/* A cptr to the name of the program */
extern cptr argv0;


/* Aux functions */
extern void (*plog_aux)(cptr);
extern void (*quit_aux)(cptr);
extern void (*core_aux)(cptr);


/**** Available Functions ****/

/* Case insensitive comparison between two strings */
extern int my_stricmp(const char *s1, const char *s2);
extern int my_strnicmp(cptr a, cptr b, int n);

/* Copy a string */
extern size_t my_strcpy(char *buf, const char *src, size_t bufsize);

/* Concatenate two strings */
extern size_t my_strcat(char *buf, const char *src, size_t bufsize);

/* Test equality, prefix, suffix */
extern bool streq(cptr s, cptr t);
extern bool prefix(cptr s, cptr t);
extern bool suffix(cptr s, cptr t);


/* Print an error message */
extern void plog(cptr str);

/* Exit, with optional message */
extern void quit(cptr str);

/* Dump core, with optional message */
extern void core(cptr str);

/*
 * Character classes and case of the text of the game, which is KOI8-R.
 * Use these, not <ctype.h>: they give the same answers on every system
 * and in every locale.  (isdigit() and isxdigit() are fine: by the C
 * standard they are true only for 0-9, and a-f and A-F, in any locale.)
 *
 * The argument c is a byte of text.  Only the low 8 bits of c count, so
 * a char may be passed as it is, signed or not.  Unlike <ctype.h> there
 * is no EOF: -1 is the byte 0xFF (the capital hard sign).
 *
 * a_isalpha(), a_isupper(), a_islower(), a_isprint(), a_toupper() and
 * a_tolower() give what koi8_isalpha() and the others of "z-koi8.h"
 * give: ASCII as in the C locale; the small Russian letters are
 * 0xC0-0xDF and 0xA3 (io), the capital ones 0xE0-0xFF and 0xB3 (IO);
 * every byte from 0x80 up is printable.  a_toupper() and a_tolower()
 * return 0-255, even when c is negative.
 *
 * a_isspace() is true only for the six ASCII white space characters
 * ' ', '\t', '\n', '\v', '\f' and '\r', as in the C locale.
 *
 * a_iscntrl() is true for the control characters 0x00-0x1F and 0x7F,
 * the bytes that are not printable.
 */
extern int a_toupper(int c);
extern int a_tolower(int c);
extern int a_isupper(int c);
extern int a_islower(int c);
extern int a_isalpha(int c);
extern int a_isprint(int c);
extern int a_isspace(int c);
extern int a_iscntrl(int c);

#endif


