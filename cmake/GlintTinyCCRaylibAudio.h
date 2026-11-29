#pragma once

// Use TinyCC's C11 atomics and the scalar audio paths on ARM64 when building raylib's raudio.c.
#if defined(__TINYC__) && defined(__aarch64__)
#include <stdatomic.h>
#define MA_ATOMIC_MODERN_GCC
#define __atomic_exchange_n atomic_exchange_explicit
#define MA_NO_NEON
#define DRFLAC_NO_NEON
#define DR_MP3_NO_SIMD
#endif
