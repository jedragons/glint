#!/bin/sh
driver=$1
runtime=$2
# CMake supplies the original C compiler as the third argument.
shift 3
exec "$driver" -Wl,--no-eh-frame-hdr "$@" "$runtime"
