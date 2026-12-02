#include <cstdio>

#ifndef WORKAROUND
#define WORKAROUND 0
#endif

extern "C" void throw_exception() noexcept(false);

int main() {
    try {
#if WORKAROUND
        auto* call = &throw_exception;
        call();
#else
        throw_exception();
#endif
    }
    catch (int value) {
        std::printf("Caught: %d\n", value);
        return value == 42 ? 0 : 1;
    }
    std::puts("Exception was not caught");
    return 2;
}
