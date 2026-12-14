#!/bin/sh
#
# Remove the game that the macOS installer package installed (task T8.2):
# the program @BINDIR@/angband-ru, the directory @DATADIR@ (the lib
# folder, the documents and this script) and the receipt of the package
# @IDENTIFIER@.  The user directories (~/.angband/Angband-ru, with the
# savefiles) are kept.  The messages are in Russian, for the players.
#
# Run it as root:
#
#   sudo @DATADIR@/uninstall.sh
#
# This file is a template: packaging/macos/build-pkg.sh replaces the
# words between @ signs.

prog='@BINDIR@/angband-ru'
data='@DATADIR@'
id='@IDENTIFIER@'

# The paths come from build-pkg.sh; never remove anything else.
case $data in
/*/share/angband-ru) ;;
*)
	echo "uninstall.sh: неверный путь '$data'" >&2
	exit 1
	;;
esac

if [ ! -w "${prog%/*}" ] || [ ! -w "${data%/*}" ]; then
	echo "Недостаточно прав. Запустите удаление так:" >&2
	echo "  sudo $data/uninstall.sh" >&2
	exit 1
fi

st=0
rm -f "$prog" || st=1
rm -rf "$data" || st=1
if [ -e "$prog" ] || [ -e "$data" ]; then
	echo "Не удалось удалить $prog или $data." >&2
	st=1
fi

# The receipt in the package database (pkgutil --pkgs).
if pkgutil --pkg-info "$id" >/dev/null 2>&1; then
	if ! pkgutil --forget "$id" >/dev/null; then
		echo "Не удалось удалить запись о пакете: sudo pkgutil --forget $id" >&2
		st=1
	fi
fi

if [ $st = 0 ]; then
	echo "Angband (angband-ru) удалён."
	echo "Сохранённые игры и настройки остались в папке ~/.angband/Angband-ru"
	echo "каждого пользователя; удалите её сами, если она больше не нужна."
fi
exit $st
