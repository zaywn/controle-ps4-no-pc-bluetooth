param([switch]$Silencioso)

$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'Controle PS4 - conexao automatica'

# ---------- 1) Rodar como administrador (precisa para reparar o Bluetooth) ----------
$ehAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $ehAdmin) {
    $args2 = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    if ($Silencioso) { $args2 += ' -Silencioso' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $args2
    exit
}

# ---------- 2) Encerrar outra copia ja rodando ----------
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*ControlePS4.ps1*' -and $_.ProcessId -ne $PID } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

$logFile = Join-Path $env:TEMP 'controle-ps4-log.txt'
function Log($t, $cor = 'Gray') {
    $l = '{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $t
    if (-not $Silencioso) { Write-Host $l -ForegroundColor $cor }
    Add-Content -Path $logFile -Value $l -ErrorAction SilentlyContinue
}

# ---------- 3) Codigo nativo: API Bluetooth do Windows (bthprops.cpl) ----------
$csharp = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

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
'@

try { Add-Type -TypeDefinition $csharp -ErrorAction Stop }
catch {
    Write-Host 'ERRO ao preparar o componente Bluetooth:' -ForegroundColor Red
    Write-Host $_.Exception.Message
    Read-Host 'Enter para sair'
    exit
}

# ---------- 4) Ajudantes do Windows Runtime (radio ligado/desligado e pareamento alternativo) ----------
$winrtOk = $true
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Devices.Enumeration.DeviceInformation, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
    $null = [Windows.Devices.Enumeration.DeviceInformationCollection, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
    $null = [Windows.Devices.Enumeration.DevicePairingResult, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
    $null = [Windows.Devices.Radios.Radio, Windows.System.Devices, ContentType = WindowsRuntime]
    $null = [Windows.Devices.Radios.RadioAccessStatus, Windows.System.Devices, ContentType = WindowsRuntime]
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
} catch { $winrtOk = $false }

function Await($op, [Type]$tipo) {
    $task = $asTask.MakeGenericMethod($tipo).Invoke($null, @($op))
    if ($task.Wait(40000)) { return $task.Result }
    return $null
}

function Ligar-RadioWindows {
    if (-not $winrtOk) { return }
    try {
        $null = Await ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus])
        $radios = Await ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
        foreach ($r in $radios) {
            if ($r.Kind -eq 'Bluetooth' -and $r.State -ne 'On') {
                Log 'Bluetooth estava DESLIGADO no Windows. Ligando...' Yellow
                $null = Await ($r.SetStateAsync('On')) ([Windows.Devices.Radios.RadioAccessStatus])
            }
        }
    } catch { Log ('Aviso (radio): ' + $_.Exception.Message) }
}

function Corrigir-Adaptador {
    Log 'Tentando consertar o adaptador Bluetooth...' Yellow
    $svc = Get-Service bthserv -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.StartType -eq 'Disabled') { Set-Service bthserv -StartupType Manual }
        if ($svc.Status -ne 'Running') { Start-Service bthserv -ErrorAction SilentlyContinue; Log 'Servico de Bluetooth iniciado.' }
    }
    Ligar-RadioWindows
    $adaptadores = Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI|ROOT)\\' }
    foreach ($a in $adaptadores) {
        if ($a.Status -ne 'OK') {
            Log ('Adaptador "{0}" com status {1}. Reiniciando o driver...' -f $a.FriendlyName, $a.Status) Yellow
            Disable-PnpDevice -InstanceId $a.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
            Start-Sleep 2
            Enable-PnpDevice -InstanceId $a.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
            Start-Sleep 3
        }
    }
}

