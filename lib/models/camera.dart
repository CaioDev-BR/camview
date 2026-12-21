/// Configuração de uma câmera Xiongmai/iCSee acessada diretamente na rede local.
class CameraConfig {
  CameraConfig({
    required this.id,
    required this.name,
    required this.host,
    this.rtspPort = 554,
    this.dvripPort = 34567,
    required this.username,
    required this.password,
    this.channel = 0,
    this.mainStream = true,
  });

  final String id;
  String name;
  String host;
  int rtspPort;
  int dvripPort;
  String username;
  String password;
  int channel;
  bool mainStream;

  /// URL RTSP no formato nativo das câmeras Xiongmai.
  ///
  /// Exemplo verificado nas câmeras deste projeto:
  /// rtsp://192.168.1.28:554/user=USER_password=PASS_channel=0_stream=0.sdp?real_stream
  String rtspUrl({bool? main}) {
    final stream = (main ?? mainStream) ? 0 : 1;
    return 'rtsp://$host:$rtspPort/user=${username}_password=$password'
        '_channel=${channel}_stream=$stream.sdp?real_stream';
  }

  CameraConfig copyWith({
    String? name,
    String? host,
    int? rtspPort,
    int? dvripPort,
    String? username,
    String? password,
    int? channel,
    bool? mainStream,
  }) {
    return CameraConfig(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      rtspPort: rtspPort ?? this.rtspPort,
      dvripPort: dvripPort ?? this.dvripPort,
      username: username ?? this.username,
      password: password ?? this.password,
      channel: channel ?? this.channel,
      mainStream: mainStream ?? this.mainStream,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'rtspPort': rtspPort,
        'dvripPort': dvripPort,
        'username': username,
        'password': password,
        'channel': channel,
        'mainStream': mainStream,
      };

  factory CameraConfig.fromJson(Map<String, dynamic> json) => CameraConfig(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Câmera',
        host: json['host'] as String? ?? '',
        rtspPort: (json['rtspPort'] as num?)?.toInt() ?? 554,
        dvripPort: (json['dvripPort'] as num?)?.toInt() ?? 34567,
        username: json['username'] as String? ?? 'admin',
        password: json['password'] as String? ?? '',
        channel: (json['channel'] as num?)?.toInt() ?? 0,
        mainStream: json['mainStream'] as bool? ?? true,
      );
}
