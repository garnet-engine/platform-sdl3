# garnet-platform-sdl3

SDL3 implementation of the `garnet-platform` desktop windowing contract
(`Garnet::Platform::SDL3Window` and `Garnet::Platform::SDL3Host`).

Supports macOS, Windows, and Linux with OpenGL, Metal (`SDL_Metal_CreateView`),
Vulkan (`SDL_Vulkan_CreateSurface`), and Direct3D 12 (`HWND`), plus IME text
composition, native tablet pens, file drag-and-drop, cursors, clipboard, and
thread-safe event wakeups.
