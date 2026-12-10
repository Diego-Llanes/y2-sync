#!/bin/zsh
# Runs the MTP engine against a pretend player (a temp folder) that crashes and drops out at every step.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d)
P=../Sources/Y2MTP
cc -w -include stdarg.h -I$P/include -I$P $(pkg-config --cflags-only-I libmtp) -I"$(brew --prefix)/include" torture.c fake_libmtp.c $P/y2mtp.c $P/y2proxy.c -framework CoreFoundation -o $T/t
ROOT=$T/sd $T/t 2>/dev/null
