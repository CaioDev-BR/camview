import 'package:material_ui/material_ui.dart';

import '../models/camera.dart';
import '../services/camera_store.dart';

class CameraFormScreen extends StatefulWidget {
  const CameraFormScreen({super.key, required this.store, this.camera});

  final CameraStore store;
  final CameraConfig? camera;

  @override
  State<CameraFormScreen> createState() => _CameraFormScreenState();
}

class _CameraFormScreenState extends State<CameraFormScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _host;
  late final TextEditingController _rtspPort;
  late final TextEditingController _dvripPort;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _channel;

  bool _mainStream = true;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    final c = widget.camera;
    _name = TextEditingController(text: c?.name ?? '');
    _host = TextEditingController(text: c?.host ?? '');
    _rtspPort = TextEditingController(text: '${c?.rtspPort ?? 554}');
    _dvripPort = TextEditingController(text: '${c?.dvripPort ?? 34567}');
    _username = TextEditingController(text: c?.username ?? 'admin');
    _password = TextEditingController(text: c?.password ?? '');
    _channel = TextEditingController(text: '${c?.channel ?? 0}');
    _mainStream = c?.mainStream ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _rtspPort.dispose();
    _dvripPort.dispose();
    _username.dispose();
    _password.dispose();
    _channel.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final existing = widget.camera;
    final camera = CameraConfig(
      id: existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: _name.text.trim(),
      host: _host.text.trim(),
      rtspPort: int.parse(_rtspPort.text.trim()),
      dvripPort: int.parse(_dvripPort.text.trim()),
      username: _username.text.trim(),
      password: _password.text,
      channel: int.tryParse(_channel.text.trim()) ?? 0,
      mainStream: _mainStream,
    );
    if (existing == null) {
      await widget.store.add(camera);
    } else {
      await widget.store.update(camera);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.camera != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Editar câmera' : 'Nova câmera')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Nome',
                    hintText: 'Garagem, quintal...',
                    prefixIcon: Icon(Icons.label_outline),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Informe um nome' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _host,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'IP ou host',
                    hintText: '192.168.1.28',
                    prefixIcon: Icon(Icons.lan_outlined),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Informe o IP' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _rtspPort,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Porta RTSP'),
                        validator: _portValidator,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dvripPort,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Porta DVRIP'),
                        validator: _portValidator,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _channel,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Canal'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _username,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Usuário',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  obscureText: !_showPassword,
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Stream principal (HD)'),
                  subtitle: const Text(
                      'Desligado usa o stream secundário, mais leve'),
                  value: _mainStream,
                  onChanged: (v) => setState(() => _mainStream = v),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(editing ? 'Salvar alterações' : 'Adicionar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _portValidator(String? v) {
    final port = int.tryParse(v?.trim() ?? '');
    if (port == null || port < 1 || port > 65535) return 'Porta inválida';
    return null;
  }
}
