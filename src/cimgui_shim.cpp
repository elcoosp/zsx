// Font-atlas build shim for the cimgui live-frame check (WP 6.4): the
// translated Zig binding has no GetTexDataAsAlpha8 decl, and a frame
// without a renderer backend must build the atlas explicitly.
#include "imgui.h"

extern "C" void zsx_imgui_build_fonts(void) {
    ImGuiIO& io = ImGui::GetIO();
    unsigned char* pixels = nullptr;
    io.Fonts->GetTexDataAsAlpha8(&pixels, nullptr, nullptr);
}
