"""Minimal Windows HID access with ctypes, from the DualSense lever project."""
import ctypes
import ctypes.wintypes as wt

hid = ctypes.WinDLL("hid")
setupapi = ctypes.WinDLL("setupapi")
k32 = ctypes.WinDLL("kernel32", use_last_error=True)


class GUID(ctypes.Structure):
    _fields_ = [("d1", wt.DWORD), ("d2", wt.WORD), ("d3", wt.WORD), ("d4", ctypes.c_ubyte * 8)]


class SP_DEVICE_INTERFACE_DATA(ctypes.Structure):
    _fields_ = [("cbSize", wt.DWORD), ("guid", GUID), ("flags", wt.DWORD), ("reserved", ctypes.c_void_p)]


setupapi.SetupDiGetClassDevsW.restype = ctypes.c_void_p
setupapi.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(GUID), wt.LPCWSTR, wt.HWND, wt.DWORD]
setupapi.SetupDiEnumDeviceInterfaces.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(GUID), wt.DWORD,
                                                 ctypes.POINTER(SP_DEVICE_INTERFACE_DATA)]
setupapi.SetupDiGetDeviceInterfaceDetailW.argtypes = [ctypes.c_void_p, ctypes.POINTER(SP_DEVICE_INTERFACE_DATA),
                                                      ctypes.c_void_p, wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
setupapi.SetupDiDestroyDeviceInfoList.argtypes = [ctypes.c_void_p]
k32.CreateFileW.restype = wt.HANDLE
k32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, ctypes.c_void_p, wt.DWORD, wt.DWORD, wt.HANDLE]
k32.ReadFile.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
k32.WriteFile.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
k32.CloseHandle.argtypes = [wt.HANDLE]
for fn in ("HidD_GetFeature", "HidD_SetFeature"):
    getattr(hid, fn).argtypes = [wt.HANDLE, ctypes.c_void_p, wt.ULONG]
hid.HidD_GetHidGuid.argtypes = [ctypes.POINTER(GUID)]

INVALID = wt.HANDLE(-1).value


def hid_paths(vid, pid):
    g = GUID()
    hid.HidD_GetHidGuid(ctypes.byref(g))
    info = setupapi.SetupDiGetClassDevsW(ctypes.byref(g), None, None, 0x12)  # PRESENT | DEVICEINTERFACE
    paths, i = [], 0
    try:
        while True:
            d = SP_DEVICE_INTERFACE_DATA()
            d.cbSize = ctypes.sizeof(d)
            if not setupapi.SetupDiEnumDeviceInterfaces(info, None, ctypes.byref(g), i, ctypes.byref(d)):
                break
            i += 1
            need = wt.DWORD()
            setupapi.SetupDiGetDeviceInterfaceDetailW(info, ctypes.byref(d), None, 0, ctypes.byref(need), None)
            buf = ctypes.create_string_buffer(need.value)
            ctypes.c_uint32.from_buffer(buf).value = 8  # cbSize of SP_DEVICE_INTERFACE_DETAIL_DATA_W on x64
            if setupapi.SetupDiGetDeviceInterfaceDetailW(info, ctypes.byref(d), buf, need, None, None):
                paths.append(ctypes.wstring_at(ctypes.addressof(buf) + 4))
    finally:
        setupapi.SetupDiDestroyDeviceInfoList(info)
    return [p for p in paths if f"vid_{vid:04x}&pid_{pid:04x}" in p.lower()]


class Dev:
    def __init__(self, path):
        self.path = path
        self.h = k32.CreateFileW(path, 0xC0000000, 3, None, 3, 0, None)  # RW, share RW, OPEN_EXISTING
        if self.h in (None, INVALID):
            raise OSError(f"cannot open {path}: error {ctypes.get_last_error()}")

    def close(self):
        k32.CloseHandle(self.h)

    def get_feature(self, rid, size=64):
        buf = (ctypes.c_ubyte * size)(rid)
        if not hid.HidD_GetFeature(self.h, buf, size):
            raise OSError(f"GetFeature 0x{rid:02x} failed: {ctypes.get_last_error()}")
        return bytes(buf)

    def set_feature(self, rid, data, size=64):
        buf = (ctypes.c_ubyte * size)(rid, *data)
        if not hid.HidD_SetFeature(self.h, buf, size):
            raise OSError(f"SetFeature 0x{rid:02x} failed: {ctypes.get_last_error()}")

    def read(self, size=64):
        buf = (ctypes.c_ubyte * size)()
        n = wt.DWORD()
        if not k32.ReadFile(self.h, buf, size, ctypes.byref(n), None):
            raise OSError(f"ReadFile failed: {ctypes.get_last_error()}")
        return bytes(buf[: n.value])

    def write(self, data):
        buf = (ctypes.c_ubyte * len(data))(*data)
        n = wt.DWORD()
        if not k32.WriteFile(self.h, buf, len(data), ctypes.byref(n), None):
            raise OSError(f"WriteFile failed: {ctypes.get_last_error()}")
