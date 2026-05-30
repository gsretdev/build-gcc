#!/bin/sh
set -eu

# Directory where sources are downloaded and unpacked.
SRCDIR="$PWD"/src
# Directory where build artifacts are stored.
BUILDDIR="$PWD"/build
# Directory where build outputs are installed.
PREFIX="$PWD"/target

# Binutils for target architecture.
# Debian/Ubuntu: apt install binutils-arm-none-eabi
AS_FOR_TARGET=arm-none-eabi-as
LD_FOR_TARGET=arm-none-eabi-ld
AR_FOR_TARGET=arm-none-eabi-ar
RANLIB_FOR_TARGET=arm-none-eabi-ranlib

# Flags passed to the native compiler for building gcc.
# -std=gnu89 avoids several build errors with newer defaults.
# For example, configure fails with -Wimplicit-int.
CFLAGS="-O2 -std=gnu89"
# Flags passed to make. See below.
MAKEFLAGS=

# Target architecture according to gcc.
TARGET=arm-elf

# Variable overrides passed to make.
# gcc Makefile assumes binutils are named with the same target.
# Configure picks these up from the environment, but Makefile.in doesn't
# substitute them, so we have to pass them to make ourselves.
MAKEVARS="AR_FOR_TARGET=$AR_FOR_TARGET RANLIB_FOR_TARGET=$RANLIB_FOR_TARGET"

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
	download https://sources.debian.org/data/main/g/gcc-2.96/2.96-9/gcc-2.96-20000731.tar.bz2 "$GCC_TAR"

	for f in config.guess config.sub; do
		download https://cgit.git.savannah.gnu.org/cgit/config.git/plain/"$f" "$SRCDIR"/"$f"
		chmod +x "$SRCDIR"/"$f"
	done

	echo "I: extracting"

	# Info documentation fails to build.
	# If the directory is absent, it is skipped.
	tar -xf "$GCC_TAR" -C "$SRCDIR" --exclude=texinfo

	echo "I: patching"

	# Update config.guess and config.sub to support 64-bit hosts.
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

echo "I: installing target tools"
# Install the target assembler and linker where xgcc looks for them.
# https://gcc.gnu.org/onlinedocs/gcc-3.0/gcc_4.html#SEC60
# They are used for building the target libgcc.
# If they aren't installed correctly, xgcc calls the native tools.
mkdir -p "$PREFIX"/"$TARGET"/bin
ln -sf "$(command -v "$AS_FOR_TARGET")" "$PREFIX"/"$TARGET"/bin/as
ln -sf "$(command -v "$LD_FOR_TARGET")" "$PREFIX"/"$TARGET"/bin/ld

echo "I: configuring"
rm -rf "$BUILDDIR"
mkdir -p "$BUILDDIR"
cd "$BUILDDIR"
CFLAGS="$CFLAGS" "$GCC_SRC"/configure \
	--prefix="$PREFIX" \
	--target="$TARGET" \
	--enable-languages=c \
	--disable-nls \
	--disable-win32-registry

echo "I: building"
make $MAKEFLAGS $MAKEVARS all-gcc

echo "I: installing"
make $MAKEFLAGS $MAKEVARS install-gcc

echo "I: success, gcc installed as $PREFIX/bin/$TARGET-gcc"
