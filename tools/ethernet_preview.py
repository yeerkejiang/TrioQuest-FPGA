"""Nexys A7-100T Arcade Monitor — real-time UDP Ethernet VGA preview + USB-UART PC keyboard bridge.

Video protocol (UDP port 36768, header "!4sHBB" = "NA7V", frame_id, row, mode):
  - mode 0: 320x240 RGB332 (legacy 100M)
  - mode 1: 160x60  RGB332 (legacy 10M)
  - mode 2: 320x240 exact 12-bit RGB444 packed 2px/3B (100M 60 FPS)
  - mode 3: 320x240 exact 12-bit RGB444 packed 2px/3B (10M 8-pass interlaced 7.5 FPS)

PC Keyboard UART protocol (115200 8N1 on board USB-UART COM port):
  - Two bytes carry P1/P2 (byte 0: 0x80|bits[5:0]) and P3/R/M/P (byte 1: 0xC0|bits[11:6]), refreshed at least every 40 ms.
"""

import argparse
from collections import deque
import ctypes
from ctypes import wintypes
import datetime
import os
import pathlib
import socket
import struct
import time

WIDTH, HEIGHT = 320, 240
PORT = 36768
HEADER = struct.Struct("!4sHBB")
SIGNATURE = b"NA7V"

FORMATS = {
    0: (320, 240, 320, "rgb332", "100M · 320×240 · RGB332"),
    1: (160, 60,  160, "rgb332", "10M 降采样 · 160×60 · RGB332"),
    2: (320, 240, 480, "rgb444", "100M 高清 · 320×240 · 12-bit 真彩"),
    3: (320, 240, 480, "rgb444", "10M 高清 · 320×240 · 12-bit 真彩"),
}

KEY_BITS = {
    "a": 0x01, "d": 0x02, "w": 0x04,
    "j": 0x08, "l": 0x10, "i": 0x20,
    "f": 0x40, "h": 0x80, "t": 0x100,
    "r": 0x200, "m": 0x400, "p": 0x800,
}
KEY_ALIASES = {"left": "j", "right": "l", "up": "i"}
WIN_VK_BITS = (
    (0x41, 0x01),  # A -> P1 left
    (0x44, 0x02),  # D -> P1 right
    (0x57, 0x04),  # W -> P1 jump
    (0x4A, 0x08),  # J -> P2 left
    (0x25, 0x08),  # Left arrow -> P2 left
    (0x4C, 0x10),  # L -> P2 right
    (0x27, 0x10),  # Right arrow -> P2 right
    (0x49, 0x20),  # I -> P2 jump
    (0x26, 0x20),  # Up arrow -> P2 jump
    (0x46, 0x40),  # F -> P3 left
    (0x48, 0x80),  # H -> P3 right
    (0x54, 0x100), # T -> P3 jump
    (0x52, 0x200), # R -> retry current stage (+ clear stuck keys)
    (0x4D, 0x400), # M -> toggle BGM mute
    (0x50, 0x800), # P -> toggle pause
)


