using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Text;
using System.Threading;
#if WINRT
using Windows.Devices.Enumeration;
#endif

public class BtDev {
    public ulong Address;
    public string Name;
    public uint Cod;
    public bool Connected, Remembered, Authenticated, IsController;
    public double AgeSec;
    internal BT.DEVINFO Info;
    public string Mac {
        get {
            byte[] b = BitConverter.GetBytes(Address);
            return string.Format("{0:X2}:{1:X2}:{2:X2}:{3:X2}:{4:X2}:{5:X2}", b[5], b[4], b[3], b[2], b[1], b[0]);
        }
    }
}

public static class BT {
    [StructLayout(LayoutKind.Sequential)]
    struct FINDRADIO { public int dwSize; }

    [StructLayout(LayoutKind.Sequential)]
    internal struct SYSTEMTIME { public ushort y, mo, dow, d, h, mi, s, ms; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    internal struct DEVINFO {
        public int dwSize;
        public ulong Address;
        public uint Cod;
        public int Connected;
        public int Remembered;
        public int Authenticated;
        public SYSTEMTIME LastSeen;
        public SYSTEMTIME LastUsed;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 248)] public string Name;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct SEARCH {
        public int dwSize;
        public int fAuth, fRem, fUnk, fConn, fInq;
        public byte mult;
        public IntPtr hRadio;
    }

    [DllImport("bthprops.cpl", SetLastError = true)]
    static extern IntPtr BluetoothFindFirstRadio(ref FINDRADIO p, out IntPtr h);
    [DllImport("bthprops.cpl", SetLastError = true)]
    static extern bool BluetoothFindRadioClose(IntPtr h);
    [DllImport("bthprops.cpl", SetLastError = true)]
    static extern IntPtr BluetoothFindFirstDevice(ref SEARCH p, ref DEVINFO d);
    [DllImport("bthprops.cpl", SetLastError = true)]
    static extern bool BluetoothFindNextDevice(IntPtr h, ref DEVINFO d);
    [DllImport("bthprops.cpl", SetLastError = true)]
    static extern bool BluetoothFindDeviceClose(IntPtr h);
    [DllImport("bthprops.cpl", CharSet = CharSet.Unicode)]
    static extern int BluetoothAuthenticateDevice(IntPtr hwnd, IntPtr hRadio, ref DEVINFO d, string pass, int len);
    [DllImport("bthprops.cpl")]
    static extern int BluetoothAuthenticateDeviceEx(IntPtr hwnd, IntPtr hRadio, ref DEVINFO d, IntPtr oob, int req);
    [DllImport("bthprops.cpl")]
    static extern int BluetoothSetServiceState(IntPtr hRadio, ref DEVINFO d, ref Guid g, int flags);
    [DllImport("bthprops.cpl")]
    static extern int BluetoothRemoveDevice(ref ulong addr);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr h);

    static readonly Guid HID = new Guid("00001124-0000-1000-8000-00805F9B34FB");
    public static bool PairOk;

    public static IntPtr OpenRadio() {
        FINDRADIO p = new FINDRADIO();
        p.dwSize = 4;
        IntPtr h;
        IntPtr f = BluetoothFindFirstRadio(ref p, out h);
        if (f == IntPtr.Zero) return IntPtr.Zero;
        BluetoothFindRadioClose(f);
        return h;
    }

    public static void CloseRadio(IntPtr h) {
        if (h != IntPtr.Zero) CloseHandle(h);
    }

    static double Age(SYSTEMTIME t) {
        if (t.y < 2000) return double.MaxValue;
        try {
            DateTime dt = new DateTime(t.y, t.mo, t.d, t.h, t.mi, t.s);
            double a = Math.Abs((DateTime.Now - dt).TotalSeconds);
            double b = Math.Abs((DateTime.UtcNow - dt).TotalSeconds);
            return Math.Min(a, b);
        } catch { return double.MaxValue; }
    }

    static BtDev Make(DEVINFO d) {
        BtDev v = new BtDev();
        v.Info = d;
        v.Address = d.Address;
        v.Name = d.Name == null ? "" : d.Name.TrimEnd('\0');
        v.Cod = d.Cod;
        v.Connected = d.Connected != 0;
        v.Remembered = d.Remembered != 0;
        v.Authenticated = d.Authenticated != 0;
        v.AgeSec = Age(d.LastSeen);
        string n = v.Name.ToLowerInvariant();
        bool porNome = n.Contains("wireless controller") || n.Contains("dualshock") || n.Contains("dualsense") || n.Contains("ps4") || n.Contains("playstation");
        bool porClasse = ((d.Cod >> 8) & 0x1F) == 5 && ((d.Cod >> 2) & 0xF) == 2;
        v.IsController = porNome || porClasse;
        return v;
    }

    public static List<BtDev> Scan(IntPtr radio, bool inquiry, int mult) {
        List<BtDev> list = new List<BtDev>();
        SEARCH s = new SEARCH();
        s.dwSize = Marshal.SizeOf(typeof(SEARCH));
        s.fAuth = 1; s.fRem = 1; s.fUnk = 1; s.fConn = 1;
        s.fInq = inquiry ? 1 : 0;
        s.mult = (byte)mult;
        s.hRadio = radio;
        DEVINFO d = new DEVINFO();
        d.dwSize = Marshal.SizeOf(typeof(DEVINFO));
        IntPtr h = BluetoothFindFirstDevice(ref s, ref d);
        if (h == IntPtr.Zero) return list;
        do {
            list.Add(Make(d));
            d = new DEVINFO();
            d.dwSize = Marshal.SizeOf(typeof(DEVINFO));
        } while (BluetoothFindNextDevice(h, ref d));
        BluetoothFindDeviceClose(h);
        return list;
    }

    public static int SetHid(IntPtr radio, BtDev dev, bool enable) {
        DEVINFO d = dev.Info;
        Guid g = HID;
        return BluetoothSetServiceState(radio, ref d, ref g, enable ? 1 : 0);
    }

    public static int Reconnect(IntPtr radio, BtDev dev) {
        SetHid(radio, dev, false);
        Thread.Sleep(700);
        return SetHid(radio, dev, true);
    }

    public static int Remove(BtDev dev) {
        ulong a = dev.Address;
        int r = BluetoothRemoveDevice(ref a);
        dev.Info.Authenticated = 0;
        dev.Info.Remembered = 0;
        dev.Remembered = false;
        dev.Authenticated = false;
        return r;
    }

    public static string Pair(IntPtr radio, BtDev dev) {
        StringBuilder sb = new StringBuilder();
        DEVINFO d = dev.Info;
        int r = BluetoothAuthenticateDeviceEx(IntPtr.Zero, radio, ref d, IntPtr.Zero, 1);
        sb.Append("metodo1=" + r + " ");
        if (r != 0) {
            r = BluetoothAuthenticateDeviceEx(IntPtr.Zero, radio, ref d, IntPtr.Zero, 0);
            sb.Append("metodo2=" + r + " ");
        }
        if (r != 0) {
            r = BluetoothAuthenticateDevice(IntPtr.Zero, radio, ref d, null, 0);
            sb.Append("metodo3=" + r + " ");
        }
        if (r != 0) {
            r = BluetoothAuthenticateDevice(IntPtr.Zero, radio, ref d, "0000", 4);
            sb.Append("metodo4=" + r + " ");
        }
        PairOk = (r == 0);
        dev.Info = d;
        if (PairOk) {
            Thread.Sleep(800);
            int h = SetHid(radio, dev, true);
            sb.Append("hid=" + h);
        }
        return sb.ToString();
    }
}

