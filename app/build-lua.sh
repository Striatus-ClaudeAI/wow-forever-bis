#!/bin/bash
# Builds Lua 5.1 (the game's version) from lua.org's source into tools/lua51, for the GitHub jobs (Windows, Git Bash).
set -euo pipefail
curl -fsSL --retry 3 -o lua.tar.gz https://www.lua.org/ftp/lua-5.1.5.tar.gz
echo "2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333  lua.tar.gz" | sha256sum -c -
tar xzf lua.tar.gz; mkdir -p tools/lua51
cd lua-5.1.5/src; rm luac.c print.c
gcc -O2 -static -o ../../tools/lua51/lua5.1.exe *.c -lm
cd ../..; rm -rf lua-5.1.5 lua.tar.gz; tools/lua51/lua5.1.exe -v
