# ---- Run as Administrator (needed to trim other processes) ----
# When compiled with ps2exe use -requireAdmin instead ($PSCommandPath is empty there)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and $PSCommandPath) {
    Start-Process powershell -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# C# types stay loaded for the whole PowerShell window. If an older version of this script
# already ran in this window, the new types cannot be added: ask for a fresh window.
$staleUi  = ('RoundPanel' -as [type]) -and -not ('DarkSelect' -as [type])
$staleMem = ('MemTools' -as [type]) -and -not ([MemTools].GetMethod('DarkTitle'))
if ($staleUi -or $staleMem) {
    [void][System.Windows.Forms.MessageBox]::Show("An older version of Memory Cleaner was already loaded in this PowerShell window.`n`nClose this window and run the script again from a new one.", "Memory Cleaner", 'OK', 'Information')
    exit
}

# ---- Native helpers ----
if (-not ('MemTools' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public class MemTools {
    [StructLayout(LayoutKind.Sequential)]
    public struct MEMORYSTATUSEX {
        public uint dwLength; public uint dwMemoryLoad;
        public ulong ullTotalPhys; public ulong ullAvailPhys;
        public ulong ullTotalPageFile; public ulong ullAvailPageFile;
        public ulong ullTotalVirtual; public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX s);
    [DllImport("psapi.dll")] static extern bool EmptyWorkingSet(IntPtr hProcess);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);

    // returns { total physical, available physical, memory load % }
    public static ulong[] Mem() {
        MEMORYSTATUSEX s = new MEMORYSTATUSEX();
        s.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        GlobalMemoryStatusEx(ref s);
        return new ulong[] { s.ullTotalPhys, s.ullAvailPhys, s.dwMemoryLoad };
    }
    public static bool Trim(int pid) {
        IntPtr h = OpenProcess(0x0400 | 0x0100, false, pid); // QUERY_INFORMATION | SET_QUOTA
        if (h == IntPtr.Zero) return false;
        try { return EmptyWorkingSet(h); } finally { CloseHandle(h); }
    }
    // dark title bar (Windows 10 1903+ / Windows 11); colors are COLORREF 0x00BBGGRR
    public static void DarkTitle(IntPtr h, int captionColor) {
        try {
            int on = 1;
            DwmSetWindowAttribute(h, 20, ref on, 4);
            DwmSetWindowAttribute(h, 19, ref on, 4);
            int cap = captionColor;
            DwmSetWindowAttribute(h, 35, ref cap, 4);
            int txt = 0x00FFFFFF;
            DwmSetWindowAttribute(h, 36, ref txt, 4);
        } catch (Exception) { }
    }
}
'@
}

# ---- Custom anti-aliased controls ----
if (-not ('RoundPanel' -as [type])) {
Add-Type -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing') -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public static class Gfx {
    public static GraphicsPath Round(RectangleF r, float radius) {
        GraphicsPath p = new GraphicsPath();
        float rad = Math.Min(radius, Math.Min(r.Width, r.Height) / 2f);
        if (rad < 1f) { p.AddRectangle(r); return p; }
        float d = rad * 2f;
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }
}

public class RoundPanel : Panel {
    public int Radius = 14;
    public RoundPanel() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (GraphicsPath p = Gfx.Round(new RectangleF(0, 0, Width - 1, Height - 1), Radius))
        using (SolidBrush b = new SolidBrush(BackColor)) { g.FillPath(b, p); }
    }
}

public class RoundButton : Button {
    public Color NormalColor = Color.FromArgb(144, 202, 249);
    public Color HoverColor = Color.FromArgb(171, 214, 251);
    public Color PressColor = Color.FromArgb(118, 183, 238);
    public Color DisabledColor = Color.FromArgb(66, 70, 78);
    public Color DisabledText = Color.FromArgb(135, 139, 147);
    private bool hover;
    private bool pressed;
    public RoundButton() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
        Cursor = Cursors.Hand;
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; pressed = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { pressed = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { pressed = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : Color.Black);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Color c = !Enabled ? DisabledColor : (pressed ? PressColor : (hover ? HoverColor : NormalColor));
        using (GraphicsPath p = Gfx.Round(new RectangleF(0, 0, Width - 1, Height - 1), Height / 2f))
        using (SolidBrush b = new SolidBrush(c)) { g.FillPath(b, p); }
        TextRenderer.DrawText(g, Text, Font, ClientRectangle, Enabled ? ForeColor : DisabledText,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
    }
}

public class RoundBar : Control {
    private int v;
    public Color TrackColor = Color.FromArgb(62, 62, 66);
    public Color FillColor = Color.FromArgb(52, 211, 153);
    public int Value {
        get { return v; }
        set { v = Math.Max(0, Math.Min(100, value)); Invalidate(); }
    }
    public RoundBar() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        float r = Height / 2f;
        using (GraphicsPath p = Gfx.Round(new RectangleF(0, 0, Width - 1, Height - 1), r))
        using (SolidBrush b = new SolidBrush(TrackColor)) { g.FillPath(b, p); }
        float fw = (Width - 1) * v / 100f;
        if (fw > 1f) {
            using (GraphicsPath p2 = Gfx.Round(new RectangleF(0, 0, fw, Height - 1), r))
            using (SolidBrush b2 = new SolidBrush(FillColor)) { g.FillPath(b2, p2); }
        }
    }
}

