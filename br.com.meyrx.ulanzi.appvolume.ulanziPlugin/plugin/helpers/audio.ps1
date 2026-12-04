# Volume por programa + popup na tela. Fica rodando (o plugin abre um só) e conversa por stdin/stdout:
#
#   entrada, uma linha por comando:
#     adjust <passo> <popup>      ex.: "adjust -2 1"   (passo em pontos de 0 a 100)
#     mute <popup>                liga/desliga o mudo do programa em foco
#     get                         só manda o estado atual
#     config <fallback> <nome> <volume> <posicao> <duracaoMs> <escala>
#                                 fallback: master | last | none ; nome/volume: 1|0 (o que o popup mostra)
#                                 posicao: top | center | bottom | topright | bottomright
#     target <pid>                (testes) usa este processo como "em foco"
#     render <vol> <mudo 1|0> <caminho do exe>   (imagens da loja) devolve {"t":"render","tile":...,"tileUp":...,"popup":...}
#   saída, uma linha JSON por mudança:
#     {"t":"state","kind":"app|master|none","name":"...","exe":"...","pid":1,"vol":45,"muted":false,"tile":"<png base64>"}
#
# O popup é uma janela que não pega foco nem clique (não muda qual programa está "em foco").
param([int]$ParentPid = 0)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
[Console]::InputEncoding = New-Object Text.UTF8Encoding($false)

Add-Type -ReferencedAssemblies System.Drawing, System.Windows.Forms -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

