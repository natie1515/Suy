// SPDX-License-Identifier: AGPL-3.0-or-later
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;
List<Json> rows(dynamic value) => value is List
    ? value.whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList()
    : <Json>[];
Json object(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
String str(dynamic value) => value is String ? value : '';
int number(dynamic value) => value is num ? value.toInt() : 0;

class NekoraError implements Exception {
  final String message;
  final int status;
  const NekoraError(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

Uri serverOrigin(String text) {
  final raw = text.trim();
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (raw.isEmpty || uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    throw const NekoraError('Escribe la URL HTTPS de tu servidor Nekora, sin rutas.');
  }
  return Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null);
}

class NekoraApi {
  NekoraApi(this.origin, {this.session, http.Client? client}) : _client = client ?? http.Client();
  final Uri origin;
  final http.Client _client;
  String? session;

  Uri path(String value, [Map<String, String>? query]) {
    if (!value.startsWith('/') || value.startsWith('//')) {
      throw const NekoraError('Ruta inválida');
    }
    final u = origin.resolve(value);
    if (u.origin != origin.origin) throw const NekoraError('Origen inválido');
    return query == null ? u : u.replace(queryParameters: query);
  }

  Map<String, String> get headers => {
    'Accept': 'application/json',
    if (session != null) 'Cookie': 'nekora_session=$session',
  };

  Future<Json> request(String method, String route, {Json? body, Map<String, String>? query, List<int>? bytes, int timeout = 30}) async {
    final req = http.Request(method, path(route, query))
      ..followRedirects = false
      ..headers.addAll(headers);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    } else if (bytes != null) {
      req.headers['Content-Type'] = 'application/octet-stream';
      req.bodyBytes = bytes;
    }
    final response = await (() async => http.Response.fromStream(await _client.send(req)))()
        .timeout(Duration(seconds: timeout));
    Json data;
    try { data = object(jsonDecode(utf8.decode(response.bodyBytes))); }
    catch (_) { throw const NekoraError('El servidor no devolvió una respuesta de Nekora.'); }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NekoraError(str(data['error']).isEmpty ? 'Error HTTP ${response.statusCode}' : str(data['error']), response.statusCode);
    }
    if (route == '/api/login') {
      final match = RegExp(r'(?:^|[,;]\s*)nekora_session=([a-f0-9]{64})\b').firstMatch(response.headers['set-cookie'] ?? '');
      session = match?.group(1);
      if (session == null) throw const NekoraError('No se recibió una sesión válida.');
    }
    return data;
  }

  Future<Json> health() => request('GET', '/api/health');
  Future<Json> login(String handle, String password) => request('POST', '/api/login', body: {'handle': handle, 'password': password});
  Future<Json> me() => request('GET', '/api/me');
  Future<Json> state() => request('GET', '/api/state');
  Future<List<Json>> inbox() async => rows((await request('GET', '/api/chat/list'))['rooms']);
  Future<Json> messages(String room, {String? version}) => request('GET', '/api/messages', query: {
    'room': room, 'compact': '1', if (version != null) 'version': version,
  });
  Future<Json> send(String room, String text, String clientId, {Json? media, bool sticker = false, String? replyTo, String? savedStickerId, Json? stickerAudio, Json? stickerMotion, int? voiceDuration}) =>
      request('POST', '/api/messages', query: {'compact': '1'}, body: {
        'roomId': room, 'text': text, 'clientId': clientId,
        if (media != null) 'media': media,
        if (sticker) 'sticker': true,
        if (savedStickerId != null) 'savedStickerId': savedStickerId,
        if (stickerAudio != null) 'stickerAudio': stickerAudio,
        if (stickerMotion != null) 'stickerMotion': stickerMotion,
        if (voiceDuration != null) 'voice': true,
        if (voiceDuration != null) 'voiceDuration': voiceDuration,
        if (replyTo != null) 'replyTo': replyTo,
      }, timeout: 90);
  Future<void> logout() async { try { await request('POST', '/api/logout'); } finally { session = null; } }
  void close() => _client.close();

  // Only resolve private media from our own server; never send the cookie to another host.
  Uri? mediaUri(dynamic value) {
    final raw = str(value);
    if (!raw.startsWith('/') || raw.startsWith('//')) return null;
    if (!raw.startsWith('/api/media/') && !raw.startsWith('/api/chat/media/') &&
        !raw.startsWith('/assets/') && !raw.startsWith('/api/bots/image/') && !raw.startsWith('/api/stickers/saved-media?')) return null;
    final u = path(raw);
    return u.origin == origin.origin ? u : null;
  }

  Future<Json> upload(File file, String name, void Function(double) progress) async {
    final size = await file.length();
    if (size < 1 || size > 300 * 1024 * 1024) throw const NekoraError('Máximo 300 MB por archivo.');
    final ext = name.toLowerCase().split('.').last;
    const pictures = {'png':'image/png','jpg':'image/jpeg','jpeg':'image/jpeg','webp':'image/webp','gif':'image/gif'};
    if (pictures.containsKey(ext)) {
      if (size > 5 * 1024 * 1024) throw const NekoraError('Utiliza una imagen de hasta 5 MB.');
      final data = base64Encode(await file.readAsBytes());
      progress(1);
      return {'kind':'image','name':name,'data':'data:${pictures[ext]};base64,$data'};
    }
    const formats = {'mp4':'video/mp4','webm':'video/webm','mp3':'audio/mpeg','m4a':'audio/mp4','wav':'audio/wav','ogg':'audio/ogg'};
    final mime = formats[ext] ?? 'application/octet-stream';
    final kind = mime == 'application/octet-stream' ? 'file' : mime.split('/').first;
    final init = await request('POST', '/api/uploads/init', body: {'size':size,'kind':kind,'mime':mime,'name':name});
    final uploadId = str(init['id']);
    final chunk = number(init['chunkSize']);
    if (uploadId.isEmpty || chunk < 1 || chunk > 8*1024*1024) throw const NekoraError('Subida inválida.');
    final input = await file.open();
    var done = false;
    try {
      var offset = 0;
      while (offset < size) {
        final data = await input.read(min(chunk,size-offset));
        final result = await request('PUT','/api/uploads/chunk',query:{'id':uploadId,'offset':'$offset'},bytes:data,timeout:180);
        final received = number(result['received']);
        if (received != offset + data.length) throw const NekoraError('La subida no avanzó correctamente.');
        offset = received;
        progress(offset/size);
      }
      final result = await request('POST','/api/uploads/finish',body:{'id':uploadId});
      done = true;
      return object(result['media']);
    } finally {
      await input.close();
      if (!done) { try { await request('POST','/api/uploads/cancel',body:{'id':uploadId}); } catch (_) {} }
    }
  }
}
