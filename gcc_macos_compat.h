/* GCC 16 + macOS SDK workaround.
 *
 * When GCC's C++ module mapper is active, its "#include_next <stdlib.h>" inside
 * <cstdlib> is intercepted by the module system and the resulting declarations
 * of at_quick_exit / quick_exit are not visible in :: scope.  GCC's <cstdlib>
 * then fails with "has not been declared in '::'".
 *
 * Pre-declaring them here (force-included before every translation unit) gives
 * the "using ::at_quick_exit;" the declaration it needs.
 */
#if defined(__GNUC__) && !defined(__clang__) && defined(__APPLE__)
#ifdef __cplusplus
extern "C" {
#endif
int  at_quick_exit(void (*)(void)) __attribute__((__nothrow__));
void quick_exit(int)               __attribute__((__nothrow__, __noreturn__));
#ifdef __cplusplus
}
#endif
#endif