public static class Program {
    static bool silent = false;
    static string logFile = "";

    [DllImport("kernel32.dll")]
    static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]
    static extern bool ShowWindow(IntPtr h, int cmd);

    static void Log(string texto) { Log(texto, ConsoleColor.Gray); }

    static void Log(string texto, ConsoleColor cor) {
        string l = DateTime.Now.ToString("HH:mm:ss") + " " + texto;
        if (!silent) {
            try { Console.ForegroundColor = cor; Console.WriteLine(l); Console.ResetColor(); } catch { }
        }
        try { File.AppendAllText(logFile, l + Environment.NewLine); } catch { }
    }

    static string RunPS(string cmd, bool esperar) {
        try {
            ProcessStartInfo psi = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -Command \"" + cmd + "\"");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = esperar;
            Process p = Process.Start(psi);
            if (!esperar) return "";
            string o = p.StandardOutput.ReadToEnd();
            p.WaitForExit(60000);
            return o;
        } catch { return ""; }
    }

    static void RunExe(string exe, string args) {
        try {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            Process p = Process.Start(psi);
            p.WaitForExit(30000);
        } catch { }
    }

    static string ServicoStatus() {
        try { return new ServiceController("bthserv").Status.ToString(); } catch { return "nao encontrado"; }
    }

    static void Aviso(string texto) {
        try { Console.Beep(880, 150); Console.Beep(1175, 200); } catch { }
        if (silent) {
            RunPS("Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $n=New-Object System.Windows.Forms.NotifyIcon; $n.Icon=[System.Drawing.SystemIcons]::Information; $n.Visible=$true; $n.ShowBalloonTip(4000,'Controle PS4','" + texto + "','Info'); Start-Sleep 5; $n.Dispose()", false);
        }
    }

    static void Instalar() {
        string exe = Process.GetCurrentProcess().MainModule.FileName;
        RunPS("$a=New-ScheduledTaskAction -Execute '" + exe + "' -Argument '/silencioso'; $t=New-ScheduledTaskTrigger -AtLogOn; $p=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest -LogonType Interactive; $s=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero); Register-ScheduledTask -TaskName ControlePS4Auto -Action $a -Trigger $t -Principal $p -Settings $s -Force | Out-Null", true);
        Log("Instalado! O programa vai iniciar escondido toda vez que voce ligar o PC.", ConsoleColor.Green);
    }

    static void Desinstalar() {
        RunPS("Unregister-ScheduledTask -TaskName ControlePS4Auto -Confirm:$false -ErrorAction SilentlyContinue", true);
        Log("Removido. O programa nao inicia mais sozinho com o PC.", ConsoleColor.Green);
    }

    static void CorrigirAdaptador() {
        Log("Tentando consertar o adaptador Bluetooth...", ConsoleColor.Yellow);
        try {
            ServiceController sc = new ServiceController("bthserv");
            if (sc.Status != ServiceControllerStatus.Running) {
                RunExe("sc.exe", "config bthserv start= demand");
                try {
                    sc.Start();
                    sc.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(10));
                    Log("Servico de Bluetooth iniciado.");
                } catch (Exception ex) { Log("Nao consegui iniciar o servico: " + ex.Message); }
            }
        } catch { }
        RunPS("Get-PnpDevice -Class Bluetooth | Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI|ROOT)' -and $_.Status -ne 'OK' } | ForEach-Object { Disable-PnpDevice -InstanceId $_.InstanceId -Confirm:$false; Start-Sleep 2; Enable-PnpDevice -InstanceId $_.InstanceId -Confirm:$false }", true);
        Log("Se continuar sem adaptador: confira se ele esta plugado, se o Modo Aviao esta desligado e se o driver esta instalado.", ConsoleColor.Yellow);
    }

    static bool EsperarConectado(IntPtr radio, ulong addr, int segundos) {
        for (int i = 0; i < segundos; i++) {
            Thread.Sleep(1000);
            foreach (BtDev d in BT.Scan(radio, false, 1)) {
                if (d.Address == addr && d.Connected) return true;
            }
        }
        return false;
    }

