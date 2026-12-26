"""Non-invasive Win32 desktop checks. Requires Python 3.10+ and pywin32."""
import ctypes as ct
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import time
import threading
import traceback
import uuid

import win32api as api
import win32con as con
import win32event
import win32gui as gui
import win32process as proc
import win32service

u = ct.windll.user32
u.SetThreadDpiAwarenessContext(ct.c_void_p(-4))
EXE = Path(sys.argv[1]).resolve(strict=True)
ROOT = Path(__file__).resolve().parent
STYLE = 0x080800A8  # noactivate, layered, toolwindow, transparent, topmost


class GuiInfo(ct.Structure):
    _fields_ = [("size", ct.c_uint), ("flags", ct.c_uint)] + [
        (field, ct.c_void_p) for field in "active focus capture menu move caret".split()
    ] + [("rect", ct.c_long * 4)]


def snapshot(tid):
    info = GuiInfo(ct.sizeof(GuiInfo))
    assert u.GetGUIThreadInfo(tid, ct.byref(info)), "GUI thread unavailable"
    return gui.GetForegroundWindow(), info.active, info.focus, info.caret


def cursors():
    import win32ui
    images = []
    screen = gui.GetDC(0)
    try:
        src = win32ui.CreateDCFromHandle(screen)
        for kind in (con.IDC_ARROW, con.IDC_HAND, con.IDC_IBEAM):
            dc = src.CreateCompatibleDC()
            bitmap = win32ui.CreateBitmap()
            bitmap.CreateCompatibleBitmap(src, 96, 96)
            dc.SelectObject(bitmap)
            dc.FillSolidRect((0, 0, 96, 96), 0xABCDEF)
            gui.DrawIconEx(dc.GetSafeHdc(), 0, 0, gui.LoadCursor(0, kind), 96, 96, 0, 0, 3)
            images.append(bitmap.GetBitmapBits(True))
            dc.DeleteDC()
            gui.DeleteObject(bitmap.GetHandle())
    finally:
        gui.ReleaseDC(0, screen)
    return images


def icons():
    module = api.LoadLibraryEx(str(EXE), 0, 2)
    try:
        group = api.LoadResource(module, 14, 101)
        assert struct.unpack_from("<HHH", group) == (0, 1, 5)
        sizes = set()
        for i in range(5):
            w, h, _, _, _, _, length, rid = struct.unpack_from("<BBBBHHIH", group, 6 + i * 14)
            size = w or 256
            png = api.LoadResource(module, 3, rid)
            assert w == h and len(png) == length
            assert png == (ROOT / "icon_13" / f"icon_13_{size}.png").read_bytes()
            sizes.add(size)
        assert sizes == {16, 24, 32, 48, 256}
    finally:
        api.FreeLibrary(module)
    print("PASS PE group 101 matches all five #13 PNGs")


def owned(name, pid):
    h = gui.FindWindow(name, None)
    return h if h and proc.GetWindowThreadProcessId(h)[1] == pid else 0