// Thin dark scrollbar that drives a DataGridView by row index
public class DarkScroll : Control {
    private int total = 1;
    private int page = 1;
    private int max = 0;
    private int val = 0;
    private bool drag;
    private bool hot;
    private float dragOff;
    public Color LaneColor = Color.FromArgb(26, 26, 28);
    public Color ThumbColor = Color.FromArgb(92, 100, 116);
    public Color ThumbHot = Color.FromArgb(138, 148, 166);
    public event EventHandler ValueChanged;
    public int Value { get { return val; } }
    public bool Dragging { get { return drag; } }

    public DarkScroll() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
    }
    public void Configure(int totalRows, int pageRows, int first) {
        total = Math.Max(1, totalRows);
        page = Math.Max(1, pageRows);
        max = Math.Max(0, total - page);
        val = Math.Max(0, Math.Min(max, first));
        Invalidate();
    }
    private RectangleF Thumb() {
        float pad = 2f;
        float h = Height - pad * 2f;
        float th = Math.Max(Math.Min(h, 30f), h * page / (float)total);
        if (th > h) th = h;
        float y = pad + ((max > 0) ? (h - th) * val / (float)max : 0f);
        float w = Math.Max(4f, Width * 0.5f);
        return new RectangleF((Width - w) / 2f, y, w, th);
    }
    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.Clear(LaneColor);
        if (max <= 0) return;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        RectangleF t = Thumb();
        using (GraphicsPath p = Gfx.Round(t, t.Width / 2f))
        using (SolidBrush b = new SolidBrush((hot || drag) ? ThumbHot : ThumbColor)) { g.FillPath(b, p); }
    }
    private void Raise() { if (ValueChanged != null) ValueChanged(this, EventArgs.Empty); }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (max <= 0 || e.Button != MouseButtons.Left) return;
        RectangleF t = Thumb();
        if (e.Y >= t.Top && e.Y <= t.Bottom) {
            drag = true;
            dragOff = e.Y - t.Top;
        } else {
            int nv = val + (e.Y < t.Top ? -page : page);
            nv = Math.Max(0, Math.Min(max, nv));
            if (nv != val) { val = nv; Raise(); }
        }
        Invalidate();
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (drag) {
            float pad = 2f;
            float h = Height - pad * 2f;
            RectangleF t = Thumb();
            float range = h - t.Height;
            int nv = (range > 0f) ? (int)Math.Round((e.Y - dragOff - pad) / range * max) : 0;
            nv = Math.Max(0, Math.Min(max, nv));
            if (nv != val) { val = nv; Invalidate(); Raise(); }
        } else {
            bool hh = max > 0 && Thumb().Contains(e.X, e.Y);
            if (hh != hot) { hot = hh; Invalidate(); }
        }
    }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
}

public class DarkMenuColors : ProfessionalColorTable {
    private static readonly Color bg = Color.FromArgb(40, 44, 52);
    private static readonly Color hi = Color.FromArgb(62, 69, 84);
    private static readonly Color bd = Color.FromArgb(76, 82, 96);
    public override Color ToolStripDropDownBackground { get { return bg; } }
    public override Color ImageMarginGradientBegin { get { return bg; } }
    public override Color ImageMarginGradientMiddle { get { return bg; } }
    public override Color ImageMarginGradientEnd { get { return bg; } }
    public override Color MenuBorder { get { return bd; } }
    public override Color MenuItemBorder { get { return hi; } }
    public override Color MenuItemSelected { get { return hi; } }
    public override Color MenuItemSelectedGradientBegin { get { return hi; } }
    public override Color MenuItemSelectedGradientEnd { get { return hi; } }
    public override Color MenuItemPressedGradientBegin { get { return hi; } }
    public override Color MenuItemPressedGradientMiddle { get { return hi; } }
    public override Color MenuItemPressedGradientEnd { get { return hi; } }
    public override Color SeparatorDark { get { return bd; } }
    public override Color SeparatorLight { get { return bd; } }
}

// Dark rounded drop-down (replaces the white ComboBox)
public class DarkSelect : Control {
    private string[] items = new string[0];
    private int sel = 0;
    private bool hot;
    private ContextMenuStrip menu;
    public event EventHandler SelectedIndexChanged;
    public Color BoxColor = Color.FromArgb(44, 48, 58);
    public Color HotColor = Color.FromArgb(56, 61, 74);
    public Color BorderColor = Color.FromArgb(76, 82, 96);
    public Color AccentColor = Color.FromArgb(52, 211, 153);
    public int Radius = 8;

