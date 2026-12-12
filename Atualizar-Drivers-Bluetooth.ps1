$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'Drivers Bluetooth - atualizar e deixar compativel'

# ---- precisa ser administrador ----
$ehAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $ehAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"')
    exit
}

$fabricantes = @{
    '0A12' = 'Cambridge Silicon Radio (CSR) - chip de muitos dongles genericos'
    '0BDA' = 'Realtek'
    '8087' = 'Intel'
    '0CF3' = 'Qualcomm Atheros'
    '04CA' = 'Lite-On (Atheros/Qualcomm)'
    '13D3' = 'IMC Networks (Realtek/MediaTek)'
    '0489' = 'Foxconn / Hon Hai'
    '0E8D' = 'MediaTek'
    '0A5C' = 'Broadcom'
    '413C' = 'Dell (Broadcom)'
    '1286' = 'Marvell'
    '2357' = 'TP-Link'
    '0930' = 'Toshiba'
}

function Titulo($t) { Write-Host ''; Write-Host "=== $t ===" -ForegroundColor Cyan }
function Ok($t)    { Write-Host $t -ForegroundColor Green }
function Aviso($t) { Write-Host $t -ForegroundColor Yellow }
function Erro($t)  { Write-Host $t -ForegroundColor Red }
function Prop($id, $key) { try { (Get-PnpDeviceProperty -InstanceId $id -KeyName $key -ErrorAction Stop).Data } catch { $null } }

function Get-Adaptadores {
    Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -match '^(USB|PCI)\\' }
}

function Info-Adaptador($a) {
    $id  = $a.InstanceId
    $ver = Prop $id 'DEVPKEY_Device_DriverVersion'
    $dat = Prop $id 'DEVPKEY_Device_DriverDate'
    $pro = Prop $id 'DEVPKEY_Device_DriverProvider'
    $inf = Prop $id 'DEVPKEY_Device_DriverInfPath'
    $cod = Prop $id 'DEVPKEY_Device_ProblemCode'
    $m = [regex]::Match($id, 'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})')
    [pscustomobject]@{
        Nome = $a.FriendlyName; Status = $a.Status; Id = $id
        Versao = $ver; Data = $dat; Provedor = $pro; Inf = $inf; Problema = $cod
        VID = $(if ($m.Success) { $m.Groups[1].Value } else { '' })
        PID = $(if ($m.Success) { $m.Groups[2].Value } else { '' })
    }
}

function Diagnostico {
    Titulo 'Adaptadores Bluetooth encontrados'
    $lista = @(Get-Adaptadores)
    if ($lista.Count -eq 0) {
        Erro 'Nenhum adaptador Bluetooth foi detectado pelo Windows.'
        Write-Host 'Dispositivos USB com problema (o adaptador pode estar aqui):'
        Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'OK' -and $_.InstanceId -match '^USB' } |
            ForEach-Object { Write-Host ('  - {0} [{1}] {2}' -f $_.FriendlyName, $_.Status, $_.InstanceId) }
        Aviso 'Teste outra porta USB (de preferencia USB 2.0) e tente de novo.'
        return
    }
    foreach ($a in $lista) {
        $i = Info-Adaptador $a
        Write-Host ''
        Write-Host ('Adaptador : ' + $i.Nome) -ForegroundColor White
        Write-Host ('Status    : ' + $i.Status + $(if ($i.Problema) { "  (codigo de problema $($i.Problema))" } else { '' }))
        Write-Host ('Driver    : versao {0} | data {1} | provedor {2}' -f $i.Versao, $i.Data, $i.Provedor)
        if ($i.VID) {
            $fab = $fabricantes[$i.VID]
            if (-not $fab) { $fab = 'fabricante desconhecido' }
            Write-Host ('Chip/ID   : VID_{0} PID_{1} -> {2}' -f $i.VID, $i.PID, $fab)
            if ($i.VID -eq '0A12') {
                Aviso 'Dica: dongles CSR genericos costumam ser clones. Drivers "novos" de terceiros pioram'
                Aviso '      a situacao; o driver generico da Microsoft (opcao 5) costuma ser o melhor.'
            }
        } else {
            Write-Host 'Chip/ID   : adaptador interno (placa/notebook)'
        }
    }
}

