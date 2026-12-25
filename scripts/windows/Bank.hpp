#pragma once
#include <windows.h>
#include <stdexcept>
#include <string>

// Resource directory adjacent to Contents/x86_64-win in a standard VST3 bundle.
extern HINSTANCE ghInst;
inline std::wstring resources() {
    // MuseScore 4.7 can release the controller after unloading its DLL at exit.
    // Keep code and vtables valid until process teardown. Samples still unmap.
    HMODULE module;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                            reinterpret_cast<LPCWSTR>(ghInst), &module))
        throw std::runtime_error("Missing VST3 module");
    wchar_t path[32768];
    DWORD length = GetModuleFileNameW(ghInst, path, 32768);
    if (!length || length >= 32768) throw std::runtime_error("Missing VST3 module");
    std::wstring dll(path, length);
    return dll.substr(0, dll.rfind(L'\\')) + L"\\..\\Resources\\";
}

inline void* mapBank(const std::wstring& path, size_t& size, size_t minimum, size_t maximum) {
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                              OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return nullptr;
    LARGE_INTEGER bytes{};
    HANDLE section = nullptr;
    if (GetFileSizeEx(file, &bytes) && bytes.QuadPart >= static_cast<LONGLONG>(minimum)
        && bytes.QuadPart <= static_cast<LONGLONG>(maximum))
        section = CreateFileMappingW(file, nullptr, PAGE_READONLY, 0, 0, nullptr);
    CloseHandle(file);
    if (!section) return nullptr;
    void* data = MapViewOfFile(section, FILE_MAP_READ, 0, 0, 0);
    CloseHandle(section);
    size = static_cast<size_t>(bytes.QuadPart);
    return data;
}
