#!/bin/sh
set -eu

# Directory where sources are downloaded and unpacked.
SRCDIR="$PWD"/src
# Directory where build artifacts are stored.
BUILDDIR="$PWD"/build
# Directory where build outputs are installed.
PREFIX="$PWD"/target

# Flags passed to the native compiler for building gcc.
# -std=gnu89 avoids several build errors with newer defaults.
# For example, configure fails with -Wimplicit-int.
CFLAGS="-O2 -std=gnu89"
# Flags passed to make. See below.
MAKEFLAGS=

# Target architecture according to gcc.
TARGET=arm-elf

BINUTILS_SRC="$SRCDIR"/binutils-2.10
BINUTILS_TAR="$SRCDIR"/binutils-2.10.tar.bz2

GCC_SRC="$SRCDIR"/gcc-2.96-20000731
GCC_TAR="$SRCDIR"/gcc-2.96-20000731.tar.bz2

while getopts "j:" opt; do
	case "$opt" in
		# Pass -jN to enable parallel make
		j) MAKEFLAGS="${MAKEFLAGS:+$MAKEFLAGS }-j$OPTARG";;
		\?) echo "invalid option: -$opt" >&2; exit 1;;
	esac
done

download() {
	local url=$1 dest=$2
	if [ ! -e "$dest" ]; then
		echo "I: downloading $url"
		curl -so "$dest" "$url"
	fi
}

mkdir -p "$SRCDIR"

if [ ! -d "$GCC_SRC" ]; then
	if [ ! -d "$BINUTILS_SRC" ]; then
		download https://sourceware.org/pub/binutils/releases/binutils-2.10.tar.bz2 "$BINUTILS_TAR"

		echo "I: extracting binutils"
		# Info documentation fails to build.
		# If the directory is absent, it is skipped.
		tar -xf "$BINUTILS_TAR" -C "$SRCDIR" --exclude=texinfo
	fi

	download https://sources.debian.org/data/main/g/gcc-2.96/2.96-9/gcc-2.96-20000731.tar.bz2 "$GCC_TAR"

	for f in config.guess config.sub; do
		download https://cgit.git.savannah.gnu.org/cgit/config.git/plain/"$f" "$SRCDIR"/"$f"
		chmod +x "$SRCDIR"/"$f"
	done

	echo "I: extracting gcc"

	# Info documentation fails to build.
	# If the directory is absent, it is skipped.
	tar -xf "$GCC_TAR" -C "$SRCDIR" --exclude=texinfo

	# Add binutils subdirs to the gcc source for a combined build.
	for d in "$BINUTILS_SRC"/*/; do
		rd=$(basename "$d")
		if [ ! -e "$GCC_SRC"/"$rd" ]; then
			ln -s "$BINUTILS_SRC"/"$rd" "$GCC_SRC"/"$rd"
		fi
	done

	echo "I: patching"

	# Update config.guess and config.sub to support 64-bit hosts.
	cp "$SRCDIR"/config.guess "$SRCDIR"/config.sub "$BINUTILS_SRC"
	cp "$SRCDIR"/config.guess "$SRCDIR"/config.sub "$GCC_SRC"

	# Apply patches.
	for p in patches/*; do
		patch -d "$GCC_SRC" -p1 < "$p"
	done

	# Skip running bison to update c-parse.c.
	# The newer changes are minor (added two ggc_collect() calls).
	touch "$GCC_SRC"/gcc/c-parse.y "$GCC_SRC"/gcc/c-parse.h "$GCC_SRC"/gcc/c-parse.c

	# Skip running autoheader to update config.in.
	# The newer configure.in changes don't affect it.
	touch "$GCC_SRC"/gcc/cstamp-h.in
fi

echo "I: configuring"
rm -rf "$BUILDDIR"
mkdir -p "$BUILDDIR"
cd "$BUILDDIR"
CFLAGS="$CFLAGS" LEX="$GCC_SRC/missing flex" "$GCC_SRC"/configure \
	--prefix="$PREFIX" \
	--target="$TARGET" \
	--enable-languages=c \
	--disable-nls \
	--disable-win32-registry

echo "I: building"
make $MAKEFLAGS all-gas all-ld all-binutils all-gcc

echo "I: installing"
make $MAKEFLAGS install-gas install-ld install-binutils install-gcc

echo "I: success, $TARGET tools installed in $PREFIX/bin"
