/*
 * This file is part of the DXX-Rebirth project <https://github.com/dxx-rebirth/dxx-rebirth/>.
 * It is copyright by its individual contributors, as recorded in the
 * project's Git history.  See COPYING.txt at the top level for license
 * terms and a link to the Git history.
 */
/* Maths.h library header file */

#pragma once

#include <cstdint>
#include <optional>
#include <stdlib.h>
#include "pstypes.h"



#define D_RAND_MAX 32767

#include <cstddef>
#include "dsx-ns.h"
#include <array>

namespace dcx {

void d_srand (unsigned int seed);

[[nodiscard]]
int d_rand ();			// Random number function which returns in the range 0-0x7FFF


//=============================== FIXED POINT ===============================

typedef int64_t fix64;		//64 bits int, for timers
typedef int32_t fix;		//16 bits int, 16 bits frac
typedef int16_t fixang;		//angles

enum class quadint : int64_t // integer 64 bit, previously called "quad"
{
};

//Convert an int to a fix/fix64 and back
static constexpr fix i2f(const int &i)
{
	return i << 16;
}

static constexpr int f2i(const fix &f)
{
	return f >> 16;
}

//Convert fix to float and float to fix
static constexpr float f2fl(const fix &f)
{
	return static_cast<float>(f) / 65536.0f;
}

static constexpr double f2db(const fix &f)
{
	return static_cast<double>(f) / 65536.0;
}

static constexpr fix fl2f(const float &f)
{
	return static_cast<fix>(f * 65536);
}

//Some handy constants
#define f0_0	0
#define f1_0	0x10000
#define f2_0	0x20000
#define f3_0	0x30000
#define f10_0	0xa0000

#define f0_5 0x8000
#define f0_1 0x199a

//Get the int part of a fix, with rounding
static constexpr int f2ir(const fix &f)
{
	return (f + f0_5) >> 16;
}

#define F0_0	f0_0
#define F1_0	f1_0
#define F2_0	f2_0
#define F3_0	f3_0
#define F10_0	f10_0

#define F0_5 	f0_5
#define F0_1 	f0_1

//multiply two fixes, return a fix(64)
[[gnu::const]]
[[nodiscard]]
fix64 fixmul64 (fix a, fix b);

/* 64-bit divisions are slow library calls on m68k. The FPU of the 680x0 works
 * with 64-bit mantissas, enough to get the same quotients up to 32 bits.
 */
#if defined(__m68k__) && defined(__HAVE_68881__) && !defined(__mcoldfire__)
#define DXX_USE_FPU_FIXDIV	1
#else
#define DXX_USE_FPU_FIXDIV	0
#endif

#ifdef __m68k__
/* The 68060 and ColdFire cannot multiply two 32-bit numbers into 64 bits.
 * Compute only the bits of the product which fit into a fix.
 */
[[gnu::const]]
[[nodiscard]]
static inline fix fixmul(const fix a, const fix b)
{
	const uint32_t bl = static_cast<uint16_t>(b);
	/* Like the 64-bit division, round towards zero. */
	const uint32_t low = static_cast<uint16_t>(a) * bl + (static_cast<uint32_t>((a ^ b) >> 31) >> 16);
	return static_cast<uint32_t>(a) * static_cast<uint32_t>(b >> 16) + static_cast<uint32_t>(a >> 16) * bl + (low >> 16);
}

/* Sum of products, rounded down */
class fixmul_sum
{
	uint32_t high{}, low{};
public:
	constexpr void add(const fix a, const fix b)
	{
		const uint32_t bl = static_cast<uint16_t>(b);
		const uint32_t product = static_cast<uint16_t>(a) * bl;
		high += static_cast<uint32_t>(a) * static_cast<uint32_t>(b >> 16) + static_cast<uint32_t>(a >> 16) * bl;
		low += product;
		if (low < product)
			high += 0x10000;
	}
	[[nodiscard]]
	constexpr fix get() const
	{
		return high + (low >> 16);
	}
};
#else
/* On x86/amd64 for Windows/Linux, truncating fix64->fix is free. */
[[gnu::const]]
[[nodiscard]]
static inline fix fixmul(fix a, fix b)
{
	return static_cast<fix>(fixmul64(a, b));
}
#endif

//divide two fixes, return a fix
[[gnu::const]]
[[nodiscard]]
fix fixdiv (fix a, fix b);

//multiply two fixes, then divide by a third, return a fix
[[gnu::const]]
[[nodiscard]]
fix fixmuldiv (fix a, fix b, fix c);

//multiply two fixes, and add 64-bit product to a quadint
[[nodiscard]]
constexpr quadint fixmulaccum(const quadint q, const auto a, const auto b)
{
	return quadint{static_cast<int64_t>(q) + (int64_t{a} * int64_t{b})};
}

//extract a fix from a quadint product
[[nodiscard]]
constexpr fix fixquadadjust(const quadint q)
{
	return static_cast<fix>(static_cast<int64_t>(q) >> 16);
}

//computes the square root of a long, returning a short
[[gnu::const]]
[[nodiscard]]
ushort long_sqrt (int32_t a);

//computes the square root of a quadint, returning a long
[[gnu::const]]
[[nodiscard]]
uint32_t quad_sqrt (quadint);

//computes the square root of a fix, returning a fix
[[gnu::const]]
[[nodiscard]]
fix fix_sqrt (fix a);

struct fix_sincos_result
{
	fix sin, cos;
};

[[gnu::const]]
[[nodiscard]]
fix_sincos_result fix_sincos(fixang);

//compute sine and cosine of an angle, filling in the variables
//either of the pointers can be NULL

[[gnu::const]]
[[nodiscard]]
fix fix_sin(fixang a);

[[gnu::const]]
[[nodiscard]]
fix fix_cos(fixang a);

[[gnu::const]]
[[nodiscard]]
fix fix_fastsin(fixang a);	//no interpolation

//compute inverse sine & cosine
[[gnu::const]]
[[nodiscard]]
fixang fix_asin (fix v);

[[gnu::const]]
[[nodiscard]]
fixang fix_acos (fix v);

//given cos & sin of an angle, return that angle.
//parms need not be normalized, that is, the ratio of the parms cos/sin must
//equal the ratio of the actual cos & sin for the result angle, but the parms 
//need not be the actual cos & sin.  
//NOTE: this is different from the standard C atan2, since it is left-handed.
[[gnu::const]]
[[nodiscard]]
fixang fix_atan2 (fix cos, fix sin);

[[nodiscard]]
std::optional<int32_t> checkmuldiv(fix a, fix b, fix divisor);

extern const std::array<uint8_t, 256> guess_table;
extern const std::array<int16_t, 256> sincos_table;
extern const std::array<ushort, 258> asin_table;
extern const std::array<ushort, 258> acos_table;

}