    public DarkSelect() {
        SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint | ControlStyles.Selectable, true);
        TabStop = true;
        Cursor = Cursors.Hand;
    }
    public string[] Items {
        get { return items; }
        set { items = value ?? new string[0]; if (sel >= items.Length) sel = 0; Invalidate(); }
    }
    public int SelectedIndex {
        get { return sel; }
        set {
            if (value < 0 || value >= items.Length || value == sel) return;
            sel = value;
            Invalidate();
            if (SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty);
        }
    }
    public string SelectedItem { get { return (sel >= 0 && sel < items.Length) ? items[sel] : ""; } }

    protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnClick(EventArgs e) { base.OnClick(e); ShowMenu(); }
    protected override void OnKeyDown(KeyEventArgs e) {
        base.OnKeyDown(e);
        if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter || e.KeyCode == Keys.F4) { ShowMenu(); e.Handled = true; }
    }

    private void ShowMenu() {
        if (menu != null) { menu.Dispose(); }
        menu = new ContextMenuStrip();
        ToolStripProfessionalRenderer rd = new ToolStripProfessionalRenderer(new DarkMenuColors());
        rd.RoundedEdges = false;
        menu.Renderer = rd;
        menu.ShowImageMargin = false;
        menu.ShowCheckMargin = false;
        menu.BackColor = Color.FromArgb(40, 44, 52);
        menu.ForeColor = Color.White;
        menu.Font = Font;
        menu.MinimumSize = new Size(Width, 0);
        for (int i = 0; i < items.Length; i++) {
            ToolStripMenuItem mi = new ToolStripMenuItem(items[i]);
            mi.Tag = i;
            mi.Padding = new Padding(6, 5, 6, 5);
            mi.ForeColor = (i == sel) ? AccentColor : Color.White;
            mi.Click += OnItemClick;
            menu.Items.Add(mi);
        }
        menu.Show(this, new Point(0, Height + 2));
    }
    private void OnItemClick(object sender, EventArgs e) {
        ToolStripItem it = (ToolStripItem)sender;
        SelectedIndex = (int)it.Tag;
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.Clear(Parent != null ? Parent.BackColor : BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        RectangleF r = new RectangleF(0.5f, 0.5f, Width - 2, Height - 2);
        using (GraphicsPath p = Gfx.Round(r, Radius))
        using (SolidBrush b = new SolidBrush(hot ? HotColor : BoxColor))
        using (Pen pen = new Pen(Focused ? AccentColor : BorderColor, 1f)) {
            g.FillPath(b, p);
            g.DrawPath(pen, p);
        }
        int rightPad = (int)(Height * 0.9f);
        Rectangle tr = new Rectangle(12, 0, Math.Max(10, Width - 12 - rightPad), Height);
        TextRenderer.DrawText(g, SelectedItem, Font, tr, ForeColor,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine);
        float cx = Width - Height * 0.5f;
        float cy = Height / 2f;
        float s = Height * 0.12f;
        using (Pen cp = new Pen(ForeColor, 1.6f)) {
            cp.StartCap = LineCap.Round;
            cp.EndCap = LineCap.Round;
            g.DrawLines(cp, new PointF[] {
                new PointF(cx - s * 1.4f, cy - s * 0.6f),
                new PointF(cx, cy + s * 0.8f),
                new PointF(cx + s * 1.4f, cy - s * 0.6f) });
        }
    }
}
'@
}

# ---- Errors: show a message + write a log instead of failing silently ----
$script:errorShown = $false
function Write-ErrorLog($err) {
    try {
        $msg = ($err | Out-String)
        $log = Join-Path $env:TEMP 'MemoryCleaner_error.log'
        Add-Content -Path $log -Value ("[{0}] {1}" -f (Get-Date), $msg)
        if (-not $script:errorShown) {
            $script:errorShown = $true
            [void][System.Windows.Forms.MessageBox]::Show("Something went wrong:`n`n$msg`nLog file: $log", "Memory Cleaner", 'OK', 'Error')
        }
    } catch {}
}
trap { Write-ErrorLog $_; break }

# crisp text on high-DPI screens (must run before the first window is created)
[void][MemTools]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

$bullet = [char]0x2022
$script:loading = $false
$script:cleaning = $false
$script:lastClean = ""
$script:unchecked = @{}      # titles the user unchecked (everything else is checked by default, like Lenovo)
$script:groupIds = @{}       # title -> process ids
$script:infoCache = @{}      # process name -> title + icon
$minSizeMB = 1               # hide apps smaller than this
$sizeBoost = 1.4             # default window size = design size x 1.4 (limited to the screen)