def grid(h, pid, below, edit):
    z = []
    gui.EnumWindows(lambda window, _: z.append(window), None)
    assert z.index(h) < z.index(below), "overlay below application"
    l, t, r, b = gui.GetWindowRect(h)
    points = [(l + (r-l-1)*i//16, t + (b-t-1)*j//16)
              for i in range(17) for j in range(17)]
    if edit:
        points.extend([(100, 180), (480, 180), (850, 180)])
        assert all(gui.WindowFromPoint(pt) == edit for pt in points[-3:])
    else:
        points.append((u.GetSystemMetrics(0)//2, u.GetSystemMetrics(1)//2))
        l, t, r, b = gui.GetWindowRect(gui.FindWindow("Shell_TrayWnd", None))
        points.append(((l+r)//2, (t+b)//2))
    prop = owned("DoxieProp", pid)
    assert prop and gui.IsWindowVisible(prop)
    l, t, r, b = gui.GetWindowRect(prop)
    points.append(((l+r)//2, (t+b)//2))
    for pt in points:
        target = gui.WindowFromPoint(pt)
        assert target and proc.GetWindowThreadProcessId(target)[1] != pid, pt
    return len(points)


def fixture(root):
    # An additional atlas even in the standalone Windows PR.
    pack = root / "Doxie/Characters/probe"
    pack.mkdir(parents=True)
    (pack / "atlas.png").write_bytes((ROOT / "icon_13/icon_13_48.png").read_bytes())
    label = dict(en="Probe", zh="Probe")
    data = dict(schema_version=1, id="probe", group="probe", group_label=label,
                group_order=1, order=1, name=label, kind="anime2d", scale=1,
                ground_anchor_y=0.9, cursor_prop=dict(kind="badge"),
                anime2d=dict(atlas="atlas.png", tile_width=48, tile_height=48, cols=1,
                             rows=1, facing_default="right", outline_width_scale=1,
                             states=dict(idle=dict(frames=[0], fps=4, loop=True))))
    (pack / "character.json").write_text(json.dumps(data))


def run(root, private=False, kill=False):
    counts = {6: 0, 8: 0, 26: 0, 31: 0}
    def observe(h, msg, w, l):
        if msg in counts:
            counts[msg] += 1
        return gui.DefWindowProc(h, msg, w, l)

    cls = gui.WNDCLASS()
    cls.lpszClassName = "DoxieTest" + uuid.uuid4().hex
    cls.lpfnWndProc = observe
    gui.RegisterClass(cls)
    tid = edit = 0
    if private:
        assert not gui.FindWindow("Shell_TrayWnd", None) and not gui.GetForegroundWindow()
        tid = api.GetCurrentThreadId()
        target = gui.CreateWindow(cls.lpszClassName, "Editor", con.WS_POPUP | con.WS_VISIBLE,
                                  0, 0, u.GetSystemMetrics(0), u.GetSystemMetrics(1), 0, 0, 0, None)
        edit = gui.CreateWindow("EDIT", "", con.WS_VISIBLE | con.WS_CHILD | con.ES_AUTOHSCROLL,
                                0, 0, 1000, 480, target, 0, 0, None)
        gui.SetFocus(edit)
        def monitor(h, msg, w, l):
            if msg in counts:
                counts[msg] += 1
            return gui.CallWindowProc(original, h, msg, w, l)
        original = gui.SetWindowLong(edit, con.GWL_WNDPROC, monitor)
        # Queue-local state only. No SendInput, global keyboard hooks or desktop switch.
        keys = (ct.c_ubyte * 256)()
        keys[con.VK_RMENU] = keys[con.VK_MENU] = 128
        assert u.SetKeyboardState(keys)
        fixture(root)
    else:
        target = gui.CreateWindowEx(0x08000080, cls.lpszClassName, "", con.WS_POPUP,
                                    0, 0, 0, 0, 0, 0, 0, None)
        native = cursors()
    gui.PumpWaitingMessages()
    expected = snapshot(tid)
    if private:
        assert expected[1:] == (target, edit, edit), expected
    else:
        assert expected[0] and expected[2], "Need an existing focused foreground window"
    counts = dict.fromkeys(counts, 0)
    env = dict(os.environ, APPDATA=str(root), DOXIE_TRACE="1")
    if private:
        env["DOXIE_REPLAY"] = "1"
    (root / "Doxie").mkdir(exist_ok=True)
    (root / "Doxie/settings.json").write_text('{"mute_paw":true,"mute_bark":true}')
    log = root / "trace.log"
    samples = hits = frames = held = 0
    text = ""
    seen = set()
    menu_requested = menu_seen = False
    candidate = None
    with log.open("wb") as out:
        start = time.monotonic()
        pet = subprocess.Popen([EXE], cwd=EXE.parent, env=env, stderr=out)
        try:
            ready = None
            while True:
                gui.PumpWaitingMessages()
                now = time.monotonic()
                assert pet.poll() is None, (pet.returncode, log.read_bytes()[-500:])
                actual = snapshot(tid)
                assert actual == expected, (expected, actual)
                samples += 1
                if private:
                    assert api.GetKeyState(con.VK_RMENU) < 0, "right Alt interrupted"
                    held += 1
                    if len(text) < 100 and now-start > len(text)*0.05:
                        text += chr(65 + len(text) % 26)
                        gui.SendMessage(edit, con.WM_CHAR, ord(text[-1]), 1)
                        assert gui.GetWindowText(edit) == text
                host = owned("DoxieHost", pet.pid)
                glass = owned("DoxieGlass", pet.pid)
                prop = owned("DoxieProp", pet.pid)
                if ready:
                    assert glass in seen and gui.IsWindowVisible(glass), "glass recreated or hidden"
                if private and menu_requested and not menu_seen and owned("#32768", pet.pid):
                    gui.PostMessage(host, con.WM_CANCELMODE, 0, 0)
                    menu_seen = True
                if glass and gui.IsWindowVisible(glass) and prop:
                    if not ready:
                        ready = now
                    if private:
                        if not candidate:
                            # A later topmost popup must stay above the moving pet.
                            candidate = gui.CreateWindowEx(0x08000088, "STATIC", "Candidate",
                                con.WS_POPUP, 5, 5, 40, 15, 0, 0, 0, None)
                            gui.ShowWindow(candidate, con.SW_SHOWNOACTIVATE)
                        if now-ready > 4.5 and not menu_requested:
                            gui.PostMessage(host, con.WM_APP + 1, 1, con.WM_RBUTTONUP)
                            menu_requested = True
                    for h in (host, glass, prop):
                        assert gui.GetWindowLong(h, -20) & STYLE == STYLE
                        assert u.GetClassLongPtrW(h, -34) and u.GetClassLongPtrW(h, -14)
                    _, alpha, flags = gui.GetLayeredWindowAttributes(glass)
                    assert alpha == 255 and flags & 2
                    if frames % 60 == 0:
                        if candidate:
                            z = []
                            gui.EnumWindows(lambda h, _: z.append(h), None)
                            assert z.index(candidate) < min(z.index(glass), z.index(prop))
                        hits += grid(glass, pet.pid, target if private else expected[0], edit)
                        if not private:
                            assert native == cursors()
                    frames += 1
                    seen.add(glass)
                    if now-ready >= (0.8 if kill else 6):
                        break
                elif ready:
                    raise AssertionError("lost overlay")
                assert now-start < 25, "startup or render timeout"
                time.sleep(0.005)
            if kill:
                pet.kill()
            else:
                gui.PostMessage(host, con.WM_CLOSE, 0, 0)
            until = time.monotonic() + 6
            while pet.poll() is None:
                gui.PumpWaitingMessages()
                assert snapshot(tid) == expected
                assert time.monotonic() < until
                time.sleep(0.005)
            assert bool(pet.returncode) == kill
        finally:
            if pet.poll() is None:
                pet.kill()
            pet.wait()
    gui.PumpWaitingMessages()
    assert snapshot(tid) == expected
    assert not any(counts.values()), counts
    assert not any(owned(cls, pet.pid) for cls in ("DoxieGlass", "DoxieProp", "DoxieHost"))
    trace = log.read_text(errors="replace")
    drawn = re.findall(r"frame alpha=(\S+) mask=(\d+) x=(\S+) character=(\S+)", trace)
    assert drawn and all(float(f[0]) == 1 for f in drawn), trace[-300:]
    assert "mouse input sink=true" in trace and "Layered fallback" not in trace and hits and frames > 10
    if private:
        assert len(text) == 100 and gui.GetWindowText(edit) == text and held > 500
        assert {f[1] for f in drawn} >= {"0", "1", "2"}
        assert len({f[2] for f in drawn}) > 3 and len({f[3] for f in drawn}) >= 2
        assert len(seen) == 1 and menu_seen
        gui.DestroyWindow(candidate)
        print(f"PASS Edit focus/caret, text={len(text)}, thread-local VK_RMENU={held}, hover/drag/switch/menu/candidate")
    else:
        assert native == cursors()
    gui.DestroyWindow(target)
    print(f"PASS {('kill' if kill else 'close')} samples={samples} messages={counts} "
          f"topmost/through={hits} alpha=1x{len(drawn)} layer=255x{frames}")


def isolated(root):
    # Never switch to this desktop. On a non-input desktop foreground is NULL;
    # check actual foreground separately on the interactive desktop.
    name = "Doxie-" + uuid.uuid4().hex
    desktop = win32service.CreateDesktop(name, 0, 0xF01FF, None)
    si = proc.STARTUPINFO()
    si.lpDesktop = name
    cmd = subprocess.list2cmdline([sys.executable, __file__, str(EXE), str(root)])
    child, _, _, _ = proc.CreateProcess(sys.executable, cmd, None, None, False,
                                        con.CREATE_NO_WINDOW, None, None, si)
    try:
        assert win32event.WaitForSingleObject(child, 45000) == 0, "private desktop timed out"
        print((root / "result").read_text(), end="")
        assert proc.GetExitCodeProcess(child) == 0
    finally:
        desktop.CloseDesktop()


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Assertions must be enabled")
    if len(sys.argv) == 3:
        folder = Path(sys.argv[2])
        with (folder / "result").open("w") as output:
            sys.stdout = output
            try:
                run(folder, private=True)
            except BaseException:
                traceback.print_exc(file=output)
                sys.exit(1)
    else:
        assert not gui.FindWindow("DoxieHost", None), "Close the existing Doxie first"
        icons()
        guard = subprocess.Popen([EXE, "--cursor-guard", str(os.getpid()), "--handshake"],
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        timeout = threading.Timer(8, guard.kill)
        timeout.start()
        try:
            assert guard.stdout.readline().strip() == b"ready"
            guard.communicate(b"disarm", timeout=5)
        finally:
            timeout.cancel()
            if guard.poll() is None:
                guard.kill()
                guard.wait()
        assert guard.returncode == 0
        print("PASS legacy guard handshake and disarm")
        with tempfile.TemporaryDirectory() as tmp:
            isolated(Path(tmp))
        for forced in (False, True):
            with tempfile.TemporaryDirectory() as tmp:
                run(Path(tmp), kill=forced)
