// Compiled by smoke.ps1 in Windows PowerShell. Never send input to a foreign window.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public sealed class ClickTarget : Form {
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point p);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after,
        [MarshalAs(UnmanagedType.LPWStr)] string cls, IntPtr name);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern uint SendInput(uint count, INPUT[] events, int size);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int l,t,r,b; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT {
        public uint type;
        public MOUSEINPUT mouse;
    }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT {
        public int dx,dy;
        public uint data,flags,time;
        public IntPtr extra;
    }
    readonly Point original;
    readonly Rectangle screen;
    readonly IntPtr dpi;
    int down, up, drag, right, release, wheel;

    public ClickTarget() {
        dpi = SetThreadDpiAwarenessContext(new IntPtr(-4));
        original = Cursor.Position;
        screen = Screen.PrimaryScreen.Bounds;
        StartPosition = FormStartPosition.Manual;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        BackColor = Color.FromArgb(35,85,135);
        int n = Math.Min(760, Math.Min(screen.Width,screen.Height)-32);
        Bounds = new Rectangle((screen.Width-n)/2,(screen.Height-n)/2,n,n);
    }
    public void StartProbe() {
        Show();
        Cursor.Position = new Point(screen.Width/2,screen.Height/2);
        Pump(100);
    }
    public void FinishProbe() {
        Dispose();
        Cursor.Position = original;
        if (dpi != IntPtr.Zero) SetThreadDpiAwarenessContext(dpi);
    }
    static void Pump(int ms) {
        var clock = Stopwatch.StartNew();
        do { Application.DoEvents(); Thread.Sleep(8); } while (clock.ElapsedMilliseconds < ms);
    }
    protected override void WndProc(ref Message m) {
        switch (m.Msg) {
            case 0x201: down++; break;
            case 0x202: up++; break;
            case 0x200: if ((m.WParam.ToInt64() & 1)!=0) drag++; break;
            case 0x204: right++; break;
            case 0x205: release++; break;
            case 0x20a: wheel++; break;
        }
        base.WndProc(ref m);
    }
    Rectangle Glass(int pid, Point p) {
        IntPtr h = IntPtr.Zero;
        while ((h=FindWindowExW(IntPtr.Zero,h,"DoxieGlass",IntPtr.Zero))!=IntPtr.Zero) {
            uint owner;
            RECT r;
            GetWindowThreadProcessId(h,out owner);
            if (owner!=pid || !IsWindowVisible(h) || !GetWindowRect(h,out r)) continue;
            var rect = Rectangle.FromLTRB(r.l,r.t,r.r,r.b);
            if (!rect.Contains(p)) continue;
            // The receiver itself must never cover the overlay.
            for (var above=GetWindow(Handle,3); above!=IntPtr.Zero; above=GetWindow(above,3))
                if (above==h) return rect;
        }
        return Rectangle.Empty;
    }
    void Hit(int pid, Point p) {
        var hit = WindowFromPoint(p);
        if (!Bounds.Contains(p) || Glass(pid,p).IsEmpty || hit!=Handle)
            throw new Exception(String.Format("At {0} WindowFromPoint={1}, expected {2} under glass",p,hit,Handle));
    }
    static INPUT Mouse(uint flags, int dx=0, uint data=0) {
        return new INPUT {mouse=new MOUSEINPUT {flags=flags,dx=dx,data=data}};
    }
    void Exercise(int pid, Point p, string label) {
        Cursor.Position = p;
        Hit(pid,p);
        Hit(pid,new Point(p.X-8,p.Y));
        down=up=drag=right=release=wheel=0;
        var input = new INPUT[] {
            Mouse(2), Mouse(1,-4), Mouse(4),
            Mouse(8), Mouse(16), Mouse(0x800,0,120)
        };
        if (Cursor.Position!=p || WindowFromPoint(p)!=Handle ||
            SendInput((uint)input.Length,input,Marshal.SizeOf(typeof(INPUT)))!=input.Length)
            throw new Exception("Input interrupted");
        Pump(260);
        Console.WriteLine("{0} {1} WindowFromPoint={2} left={3}/{4} drag={5} right={6}/{7} wheel={8}",
            label,p,Handle,down,up,drag,right,release,wheel);
        if (down!=1 || up!=1 || drag<1 || right!=1 || release!=1 || wheel!=1)
            throw new Exception("Missing mouse messages");
    }
    public void Verify(int pid) {
        Point center = new Point(screen.Width/2,screen.Height/2);
        Cursor.Position = center;
        Pump(1100);
        Hit(pid,center);
        // Sample the composed desktop, not a render target or a print of the form.
        Rectangle area = Rectangle.Intersect(Bounds,Glass(pid,center));
        area.Inflate(-16,-16);
        int background=0,white=0,ink=0;
        Point pet=Point.Empty;
        Point clear=Point.Empty;
        using (var image = new Bitmap(area.Width,area.Height)) {
            using (var g = Graphics.FromImage(image))
                g.CopyFromScreen(area.Location,Point.Empty,area.Size);
            for (int y=0;y<area.Height;y+=2)
            for (int x=0;x<area.Width;x+=2) {
                var c=image.GetPixel(x,y);
                if (c.ToArgb()==BackColor.ToArgb()) {
                    background++;
                    if (background==100) clear=new Point(area.X+x,area.Y+y);
                }
                if (c.R>240 && c.G>240 && c.B>240) white++;
                if (c.R<85 && c.G<75 && c.B<95) {
                    ink++;
                    if (ink==50) pet=new Point(area.X+x,area.Y+y);
                }
            }
        }
        Console.WriteLine("Desktop samples: backdrop={0}, white={1}, ink={2}",background,white,ink);
        if (background<area.Width*area.Height/6 || white<10 || ink<50)
            throw new Exception("Missing transparent background, outline or pet");
        Exercise(pid,pet,"pet");
        Exercise(pid,center,"center");
        Exercise(pid,clear,"transparent");
        Location = new Point(screen.Right-Width,screen.Bottom-Height);
        Point corner = new Point(screen.Right-32,screen.Bottom-16);
        Cursor.Position = corner;
        for (int i=0;i<60 && Glass(pid,corner).IsEmpty;i++) Pump(100);
        Exercise(pid,corner,"bottom-right");
        Hide();
    }
}