function Desligar-Economia {
    Titulo 'Desligando a economia de energia do adaptador (evita queda e "dispositivo nao responde")'
    $pm = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)
    foreach ($a in Get-Adaptadores) {
        $achou = $false
        foreach ($p in $pm) {
            if ($p.InstanceName -like ($a.InstanceId + '*')) {
                $achou = $true
                if ($p.Enable) {
                    $p.Enable = $false
                    Set-CimInstance -InputObject $p -ErrorAction SilentlyContinue
                    Ok ('Economia desligada para: ' + $a.FriendlyName)
                } else { Write-Host ('Ja estava desligada: ' + $a.FriendlyName) }
            }
        }
        if (-not $achou) { Aviso ('Nao consegui ajustar a energia de: ' + $a.FriendlyName) }
    }
}

function Limpar-Fantasmas {
    Titulo 'Removendo dispositivos Bluetooth/controles antigos (fantasmas)'
    $fant = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object {
        -not $_.Present -and (($_.Class -eq 'Bluetooth') -or ($_.FriendlyName -match 'Wireless Controller|DUALSHOCK|DualSense'))
    })
    if ($fant.Count -eq 0) { Write-Host 'Nada para limpar.'; return }
    foreach ($d in $fant) {
        pnputil /remove-device "$($d.InstanceId)" 2>&1 | Out-Null
        Write-Host ('Removido: ' + $d.FriendlyName)
    }
}

function Atualizar-WindowsUpdate {
    Titulo 'Procurando drivers de Bluetooth no Windows Update (precisa de internet)'
    foreach ($sv in 'wuauserv', 'bits') {
        $s = Get-Service $sv -ErrorAction SilentlyContinue
        if ($s -and $s.Status -ne 'Running') { Start-Service $sv -ErrorAction SilentlyContinue }
    }
    try {
        $session  = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $searcher.ServerSelection = 2
        Write-Host 'Buscando... (pode levar 1 a 3 minutos)'
        $res = $searcher.Search("IsInstalled=0 and Type='Driver'")
        $achados = @()
        foreach ($u in $res.Updates) {
            if ($u.DriverClass -eq 'Bluetooth' -or $u.Title -match 'Bluetooth') { $achados += $u }
        }
        if ($achados.Count -eq 0) {
            Aviso 'O Windows Update nao tem driver de Bluetooth mais novo para o seu adaptador.'
            Write-Host 'Use a opcao 6 para procurar o driver do fabricante.'
            return
        }
        $colecao = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $achados) {
            Write-Host ('Encontrado: {0}  (versao de {1})' -f $u.Title, $u.DriverVerDate) -ForegroundColor White
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            $null = $colecao.Add($u)
        }
        Write-Host 'Baixando...'
        $dl = $session.CreateUpdateDownloader()
        $dl.Updates = $colecao
        $null = $dl.Download()
        Write-Host 'Instalando...'
        $inst = $session.CreateUpdateInstaller()
        $inst.Updates = $colecao
        $r = $inst.Install()
        if ($r.ResultCode -eq 2) { Ok 'Driver instalado com sucesso.' } else { Erro ('Instalacao terminou com codigo ' + $r.ResultCode) }
        if ($r.RebootRequired) { Aviso 'E preciso REINICIAR o computador para concluir.' }
    } catch {
        Erro ('Nao consegui falar com o Windows Update: ' + $_.Exception.Message)
    }
}

function Reinstalar-Adaptador {
    Titulo 'Reinstalando o driver do adaptador (o Windows detecta e instala de novo)'
    foreach ($a in Get-Adaptadores) {
        Write-Host ('Removendo: ' + $a.FriendlyName)
        pnputil /remove-device "$($a.InstanceId)" 2>&1 | Out-Null
    }
    Start-Sleep 3
    pnputil /scan-devices 2>&1 | Out-Null
    Start-Sleep 5
    Ok 'Pronto. Se o adaptador sumiu da lista, tire e ponha de novo na USB.'
}

