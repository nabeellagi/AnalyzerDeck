#include <exception>
#include <iostream>
#include <string>
#include "qrcodegen.hpp"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

using qrcodegen::QrCode;

int main(int argc, char *argv[]) {
#ifdef _WIN32
    struct CodePage {
        UINT old = GetConsoleOutputCP();
        CodePage()  { if (old) SetConsoleOutputCP(CP_UTF8); }
        ~CodePage() { if (old) SetConsoleOutputCP(old); }
    } codePage;
#endif

    const std::string prefix = "--url=";
    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg.rfind(prefix, 0) == 0) url = arg.substr(prefix.size());
        else if (arg == "--url" && i + 1 < argc) url = argv[++i];
    }
    if (url.empty()) {
        std::cerr << "Usage: qrgen.exe --url=<URL>\n";
        return 1;
    }
    try {
        const QrCode qr = QrCode::encodeText(url.c_str(), QrCode::Ecc::LOW);
        const int size = qr.getSize();
        const int border = 4;

        auto isLight = [&](int x, int y) {
            return x < 0 || x >= size || y < 0 || y >= size || !qr.getModule(x, y);
        };

        std::string out;

        for (int y = -border; y < size + border; y += 2) {
            for (int x = -border; x < size + border; x++) {
                const bool top = isLight(x, y), bottom = isLight(x, y + 1);
                if (top && bottom) out += "\xE2\x96\x88";   // full block
                else if (top)      out += "\xE2\x96\x80";   // upper half
                else if (bottom)   out += "\xE2\x96\x84";   // lower half
                else               out += ' ';
            }
            out += '\n';
        }
        std::cout << out;
    } catch (const std::exception &e) {
        std::cerr << "Could not create QR code: " << e.what() << '\n';
        return 2;
    }
    return 0;
}