function Parear-WinRT($nome) {
    if (-not $winrtOk) { return $false }
    try {
        $aqs   = 'System.Devices.Aep.ProtocolId:="{e0cbf06c-cd8b-4647-bb8a-263b43f0f974}"'
        $props = [string[]]@('System.Devices.Aep.IsPaired', 'System.Devices.Aep.CanPair')
        $kind  = [Windows.Devices.Enumeration.DeviceInformationKind]::AssociationEndpoint
        $achados = Await ([Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($aqs, $props, $kind)) ([Windows.Devices.Enumeration.DeviceInformationCollection])
        foreach ($d in $achados) {
            if ($d.Name -eq $nome -and -not $d.Properties['System.Devices.Aep.IsPaired']) {
                $res = Await ($d.Pairing.PairAsync()) ([Windows.Devices.Enumeration.DevicePairingResult])
                if ($res) { Log ('Metodo alternativo (WinRT): ' + $res.Status) }
                if ($res -and ($res.Status -eq 'Paired' -or $res.Status -eq 'AlreadyPaired')) { return $true }
            }
        }
    } catch { Log ('Aviso (WinRT): ' + $_.Exception.Message) }
    return $false
}

function Conectado-Agora($radio, $mac) {
    $l = [BT]::Scan($radio, $false, 1)
    if (@($l | Where-Object { $_.Mac -eq $mac -and $_.Connected }).Count -gt 0) { return $true }
    $p = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object {
        $_.FriendlyName -match 'Wireless Controller|DUALSHOCK|DualSense' -and $_.Status -eq 'OK' -and $_.InstanceId -match '00001124|BTH'
    }
    return [bool]$p
}

function Aviso($texto) {
    [Console]::Beep(880, 150); [Console]::Beep(1175, 200)
    if ($Silencioso) {
        try {
            Add-Type -AssemblyName System.Windows.Forms, System.Drawing
            $ni = New-Object System.Windows.Forms.NotifyIcon
            $ni.Icon = [System.Drawing.SystemIcons]::Information
            $ni.Visible = $true
            $ni.ShowBalloonTip(4000, 'Controle PS4', $texto, 'Info')
            Start-Sleep 5
            $ni.Dispose()
        } catch { }
    }
}

function Parear-Controle($radio, $c) {
    $mac = $c.Mac
    Log ('Pareando "{0}" [{1}]...' -f $c.Name, $mac) Cyan
    $info = [BT]::Pair($radio, $c)
    Log ('Resultado do pareamento: ' + $info)
    Start-Sleep 3
    if (Conectado-Agora $radio $mac) { return $true }
    if ([BT]::PairOk) {
        Log 'Pareado, forcando conexao...' Yellow
        [BT]::Reconnect($radio, $c) | Out-Null
        Start-Sleep 4
        if (Conectado-Agora $radio $mac) { return $true }
    }
    Log 'Tentando metodo alternativo do Windows...' Yellow
    if (Parear-WinRT $c.Name) {
        Start-Sleep 3
        if (Conectado-Agora $radio $mac) { return $true }
    }
    return $false
}

# ---------- 5) Diagnostico inicial ----------
if (-not $Silencioso) {
    Clear-Host
    Write-Host '=== Controle PS4: conexao automatica ===' -ForegroundColor Cyan
    Write-Host 'Segure PS + SHARE no controle ate piscar rapido (duas piscadas seguidas).' -ForegroundColor White
    Write-Host 'Teclas:  R = refazer pareamento do zero | S = abrir config. Bluetooth | Q = sair' -ForegroundColor DarkGray
    Write-Host ''
}
Log ('Windows ' + [Environment]::OSVersion.Version + ' | administrador: ' + $ehAdmin)
Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI|ROOT)\\' } |
    ForEach-Object { Log ('Adaptador: {0} [{1}]' -f $_.FriendlyName, $_.Status) }
$svc = Get-Service bthserv -ErrorAction SilentlyContinue
if ($svc) { Log ('Servico Bluetooth: ' + $svc.Status) }
Ligar-RadioWindows
Log ('Arquivo de log: ' + $logFile) DarkGray

# ---------- 6) Laco principal ----------
$falhasRec   = @{}
$falhasPar   = @{}
$jaAvisou    = @{}
$abriuConfig = $false
$semRadio    = 0
$reset       = $false
$conectadoAntes = $false
$ultimaInq   = [DateTime]::MinValue

