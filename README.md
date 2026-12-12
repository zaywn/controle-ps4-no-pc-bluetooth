# Controle PS4 no PC — conexão automática por Bluetooth

## ⬇️ BAIXAR E USAR AGORA (sem estresse)

### [Clique aqui para baixar tudo em ZIP](https://github.com/zaywn/controle-ps4-no-pc-bluetooth/archive/refs/heads/main.zip)

Depois é só:

1. **Extraia o ZIP** (botão direito > Extrair tudo). Não rode de dentro do zip.
2. Dê dois cliques em **`INICIAR.bat`** e aceite o aviso de administrador.
3. Segure **PS + SHARE** no controle até a luz piscar rápido.
4. Pronto — o programa acha, pareia e conecta sozinho.

> Se o Windows mostrar “protegeu o seu computador”, clique em **Mais informações > Executar assim mesmo**. Isso acontece porque o programa é compilado na sua máquina e não tem assinatura paga.

---

Jeito fácil de conectar o controle de PS4 (DualShock 4) no PC com Windows, sem ficar abrindo as configurações de Bluetooth toda vez.

O programa procura o controle, pareia, conecta e, se a conexão cair ou o pareamento antigo travar, tenta reconectar ou refazer o pareamento sozinho.

> Também reconhece DualSense pelo nome/classe Bluetooth, mas o foco e os testes descritos aqui são o controle de PS4.

## Como usar

1. Baixe o `.zip` e extraia **tudo** (botão direito > Extrair tudo). Não rode de dentro do zip.
2. Dê dois cliques em **`INICIAR.bat`**.
   - Na primeira vez, ele cria o `ControlePS4.exe` sozinho usando o compilador que já vem no Windows.
   - Aceite o aviso de administrador — é necessário para reparar/parear o Bluetooth.
3. No controle, segure **PS + SHARE** até a luz piscar rápido.
4. Espere o programa achar o controle, parear e conectar.

Pronto. Na janela do programa:

| Tecla | O que faz |
| --- | --- |
| `R` | Refazer o pareamento do zero |
| `S` | Abrir as configurações de Bluetooth do Windows |
| `I` | Iniciar escondido junto com o Windows |
| `U` | Remover o início automático |
| `Q` | Sair |

## Se o Windows avisar “protegeu o seu computador”

Clique em **Mais informações > Executar assim mesmo**.

Dica: antes de extrair, clique com o botão direito no `.zip` > **Propriedades** > marque **Desbloquear** > OK. Isso costuma evitar esse aviso.

## Se não funcionar

- Confira se o Bluetooth do PC está ligado e se o adaptador está plugado.
- O log fica em `%TEMP%\controle-ps4-log.txt` — cole esse caminho no Executar do Windows (`Windows + R`).
- Se o Windows disser “dispositivo não responde” ou o adaptador falhar, rode **`Atualizar-Drivers.bat`** e escolha **1 (FAZER TUDO)**. Depois reinicie o PC.

O menu de drivers consegue, entre outras coisas:

- mostrar o adaptador, driver, versão e fabricante;
- desligar a economia de energia do adaptador;
- remover dispositivos/controles antigos (“fantasmas”);
- procurar driver no Windows Update;
- reinstalar o adaptador;
- voltar para o driver genérico da Microsoft (útil em dongles CSR/genéricos);
- abrir a busca do driver do fabricante.

## Arquivos

| Arquivo | Para que serve |
| --- | --- |
| `INICIAR.bat` | Abre tudo e cria o EXE se precisar |
| `ControlePS4.cs` | Código-fonte do programa |
| `Construir-EXE.bat` | Recria o EXE com o compilador do Windows |
| `app.manifest` | Pede permissão de administrador |
| `ControlePS4.ps1` | Versão de reserva em PowerShell |
| `Atualizar-Drivers.bat` | Menu para atualizar/reparar o driver Bluetooth |
| `Atualizar-Drivers-Bluetooth.ps1` | Código do menu de drivers |
| `LEIA-ME.txt` | Instruções rápidas |

## Segurança / transparência

- O código-fonte está aberto aqui no repositório: dá para ler antes de rodar.
- O programa pede administrador porque mexe no pareamento, no serviço de Bluetooth e, no menu de drivers, pode remover/reinstalar o adaptador.
- O menu de drivers pode criar ponto de restauração antes de trocar o driver, procurar atualizações no Windows Update e abrir uma busca no Google pelo driver do fabricante.
- Não rode scripts que você não leu, de ninguém — inclusive deste repositório. Leia, compare e, se preferir, compile você mesmo com `Construir-EXE.bat`.

## Requisitos

- Windows com Bluetooth funcionando
- Controle de PS4 carregado
- Permissão de administrador

---

## English summary

**PS4 Controller on PC via Bluetooth — easy auto-pair and reconnect fix for Windows.**

If your DualShock 4 / Wireless Controller won't connect, won't pair, disconnects, or Windows says the Bluetooth device is not responding, this tool scans for the controller, pairs it, connects it, reconnects it when it drops, and can remove a broken old pairing and pair again automatically. It also includes a Bluetooth driver repair menu.

Keywords: PS4 controller PC Bluetooth, DualShock 4 Windows, Wireless Controller not connecting, controle PS4 no PC, controle de PS4 não conecta, parear controle PS4 Bluetooth, PS + Share pairing.