# installed RAM (16 GB instead of the 15.4 GB "visible" value)
$cap = (Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum
if ($cap) { $script:installedGB = [math]::Round($cap / 1GB) }
else { $script:installedGB = [math]::Ceiling(([MemTools]::Mem())[0] / 1GB) }

# width of the native scrollbar we hide behind the clip panel
$script:sbW = [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth + 4

# ---- Colors ----
$cBg      = [System.Drawing.Color]::FromArgb(0, 0, 0)
$cCard    = [System.Drawing.Color]::FromArgb(33, 33, 35)
$cHeader  = [System.Drawing.Color]::FromArgb(26, 26, 28)
$cRow     = [System.Drawing.Color]::FromArgb(52, 59, 71)
$cLine    = [System.Drawing.Color]::FromArgb(36, 41, 51)
$cMuted   = [System.Drawing.Color]::FromArgb(190, 190, 195)

# ---- Main window (resizable, maximizable) ----
$form = New-Object System.Windows.Forms.Form
$form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$form.Text = "GeOrGe Adel - Memory Cleaner"
$form.FormBorderStyle = "Sizable"
$form.MaximizeBox = $true
$form.MinimizeBox = $true
$form.ClientSize = New-Object System.Drawing.Size(725, 700)
$form.MinimumSize = New-Object System.Drawing.Size(745, 600)
$form.StartPosition = "CenterScreen"
$form.BackColor = $cBg
$form.ForeColor = [System.Drawing.Color]::White
try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Get-Process -Id $PID).Path) } catch {}

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "GA  >  Memory cleaner"
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12)
$lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(138, 180, 248)
$lblTitle.Location = New-Object System.Drawing.Point(20, 15)
$lblTitle.AutoSize = $true
$form.Controls.Add($lblTitle)

# ---- Memory card ----
$panelMem = New-Object RoundPanel
$panelMem.Radius = 14
$panelMem.BackColor = $cCard
$panelMem.Location = New-Object System.Drawing.Point(20, 45)
$panelMem.Size = New-Object System.Drawing.Size(685, 90)
$panelMem.Anchor = "Top,Left,Right"
$form.Controls.Add($panelMem)

$lblMemUsageHeader = New-Object System.Windows.Forms.Label
$lblMemUsageHeader.Text = "Memory usage"
$lblMemUsageHeader.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10.5)
$lblMemUsageHeader.Location = New-Object System.Drawing.Point(18, 12)
$lblMemUsageHeader.AutoSize = $true
$panelMem.Controls.Add($lblMemUsageHeader)

$lblMemPercent = New-Object System.Windows.Forms.Label
$lblMemPercent.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10.5)
$lblMemPercent.AutoSize = $false
$lblMemPercent.TextAlign = "TopRight"
$lblMemPercent.Size = New-Object System.Drawing.Size(80, 24)
$lblMemPercent.Location = New-Object System.Drawing.Point(587, 12)
$lblMemPercent.Anchor = "Top,Right"
$panelMem.Controls.Add($lblMemPercent)

$bar = New-Object RoundBar
$bar.Location = New-Object System.Drawing.Point(18, 42)
$bar.Size = New-Object System.Drawing.Size(649, 12)
$bar.Anchor = "Top,Left,Right"
$panelMem.Controls.Add($bar)

$lblMemDetails = New-Object System.Windows.Forms.Label
$lblMemDetails.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblMemDetails.ForeColor = $cMuted
$lblMemDetails.Location = New-Object System.Drawing.Point(18, 64)
$lblMemDetails.AutoSize = $true
$panelMem.Controls.Add($lblMemDetails)

# ---- Options row (table layout: radios | spacer | Auto refresh | Auto cleaner) ----
$rbAppsOnly = New-Object System.Windows.Forms.RadioButton
$rbAppsOnly.Text = "Applications Only"
$rbAppsOnly.AutoSize = $true
$rbAppsOnly.Checked = $true
$rbAppsOnly.ForeColor = [System.Drawing.Color]::White
$rbAppsOnly.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$rbAppsOnly.Margin = New-Object System.Windows.Forms.Padding(0, 0, 18, 0)

$rbWithSystem = New-Object System.Windows.Forms.RadioButton
$rbWithSystem.Text = "With System Apps"
$rbWithSystem.AutoSize = $true
$rbWithSystem.ForeColor = [System.Drawing.Color]::White
$rbWithSystem.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$rbWithSystem.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 0)

$flowRadios = New-Object System.Windows.Forms.FlowLayoutPanel
$flowRadios.AutoSize = $true
$flowRadios.WrapContents = $false
$flowRadios.FlowDirection = "LeftToRight"
$flowRadios.Anchor = "Left"
$flowRadios.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 0)
$flowRadios.Controls.Add($rbAppsOnly)
$flowRadios.Controls.Add($rbWithSystem)

function New-OptionLabel($text) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.AutoSize = $true
    $l.ForeColor = [System.Drawing.Color]::LightGray
    $l.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $l.Anchor = "Left"
    $l.Margin = New-Object System.Windows.Forms.Padding(18, 0, 8, 0)
    return $l
}
function New-Select($w, [string[]]$items) {
    $c = New-Object DarkSelect
    $c.Size = New-Object System.Drawing.Size($w, 32)
    $c.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $c.ForeColor = [System.Drawing.Color]::White
    $c.Items = $items
    $c.Anchor = "Left"
    $c.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 0)
    return $c
}

