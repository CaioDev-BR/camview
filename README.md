# CamView

Aplicativo independente para acessar câmeras que usam o app **iCSee / XMEye**
(hardware Xiongmai) diretamente pela rede local, sem nuvem e sem o app do
fabricante. Roda em **Android** e **Windows** com uma única base de código.

> Projeto pessoal e privado. Não é afiliado à iCSee, XMEye ou Xiongmai.

## Funcionalidades

- Cadastro de câmeras (IP, portas RTSP/DVRIP, usuário, senha, canal)
- Monitor ao vivo com grade 1, 2, 4 ou 9 quadros e seleção de dispositivos
- Visualização ao vivo via RTSP (stream principal HD ou secundário leve)
- PTZ individual por câmera, âncora configurável e retorno automático após
  detecção
- Cartão SD: listagem, visualização e reprodução com velocidade e marcador de
  detecção
- Snapshot em JPEG e gravação local dos streams
- Registro de eventos (alarmes, erros, downloads)
- Widget da tela inicial no Android com miniaturas das câmeras
- Atualização do APK pelo próprio app (seção de atualizações nos Ajustes)
- Armazenamento das configurações no dispositivo

## Arquitetura

```
lib/
  main.dart                  entrada do app
  app.dart                   tema e MaterialApp
  models/camera.dart         configuração de câmera + URL RTSP
  services/
    camera_store.dart        persistência (SharedPreferences)
    dvrip_client.dart        protocolo DVRIP/Sofia (TCP 34567)
    sofia_hash.dart          hash de senha proprietário
  screens/
    home_screen.dart         lista de câmeras
    camera_form_screen.dart  cadastro/edição
    live_view_screen.dart    player ao vivo + PTZ + snapshot + gravação
  widgets/ptz_pad.dart       controle direcional
```

- **Vídeo**: `media_kit` (libmpv) sobre RTSP.
- **Controle**: DVRIP, o protocolo nativo das câmeras Xiongmai, implementado em
  Dart puro (`lib/services/dvrip_client.dart`).
- **Sem nuvem**: o app fala apenas com a câmera na sua rede.

### Protocolo DVRIP

Resumo do formato usado (documentado no código):

- Cabeçalho de 20 bytes: `0xFF`, versão, sessão (LE u32), sequência (LE u32),
  comando (LE u16), tamanho (LE u32).
- Login (comando `1000`) com o "sofia hash" da senha (MD5 mapeado em base62).
- Keepalive (`1006`), PTZ (`1400` → `OPPTZControl`), alarmes (`1500`/`1504`).

## Como rodar

Requisitos: Flutter 3.50+, Android SDK (para Android), Visual Studio com
"Desktop development with C++" (para Windows).

```powershell
flutter pub get
flutter run -d windows
# ou
flutter run -d android
```

Build:

```powershell
flutter build windows
flutter build apk --release
```

## Cadastro de câmera

Preencha com os dados que o app da iCSee mostra em *Configurações do
dispositivo → Informações da rede*:

| Campo      | Exemplo       |
|------------|---------------|
| IP         | 192.168.1.28  |
| Porta RTSP | 554           |
| Porta DVRIP| 34567         |
| Usuário    | admin         |
| Senha      | (a do app)    |
| Canal      | 0             |

## Acesso remoto

O app não usa nuvem. Para acessar de fora de casa, use uma VPN
(WireGuard/Tailscale) rodando **no roteador** ou em um dispositivo sempre
ligado na rede local - nunca exponha a câmera diretamente à internet.

## Atualização do app

No Android, os Ajustes têm a seção **Atualizações**: o app consulta a última
release deste repositório, baixa o APK e abre o instalador do sistema.
Enquanto o repositório for privado, informe um token do GitHub com leitura
de repositório (o token fica salvo apenas no aparelho).

## Segurança

- As credenciais ficam apenas no armazenamento local do dispositivo.
- Nenhum dado é enviado para servidores de terceiros.
- Não exponha a porta 34567/554 da câmera na internet.

## Roadmap

- Grade multi-câmera
- Detecção de movimento com gravação automática de clipes
- Áudio bidirecional (falar pela câmera)
- Onvif (quando habilitado na câmera)
