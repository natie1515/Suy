import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekora_mobile/nekora_api.dart';

void main() {
  test('requires HTTPS server origin and rejects redirects to other origins', () {
    expect(serverOrigin('nekora.example').toString(), 'https://nekora.example');
    expect(() => serverOrigin('http://nekora.example'), throwsA(isA<NekoraError>()));
    expect(() => serverOrigin('https://a.example/profile'), throwsA(isA<NekoraError>()));
    final api = NekoraApi(serverOrigin('https://nekora.example'));
    expect(api.mediaUri('https://other.example/api/media/test'), isNull);
    expect(() => api.path('//other.example/api/me'), throwsA(isA<NekoraError>()));
    api.close();
  });
  test('login cookie, inbox, compact messages and bot command use Nekora routes', () async {
    final token = List.filled(64, 'a').join();
    final client = MockClient((request) async {
      expect(request.url.host, 'nekora.example');
      expect(request.followRedirects, isFalse);
      if (request.url.path == '/api/login') {
        expect(jsonDecode(request.body)['handle'], 'miwa');
        return http.Response('{"me":{"id":"u1"}}', 200, headers: {'set-cookie':'nekora_session=$token; HttpOnly; Secure'});
      }
      expect(request.headers['cookie'], 'nekora_session=$token');
      if(request.url.path=='/api/chat/list')return http.Response('{"rooms":[{"id":"r1","unread":2}]}',200);
      if(request.method=='POST'){
        expect(jsonDecode(request.body)['text'], '.menu');
        expect(jsonDecode(request.body)['roomId'], 'r1');
        return http.Response('{"id":"m1"}',201);
      }
      expect(request.url.queryParameters['compact'],'1');
      return http.Response('{"messages":[],"version":"one"}',200);
    });
    final api = NekoraApi(serverOrigin('nekora.example'),client:client);
    await api.login('miwa','example-pass');
    expect(api.session, token);
    expect((await api.inbox()).single['unread'],2);
    expect((await api.messages('r1'))['version'],'one');
    expect((await api.send('r1','.menu','test-client-001'))['id'],'m1');
    api.close();
  });
}