#if WINRT
    static string PairWinRT(BtDev c) {
        try {
            string alvo = c.Mac.Replace(":", "").ToLowerInvariant();
            string aqs = "System.Devices.Aep.ProtocolId:=\"{e0cbf06c-cd8b-4647-bb8a-263b43f0f974}\"";
            string[] props = new string[] { "System.Devices.Aep.IsPaired", "System.Devices.Aep.CanPair", "System.Devices.Aep.DeviceAddress" };
            for (int tentativa = 0; tentativa < 2; tentativa++) {
                DeviceInformationCollection col = DeviceInformation.FindAllAsync(aqs, props, DeviceInformationKind.AssociationEndpoint).AsTask().Result;
                foreach (DeviceInformation di in col) {
                    string end = "";
                    if (di.Properties.ContainsKey("System.Devices.Aep.DeviceAddress") && di.Properties["System.Devices.Aep.DeviceAddress"] != null) {
                        end = di.Properties["System.Devices.Aep.DeviceAddress"].ToString().Replace(":", "").ToLowerInvariant();
                    }
                    bool achou = (end == alvo) || (end == "" && di.Name == c.Name);
                    if (!achou) continue;
                    if (di.Pairing.IsPaired) return "AlreadyPaired";
                    DeviceInformationCustomPairing cp = di.Pairing.Custom;
                    cp.PairingRequested += (s, a) => {
                        if (a.PairingKind == DevicePairingKinds.ProvidePin) a.Accept("0000");
                        else a.Accept();
                    };
                    DevicePairingResult r = cp.PairAsync(DevicePairingKinds.ConfirmOnly | DevicePairingKinds.ProvidePin | DevicePairingKinds.ConfirmPinMatch, DevicePairingProtectionLevel.None).AsTask().Result;
                    return r.Status.ToString();
                }
            }
            return "dispositivo nao apareceu para o Windows";
        } catch (Exception ex) { return "erro: " + ex.Message; }
    }