$lblRefresh = New-OptionLabel "Auto refresh:"
$cmbRefresh = New-Select 150 @("Off (Manual)", "Every 2 Seconds", "Every 5 Seconds", "Every 10 Seconds")
$lblAutoClean = New-OptionLabel "Auto cleaner:"
$cmbClean = New-Select 130 @("Off", "1 minute", "2 minutes", "5 minutes", "10 minutes", "15 minutes", "30 minutes")
$cmbRefresh.SelectedIndex = 3  # Default: every 10 seconds
$cmbClean.SelectedIndex = 3    # Default: every 5 minutes

$opt = New-Object System.Windows.Forms.TableLayoutPanel
$opt.Location = New-Object System.Drawing.Point(20, 142)
$opt.Size = New-Object System.Drawing.Size(685, 38)
$opt.Anchor = "Top,Left,Right"
$opt.ColumnCount = 6
$opt.RowCount = 1
[void]$opt.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))
[void]$opt.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::AutoSize)))
[void]$opt.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100)))
foreach ($i in 1..4) { [void]$opt.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::AutoSize))) }
$opt.Controls.Add($flowRadios, 0, 0)
$opt.Controls.Add($lblRefresh, 2, 0)
$opt.Controls.Add($cmbRefresh, 3, 0)
$opt.Controls.Add($lblAutoClean, 4, 0)
$opt.Controls.Add($cmbClean, 5, 0)
$form.Controls.Add($opt)

# ---- Applications card (grid + footer) ----
$card = New-Object RoundPanel
$card.Radius = 14
$card.BackColor = $cCard
$card.Location = New-Object System.Drawing.Point(20, 190)
$card.Size = New-Object System.Drawing.Size(685, 490)
$card.Anchor = "Top,Bottom,Left,Right"
$form.Controls.Add($card)

$lblApps = New-Object System.Windows.Forms.Label
$lblApps.Text = "Applications"
$lblApps.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 11)
$lblApps.Location = New-Object System.Drawing.Point(20, 14)
$lblApps.AutoSize = $true
$card.Controls.Add($lblApps)

# the grid sits inside a clip panel; its native (white) scrollbar is pushed outside the clip area
$clip = New-Object System.Windows.Forms.Panel
$clip.Location = New-Object System.Drawing.Point(0, 52)
$clip.Size = New-Object System.Drawing.Size(673, 374)
$clip.Anchor = "Top,Bottom,Left,Right"
$clip.BackColor = $cRow
$card.Controls.Add($clip)

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(0, 0)
$grid.Size = New-Object System.Drawing.Size((673 + $script:sbW), 374)
$grid.Anchor = "Top,Left"
$grid.BackgroundColor = $cRow
$grid.BorderStyle = "None"
$grid.CellBorderStyle = "SingleHorizontal"
$grid.GridColor = $cLine
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersBorderStyle = "None"
$grid.ColumnHeadersHeightSizeMode = "DisableResizing"
$grid.ColumnHeadersHeight = 42
$grid.ColumnHeadersDefaultCellStyle.BackColor = $cHeader
$grid.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::White
$grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $cHeader
$grid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$grid.DefaultCellStyle.BackColor = $cRow
$grid.DefaultCellStyle.ForeColor = [System.Drawing.Color]::White
$grid.DefaultCellStyle.SelectionBackColor = $cRow
$grid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
$grid.DefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$grid.RowHeadersVisible = $false
$grid.SelectionMode = "FullRowSelect"
$grid.AllowUserToAddRows = $false
$grid.AllowUserToResizeRows = $false
$grid.AllowUserToResizeColumns = $false
$grid.RowTemplate.Height = 44
$grid.AutoSizeColumnsMode = "Fill"
$clip.Controls.Add($grid)

# custom dark scrollbar (lane on the right side of the list)
$sbar = New-Object DarkScroll
$sbar.Location = New-Object System.Drawing.Point(673, 52)
$sbar.Size = New-Object System.Drawing.Size(12, 374)
$sbar.Anchor = "Top,Bottom,Right"
$card.Controls.Add($sbar)

$colChk = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
$colChk.HeaderText = ""
$colChk.AutoSizeMode = "None"
$colChk.Width = 50
$colChk.SortMode = "NotSortable"
[void]$grid.Columns.Add($colChk)

$colIcon = New-Object System.Windows.Forms.DataGridViewImageColumn
$colIcon.HeaderText = ""
$colIcon.AutoSizeMode = "None"
$colIcon.Width = 40
$colIcon.ImageLayout = "Zoom"
$colIcon.ReadOnly = $true
$colIcon.SortMode = "NotSortable"
[void]$grid.Columns.Add($colIcon)

$colName = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colName.HeaderText = "Name"
$colName.FillWeight = 300
$colName.ReadOnly = $true
$colName.SortMode = "NotSortable"
[void]$grid.Columns.Add($colName)

