// Real input for checking BUGS! on Windows: the mouse, a finger on a touch screen, and the
// screen's size. Loaded by check.ps1 with Add-Type, so it keeps to C# 5 for Windows PowerShell.
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class BugsInput
{
    [DllImport("user32.dll")]
    static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")]
    static extern void mouse_event(uint flags, int dx, int dy, int data, UIntPtr extra);
    const uint LeftDown = 0x02, LeftUp = 0x04, Wheel = 0x0800;

    public static void Click(int x, int y)
    {
        SetCursorPos(x, y);
        Thread.Sleep(120);
        mouse_event(LeftDown, 0, 0, 0, UIntPtr.Zero);
        Thread.Sleep(70);
        mouse_event(LeftUp, 0, 0, 0, UIntPtr.Zero);
    }

    // Moves the pointer without pressing, as a hover.
    public static void Move(int x, int y)
    {
        SetCursorPos(x - 3, y - 3);
        Thread.Sleep(60);
        SetCursorPos(x, y);
        Thread.Sleep(200);
    }

    public static void Drag(int x1, int y1, int x2, int y2, int steps)
    {
        SetCursorPos(x1, y1);
        Thread.Sleep(120);
        mouse_event(LeftDown, 0, 0, 0, UIntPtr.Zero);
        Thread.Sleep(80);
        for (int i = 1; i <= steps; i++) {
            SetCursorPos(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps);
            Thread.Sleep(20);
        }
        Thread.Sleep(80);
        mouse_event(LeftUp, 0, 0, 0, UIntPtr.Zero);
    }

    // As a hand drags a file: press, hold a moment, start moving slowly, then carry it over. The
    // moves are real mouse input, which Windows' drag and drop follows.
    const uint MoveFlag = 0x0001, AbsoluteFlag = 0x8000;
    static void MoveTo(int x, int y)
    {
        int w = GetSystemMetrics(0), h = GetSystemMetrics(1);
        mouse_event(MoveFlag | AbsoluteFlag, x * 65535 / Math.Max(1, w - 1), y * 65535 / Math.Max(1, h - 1), 0, UIntPtr.Zero);
    }
    public static void DragSlowly(int x1, int y1, int x2, int y2)
    {
        SetCursorPos(x1, y1);
        MoveTo(x1, y1);
        Thread.Sleep(300);
        mouse_event(LeftDown, 0, 0, 0, UIntPtr.Zero);
        Thread.Sleep(400);
        for (int i = 1; i <= 10; i++) {
            MoveTo(x1 + i, y1 + i);
            Thread.Sleep(40);
        }
        for (int i = 1; i <= 80; i++) {
            MoveTo(x1 + 10 + (x2 - x1 - 10) * i / 80, y1 + 10 + (y2 - y1 - 10) * i / 80);
            Thread.Sleep(25);
        }
        for (int i = 0; i < 6; i++) {
            MoveTo(x2 + (i % 2), y2);
            Thread.Sleep(100);
        }
        mouse_event(LeftUp, 0, 0, 0, UIntPtr.Zero);
    }

    public static void Scroll(int x, int y, int clicks)
    {
        SetCursorPos(x, y);
        Thread.Sleep(100);
        mouse_event(Wheel, 0, 0, 120 * clicks, UIntPtr.Zero);
    }

    // The screen: Levi's laptop is 1920 x 1080.
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    static extern int ChangeDisplaySettings(ref DEVMODE devMode, int flags);

    // 0 when it worked.
    public static int SetResolution(int width, int height)
    {
        DEVMODE mode = new DEVMODE();
        mode.dmSize = (short) Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, -1, ref mode))
            return -100;
        mode.dmPelsWidth = width;
        mode.dmPelsHeight = height;
        mode.dmFields = 0x80000 | 0x100000;
        // CDS_UPDATEREGISTRY, so it stays.
        return ChangeDisplaySettings(ref mode, 1);
    }

    [DllImport("user32.dll")]
    static extern int GetSystemMetrics(int index);
    // SM_DIGITIZER and SM_MAXIMUMTOUCHES: what Windows says about touch.
    public static string TouchInfo()
    {
        return "digitizer 0x" + GetSystemMetrics(94).ToString("X") + " touches " + GetSystemMetrics(95);
    }

    public static string ScreenSize()
    {
        return GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
    }

    public static string Modes()
    {
        System.Text.StringBuilder text = new System.Text.StringBuilder();
        DEVMODE mode = new DEVMODE();
        mode.dmSize = (short) Marshal.SizeOf(typeof(DEVMODE));
        for (int i = 0; EnumDisplaySettings(null, i, ref mode) && i < 400; i++)
            text.Append(mode.dmPelsWidth + "x" + mode.dmPelsHeight + "@" + mode.dmBitsPerPel + " ");
        return text.ToString();
    }

    // Top-level windows, with the process that owns each.
    delegate bool EnumProc(IntPtr hwnd, IntPtr data);
    [DllImport("user32.dll")]
    static extern bool EnumWindows(EnumProc proc, IntPtr data);
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetWindowText(IntPtr hwnd, System.Text.StringBuilder text, int max);
    [DllImport("user32.dll")]
    static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")]
    static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    public static string Windows()
    {
        System.Text.StringBuilder all = new System.Text.StringBuilder();
        EnumWindows(delegate (IntPtr hwnd, IntPtr data) {
            if (!IsWindowVisible(hwnd))
                return true;
            uint pid;
            GetWindowThreadProcessId(hwnd, out pid);
            System.Text.StringBuilder title = new System.Text.StringBuilder(256);
            GetWindowText(hwnd, title, 256);
            RECT r;
            GetWindowRect(hwnd, out r);
            all.Append(pid + " '" + title + "' " + r.left + "," + r.top + "," + r.right + "," + r.bottom + "\n");
            return true;
        }, IntPtr.Zero);
        return all.ToString();
    }

    // The title-bar menu, where Bugs mode adds its item.
    [DllImport("user32.dll")]
    static extern IntPtr GetSystemMenu(IntPtr hwnd, bool revert);
    [DllImport("user32.dll")]
    static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetMenuString(IntPtr menu, uint item, System.Text.StringBuilder text, int max, uint flags);
    [DllImport("user32.dll")]
    static extern uint GetMenuItemID(IntPtr menu, int pos);
    [DllImport("user32.dll")]
    static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")]
    static extern bool SetForegroundWindow(IntPtr hwnd);

    public static string SystemMenu(IntPtr hwnd)
    {
        IntPtr menu = GetSystemMenu(hwnd, false);
        if (menu == IntPtr.Zero)
            return "";
        System.Text.StringBuilder all = new System.Text.StringBuilder();
        int count = GetMenuItemCount(menu);
        for (int i = 0; i < count; i++) {
            System.Text.StringBuilder text = new System.Text.StringBuilder(256);
            GetMenuString(menu, (uint) i, text, 256, 0x400);
            all.Append(GetMenuItemID(menu, i).ToString("X") + "=" + text + "|");
        }
        return all.ToString();
    }

    public static bool SysCommand(IntPtr hwnd, int id)
    {
        return PostMessage(hwnd, 0x0112, new IntPtr(id), IntPtr.Zero);
    }

    public static bool Front(IntPtr hwnd)
    {
        return SetForegroundWindow(hwnd);
    }

    // A finger, as on Levi's touch screen.
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int x; public int y; }
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int left; public int top; public int right; public int bottom; }
    [StructLayout(LayoutKind.Sequential)]
    public struct POINTER_INFO
    {
        public int pointerType;
        public uint pointerId;
        public uint frameId;
        public uint pointerFlags;
        public IntPtr sourceDevice;
        public IntPtr hwndTarget;
        public POINT ptPixelLocation;
        public POINT ptHimetricLocation;
        public POINT ptPixelLocationRaw;
        public POINT ptHimetricLocationRaw;
        public uint dwTime;
        public uint historyCount;
        public int inputData;
        public uint dwKeyStates;
        public ulong performanceCount;
        public int buttonChangeType;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct POINTER_TOUCH_INFO
    {
        public POINTER_INFO pointerInfo;
        public uint touchFlags;
        public uint touchMask;
        public RECT rcContact;
        public RECT rcContactRaw;
        public uint orientation;
        public uint pressure;
    }
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool InitializeTouchInjection(uint maxCount, uint mode);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool InjectTouchInput(uint count, [In] POINTER_TOUCH_INFO[] contacts);

    const uint InRange = 0x2, InContact = 0x4, Down = 0x10000, Update = 0x20000, Up = 0x40000;
    static bool s_touchReady;
    public static int LastError;

    public static bool TouchReady()
    {
        if (!s_touchReady) {
            s_touchReady = InitializeTouchInjection(1, 1);
            if (!s_touchReady)
                LastError = Marshal.GetLastWin32Error();
        }
        return s_touchReady;
    }

    static bool Touch(int x, int y, uint flags)
    {
        POINTER_TOUCH_INFO contact = new POINTER_TOUCH_INFO();
        contact.pointerInfo.pointerType = 2; // PT_TOUCH
        contact.pointerInfo.pointerId = 0;
        contact.pointerInfo.pointerFlags = flags;
        contact.pointerInfo.ptPixelLocation.x = x;
        contact.pointerInfo.ptPixelLocation.y = y;
        contact.touchMask = 0x1 | 0x2 | 0x4;
        contact.orientation = 90;
        contact.pressure = 32000;
        contact.rcContact.left = x - 4;
        contact.rcContact.right = x + 4;
        contact.rcContact.top = y - 4;
        contact.rcContact.bottom = y + 4;
        bool ok = InjectTouchInput(1, new POINTER_TOUCH_INFO[] { contact });
        if (!ok)
            LastError = Marshal.GetLastWin32Error();
        return ok;
    }

    public static bool TouchTap(int x, int y)
    {
        if (!TouchReady())
            return false;
        if (!Touch(x, y, Down | InRange | InContact))
            return false;
        // A real finger reports a few frames while down.
        for (int i = 0; i < 4; i++) {
            Thread.Sleep(20);
            Touch(x, y, Update | InRange | InContact);
        }
        Thread.Sleep(20);
        return Touch(x, y, Up);
    }

    // As TouchTap, with no frames between down and up.
    public static bool TouchTapQuick(int x, int y)
    {
        if (!TouchReady())
            return false;
        if (!Touch(x, y, Down | InRange | InContact))
            return false;
        Thread.Sleep(90);
        return Touch(x, y, Up);
    }

    public static bool TouchDrag(int x1, int y1, int x2, int y2, int steps)
    {
        if (!TouchReady())
            return false;
        if (!Touch(x1, y1, Down | InRange | InContact))
            return false;
        Thread.Sleep(60);
        for (int i = 1; i <= steps; i++) {
            Touch(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps, Update | InRange | InContact);
            Thread.Sleep(16);
        }
        Thread.Sleep(60);
        return Touch(x2, y2, Up);
    }
}