#endif

    static bool ParearControle(IntPtr radio, BtDev c) {
        Log("Pareando \"" + c.Name + "\" [" + c.Mac + "]...", ConsoleColor.Cyan);
#if WINRT
        string st = PairWinRT(c);
        Log("Pareamento pelo Windows (metodo moderno): " + st);
        if (st == "Paired" || st == "AlreadyPaired") {
            BT.SetHid(radio, c, true);
            if (EsperarConectado(radio, c.Address, 8)) return true;
            BT.Reconnect(radio, c);
            if (EsperarConectado(radio, c.Address, 8)) return true;
        }
#endif
        string info = BT.Pair(radio, c);
        Log("Resultado do pareamento (metodo antigo): " + info);
        if (EsperarConectado(radio, c.Address, 6)) return true;
        if (BT.PairOk) {
            Log("Pareado, forcando a conexao...", ConsoleColor.Yellow);
            BT.Reconnect(radio, c);
            if (EsperarConectado(radio, c.Address, 8)) return true;
        }
        return false;
    }

    static void Run() {
        if (!silent) {
            try {
                Console.Title = "Controle PS4 - conexao automatica";
                Console.Clear();
                Console.ForegroundColor = ConsoleColor.Cyan;
                Console.WriteLine("=== Controle PS4: conexao automatica ===");
                Console.ForegroundColor = ConsoleColor.White;
                Console.WriteLine("Segure PS + SHARE no controle ate piscar rapido (duas piscadas seguidas).");
                Console.ForegroundColor = ConsoleColor.DarkGray;
                Console.WriteLine("Teclas: R = refazer pareamento | S = config. Bluetooth | I = iniciar com o PC | U = remover | Q = sair");
                Console.ResetColor();
                Console.WriteLine();
            } catch { }
        }
        Log("Windows " + Environment.OSVersion.Version + " | processo de " + (Environment.Is64BitProcess ? "64" : "32") + " bits");
        string ad = RunPS("Get-PnpDevice -Class Bluetooth | Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI|ROOT)' } | ForEach-Object { $_.FriendlyName + ' [' + $_.Status + ']' }", true);
        foreach (string linha in ad.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)) Log("Adaptador: " + linha);
        Log("Servico Bluetooth: " + ServicoStatus());
        Log("Log salvo em: " + logFile, ConsoleColor.DarkGray);

        Dictionary<string, int> falhasRec = new Dictionary<string, int>();
        Dictionary<string, int> falhasPar = new Dictionary<string, int>();
        Dictionary<string, bool> jaAvisou = new Dictionary<string, bool>();
        Dictionary<string, DateTime> ultimaTent = new Dictionary<string, DateTime>();
        bool abriuConfig = false, reset = false, conectadoAntes = false;
        int semRadio = 0;
        DateTime ultimaInq = DateTime.MinValue;

        while (true) {
            if (!silent) {
                try {
                    while (Console.KeyAvailable) {
                        ConsoleKey k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.R) { reset = true; Log("Reset pedido: vou refazer o pareamento do zero.", ConsoleColor.Yellow); }
                        else if (k == ConsoleKey.S) { Process.Start("ms-settings:bluetooth"); }
                        else if (k == ConsoleKey.I) { Instalar(); }
                        else if (k == ConsoleKey.U) { Desinstalar(); }
                        else if (k == ConsoleKey.Q) { Log("Saindo."); return; }
                    }
                } catch { }
            }

            IntPtr radio = BT.OpenRadio();
            if (radio == IntPtr.Zero) {
                semRadio++;
                Log("Nenhum adaptador Bluetooth ativo encontrado.", ConsoleColor.Red);
                if (semRadio == 1 || semRadio % 6 == 0) CorrigirAdaptador();
                Thread.Sleep(5000);
                continue;
            }
            semRadio = 0;

            try {
                bool fazInq = !conectadoAntes || (DateTime.Now - ultimaInq).TotalSeconds > 60;
                if (fazInq) ultimaInq = DateTime.Now;
                List<BtDev> lista = BT.Scan(radio, fazInq, 6);
                List<BtDev> ctrls = new List<BtDev>();
                foreach (BtDev d in lista) { if (d.IsController) ctrls.Add(d); }
                conectadoAntes = false;
                foreach (BtDev d in ctrls) { if (d.Connected) conectadoAntes = true; }

                if (ctrls.Count == 0) {
                    Log(string.Format("Procurando... ({0} dispositivo(s) Bluetooth por perto, nenhum controle ainda)", lista.Count), ConsoleColor.DarkGray);
                }

                foreach (BtDev c in ctrls) {
                    string mac = c.Mac;
                    if (!falhasRec.ContainsKey(mac)) { falhasRec[mac] = 0; falhasPar[mac] = 0; jaAvisou[mac] = false; }

                    if (c.Connected && !reset) {
                        if (!jaAvisou[mac]) {
                            Log("CONECTADO: " + c.Name + " [" + mac + "]", ConsoleColor.Green);
                            Aviso("Controle conectado!");
                            jaAvisou[mac] = true;
                        }
                        falhasRec[mac] = 0; falhasPar[mac] = 0;
                        continue;
                    }
                    jaAvisou[mac] = false;

                    bool pareado = c.Remembered && c.Authenticated;
                    if (reset && pareado) {
                        Log("Removendo pareamento antigo...", ConsoleColor.Yellow);
                        BT.Remove(c);
                        Thread.Sleep(2000);
                        pareado = false;
                    }
                    reset = false;

                    if (pareado) {
                        falhasRec[mac]++;
                        Log("Controle pareado mas desconectado. Tentando reconectar (tentativa " + falhasRec[mac] + ")...", ConsoleColor.Yellow);
                        BT.Reconnect(radio, c);
                        if (EsperarConectado(radio, c.Address, 5)) {
                            Log("CONECTADO: " + c.Name + " [" + mac + "]", ConsoleColor.Green);
                            Aviso("Controle conectado!");
                            jaAvisou[mac] = true; falhasRec[mac] = 0;
                            continue;
                        }
                        bool piscando = c.AgeSec < 40;
                        if ((piscando && falhasRec[mac] >= 2) || falhasRec[mac] >= 4) {
                            Log("Reconexao nao funcionou. Apagando pareamento velho e pareando de novo...", ConsoleColor.Yellow);
                            BT.Remove(c);
                            Thread.Sleep(2000);
                            pareado = false;
                            falhasRec[mac] = 0;
                        } else {
                            continue;
                        }
                    }

                    if (!pareado) {
                        if (ultimaTent.ContainsKey(mac) && (DateTime.Now - ultimaTent[mac]).TotalSeconds < 20) continue;
                        ultimaTent[mac] = DateTime.Now;
                        if (ParearControle(radio, c)) {
                            Log("CONECTADO: " + c.Name + " [" + mac + "]", ConsoleColor.Green);
                            Aviso("Controle encontrado e conectado!");
                            jaAvisou[mac] = true; falhasPar[mac] = 0;
                        } else {
                            falhasPar[mac]++;
                            Log("Nao consegui conectar (falha " + falhasPar[mac] + ").", ConsoleColor.Red);
                            if (falhasPar[mac] >= 3 && !abriuConfig) {
                                abriuConfig = true;
                                Log("Plano B: abrindo o Bluetooth do Windows. Clique em Adicionar dispositivo > Bluetooth > Wireless Controller.", ConsoleColor.Yellow);
                                try { Process.Start("ms-settings:bluetooth"); } catch { }
                            }
                        }
                    }
                }
            }
            catch (Exception ex) { Log("ERRO: " + ex.Message, ConsoleColor.Red); }
            finally { BT.CloseRadio(radio); }

            Thread.Sleep(conectadoAntes ? 3000 : 1000);
        }
    }

    public static int Main(string[] args) {
        logFile = Path.Combine(Path.GetTempPath(), "controle-ps4-log.txt");
        bool soInstalar = false, soDesinstalar = false;
        foreach (string a in args) {
            string x = a.ToLowerInvariant();
            if (x == "/silencioso") silent = true;
            else if (x == "/instalar") soInstalar = true;
            else if (x == "/desinstalar") soDesinstalar = true;
        }
        if (soInstalar) { Instalar(); return 0; }
        if (soDesinstalar) { Desinstalar(); return 0; }

        try {
            string meu = Process.GetCurrentProcess().ProcessName;
            foreach (Process p in Process.GetProcessesByName(meu)) {
                if (p.Id != Process.GetCurrentProcess().Id) { try { p.Kill(); } catch { } }
            }
        } catch { }

        if (silent) { try { ShowWindow(GetConsoleWindow(), 0); } catch { } }

        try { Run(); }
        catch (Exception e) {
            Log("ERRO FATAL: " + e.ToString(), ConsoleColor.Red);
            if (!silent) { Console.WriteLine("Aperte Enter para sair."); Console.ReadLine(); }
            return 1;
        }
        return 0;
    }
}