$colPct = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colPct.HeaderText = "Percentage"
$colPct.FillWeight = 80
$colPct.ReadOnly = $true
$colPct.SortMode = "NotSortable"
[void]$grid.Columns.Add($colPct)

$colMB = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colMB.HeaderText = "Size"
$colMB.FillWeight = 80
$colMB.ReadOnly = $true
$colMB.SortMode = "NotSortable"
[void]$grid.Columns.Add($colMB)

$chkSelectAll = New-Object System.Windows.Forms.CheckBox
$chkSelectAll.Text = "Select All"
$chkSelectAll.Location = New-Object System.Drawing.Point(20, 438)
$chkSelectAll.AutoSize = $true
$chkSelectAll.ForeColor = [System.Drawing.Color]::LightGray
$chkSelectAll.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$chkSelectAll.Anchor = "Bottom,Left"
$card.Controls.Add($chkSelectAll)

$lblSummary = New-Object System.Windows.Forms.Label
$lblSummary.Text = "0 of 0 selected $bullet 0 MB total"
$lblSummary.Location = New-Object System.Drawing.Point(125, 440)
$lblSummary.AutoSize = $true
$lblSummary.ForeColor = $cMuted
$lblSummary.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblSummary.Anchor = "Bottom,Left"
$card.Controls.Add($lblSummary)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = ""
$lblStatus.Location = New-Object System.Drawing.Point(20, 464)
$lblStatus.AutoSize = $true
$lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(120, 200, 170)
$lblStatus.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
$lblStatus.Anchor = "Bottom,Left"
$card.Controls.Add($lblStatus)

$btnClean = New-Object RoundButton
$btnClean.Text = "Clean"
$btnClean.Size = New-Object System.Drawing.Size(120, 38)
$btnClean.Location = New-Object System.Drawing.Point(545, 436)
$btnClean.ForeColor = [System.Drawing.Color]::FromArgb(13, 27, 42)
$btnClean.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10.5)
$btnClean.Anchor = "Bottom,Right"
$card.Controls.Add($btnClean)

# ---- Timers ----
$refreshTimer = New-Object System.Windows.Forms.Timer
$cleanTimer = New-Object System.Windows.Forms.Timer

# ---- System tray (minimize -> tray icon, like Lenovo Vantage / other utilities) ----
$script:lastState = [System.Windows.Forms.FormWindowState]::Normal
$script:trayHintShown = $false

$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$trayRenderer = New-Object System.Windows.Forms.ToolStripProfessionalRenderer((New-Object DarkMenuColors))
$trayRenderer.RoundedEdges = $false
$trayMenu.Renderer = $trayRenderer
$trayMenu.ShowImageMargin = $false
$trayMenu.BackColor = [System.Drawing.Color]::FromArgb(40, 44, 52)
$trayMenu.ForeColor = [System.Drawing.Color]::White
$trayMenu.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$miOpen  = $trayMenu.Items.Add("Open")
$miClean = $trayMenu.Items.Add("Clean now")
[void]$trayMenu.Items.Add("-")
$miExit  = $trayMenu.Items.Add("Exit")
foreach ($it in @($miOpen, $miClean, $miExit)) { $it.Padding = New-Object System.Windows.Forms.Padding(6, 5, 6, 5) }

$tray = New-Object System.Windows.Forms.NotifyIcon
$trayIcon = $form.Icon
if (-not $trayIcon) { $trayIcon = [System.Drawing.SystemIcons]::Application }
$tray.Icon = $trayIcon
$tray.Text = "GA Memory Cleaner"
$tray.ContextMenuStrip = $trayMenu
$tray.Visible = $false

function Restore-Window {
    $tray.Visible = $false
    $form.ShowInTaskbar = $true
    $form.Show()
    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $form.BringToFront()
    $form.Activate()
}

# ---- Logic ----
function Sync-Scrollbar {
    try {
        if ($sbar.Dragging) { return }
        $total = $grid.Rows.Count
        $page = [math]::Max(1, $grid.DisplayedRowCount($false))
        $first = $grid.FirstDisplayedScrollingRowIndex
        if ($first -lt 0) { $first = 0 }
        $sbar.Configure($total, $page, $first)
    } catch {}
}

function Get-AppInfo($proc) {
    $key = $proc.Name
    if ($script:infoCache.ContainsKey($key)) { return $script:infoCache[$key] }

    $title = $proc.Name
    $icon = $null
    $path = $null
    try {
        $path = $proc.Path
        if ($path) {
            # Same source Lenovo uses: the exe's "File description" (Google Chrome, Windows Explorer, ...)
            $desc = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription
            if ($desc -and $desc.Trim()) { $title = $desc.Trim() }
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($path).ToBitmap()
        }
    } catch {}
    if (-not $icon) { $icon = [System.Drawing.SystemIcons]::Application.ToBitmap() }

    $info = [PSCustomObject]@{ Title = $title; Icon = $icon }
    if ($path) { $script:infoCache[$key] = $info }   # only cache when the path was readable
    return $info
}