while ($true) {
    if (-not $Silencioso) {
        try {
            while ([Console]::KeyAvailable) {
                $k = [Console]::ReadKey($true).Key.ToString()
                if ($k -eq 'R') { $reset = $true; Log 'Reset pedido: vou refazer o pareamento do zero.' Yellow }
                elseif ($k -eq 'S') { Start-Process 'ms-settings:bluetooth' }
                elseif ($k -eq 'Q') { Log 'Saindo.'; exit }
            }
        } catch { }
    }

    $radio = [BT]::OpenRadio()
    if ($radio -eq [IntPtr]::Zero) {
        $semRadio++
        Log 'Nenhum adaptador Bluetooth ativo encontrado (confira se esta plugado e com driver instalado).' Red
        if ($semRadio -eq 1 -or ($semRadio % 6) -eq 0) { Corrigir-Adaptador }
        Start-Sleep 5
        continue
    }
    $semRadio = 0

    try {
        $fazInq = (-not $conectadoAntes) -or (((Get-Date) - $ultimaInq).TotalSeconds -gt 60)
        if ($fazInq) { $ultimaInq = Get-Date }
        $lista = [BT]::Scan($radio, $fazInq, 6)
        $conectadoAntes = (@($lista | Where-Object { $_.IsController -and $_.Connected }).Count -gt 0)
        $ctrls = @($lista | Where-Object { $_.IsController })

        if ($ctrls.Count -eq 0) {
            Log ('Procurando... ({0} dispositivo(s) Bluetooth por perto, nenhum controle ainda)' -f $lista.Count) DarkGray
        }

        foreach ($c in $ctrls) {
            $mac = $c.Mac
            if (-not $falhasRec.ContainsKey($mac)) { $falhasRec[$mac] = 0; $falhasPar[$mac] = 0; $jaAvisou[$mac] = $false }

            if ($c.Connected -and -not $reset) {
                if (-not $jaAvisou[$mac]) {
                    Log ('CONECTADO: {0} [{1}]' -f $c.Name, $mac) Green
                    Aviso 'Controle conectado!'
                    $jaAvisou[$mac] = $true
                }
                $falhasRec[$mac] = 0; $falhasPar[$mac] = 0
                continue
            }
            $jaAvisou[$mac] = $false

            $pareado = $c.Remembered -and $c.Authenticated
            if ($reset -and $pareado) {
                Log 'Removendo pareamento antigo...' Yellow
                [BT]::Remove($c) | Out-Null
                Start-Sleep 2
                $pareado = $false
            }
            $reset = $false

            if ($pareado) {
                $falhasRec[$mac]++
                Log ('Controle pareado mas desconectado. Tentando reconectar (tentativa {0})...' -f $falhasRec[$mac]) Yellow
                [BT]::Reconnect($radio, $c) | Out-Null
                Start-Sleep 4
                if (Conectado-Agora $radio $mac) {
                    Log ('CONECTADO: {0} [{1}]' -f $c.Name, $mac) Green
                    Aviso 'Controle conectado!'
                    $jaAvisou[$mac] = $true; $falhasRec[$mac] = 0
                    continue
                }
                $piscando = $c.AgeSec -lt 40
                if (($piscando -and $falhasRec[$mac] -ge 2) -or $falhasRec[$mac] -ge 4) {
                    Log 'Reconexao nao funcionou. Apagando pareamento velho e pareando de novo...' Yellow
                    [BT]::Remove($c) | Out-Null
                    Start-Sleep 2
                    $pareado = $false
                    $falhasRec[$mac] = 0
                } else { continue }
            }

            if (-not $pareado) {
                if (Parear-Controle $radio $c) {
                    Log ('CONECTADO: {0} [{1}]' -f $c.Name, $mac) Green
                    Aviso 'Controle encontrado e conectado!'
                    $jaAvisou[$mac] = $true; $falhasPar[$mac] = 0
                } else {
                    $falhasPar[$mac]++
                    Log ('Nao consegui conectar (falha {0}).' -f $falhasPar[$mac]) Red
                    if ($falhasPar[$mac] -ge 3 -and -not $abriuConfig) {
                        $abriuConfig = $true
                        Log 'Plano B: abrindo o Bluetooth do Windows. Clique em Adicionar dispositivo > Bluetooth > Wireless Controller.' Yellow
                        Start-Process 'ms-settings:bluetooth'
                    }
                }
            }
        }
    }
    catch { Log ('ERRO: ' + $_.Exception.Message) Red }
    finally { [BT]::CloseRadio($radio) }

    if ($conectadoAntes) { Start-Sleep 3 } else { Start-Sleep 1 }
}