function Usar-DriverGenerico {
    Titulo 'Trocar para o driver generico da Microsoft (recomendado p/ dongles CSR e genericos)'
    $lista = @(Get-Adaptadores)
    if ($lista.Count -eq 0) { Erro 'Nenhum adaptador encontrado.'; return }
    Aviso 'Isso remove o driver de terceiros do adaptador; o Windows volta ao driver que ja vem nele.'
    $c = Read-Host 'Digite S para continuar'
    if ($c -notmatch '^[sS]') { return }
    try { Checkpoint-Computer -Description 'Antes de trocar driver Bluetooth' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Ok 'Ponto de restauracao criado.' }
    catch { Aviso 'Nao foi possivel criar ponto de restauracao (continuando).' }
    foreach ($a in $lista) {
        $inf = Prop $a.InstanceId 'DEVPKEY_Device_DriverInfPath'
        if ($inf -match '^oem\d+\.inf$') {
            Write-Host ('Removendo driver de terceiros ' + $inf + ' de ' + $a.FriendlyName)
            pnputil /delete-driver $inf /uninstall /force 2>&1 | Out-Null
        } else {
            Write-Host ('{0} ja usa o driver da Microsoft ({1}).' -f $a.FriendlyName, $inf)
        }
    }
    Start-Sleep 3
    pnputil /scan-devices 2>&1 | Out-Null
    Ok 'Concluido. Reinicie o PC para finalizar.'
}

function Buscar-Fabricante {
    Titulo 'Procurar o driver do fabricante'
    foreach ($a in Get-Adaptadores) {
        $i = Info-Adaptador $a
        if ($i.VID) {
            $q = "driver bluetooth USB VID_$($i.VID) PID_$($i.PID) Windows 10 11"
            Write-Host ('Abrindo busca para ' + $i.Nome + ' (VID_' + $i.VID + ' PID_' + $i.PID + ')')
            Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($q))
        } else {
            $q = "driver bluetooth $($i.Nome) Windows 11 fabricante do notebook"
            Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($q))
        }
    }
    Write-Host 'Abrindo tambem as atualizacoes opcionais do Windows (drivers extras ficam la)...'
    Start-Process 'ms-settings:windowsupdate-optionalupdates'
}

function Reiniciar-Servicos {
    Titulo 'Reiniciando os servicos de Bluetooth'
    $s = Get-Service bthserv -ErrorAction SilentlyContinue
    if ($s) {
        if ($s.StartType -eq 'Disabled') { Set-Service bthserv -StartupType Manual }
        Restart-Service bthserv -Force -ErrorAction SilentlyContinue
    }
    Get-Service 'BluetoothUserService*' -ErrorAction SilentlyContinue | Restart-Service -Force -ErrorAction SilentlyContinue
    Ok 'Servicos reiniciados.'
}

function Fazer-Tudo {
    Diagnostico
    Desligar-Economia
    Limpar-Fantasmas
    Atualizar-WindowsUpdate
    Reiniciar-Servicos
    Titulo 'Resumo'
    Ok 'Feito. REINICIE o computador e depois abra o programa do controle (INICIAR.bat).'
    Aviso 'Se ainda falhar, rode a opcao 5 (driver generico) e reinicie de novo.'
}

while ($true) {
    Clear-Host
    Write-Host '=== Drivers Bluetooth: atualizar e deixar compativel ===' -ForegroundColor Cyan
    Write-Host ''
    Write-Host ' 1 - FAZER TUDO (recomendado)'
    Write-Host ' 2 - Diagnostico (mostra adaptador, chip e driver)'
    Write-Host ' 3 - Buscar e instalar drivers de Bluetooth no Windows Update'
    Write-Host ' 4 - Reinstalar o driver do adaptador'
    Write-Host ' 5 - Usar o driver generico da Microsoft (dongles CSR/genericos)'
    Write-Host ' 6 - Procurar o driver do fabricante na internet'
    Write-Host ' 7 - Desligar economia de energia do adaptador'
    Write-Host ' 8 - Limpar controles/dispositivos antigos e reiniciar servicos'
    Write-Host ' 0 - Sair'
    Write-Host ''
    $op = Read-Host 'Escolha'
    switch ($op) {
        '1' { Fazer-Tudo }
        '2' { Diagnostico }
        '3' { Atualizar-WindowsUpdate }
        '4' { Reinstalar-Adaptador }
        '5' { Usar-DriverGenerico }
        '6' { Buscar-Fabricante }
        '7' { Desligar-Economia }
        '8' { Limpar-Fantasmas; Reiniciar-Servicos }
        '0' { exit }
        default { continue }
    }
    Write-Host ''
    Read-Host 'Enter para voltar ao menu'
}