function Update-Status {
    $parts = @()
    if ($script:lastClean) { $parts += $script:lastClean }
    if ($cleanTimer.Enabled) { $parts += "Auto cleaner: every $($cleanTimer.Interval / 60000) min" }
    $lblStatus.Text = ($parts -join "   |   ")
}

function Update-Summary {
    $selectedCount = 0
    $selectedMB = 0
    $totalCount = $grid.Rows.Count
    foreach ($row in $grid.Rows) {
        if ($row.Cells[0].Value -eq $true) {
            $selectedCount++
            $selectedMB += [int](([string]$row.Cells[4].Value) -replace '[^\d]', '')
        }
    }
    $lblSummary.Text = "$selectedCount of $totalCount selected $bullet $selectedMB MB total"
    $btnClean.Enabled = ($selectedCount -gt 0)

    $prev = $script:loading
    $script:loading = $true
    $chkSelectAll.Checked = ($totalCount -gt 0 -and $selectedCount -eq $totalCount)
    $script:loading = $prev
}

function Refresh-MemoryData {
    try { Refresh-MemoryDataCore } catch { $script:loading = $false; Write-ErrorLog $_ }
}

function Refresh-MemoryDataCore {
    $script:loading = $true

    # remember what the user unchecked (new apps are checked by default, like Lenovo)
    foreach ($row in $grid.Rows) {
        $n = [string]$row.Cells[2].Value
        if ($row.Cells[0].Value -eq $true) { $script:unchecked.Remove($n) } else { $script:unchecked[$n] = $true }
    }
    $scrollIdx = $grid.FirstDisplayedScrollingRowIndex

    # ---- memory card ----
    $m = [MemTools]::Mem()
    $usedGB = [math]::Round(([double]$m[0] - [double]$m[1]) / 1GB, 1)
    $percent = [int]$m[2]
    $lblMemPercent.Text = "$percent%"
    $tray.Text = "GA Memory Cleaner - $percent% used"
    $bar.Value = $percent
    $lblMemDetails.Text = "$usedGB GB / $($script:installedGB) GB"

    # ---- process list ----
    if ($rbAppsOnly.Checked) {
        $excludeList = @('Idle', 'System', 'Registry', 'Secure System', 'Memory Compression')
    } else {
        $excludeList = @('Idle')
    }

    $groups = @{}
    foreach ($p in (Get-Process)) {
        if ($excludeList -contains $p.Name) { continue }
        $info = Get-AppInfo $p
        $t = $info.Title
        if (-not $groups.ContainsKey($t)) {
            $groups[$t] = [PSCustomObject]@{
                Title = $t; Icon = $info.Icon; SizeMB = [double]0
                Ids = (New-Object System.Collections.ArrayList)
            }
        }
        $g = $groups[$t]
        $g.SizeMB += ($p.WorkingSet64 / 1MB)
        [void]$g.Ids.Add($p.Id)
    }

    $list = @($groups.Values | ForEach-Object { $_.SizeMB = [int][math]::Round($_.SizeMB); $_ } |
        Where-Object { $_.SizeMB -ge $minSizeMB } | Sort-Object SizeMB -Descending)

    $totalAppsMB = ($list | Measure-Object -Property SizeMB -Sum).Sum
    if (-not $totalAppsMB) { $totalAppsMB = 1 }

    $script:groupIds = @{}
    $grid.SuspendLayout()
    $grid.Rows.Clear()
    foreach ($g in $list) {
        $pct = [math]::Floor(($g.SizeMB / $totalAppsMB) * 100)   # Lenovo rounds down
        $script:groupIds[$g.Title] = $g.Ids
        $checked = -not $script:unchecked.ContainsKey($g.Title)
        [void]$grid.Rows.Add([object[]]@($checked, $g.Icon, $g.Title, "$pct%", "$($g.SizeMB) MB"))
    }
    if ($scrollIdx -ge 0 -and $scrollIdx -lt $grid.Rows.Count) { $grid.FirstDisplayedScrollingRowIndex = $scrollIdx }
    $grid.ClearSelection()
    $grid.ResumeLayout()

    $script:loading = $false
    Update-Summary
    Sync-Scrollbar
}

function Invoke-Clean([bool]$RefreshFirst) {
    if ($script:cleaning) { return }
    $script:cleaning = $true
    $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    try {
        if ($RefreshFirst) { Refresh-MemoryData }

        $ids = New-Object System.Collections.ArrayList
        foreach ($row in $grid.Rows) {
            if ($row.Cells[0].Value -eq $true) {
                $g = $script:groupIds[[string]$row.Cells[2].Value]
                if ($g) { $ids.AddRange($g) }
            }
        }

        $time = (Get-Date).ToString("HH:mm:ss")
        if ($ids.Count -eq 0) {
            $script:lastClean = "Last clean $time $bullet nothing selected"
        } else {
            $before = [MemTools]::Mem()
            foreach ($id in $ids) { [void][MemTools]::Trim([int]$id) }
            Start-Sleep -Milliseconds 800
            $after = [MemTools]::Mem()
            $freedMB = [int][math]::Max(0, ([double]$after[1] - [double]$before[1]) / 1MB)
            $script:lastClean = "Last clean $time $bullet freed about $freedMB MB"
        }
        Refresh-MemoryData
        Update-Status
    } catch {
        Write-ErrorLog $_
    } finally {
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        $script:cleaning = $false
    }
}