// ---------------------------------------------------------------- Core Audio (interfaces na ordem da vtable)
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorCo { }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
  [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices);
  [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
}
[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceCollection {
  [PreserveSig] int GetCount(out int count);
  [PreserveSig] int Item(int index, out IMMDevice device);
}
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
  [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object obj);
}
[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionManager2 {
  [PreserveSig] int GetAudioSessionControl(IntPtr guid, int flags, out IntPtr ctl);
  [PreserveSig] int GetSimpleAudioVolume(IntPtr guid, int flags, out IntPtr vol);
  [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator e);
}
[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionEnumerator {
  [PreserveSig] int GetCount(out int count);
  [PreserveSig] int GetSession(int index, out IAudioSessionControl2 session);
}
[ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionControl2 {
  [PreserveSig] int GetState(out int state);
  [PreserveSig] int GetDisplayName(out IntPtr name);
  [PreserveSig] int SetDisplayName(IntPtr a, IntPtr b);
  [PreserveSig] int GetIconPath(out IntPtr path);
  [PreserveSig] int SetIconPath(IntPtr a, IntPtr b);
  [PreserveSig] int GetGroupingParam(out Guid g);
  [PreserveSig] int SetGroupingParam(IntPtr a, IntPtr b);
  [PreserveSig] int RegisterAudioSessionNotification(IntPtr a);
  [PreserveSig] int UnregisterAudioSessionNotification(IntPtr a);
  [PreserveSig] int GetSessionIdentifier(out IntPtr id);
  [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr id);
  [PreserveSig] int GetProcessId(out int pid);
  [PreserveSig] int IsSystemSoundsSession();
}
[ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISimpleAudioVolume {
  [PreserveSig] int SetMasterVolume(float level, ref Guid ctx);
  [PreserveSig] int GetMasterVolume(out float level);
  [PreserveSig] int SetMute(bool mute, ref Guid ctx);
  [PreserveSig] int GetMute(out bool mute);
}
[ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume {
  [PreserveSig] int RegisterControlChangeNotify(IntPtr a);
  [PreserveSig] int UnregisterControlChangeNotify(IntPtr a);
  [PreserveSig] int GetChannelCount(out int n);
  [PreserveSig] int SetMasterVolumeLevel(float db, ref Guid ctx);
  [PreserveSig] int SetMasterVolumeLevelScalar(float level, ref Guid ctx);
  [PreserveSig] int GetMasterVolumeLevel(out float db);
  [PreserveSig] int GetMasterVolumeLevelScalar(out float level);
  [PreserveSig] int SetChannelVolumeLevel(int ch, float db, ref Guid ctx);
  [PreserveSig] int SetChannelVolumeLevelScalar(int ch, float level, ref Guid ctx);
  [PreserveSig] int GetChannelVolumeLevel(int ch, out float db);
  [PreserveSig] int GetChannelVolumeLevelScalar(int ch, out float level);
  [PreserveSig] int SetMute(bool mute, ref Guid ctx);
  [PreserveSig] int GetMute(out bool mute);
}
[ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IShellItemImageFactory { void GetImage(SIZEI size, int flags, out IntPtr phbm); }
[StructLayout(LayoutKind.Sequential)] struct SIZEI { public int cx; public int cy; }

static class Native {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  public delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time);
  [DllImport("user32.dll")] public static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint thread, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder sb, ref int size);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
  public static extern void SHCreateItemFromParsingName(string path, IntPtr pbc, [MarshalAs(UnmanagedType.LPStruct)] Guid riid, [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory ppv);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr h);

  public static string PathOf(int pid) {
    IntPtr h = OpenProcess(0x1000, false, pid);
    if (h == IntPtr.Zero) return "";
    try { var sb = new StringBuilder(1024); int n = sb.Capacity; return QueryFullProcessImageName(h, 0, sb, ref n) ? sb.ToString() : ""; }
    finally { CloseHandle(h); }
  }
}

// ---------------------------------------------------------------- o que está sendo controlado
public class Target {
  public string Kind = "none";   // app | master | none
  public int Pid;
  public string Exe = "";        // nome do processo (chrome.exe)
  public string Path = "";
  public string Name = "";
  public int Vol = -1;
  public bool Muted;
}

public class Osd : Form {
  public string AppName = ""; public int Vol; public bool Muted; public Bitmap AppIcon; public bool ShowName = true, ShowVolume = true; public bool Master;
  public float Zoom = 1f;
  System.Windows.Forms.Timer hide = new System.Windows.Forms.Timer();
  System.Windows.Forms.Timer fade = new System.Windows.Forms.Timer();

  public Osd() {
    FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
    BackColor = Color.FromArgb(21, 23, 29); DoubleBuffered = true; Opacity = 0.97;
    hide.Tick += (s, e) => { hide.Stop(); fade.Start(); };
    fade.Interval = 30;
    fade.Tick += (s, e) => { if (Opacity > 0.08) Opacity -= 0.08; else { fade.Stop(); Hide(); Opacity = 0.97; } };
  }
  protected override bool ShowWithoutActivation { get { return true; } }
  protected override CreateParams CreateParams {
    get { var cp = base.CreateParams; cp.ExStyle |= 0x08000000 | 0x00000080 | 0x00000008 | 0x00000020; /* NOACTIVATE, TOOLWINDOW, TOPMOST, TRANSPARENT; LAYERED vem da Opacity < 1 */ return cp; }
  }

  public void Pop(Screen screen, string position, int durationMs) {
    int w = (int)((ShowName || !ShowVolume ? 380 : 300) * Zoom), h = (int)((ShowName && ShowVolume ? 96 : 68) * Zoom);
    if (!ShowName && !ShowVolume) return;
    var a = screen.WorkingArea; int m = (int)(40 * Zoom);
    int x = a.Left + (a.Width - w) / 2, y = a.Top + (a.Height - h) / 2;
    if (position == "top") y = a.Top + m;
    else if (position == "bottom") y = a.Bottom - h - m;
    else if (position == "topright") { x = a.Right - w - m / 2; y = a.Top + m / 2; }
    else if (position == "bottomright") { x = a.Right - w - m / 2; y = a.Bottom - h - m / 2; }
    using (var p = Round(new Rectangle(0, 0, w, h), (int)(18 * Zoom))) Region = new Region(p);
    fade.Stop(); Opacity = 0.97;
    Bounds = new Rectangle(x, y, w, h);
    if (!Visible) { Native.ShowWindow(Handle, 4 /* SW_SHOWNOACTIVATE */); }
    Native.SetWindowPos(Handle, new IntPtr(-1), x, y, w, h, 0x0010 | 0x0040); // TOPMOST, NOACTIVATE, SHOWWINDOW
    Invalidate();
    hide.Stop(); hide.Interval = Math.Max(300, durationMs); hide.Start();
  }

  static GraphicsPath Round(Rectangle r, int rad) {
    var p = new GraphicsPath(); int d = rad * 2;
    p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
    p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure(); return p;
  }

  protected override void OnPaint(PaintEventArgs e) {
    var g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
    float s = Zoom; int W = Width, H = Height; float pad = 18 * s;
    float left = pad;
    if (ShowName) {
      float ic = (ShowVolume ? 56 : 40) * s;
      if (AppIcon != null) g.DrawImage(AppIcon, pad, (H - ic) / 2, ic, ic); else Painter.Speaker(g, pad, (H - ic) / 2, ic, Color.White);
      left = pad + ic + 14 * s;
    }
    float right = W - pad;
    string pct = Muted ? "MUDO" : Vol + "%";
    var accent = Muted ? Color.FromArgb(255, 107, 107) : Color.FromArgb(76, 201, 240);
    using (var fName = new Font("Segoe UI", 15 * s, FontStyle.Bold, GraphicsUnit.Pixel))
    using (var fPct = new Font("Segoe UI", 20 * s, FontStyle.Bold, GraphicsUnit.Pixel))
    using (var white = new SolidBrush(Color.White)) using (var acc = new SolidBrush(accent)) {
      float pctW = ShowVolume ? g.MeasureString("100%", fPct).Width : 0;
      if (ShowName) {
        float ny = ShowVolume ? 16 * s : (H - fName.Height) / 2;
        var fmt = new StringFormat { Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        g.DrawString(AppName, fName, white, new RectangleF(left, ny, right - left, fName.Height + 4), fmt);
      }
      if (ShowVolume) {
        float barH = 10 * s, by = ShowName ? H - 30 * s : (H - barH) / 2;
        float bw = right - left - pctW - 10 * s;
        using (var bg = new SolidBrush(Color.FromArgb(48, 52, 62))) using (var p = Round(new Rectangle((int)left, (int)by, (int)bw, (int)barH), (int)(barH / 2))) g.FillPath(bg, p);
        int fw = (int)(bw * (Muted ? 0 : Vol) / 100f);
        if (fw > barH) using (var p = Round(new Rectangle((int)left, (int)by, fw, (int)barH), (int)(barH / 2))) g.FillPath(acc, p);
        var f2 = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center };
        g.DrawString(pct, fPct, Muted ? acc : white, new RectangleF(right - pctW - 4 * s, by + barH / 2 - 16 * s, pctW + 4 * s, 32 * s), f2);
      }
    }
  }
}

public static class Painter {
  // alto-falante desenhado (volume geral / sem ícone)
  public static void Speaker(Graphics g, float x, float y, float size, Color c) {
    float u = size / 24f;
    using (var b = new SolidBrush(c)) {
      g.FillPolygon(b, new[] { new PointF(x + 3 * u, y + 9 * u), new PointF(x + 7 * u, y + 9 * u), new PointF(x + 12 * u, y + 4 * u), new PointF(x + 12 * u, y + 20 * u), new PointF(x + 7 * u, y + 15 * u), new PointF(x + 3 * u, y + 15 * u) });
    }
    using (var p = new Pen(c, 2 * u)) { g.DrawArc(p, x + 9 * u, y + 7 * u, 8 * u, 10 * u, -60, 120); g.DrawArc(p, x + 9 * u, y + 3 * u, 12 * u, 18 * u, -60, 120); }
  }
}

public class AppVolume {
  public Osd Popup = new Osd();
  public string Fallback = "master", Position = "bottom"; public int DurationMs = 1500; public bool ShowName = true, ShowVolume = true;
  public int ForcedPid = 0;
  Target last = null;          // último programa com som (fallback "last")
  Target current = new Target();
  string lastJson = "";
  Dictionary<string, Bitmap> icons = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
  static Guid Ctx = Guid.Empty;
  int ownPid = Process.GetCurrentProcess().Id;
  public Action<string> Emit = (s) => { };

  // ------------------------------------------------ programa em foco
  int ForegroundPid() {
    if (ForcedPid > 0) return ForcedPid;
    IntPtr h = Native.GetForegroundWindow(); int pid; Native.GetWindowThreadProcessId(h, out pid);
    string n = NameOf(pid);
    if (n.Equals("ApplicationFrameHost.exe", StringComparison.OrdinalIgnoreCase)) {
      // apps da Store: a janela de fora é do ApplicationFrameHost; o app é a janela de dentro
      int inner = 0;
      Native.EnumChildWindows(h, (c, l) => { int p; Native.GetWindowThreadProcessId(c, out p); if (p != pid) { inner = p; return false; } return true; }, IntPtr.Zero);
      if (inner > 0) pid = inner;
    }
    return pid;
  }
  static string NameOf(int pid) {
    string p = Native.PathOf(pid);
    if (p != "") return System.IO.Path.GetFileName(p);
    try { return Process.GetProcessById(pid).ProcessName + ".exe"; } catch { return ""; }
  }
  bool Ignored(int pid, string exe) {
    if (pid <= 0 || pid == ownPid) return true;
    string n = exe.ToLowerInvariant();
    return n == "" || n.StartsWith("ulanzi") || n == "shellexperiencehost.exe" || n == "searchhost.exe" || n == "startmenuexperiencehost.exe" || n == "lockapp.exe";
  }

  // ------------------------------------------------ sessões de áudio
  List<ISimpleAudioVolume> Sessions(int pid, string exe) {
    var list = new List<ISimpleAudioVolume>();
    var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
    IMMDeviceCollection devs;
    if (en.EnumAudioEndpoints(0 /* render */, 1 /* active */, out devs) != 0) return list;
    int n; devs.GetCount(out n);
    var names = new Dictionary<int, string>();
    for (int i = 0; i < n; i++) {
      IMMDevice d; if (devs.Item(i, out d) != 0) continue;
      Guid iid = typeof(IAudioSessionManager2).GUID; object o;
      if (d.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) continue;
      IAudioSessionEnumerator se; if (((IAudioSessionManager2)o).GetSessionEnumerator(out se) != 0) continue;
      int c; se.GetCount(out c);
      for (int k = 0; k < c; k++) {
        IAudioSessionControl2 s; if (se.GetSession(k, out s) != 0) continue;
        int spid; s.GetProcessId(out spid);
        if (spid == 0) continue;
        string sn; if (!names.TryGetValue(spid, out sn)) { sn = NameOf(spid); names[spid] = sn; }
        // mesmo processo, ou outro processo do mesmo programa (navegadores tocam som num processo filho)
        if (spid == pid || (exe != "" && sn.Equals(exe, StringComparison.OrdinalIgnoreCase))) list.Add((ISimpleAudioVolume)s);
      }
    }
    return list;
  }
  static IAudioEndpointVolume Master() {
    var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
    IMMDevice d; if (en.GetDefaultAudioEndpoint(0, 1 /* multimedia */, out d) != 0) return null;
    Guid iid = typeof(IAudioEndpointVolume).GUID; object o;
    return d.Activate(ref iid, 23, IntPtr.Zero, out o) == 0 ? (IAudioEndpointVolume)o : null;
  }

  // Resolve o alvo agora (com fallback) e lê o volume
  Target Resolve(out List<ISimpleAudioVolume> sessions, out IAudioEndpointVolume master) {
    sessions = null; master = null;
    int pid = ForegroundPid(); string exe = NameOf(pid);
    Target t;
    if (Ignored(pid, exe) && current.Kind != "none") { t = current; pid = t.Pid; exe = t.Exe; }
    else t = new Target { Pid = pid, Exe = exe, Path = Native.PathOf(pid) };
    if (t.Kind == "master") { return ReadMaster(t, out master); }
    var ss = t.Pid > 0 ? Sessions(t.Pid, t.Exe) : new List<ISimpleAudioVolume>();
    if (ss.Count == 0 && Fallback == "last" && last != null) {
      var ls = Sessions(last.Pid, last.Exe);
      if (ls.Count > 0) { t = new Target { Pid = last.Pid, Exe = last.Exe, Path = last.Path }; ss = ls; }
    }
    if (ss.Count > 0) {
      t.Kind = "app"; t.Name = DisplayName(t);
      float v; ss[0].GetMasterVolume(out v); bool m; ss[0].GetMute(out m);
      t.Vol = (int)Math.Round(v * 100); t.Muted = m; sessions = ss;
      last = t; return t;
    }
    if (Fallback == "master") return ReadMaster(new Target(), out master);
    t.Kind = "none"; t.Name = t.Exe != "" ? DisplayName(t) : ""; t.Vol = -1;
    return t;
  }
  Target ReadMaster(Target t, out IAudioEndpointVolume master) {
    master = Master(); t.Kind = "master"; t.Name = "Volume geral"; t.Pid = 0; t.Exe = ""; t.Path = "";
    if (master != null) { float v; master.GetMasterVolumeLevelScalar(out v); bool m; master.GetMute(out m); t.Vol = (int)Math.Round(v * 100); t.Muted = m; }
    return t;
  }
  static string DisplayName(Target t) {
    try {
      if (t.Path != "") { var d = FileVersionInfo.GetVersionInfo(t.Path).FileDescription; if (!string.IsNullOrEmpty(d) && d.Length <= 40) return d.Trim(); }
    } catch { }
    return System.IO.Path.GetFileNameWithoutExtension(t.Exe);
  }

  // ------------------------------------------------ comandos
  public void Adjust(int delta, bool pop) {
    List<ISimpleAudioVolume> ss; IAudioEndpointVolume mv;
    var t = Resolve(out ss, out mv);
    if (t.Kind != "none") {
      int nv = Math.Max(0, Math.Min(100, t.Vol + delta));
      if (ss != null) foreach (var s in ss) { s.SetMasterVolume(nv / 100f, ref Ctx); if (delta > 0 && t.Muted) s.SetMute(false, ref Ctx); }
      if (mv != null) { mv.SetMasterVolumeLevelScalar(nv / 100f, ref Ctx); if (delta > 0 && t.Muted) mv.SetMute(false, ref Ctx); }
      t.Vol = nv; if (delta > 0) t.Muted = false;
    }
    Publish(t, pop);
  }
  public void ToggleMute(bool pop) {
    List<ISimpleAudioVolume> ss; IAudioEndpointVolume mv;
    var t = Resolve(out ss, out mv);
    if (t.Kind != "none") {
      bool nm = !t.Muted;
      if (ss != null) foreach (var s in ss) s.SetMute(nm, ref Ctx);
      if (mv != null) mv.SetMute(nm, ref Ctx);
      t.Muted = nm;
    }
    Publish(t, pop);
  }
  // Desenha botão e popup de um programa qualquer, sem mexer no volume (imagens da loja)
  public void Render(int vol, bool muted, string path) {
    var t = new Target { Kind = "app", Path = path, Exe = System.IO.Path.GetFileName(path), Vol = vol, Muted = muted };
    t.Name = DisplayName(t);
    var icon = IconFor(t);
    var o = new Osd { AppName = t.Name, Vol = vol, Muted = muted, AppIcon = icon, ShowName = ShowName, ShowVolume = ShowVolume, Zoom = Popup.Zoom };
    int w = (int)((ShowName || !ShowVolume ? 380 : 300) * o.Zoom), h = (int)((ShowName && ShowVolume ? 96 : 68) * o.Zoom);
    o.Size = new Size(w, h);
    string pop;
    using (var b = new Bitmap(w, h)) { o.DrawToBitmap(b, new Rectangle(0, 0, w, h)); using (var ms = new MemoryStream()) { b.Save(ms, ImageFormat.Png); pop = Convert.ToBase64String(ms.ToArray()); } }
    o.Dispose();
    Emit("{\"t\":\"render\",\"name\":\"" + J(t.Name) + "\",\"tile\":\"" + Tile(t, icon, "") + "\",\"tileUp\":\"" + Tile(t, icon, "+") + "\",\"tileDown\":\"" + Tile(t, icon, "-") +
         "\",\"tileMute\":\"" + Tile(t, icon, "m") + "\",\"popup\":\"" + pop + "\"}");
  }
  public void Refresh() { List<ISimpleAudioVolume> ss; IAudioEndpointVolume mv; Publish(Resolve(out ss, out mv), false); }

  void Publish(Target t, bool pop) {
    current = t;
    var icon = IconFor(t);
    if (pop && t.Kind != "none") {
      Popup.AppName = t.Name; Popup.Vol = t.Vol; Popup.Muted = t.Muted; Popup.AppIcon = icon; Popup.Master = t.Kind == "master";
      Popup.ShowName = ShowName; Popup.ShowVolume = ShowVolume;
      IntPtr fg = Native.GetForegroundWindow();
      Popup.Pop(fg != IntPtr.Zero ? Screen.FromHandle(fg) : Screen.PrimaryScreen, Position, DurationMs);
    }
    string key = t.Kind + "|" + t.Pid + "|" + t.Exe + "|" + t.Vol + "|" + t.Muted + "|" + t.Name;
    if (key == lastJson) return;
    lastJson = key;
    Emit("{\"t\":\"state\",\"kind\":\"" + t.Kind + "\",\"name\":\"" + J(t.Name) + "\",\"exe\":\"" + J(t.Exe) + "\",\"pid\":" + t.Pid +
         ",\"vol\":" + t.Vol + ",\"muted\":" + (t.Muted ? "true" : "false") + ",\"tile\":\"" + Tile(t, icon, "") +
         "\",\"tileUp\":\"" + Tile(t, icon, "+") + "\",\"tileDown\":\"" + Tile(t, icon, "-") + "\",\"tileMute\":\"" + Tile(t, icon, "m") + "\"}");
  }
  static string J(string s) { return (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\""); }

  // ------------------------------------------------ ícones e imagem do botão (196x196)
  Bitmap IconFor(Target t) {
    if (t.Kind != "app" || t.Path == "") return null;
    Bitmap b; if (icons.TryGetValue(t.Path, out b)) return b;
    try {
      IShellItemImageFactory f; Native.SHCreateItemFromParsingName(t.Path, IntPtr.Zero, typeof(IShellItemImageFactory).GUID, out f);
      IntPtr hbm; f.GetImage(new SIZEI { cx = 128, cy = 128 }, 0x4, out hbm);
      try {
        using (var src = Image.FromHbitmap(hbm)) {
          var tmp = (Bitmap)src; var data = tmp.LockBits(new Rectangle(0, 0, tmp.Width, tmp.Height), ImageLockMode.ReadOnly, tmp.PixelFormat);
          try { using (var w = new Bitmap(data.Width, data.Height, data.Stride, PixelFormat.Format32bppArgb, data.Scan0)) b = new Bitmap(w); }
          finally { tmp.UnlockBits(data); }
        }
      } finally { Native.DeleteObject(hbm); }
    } catch { b = null; }
    icons[t.Path] = b; return b;
  }

  static string Tile(Target t, Bitmap icon, string badge) {
    const int S = 196;
    using (var b = new Bitmap(S, S, PixelFormat.Format32bppArgb)) {
      using (var g = Graphics.FromImage(b)) {
        g.SmoothingMode = SmoothingMode.AntiAlias; g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.Clear(Color.FromArgb(21, 23, 29));
        var accent = t.Muted ? Color.FromArgb(255, 107, 107) : Color.FromArgb(76, 201, 240);
        if (icon != null) g.DrawImage(icon, 58, 10, 80, 80);
        else Painter.Speaker(g, 58, 10, 80, t.Kind == "none" ? Color.FromArgb(110, 115, 128) : Color.White);
        var center = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        string name = t.Kind == "none" ? (t.Name != "" ? t.Name : "SEM SOM") : t.Name;
        using (var f = new Font("Arial", 19, FontStyle.Bold, GraphicsUnit.Pixel)) using (var w = new SolidBrush(Color.White))
          g.DrawString(name, f, w, new RectangleF(6, 94, S - 12, 26), center);
        if (t.Kind == "none") {
          using (var f = new Font("Arial", 18, FontStyle.Bold, GraphicsUnit.Pixel)) using (var gr = new SolidBrush(Color.FromArgb(150, 155, 168)))
            g.DrawString("sem áudio", f, gr, new RectangleF(0, 128, S, 30), center);
        } else {
          using (var f = new Font("Arial", 30, FontStyle.Bold, GraphicsUnit.Pixel)) using (var br = new SolidBrush(t.Muted ? accent : Color.White))
            g.DrawString(t.Muted ? "MUDO" : t.Vol + "%", f, br, new RectangleF(0, 120, S, 40), center);
          using (var bg = new SolidBrush(Color.FromArgb(48, 52, 62))) g.FillRectangle(bg, 22, 168, S - 44, 12);
          int fw = (int)((S - 44) * (t.Muted ? 0 : t.Vol) / 100f);
          using (var ac = new SolidBrush(accent)) if (fw > 0) g.FillRectangle(ac, 22, 168, fw, 12);
        }
        // selo do tipo de botão no canto: + / - / mudo
        if (badge != "") {
          using (var bb = new SolidBrush(Color.FromArgb(76, 201, 240))) g.FillEllipse(bb, S - 50, 6, 44, 44);
          using (var pen = new Pen(Color.FromArgb(21, 23, 29), 6)) {
            float cx = S - 28, cy = 28;
            if (badge == "+" || badge == "-") { g.DrawLine(pen, cx - 11, cy, cx + 11, cy); if (badge == "+") g.DrawLine(pen, cx, cy - 11, cx, cy + 11); }
            else {
              using (var dk = new SolidBrush(Color.FromArgb(21, 23, 29))) Painter.Speaker(g, cx - 17, cy - 13, 26, Color.FromArgb(21, 23, 29));
              using (var p2 = new Pen(Color.FromArgb(21, 23, 29), 4)) { g.DrawLine(p2, cx - 15, cy - 13, cx + 13, cy + 13); }
            }
          }
        }
      }
      using (var ms = new MemoryStream()) { b.Save(ms, ImageFormat.Png); return Convert.ToBase64String(ms.ToArray()); }
    }
  }
}

// ---------------------------------------------------------------- laço principal (thread de UI + leitor de stdin)
public static class Host {
  static Native.WinEventProc hookProc; // referência viva (senão o GC recolhe o callback)
  public static void Run(int parentPid) {
    Native.SetProcessDPIAware();
    Application.EnableVisualStyles();
    var av = new AppVolume();
    av.Popup.Zoom = Math.Max(1f, Screen.PrimaryScreen.Bounds.Height / 1080f);
    var outLock = new object();
    av.Emit = (s) => { lock (outLock) { Console.Out.WriteLine(s); Console.Out.Flush(); } };
    var ctx = new ApplicationContext();
    var ui = av.Popup; var h = ui.Handle; // cria a janela (para BeginInvoke) sem mostrar

    // troca de janela em foco -> atualiza os botões
    var debounce = new System.Windows.Forms.Timer { Interval = 150 };
    debounce.Tick += (s, e) => { debounce.Stop(); try { av.Refresh(); } catch { } };
    hookProc = (hk, ev, hwnd, o, c, th, tm) => { debounce.Stop(); debounce.Start(); };
    Native.SetWinEventHook(3, 3, IntPtr.Zero, hookProc, 0, 0, 0 /* OUTOFCONTEXT */);
    // volume mudado por fora (mixer do Windows, o próprio app) -> atualiza a cada 1 s
    var poll = new System.Windows.Forms.Timer { Interval = 1000 };
    poll.Tick += (s, e) => {
      try { av.Refresh(); } catch { }
      if (parentPid > 0) { try { Process.GetProcessById(parentPid); } catch { Application.Exit(); } }
    };
    poll.Start();

    var reader = new Thread(() => {
      string line;
      while ((line = Console.In.ReadLine()) != null) {
        var p = line.Trim().Split(' ');
        if (p.Length == 0 || p[0] == "") continue;
        ui.BeginInvoke((MethodInvoker)(() => {
          try {
            switch (p[0]) {
              case "adjust": av.Adjust(int.Parse(p[1]), p.Length > 2 && p[2] == "1"); break;
              case "mute": av.ToggleMute(p.Length > 1 && p[1] == "1"); break;
              case "get": av.Refresh(); break;
              case "render": av.Render(int.Parse(p[1]), p[2] == "1", string.Join(" ", p, 3, p.Length - 3)); break;
              case "target": av.ForcedPid = int.Parse(p[1]); av.Refresh(); break;
              case "config":
                av.Fallback = p[1]; av.ShowName = p[2] == "1"; av.ShowVolume = p[3] == "1"; av.Position = p[4]; av.DurationMs = int.Parse(p[5]);
                float sc; if (p.Length > 6 && float.TryParse(p[6], System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out sc) && sc > 0) av.Popup.Zoom = Math.Max(1f, Screen.PrimaryScreen.Bounds.Height / 1080f) * sc;
                av.Refresh(); break;
            }
          } catch (Exception ex) { av.Emit("{\"t\":\"error\",\"msg\":\"" + ex.GetType().Name + ": " + ex.Message.Replace("\"", "'").Replace("\\", "/").Replace("\r", " ").Replace("\n", " ") + "\"}"); }
        }));
      }
      ui.BeginInvoke((MethodInvoker)(() => Application.Exit()));
    });
    reader.IsBackground = true; reader.Start();
    av.Emit("{\"t\":\"ready\"}");
    Application.Run(ctx);
  }
}
'@

[Host]::Run($ParentPid)