RED332 = bytes((v >> 5) * 255 // 7 for v in range(256))
GREEN332 = bytes(((v >> 2) & 7) * 255 // 7 for v in range(256))
BLUE332 = bytes((v & 3) * 85 for v in range(256))

try:
    import numpy as np
    from PIL import Image, ImageTk
    HAS_PIL_NP = True
    _RED_LUT = np.frombuffer(RED332, dtype=np.uint8)
    _GRN_LUT = np.frombuffer(GREEN332, dtype=np.uint8)
    _BLU_LUT = np.frombuffer(BLUE332, dtype=np.uint8)
except Exception:
    HAS_PIL_NP = False


class _DCB(ctypes.Structure):
    _fields_ = [
        ("DCBlength", wintypes.DWORD),
        ("BaudRate", wintypes.DWORD),
        ("fFlags", wintypes.DWORD),
        ("wReserved", wintypes.WORD),
        ("XonLim", wintypes.WORD),
        ("XoffLim", wintypes.WORD),
        ("ByteSize", wintypes.BYTE),
        ("Parity", wintypes.BYTE),
        ("StopBits", wintypes.BYTE),
        ("XonChar", ctypes.c_char),
        ("XoffChar", ctypes.c_char),
        ("ErrorChar", ctypes.c_char),
        ("EofChar", ctypes.c_char),
        ("EvtChar", ctypes.c_char),
        ("wReserved1", wintypes.WORD),
    ]


class _COMMTIMEOUTS(ctypes.Structure):
    _fields_ = [
        ("ReadIntervalTimeout", wintypes.DWORD),
        ("ReadTotalTimeoutMultiplier", wintypes.DWORD),
        ("ReadTotalTimeoutConstant", wintypes.DWORD),
        ("WriteTotalTimeoutMultiplier", wintypes.DWORD),
        ("WriteTotalTimeoutConstant", wintypes.DWORD),
    ]


def _detect_ftdi_com_port():
    """Find the Nexys A7 FTDI USB-UART COM port via Windows registry (fast, stdlib-only)."""
    if os.name != "nt":
        return None
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DEVICEMAP\SERIALCOMM") as key:
            candidates = []
            idx = 0
            while True:
                try:
                    name, val, _ = winreg.EnumValue(key, idx)
                    idx += 1
                    if "VCP" in name.upper() or "FTDI" in name.upper():
                        candidates.insert(0, val)
                    else:
                        candidates.append(val)
                except OSError:
                    break
            return candidates[0] if candidates else None
    except Exception:
        return None


class UartKeySender:
    """Zero-dependency Windows serial sender for pc_keyboard_uart (115200 8N1)."""

    def __init__(self, port_name=None):
        self.port_name = port_name
        self.handle = None
        self.connected = False
        if os.name == "nt":
            self._k32 = ctypes.WinDLL("kernel32", use_last_error=True)
            self._k32.CreateFileW.restype = wintypes.HANDLE
            self._k32.CreateFileW.argtypes = [
                wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE
            ]
            self._k32.WriteFile.argtypes = [
                wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
                ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p
            ]
            self._k32.GetCommState.argtypes = [wintypes.HANDLE, ctypes.POINTER(_DCB)]
            self._k32.GetCommState.restype = wintypes.BOOL
            self._k32.SetCommState.argtypes = [wintypes.HANDLE, ctypes.POINTER(_DCB)]
            self._k32.SetCommState.restype = wintypes.BOOL
            self._k32.SetCommTimeouts.argtypes = [wintypes.HANDLE, ctypes.POINTER(_COMMTIMEOUTS)]
            self._k32.SetCommTimeouts.restype = wintypes.BOOL
            self._k32.CloseHandle.argtypes = [wintypes.HANDLE]

    def open(self):
        if os.name != "nt":
            return False
        port = self.port_name or _detect_ftdi_com_port()
        if not port:
            return False
        self.port_name = port
        GENERIC_WRITE = 0x40000000
        OPEN_EXISTING = 3
        INVALID_HANDLE = wintypes.HANDLE(-1).value
        h = self._k32.CreateFileW(f"\\\\.\\{port}", GENERIC_WRITE, 0, None, OPEN_EXISTING, 0, None)
        if h == INVALID_HANDLE or h is None:
            return False
        dcb = _DCB()
        dcb.DCBlength = ctypes.sizeof(_DCB)
        if not self._k32.GetCommState(h, ctypes.byref(dcb)):
            self._k32.CloseHandle(h)
            return False
        dcb.BaudRate = 115200
        dcb.ByteSize = 8
        dcb.Parity = 0
        dcb.StopBits = 0
        dcb.fFlags = 0x0001  # fBinary=1
        if not self._k32.SetCommState(h, ctypes.byref(dcb)):
            self._k32.CloseHandle(h)
            return False
        timeouts = _COMMTIMEOUTS(0, 0, 0, 0, 20)
        self._k32.SetCommTimeouts(h, ctypes.byref(timeouts))
        self.handle = h
        self.connected = True
        return True

    def send_mask(self, mask):
        if not self.connected or not self.handle:
            return False
        buf = bytes((0x80 | (mask & 0x3F), 0xC0 | ((mask >> 6) & 0x3F)))
        written = wintypes.DWORD(0)
        ok = self._k32.WriteFile(self.handle, buf, len(buf), ctypes.byref(written), None)
        if not ok or written.value != len(buf):
            self.close()
            return False
        return True

    def close(self):
        if self.handle:
            try:
                self._k32.CloseHandle(self.handle)
            except Exception:
                pass
        self.handle = None
        self.connected = False


class _XInputGamepad(ctypes.Structure):
    _fields_ = [
        ("buttons", wintypes.WORD),
        ("left_trigger", ctypes.c_ubyte),
        ("right_trigger", ctypes.c_ubyte),
        ("thumb_lx", ctypes.c_short),
        ("thumb_ly", ctypes.c_short),
        ("thumb_rx", ctypes.c_short),
        ("thumb_ry", ctypes.c_short),
    ]


class _XInputState(ctypes.Structure):
    _fields_ = [("packet", wintypes.DWORD), ("gamepad", _XInputGamepad)]


def player_three_gamepad_mask(buttons, left_x):
    mask = 0
    if buttons & 0x0004 or left_x < -14000:
        mask |= KEY_BITS["f"]
    if buttons & 0x0008 or left_x > 14000:
        mask |= KEY_BITS["h"]
    if buttons & 0x1000:
        mask |= KEY_BITS["t"]
    return mask


class WinKeyboardPoller:
    """Direct Windows physical-key poller (immune to Chinese IME / Caps Lock)."""

    def __init__(self):
        self._get_async = None
        if os.name == "nt":
            try:
                u32 = ctypes.WinDLL("user32", use_last_error=True)
                self._get_async = u32.GetAsyncKeyState
                self._get_async.argtypes = [ctypes.c_int]
                self._get_async.restype = ctypes.c_short
            except OSError:
                pass

    def read(self):
        if self._get_async is None:
            return 0
        mask = 0
        for vk, bit in WIN_VK_BITS:
            if self._get_async(vk) & 0x8000:
                mask |= bit
        return mask


class XInputPlayerThree:
    def __init__(self):
        self._get_state = None
        if os.name == "nt":
            try:
                dll = ctypes.WinDLL("xinput1_4.dll", winmode=0x800)
                self._get_state = dll.XInputGetState
                self._get_state.argtypes = [wintypes.DWORD, ctypes.POINTER(_XInputState)]
                self._get_state.restype = wintypes.DWORD
            except OSError:
                pass

    def read(self):
        if self._get_state is not None:
            current = _XInputState()
            for slot in range(4):
                if self._get_state(slot, ctypes.byref(current)) == 0:
                    return player_three_gamepad_mask(current.gamepad.buttons, current.gamepad.thumb_lx)
        return 0


class Preview:
    """Stateful UDP row receiver supporting progressive live updates and complete-frame tracking."""

    def __init__(self):
        self.frame_id = None
        self.rows_mask = 0
        self.total_rows = 0
        self.total_frames = 0
        self.mode = None
        self.width = WIDTH
        self.height = HEIGHT
        self.last_row_at = 0.0
        self.dirty = False
        self.frame_times = deque(maxlen=24)
        self.row_times = deque(maxlen=240)
        if HAS_PIL_NP:
            self.fb = np.zeros((HEIGHT, WIDTH, 3), dtype=np.uint8)
        else:
            self.fb_bytes = bytearray(WIDTH * HEIGHT * 3)

    def reset_buffer(self):
        self.frame_id = None
        self.rows_mask = 0
        self.dirty = True
        if HAS_PIL_NP:
            self.fb = np.zeros((self.height, self.width, 3), dtype=np.uint8)
        else:
            self.fb_bytes = bytearray(self.width * self.height * 3)

    def _decode_row_into_fb(self, row, payload, width, fmt):
        if HAS_PIL_NP:
            raw = np.frombuffer(payload, dtype=np.uint8)
            if fmt == "rgb444":
                b0 = raw[0::3]
                b1 = raw[1::3]
                b2 = raw[2::3]
                out = self.fb[row]
                out[0::2, 0] = (b0 >> 4) * 17
                out[0::2, 1] = (b0 & 0x0F) * 17
                out[0::2, 2] = (b1 >> 4) * 17
                out[1::2, 0] = (b1 & 0x0F) * 17
                out[1::2, 1] = (b2 >> 4) * 17
                out[1::2, 2] = (b2 & 0x0F) * 17
            else:
                out = self.fb[row]
                out[:, 0] = _RED_LUT[raw]
                out[:, 1] = _GRN_LUT[raw]
                out[:, 2] = _BLU_LUT[raw]
        else:
            start = row * width * 3
            if fmt == "rgb444":
                out = bytearray(width * 3)
                j = 0
                for i in range(0, len(payload), 3):
                    b0, b1, b2 = payload[i], payload[i + 1], payload[i + 2]
                    out[j]     = (b0 >> 4) * 17
                    out[j + 1] = (b0 & 0x0F) * 17
                    out[j + 2] = (b1 >> 4) * 17
                    out[j + 3] = (b1 & 0x0F) * 17
                    out[j + 4] = (b2 >> 4) * 17
                    out[j + 5] = (b2 & 0x0F) * 17
                    j += 6
                self.fb_bytes[start:start + width * 3] = out
            else:
                out = bytearray(width * 3)
                out[0::3] = payload.translate(RED332)
                out[1::3] = payload.translate(GREEN332)
                out[2::3] = payload.translate(BLUE332)
                self.fb_bytes[start:start + width * 3] = out

    def receive(self, data):
        if len(data) < HEADER.size:
            return
        signature, frame_id, row, mode = HEADER.unpack_from(data)
        if signature != SIGNATURE or mode not in FORMATS:
            return
        width, height, payload_len, fmt, _ = FORMATS[mode]
        if len(data) != HEADER.size + payload_len or row >= height:
            return

        now = time.monotonic()
        self.total_rows += 1
        self.row_times.append(now)

        if mode != self.mode:
            self.mode = mode
            self.width = width
            self.height = height
            self.frame_id = None
            self.rows_mask = 0
            if HAS_PIL_NP:
                self.fb = np.zeros((height, width, 3), dtype=np.uint8)
            else:
                self.fb_bytes = bytearray(width * height * 3)

        if now - self.last_row_at > 0.6:
            self.frame_id = None
            self.rows_mask = 0

        if frame_id != self.frame_id:
            if self.frame_id is not None and (frame_id - self.frame_id) % 65536 >= 32768:
                return
            self.frame_id = frame_id
            self.rows_mask = 0

        self.last_row_at = now
        self._decode_row_into_fb(row, memoryview(data)[HEADER.size:], width, fmt)
        self.dirty = True

        full_mask = (1 << height) - 1
        if self.rows_mask != full_mask:
            self.rows_mask |= (1 << row)
            if self.rows_mask == full_mask:
                self.total_frames += 1
                self.frame_times.append(now)

    def current_fps(self):
        if len(self.frame_times) < 2:
            return 0.0
        dt = self.frame_times[-1] - self.frame_times[0]
        return (len(self.frame_times) - 1) / dt if dt > 1e-4 else 0.0

    def current_row_rate(self):
        if len(self.row_times) < 2:
            return 0.0
        dt = self.row_times[-1] - self.row_times[0]
        return (len(self.row_times) - 1) / dt if dt > 1e-4 else 0.0


def listen(port=PORT):
    channel = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    channel.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    channel.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    channel.bind(("", port))
    return channel


def check(channel, seconds):
    preview = Preview()
    channel.settimeout(0.2)
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            preview.receive(channel.recv(2048))
        except socket.timeout:
            pass
    mode_txt = FORMATS[preview.mode][4] if preview.mode in FORMATS else "none"
    print(f"rows={preview.total_rows} frames={preview.total_frames} mode={preview.mode} ({mode_txt})")
    return 0 if preview.total_frames else 1


def show(channel, port=PORT, initial_scale=1.5, serial_port=None, enable_serial=True):
    import tkinter as tk

    BG = "#0b0f19"
    PANEL = "#121928"
    PANEL_HI = "#1a243a"
    BORDER = "#263656"
    BORDER_GLOW = "#3d6299"
    FG = "#e8f0ff"
    MUTED = "#8da0c2"
    CYAN = "#4ae0ff"
    GREEN = "#43f08a"
    AMBER = "#ffbe44"
    CORAL = "#ff5e5e"
    GOLD = "#ffd24c"

    preview = Preview()
    channel.setblocking(False)
    uart = UartKeySender(serial_port) if enable_serial else None
    if uart:
        uart.open()

    root = tk.Tk()
    root.title("Nexys A7-100T · 像素协作闯关 · 实机网口监视器")
    root.configure(bg=BG)
    root.resizable(False, False)
    root.deiconify()
    root.lift()
    root.attributes("-topmost", True)
    root.after(400, lambda: root.attributes("-topmost", False))
    root.focus_force()

    state = {
        "scale": initial_scale,
        "filter": "crisp",
        "fullscreen": False,
        "photo": None,
        "last_draw": 0.0,
        "last_uart": 0.0,
        "toast_until": 0.0,
        "key_mask": 0,
    }

    # --- Top Telemetry Header ---
    header = tk.Frame(root, bg=PANEL, highlightthickness=1, highlightbackground=BORDER)
    header.pack(fill="x", padx=12, pady=(10, 6))

    left_hdr = tk.Frame(header, bg=PANEL)
    left_hdr.pack(side="left", padx=12, pady=8)

    dot_canvas = tk.Canvas(left_hdr, width=12, height=12, bg=PANEL, highlightthickness=0)
    dot_canvas.pack(side="left", padx=(0, 8))
    status_dot = dot_canvas.create_oval(2, 2, 10, 10, fill=AMBER, outline="")

    tk.Label(
        left_hdr, text="NEXYS A7-100T", fg=CYAN, bg=PANEL,
        font=("Consolas", 11, "bold")
    ).pack(side="left")
    tk.Label(
        left_hdr, text="  |  三人协作闯关 · 网口实时监视器", fg=FG, bg=PANEL,
        font=("Microsoft YaHei UI", 10, "bold")
    ).pack(side="left")

    right_hdr = tk.Frame(header, bg=PANEL)
    right_hdr.pack(side="right", padx=12, pady=8)

    var_badge = tk.StringVar(value=f"等待连接 UDP :{port}")
    lbl_badge = tk.Label(
        right_hdr, textvariable=var_badge, fg=AMBER, bg="#1d2233",
        font=("Consolas", 9, "bold"), padx=10, pady=3,
        highlightthickness=1, highlightbackground=BORDER
    )
    lbl_badge.pack(side="right")

    var_metrics = tk.StringVar(value="0.0 FPS  ·  0 行/s  ·  0 帧")
    tk.Label(
        right_hdr, textvariable=var_metrics, fg=MUTED, bg=PANEL,
        font=("Consolas", 9)
    ).pack(side="right", padx=(0, 12))

    # --- Control Toolbar ---
    toolbar = tk.Frame(root, bg=BG)
    toolbar.pack(fill="x", padx=12, pady=(0, 6))

    btn_refs = {"scale": {}, "filter": {}}

    def make_btn(parent, text, cmd, accent=CYAN):
        return tk.Button(
            parent, text=text, command=cmd,
            fg=FG, bg=PANEL, activeforeground=BG, activebackground=accent,
            relief="flat", bd=0, padx=10, pady=4, cursor="hand2",
            font=("Microsoft YaHei UI", 9),
            highlightthickness=1, highlightbackground=BORDER
        )

    def refresh_buttons():
        for sc, btn in btn_refs["scale"].items():
            active = abs(state["scale"] - sc) < 1e-3 and not state["fullscreen"]
            btn.configure(bg=BORDER_GLOW if active else PANEL, fg="#ffffff" if active else MUTED)
        for flt, btn in btn_refs["filter"].items():
            active = state["filter"] == flt
            btn.configure(bg=BORDER_GLOW if active else PANEL, fg="#ffffff" if active else MUTED)

    def apply_canvas_size():
        if state["fullscreen"]:
            sw = root.winfo_screenwidth()
            sh = root.winfo_screenheight() - 150
            w = min(sw - 40, int(sh * 4 / 3))
            h = int(w * 3 / 4)
        else:
            w = int(640 * state["scale"])
            h = int(480 * state["scale"])
        screen.configure(width=w, height=h)
        screen.coords(splash_id, w // 2, h // 2)
        preview.dirty = True
        refresh_buttons()

    def set_scale(sc):
        if state["fullscreen"]:
            state["fullscreen"] = False
            root.attributes("-fullscreen", False)
        state["scale"] = sc
        apply_canvas_size()

    def toggle_fullscreen(_event=None):
        state["fullscreen"] = not state["fullscreen"]
        root.attributes("-fullscreen", state["fullscreen"])
        apply_canvas_size()

    def set_filter(flt):
        state["filter"] = flt
        preview.dirty = True
        refresh_buttons()

    var_toast = tk.StringVar(value="")

    def show_toast(msg, secs=3.0):
        var_toast.set(msg)
        state["toast_until"] = time.monotonic() + secs

    def save_screenshot(_event=None):
        if not HAS_PIL_NP or preview.total_rows == 0:
            show_toast("尚未收到开发板画面，无法截图")
            return
        out_dir = pathlib.Path(__file__).resolve().parent / "仿真结果"
        out_dir.mkdir(parents=True, exist_ok=True)
        ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
        out_path = out_dir / f"实板网口截图_{ts}.png"
        img = Image.fromarray(preview.fb, mode="RGB").resize((640, 480), Image.Resampling.NEAREST)
        img.save(out_path)
        show_toast(f"已保存：{out_path.name}")

    def clear_screen():
        preview.reset_buffer()
        show_toast("已清空帧缓冲，等待同步下一帧", 2.0)

    tk.Label(toolbar, text="画面缩放", fg=MUTED, bg=BG, font=("Microsoft YaHei UI", 9)).pack(side="left", padx=(2, 6))
    for sc, label in [(1.0, "1× (640)"), (1.5, "1.5× (960)"), (2.0, "2× (1280)")]:
        b = make_btn(toolbar, label, lambda s=sc: set_scale(s))
        b.pack(side="left", padx=2)
        btn_refs["scale"][sc] = b
    make_btn(toolbar, "全屏 F11", toggle_fullscreen).pack(side="left", padx=(2, 14))

    tk.Label(toolbar, text="显示风格", fg=MUTED, bg=BG, font=("Microsoft YaHei UI", 9)).pack(side="left", padx=(0, 6))
    for flt, label in [("crisp", "像素锐利"), ("smooth", "平滑去块"), ("crt", "CRT 扫描线")]:
        b = make_btn(toolbar, label, lambda f=flt: set_filter(f))
        b.pack(side="left", padx=2)
        btn_refs["filter"][flt] = b

    make_btn(toolbar, "清屏重同步", clear_screen, accent=AMBER).pack(side="right", padx=(4, 0))
    make_btn(toolbar, "📸 截图 F12", save_screenshot, accent=GREEN).pack(side="right", padx=2)

    # --- Arcade Screen Bezel ---
    bezel = tk.Frame(root, bg="#070a12", padx=4, pady=4, highlightthickness=2, highlightbackground=BORDER_GLOW)
    bezel.pack(padx=12, pady=2)

    init_w, init_h = int(640 * initial_scale), int(480 * initial_scale)
    screen = tk.Canvas(bezel, width=init_w, height=init_h, bg="#060911", highlightthickness=0)
    screen.pack()
    screen_image = screen.create_image(0, 0, anchor="nw")
    splash_id = screen.create_text(
        init_w // 2, init_h // 2,
        text=f"正在监听开发板网口 UDP 端口 {port} ...\n\n请确认 Nexys A7 已烧录 ethernet_preview.bit 并直连网线",
        fill=MUTED, font=("Microsoft YaHei UI", 12), justify="center"
    )

    # --- Bottom Controls Legend & Live Key Feedback ---
    footer = tk.Frame(root, bg=PANEL, highlightthickness=1, highlightbackground=BORDER)
    footer.pack(fill="x", padx=12, pady=(6, 10))

    keys_row = tk.Frame(footer, bg=PANEL)
    keys_row.pack(side="left", padx=12, pady=7)

    key_widgets = {}

    def add_key_group(dot_color, tag, keys):
        pill = tk.Frame(keys_row, bg=PANEL_HI, highlightthickness=1, highlightbackground=BORDER)
        pill.pack(side="left", padx=(0, 8))
        tk.Label(pill, text="■", fg=dot_color, bg=PANEL_HI, font=("Consolas", 9)).pack(side="left", padx=(6, 2), pady=2)
        tk.Label(pill, text=tag, fg=FG, bg=PANEL_HI, font=("Consolas", 9, "bold")).pack(side="left", padx=(0, 4), pady=2)
        for ch in keys:
            lbl = tk.Label(pill, text=ch.upper(), fg=MUTED, bg=PANEL, font=("Consolas", 9, "bold"), padx=4, pady=1)
            lbl.pack(side="left", padx=1, pady=2)
            key_widgets[ch.lower()] = (lbl, dot_color)
        tk.Frame(pill, width=4, bg=PANEL_HI).pack(side="left")

    add_key_group(CORAL, "P1", ["A", "D", "W"])
    add_key_group(CYAN, "P2", ["J", "L", "I"])
    add_key_group(GOLD, "P3", ["F", "H", "T"])
    add_key_group(GREEN, "SYS", ["R", "M", "P"])

    var_uart = tk.StringVar(
        value=f"⌨ {uart.port_name} 键控在线" if (uart and uart.connected) else "⌨ 串口未连接"
    )
    lbl_uart = tk.Label(
        keys_row, textvariable=var_uart,
        fg=GREEN if (uart and uart.connected) else MUTED, bg=PANEL,
        font=("Microsoft YaHei UI", 8, "bold")
    )
    lbl_uart.pack(side="left", padx=(4, 0))

    tk.Label(
        footer, textvariable=var_toast, fg=GREEN, bg=PANEL,
        font=("Microsoft YaHei UI", 9)
    ).pack(side="right", padx=12)

    def update_key_lights():
        mask = state["key_mask"]
        for ch, bit in KEY_BITS.items():
            lbl, col = key_widgets[ch]
            if mask & bit:
                lbl.configure(bg=col, fg="#080c14")
            else:
                lbl.configure(bg=PANEL, fg=MUTED)

    held_keys = set()
    gamepad = XInputPlayerThree()
    win_keys = WinKeyboardPoller()
    gamepad_mask = 0
    win_key_mask = 0

    def update_keys():
        new_mask = gamepad_mask | win_key_mask
        for key in held_keys:
            new_mask |= KEY_BITS[KEY_ALIASES.get(key, key)]
        if new_mask == state["key_mask"]:
            return
        state["key_mask"] = new_mask
        update_key_lights()
        if uart and uart.connected:
            uart.send_mask(new_mask)
            state["last_uart"] = time.monotonic()

    def on_key_event(event, pressed):
        key = (event.keysym or "").lower()
        if KEY_ALIASES.get(key, key) not in KEY_BITS:
            return None
        if pressed:
            held_keys.add(key)
        else:
            held_keys.discard(key)
        update_keys()
        return "break"

    def on_focus_out(_event):
        nonlocal gamepad_mask, win_key_mask
        gamepad_mask = 0
        win_key_mask = 0
        held_keys.clear()
        update_keys()

    root.bind("<KeyPress>", lambda event: on_key_event(event, True))
    root.bind("<KeyRelease>", lambda event: on_key_event(event, False))
    root.bind("<FocusOut>", on_focus_out)
    screen.bind("<Button-1>", lambda _event: root.focus_set())
    root.bind("<F11>", toggle_fullscreen)
    root.bind("<F12>", save_screenshot)
    root.bind("<Control-s>", save_screenshot)
    root.bind("<Escape>", lambda _e: toggle_fullscreen() if state["fullscreen"] else None)
    refresh_buttons()

    def render_canvas():
        cw = int(screen["width"])
        ch = int(screen["height"])
        if HAS_PIL_NP:
            img = Image.fromarray(preview.fb, mode="RGB")
            if state["filter"] == "smooth":
                img = img.resize((cw, ch), Image.Resampling.BICUBIC)
            else:
                img = img.resize((cw, ch), Image.Resampling.NEAREST)
            if state["filter"] == "crt":
                arr = np.array(img, dtype=np.uint8)
                arr[1::2] = (arr[1::2].astype(np.uint16) * 204 >> 8).astype(np.uint8)
                img = Image.fromarray(arr, mode="RGB")
            photo = ImageTk.PhotoImage(img)
        else:
            hdr = f"P6\n{preview.width} {preview.height}\n255\n".encode("ascii")
            photo = tk.PhotoImage(data=hdr + preview.fb_bytes, format="PPM").zoom(
                max(1, cw // preview.width), max(1, ch // preview.height)
            )
        state["photo"] = photo
        screen.itemconfigure(screen_image, image=photo)
        screen.itemconfigure(splash_id, state="hidden")

    def poll():
        nonlocal gamepad_mask, win_key_mask
        focused = root.focus_get() is not None
        pad = gamepad.read() if focused else 0
        wk = win_keys.read() if focused else 0
        if pad != gamepad_mask or wk != win_key_mask:
            gamepad_mask = pad
            win_key_mask = wk
            update_keys()
        for _ in range(2500):
            try:
                preview.receive(channel.recv(2048))
            except BlockingIOError:
                break

        now = time.monotonic()
        if uart and not uart.connected and now - state.get("last_uart_retry", 0) >= 1:
            state["last_uart_retry"] = now
            if uart.open():
                var_uart.set(f"⌨ {uart.port_name} 键控在线")
                lbl_uart.configure(fg=GREEN)

        if uart and uart.connected and (now - state["last_uart"] >= 0.04):
            if uart.send_mask(state["key_mask"]):
                state["last_uart"] = now
            else:
                var_uart.set("⌨ 串口已断开")
                lbl_uart.configure(fg=AMBER)

        if state["toast_until"] and now > state["toast_until"]:
            var_toast.set("")
            state["toast_until"] = 0.0

        live = preview.last_row_at > 0 and (now - preview.last_row_at) < 1.2
        if live and preview.dirty and (now - state["last_draw"] >= 1 / 35):
            render_canvas()
            preview.dirty = False
            state["last_draw"] = now

        if live and preview.mode in FORMATS:
            mode_label = FORMATS[preview.mode][4]
            is_hd = preview.mode in (2, 3)
            dot_color = GREEN if is_hd else (CYAN if preview.mode == 0 else AMBER)
            dot_canvas.itemconfigure(status_dot, fill=dot_color)
            lbl_badge.configure(fg=dot_color)
            var_badge.set(f"LIVE · {mode_label}")
            var_metrics.set(
                f"{preview.current_fps():4.1f} FPS  ·  {preview.current_row_rate():5.0f} 行/s  ·  {preview.total_frames} 帧"
            )
        else:
            dot_canvas.itemconfigure(status_dot, fill=AMBER if int(now * 2) % 2 else "#4b3b1e")
            lbl_badge.configure(fg=AMBER)
            var_badge.set(f"等待开发板画面 · UDP :{port}")

        root.after(8, poll)

    def on_close():
        if uart:
            uart.send_mask(0)
            uart.close()
        root.destroy()

    root.protocol("WM_DELETE_WINDOW", on_close)
    root.update_idletasks()
    print(f"PREVIEW_READY hwnd={root.winfo_id()} uart={uart.port_name if (uart and uart.connected) else 'NONE'}", flush=True)
    poll()
    root.mainloop()


def show_vga_controls(serial_port):
    import tkinter as tk

    background = "#111821"
    foreground = "#eaf0f6"
    muted = "#a9b7c7"
    active = "#48dca3"
    uart = UartKeySender(serial_port)
    keyboard = WinKeyboardPoller()
    gamepad = XInputPlayerThree()

    root = tk.Tk()
    root.title("Nexys A7 · VGA 输入转发")
    root.configure(bg=background)
    root.resizable(False, False)
    root.attributes("-topmost", True)
    root.lift()
    root.focus_force()
    root.after(400, lambda: root.attributes("-topmost", False))

    board = tk.Frame(root, bg=background, padx=22, pady=16)
    board.pack()
    tk.Label(
        board, text="VGA 输入转发", font=("Microsoft YaHei UI", 17, "bold"),
        fg=foreground, bg=background, anchor="w"
    ).pack(fill="x")
    tk.Label(
        board, text="键盘和手柄接笔记本，操作时让此窗口保持焦点。",
        font=("Microsoft YaHei UI", 10), fg=muted, bg=background, anchor="w"
    ).pack(fill="x", pady=(3, 9))
    status = tk.Label(
        board, text="", font=("Microsoft YaHei UI", 10, "bold"),
        fg=active, bg=background, anchor="w"
    )
    status.pack(fill="x", pady=(0, 10))

    lamps = {}
    for player, keys, hint in (
        ("P1", "adw", ""),
        ("P2", "jli", "也可用 ←  →  ↑"),
        ("P3", "fht", "XInput 手柄：方向 / A 跳跃"),
        ("SYS", "rmp", "R 重开/清键 · M 开关音乐 · P 暂停"),
    ):
        row = tk.Frame(board, bg=background)
        row.pack(fill="x", pady=2)
        tk.Label(row, text=player, fg=foreground, bg=background,
                 font=("Consolas", 12, "bold")).pack(side="left", padx=(0, 12))
        for key in keys:
            lamp = tk.Label(row, text=key.upper(), width=3, fg=muted, bg="#223044",
                            font=("Consolas", 12, "bold"))
            lamp.pack(side="left", padx=(0, 4))
            lamps[key] = lamp
        tk.Label(row, text=hint, fg=muted, bg=background,
                 font=("Microsoft YaHei UI", 9)).pack(side="left", padx=(7, 0))

    port = serial_port or "USB 串口"
    previous_mask = 0
    next_send = 0.0
    next_retry = 0.0
    previous_status = None

    def poll():
        nonlocal previous_mask, next_send, next_retry, previous_status
        now = time.monotonic()
        focused = root.focus_get() is not None
        mask = (keyboard.read() | gamepad.read()) if focused else 0
        if not uart.connected and now >= next_retry:
            next_retry = now + 1
            if uart.open():
                next_send = 0
        if uart.connected and (mask != previous_mask or now >= next_send):
            uart.send_mask(mask)
            next_send = now + 0.04
        if mask != previous_mask:
            for key, lamp in lamps.items():
                pressed = bool(mask & KEY_BITS[key])
                lamp.configure(bg=active if pressed else "#223044",
                               fg=background if pressed else muted)
            previous_mask = mask
        connection_status = (uart.connected, focused)
        if connection_status != previous_status:
            if uart.connected:
                suffix = "可操作" if focused else "点击此窗口继续操作"
                status.configure(text=f"{uart.port_name} 已连接 · {suffix}", fg=active)
            else:
                status.configure(text=f"{port} 未连接 · 正在重试", fg="#ffbf73")
            previous_status = connection_status
        root.after(8, poll)

    def close():
        uart.send_mask(0)
        uart.close()
        root.destroy()

    root.protocol("WM_DELETE_WINDOW", close)
    poll()
    root.update_idletasks()
    print(f"VGA_CONTROLS_READY hwnd={root.winfo_id()} uart={uart.port_name if uart.connected else 'NONE'}", flush=True)
    root.mainloop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", type=float, metavar="SECONDS", help="count received rows and frames")
    parser.add_argument("--port", type=int, default=PORT, help=f"UDP port (default {PORT})")
    parser.add_argument("--scale", type=float, default=1.0, help="initial window scale (default 1.0 -> 640x480, fits full footer)")
    parser.add_argument("--serial", type=str, default=None, help="explicit COM port for PC keyboard UART (e.g. COM12)")
    parser.add_argument("--no-serial", action="store_true", help="disable PC keyboard UART bridge")
    parser.add_argument("--vga-controls", action="store_true", help="forward controls over USB-UART without opening a UDP socket")
    args = parser.parse_args()
    if args.vga_controls:
        if args.check is not None or args.no_serial:
            parser.error("--vga-controls requires USB-UART and cannot be combined with --check")
        show_vga_controls(args.serial)
        return 0
    with listen(args.port) as channel:
        if args.check is not None:
            return check(channel, args.check)
        show(channel, port=args.port, initial_scale=args.scale, serial_port=args.serial, enable_serial=not args.no_serial)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