# ---- Events ----
$clip.Add_Resize({
    $grid.Size = New-Object System.Drawing.Size(($clip.Width + $script:sbW), $clip.Height)
    Sync-Scrollbar
})
$grid.Add_Scroll({ Sync-Scrollbar })
$sbar.Add_ValueChanged({
    try { $grid.FirstDisplayedScrollingRowIndex = $sbar.Value } catch {}
})

$chkSelectAll.Add_CheckedChanged({
    if ($script:loading) { return }
    $state = $chkSelectAll.Checked
    foreach ($row in $grid.Rows) { $row.Cells[0].Value = $state }
    Update-Summary
})

$grid.Add_CellContentClick({
    param($sender, $e)
    if ($e.ColumnIndex -eq 0 -and $e.RowIndex -ge 0) {
        $grid.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)
        Update-Summary
    }
})

$rbAppsOnly.Add_CheckedChanged({ if ($rbAppsOnly.Checked) { Refresh-MemoryData } })
$rbWithSystem.Add_CheckedChanged({ if ($rbWithSystem.Checked) { Refresh-MemoryData } })

# Auto refresh: Off / 2 / 5 / 10 seconds
$cmbRefresh.Add_SelectedIndexChanged({
    switch ($cmbRefresh.SelectedItem) {
        "Every 2 Seconds"  { $refreshTimer.Interval = 2000;  $refreshTimer.Start() }
        "Every 5 Seconds"  { $refreshTimer.Interval = 5000;  $refreshTimer.Start() }
        "Every 10 Seconds" { $refreshTimer.Interval = 10000; $refreshTimer.Start() }
        default            { $refreshTimer.Stop() }
    }
})
$refreshTimer.Add_Tick({ if (-not $script:cleaning) { Refresh-MemoryData } })

# Auto cleaner: Off / 1 / 2 / 5 / 10 / 15 / 30 minutes (cleans the checked apps)
$cmbClean.Add_SelectedIndexChanged({
    $minutes = 0
    switch ($cmbClean.SelectedItem) {
        "1 minute"   { $minutes = 1 }
        "2 minutes"  { $minutes = 2 }
        "5 minutes"  { $minutes = 5 }
        "10 minutes" { $minutes = 10 }
        "15 minutes" { $minutes = 15 }
        "30 minutes" { $minutes = 30 }
    }
    $cleanTimer.Stop()
    if ($minutes -gt 0) {
        $cleanTimer.Interval = $minutes * 60 * 1000
        $cleanTimer.Start()
    }
    Update-Status
})
$cleanTimer.Add_Tick({ Invoke-Clean $true })

$btnClean.Add_Click({ Invoke-Clean $false })

$form.Add_Resize({
    if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
        $tray.Visible = $true
        $form.Hide()
        if (-not $script:trayHintShown) {
            $script:trayHintShown = $true
            $tray.ShowBalloonTip(2500, "GA Memory Cleaner", "Still running in the tray. Click the icon to open it.", [System.Windows.Forms.ToolTipIcon]::Info)
        }
    } else {
        $script:lastState = $form.WindowState
    }
})
$tray.Add_MouseClick({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Restore-Window }
})
$miOpen.Add_Click({ Restore-Window })
$miClean.Add_Click({ Invoke-Clean $true })
$miExit.Add_Click({ $form.Close() })

$form.Add_HandleCreated({ [MemTools]::DarkTitle($form.Handle, 0) })

$form.Add_FormClosing({
    $refreshTimer.Stop(); $refreshTimer.Dispose()
    $cleanTimer.Stop(); $cleanTimer.Dispose()
    $tray.Visible = $false; $tray.Dispose()
})

$form.Add_Shown({
    # scale row/header heights to the screen DPI, then load the data
    $gfx = $form.CreateGraphics()
    $scale = $gfx.DpiX / 96
    $gfx.Dispose()
    $grid.RowTemplate.Height = [int](44 * $scale)
    $grid.ColumnHeadersHeight = [int](42 * $scale)
    Refresh-MemoryData
})

# ---- Default window size: design size x $sizeBoost, but never bigger than the screen ----
$gScr = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$dpiScale = $gScr.DpiX / 96
$gScr.Dispose()
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$cw = [int][math]::Min(725 * $sizeBoost, ($wa.Width * 0.94) / $dpiScale - 20)
$ch = [int][math]::Min(700 * $sizeBoost, ($wa.Height * 0.94) / $dpiScale - 50)
$form.ClientSize = New-Object System.Drawing.Size([math]::Max($cw, 725), [math]::Max($ch, 640))

[System.Windows.Forms.Application]::Run($form)

