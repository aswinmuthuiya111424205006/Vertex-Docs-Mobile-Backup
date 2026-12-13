import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/app.dart';
import 'package:vertexdoxs/core/config/api_config.dart';
import 'package:vertexdoxs/core/constants/api_endpoints.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/network/api_client.dart';
import 'package:vertexdoxs/core/network/api_exceptions.dart';
import 'package:vertexdoxs/core/services/external_pdf_intent_service.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/storage/token_storage.dart';
import 'package:vertexdoxs/features/ai_assistant/services/ollama_api_service.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiClient.onAuthenticationLost = null;
  });

  tearDown(() {
    ApiClient.resetHttpClientForTesting();
    OllamaApiService.resetHttpClientForTesting();
    ApiClient.onAuthenticationLost = null;
  });

  test('1. Missing access token with valid refresh token refreshes before sending request', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyRefreshToken: 'test-refresh-token-1',
    });

    final sentHeaders = <Map<String, String>>[];
    int refreshCalls = 0;

    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        return http.Response(
          jsonEncode({
            'accessToken': 'fresh-access-token',
            'refreshToken': 'fresh-refresh-token',
          }),
          200,
        );
      }
      sentHeaders.add(request.headers);
      return http.Response(jsonEncode({'ok': true}), 200);
    });
    ApiClient.setHttpClientForTesting(mockClient);

    final res = await ApiClient.get(
      ApiEndpoints.ollamaStatus,
      requiresAuth: true,
    );
    expect(res['ok'], isTrue);
    expect(refreshCalls, 1);
    expect(sentHeaders.length, 1);
    expect(sentHeaders.first['Authorization'], 'Bearer fresh-access-token');
  });

  test('2. Missing access and refresh tokens throws UnauthorizedException without sending protected request', () async {
    FlutterSecureStorage.setMockInitialValues({});
    bool networkCalled = false;
    bool authLostCalled = false;
    ApiClient.onAuthenticationLost = () => authLostCalled = true;

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        networkCalled = true;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      ApiClient.post(
        ApiEndpoints.ollamaChat,
        body: {'messages': []},
        requiresAuth: true,
      ),
      throwsA(isA<UnauthorizedException>()),
    );
    expect(networkCalled, isFalse);
    expect(authLostCalled, isTrue);
  });

  test('3. Valid access token attaches Bearer Authorization header', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyAccessToken: 'valid-test-access-token',
      AppConstants.keyRefreshToken: 'valid-test-refresh-token',
    });

    String? capturedAuth;
    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        return http.Response(jsonEncode({'status': 'READY'}), 200);
      }),
    );

    final res = await ApiClient.get(
      ApiEndpoints.ollamaStatus,
      requiresAuth: true,
    );
    expect(res['status'], 'READY');
    expect(capturedAuth, 'Bearer valid-test-access-token');
  });

  test('4. Expired access token refreshes and retries once', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyAccessToken: 'expired-access-token',
      AppConstants.keyRefreshToken: 'valid-refresh-token',
    });

    int chatCalls = 0;
    int refreshCalls = 0;
    final authHeaders = <String?>[];

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return http.Response(
            jsonEncode({
              'accessToken': 'rotated-access-token',
              'refreshToken': 'rotated-refresh-token',
            }),
            200,
          );
        }
        chatCalls++;
        authHeaders.add(request.headers['Authorization']);
        if (chatCalls == 1) {
          return http.Response(
            jsonEncode({
              'error': 'Unauthorized',
              'message': 'Invalid or expired access token',
            }),
            401,
          );
        }
        return http.Response(
          jsonEncode({
            'message': {'content': 'Hello'},
          }),
          200,
        );
      }),
    );

    final res = await ApiClient.post(
      ApiEndpoints.ollamaChat,
      body: {
        'messages': [
          {'role': 'user', 'content': 'Hi'},
        ],
      },
      requiresAuth: true,
    );

    expect(res['message']['content'], 'Hello');
    expect(refreshCalls, 1);
    expect(chatCalls, 2);
    expect(authHeaders, [
      'Bearer expired-access-token',
      'Bearer rotated-access-token',
    ]);
  });

  test('5. Concurrent 401 requests share one refresh operation', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyAccessToken: 'expired-access-token',
      AppConstants.keyRefreshToken: 'valid-refresh-token',
    });

    int refreshCalls = 0;
    int endpointCalls = 0;

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          await Future.delayed(const Duration(milliseconds: 30));
          return http.Response(
            jsonEncode({
              'accessToken': 'shared-fresh-token',
              'refreshToken': 'shared-fresh-refresh',
            }),
            200,
          );
        }
        endpointCalls++;
        if (request.headers['Authorization'] != 'Bearer shared-fresh-token') {
          return http.Response(
            jsonEncode({'message': 'Invalid or expired access token'}),
            401,
          );
        }
        return http.Response(
          jsonEncode({'ok': true, 'path': request.url.path}),
          200,
        );
      }),
    );

    final results = await Future.wait([
      ApiClient.get(ApiEndpoints.ollamaStatus, requiresAuth: true),
      ApiClient.get(ApiEndpoints.aiConversations, requiresAuth: true),
    ]);

    expect(refreshCalls, 1);
    expect(endpointCalls, 4); // 2 initial 401s + 2 retried 200s
    expect(results[0]['ok'], isTrue);
    expect(results[1]['ok'], isTrue);
  });

  test('6. Ollama streaming sends Authorization header and parses SSE chunks', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyAccessToken: 'stream-access-token',
      AppConstants.keyRefreshToken: 'stream-refresh-token',
    });

    String? capturedAuth;
    final mockStreamClient = MockClient.streaming((request, bodyStream) async {
      capturedAuth = request.headers['Authorization'];
      final sse =
          'data: ${jsonEncode({'content': 'Hi ', 'done': false})}\n\n'
          'data: ${jsonEncode({'content': 'there!', 'done': true, 'tokensUsed': 12})}\n\n';
      return http.StreamedResponse(
        Stream.value(utf8.encode(sse)),
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    OllamaApiService.setHttpClientForTesting(mockStreamClient);

    final events = await OllamaApiService.streamChat(
      messages: const [
        {'role': 'user', 'content': 'Hello'},
      ],
    ).toList();

    expect(capturedAuth, 'Bearer stream-access-token');
    expect(events.length, 2);
    expect(events[0].content, 'Hi ');
    expect(events[1].content, 'there!');
    expect(events[1].isDone, isTrue);
  });

  test(
    '7. Ollama streaming retries once after 401 with refreshed token',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        AppConstants.keyAccessToken: 'expired-stream-token',
        AppConstants.keyRefreshToken: 'stream-refresh-token',
      });

      int refreshCalls = 0;
      int streamCalls = 0;
      final streamAuthHeaders = <String?>[];

      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshCalls++;
            return http.Response(
              jsonEncode({
                'accessToken': 'refreshed-stream-token',
                'refreshToken': 'refreshed-stream-refresh',
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      OllamaApiService.setHttpClientForTesting(
        MockClient.streaming((request, bodyStream) async {
          streamCalls++;
          streamAuthHeaders.add(request.headers['Authorization']);
          if (streamCalls == 1) {
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  jsonEncode({'message': 'Invalid or expired access token'}),
                ),
              ),
              401,
            );
          }
          final sse =
              'data: ${jsonEncode({'content': 'Recovered', 'done': true})}\n\n';
          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        }),
      );

      final events = await OllamaApiService.streamChat(
        messages: const [
          {'role': 'user', 'content': 'Hello'},
        ],
      ).toList();

      expect(refreshCalls, 1);
      expect(streamCalls, 2);
      expect(streamAuthHeaders, [
        'Bearer expired-stream-token',
        'Bearer refreshed-stream-token',
      ]);
      expect(events.single.content, 'Recovered');
      expect(events.single.isDone, isTrue);
    },
  );

  testWidgets('8. Failed refresh clears session and redirects to /login', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyAccessToken: 'expired-token',
      AppConstants.keyRefreshToken: 'revoked-refresh-token',
    });

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          return http.Response(
            jsonEncode({'message': 'Refresh token revoked'}),
            401,
          );
        }
        return http.Response(
          jsonEncode({'message': 'Invalid or expired access token'}),
          401,
        );
      }),
    );

    await tester.pumpWidget(const VertexDocsApp());
    await tester.pump();

    // Trigger an authenticated API call that fails refresh
    await expectLater(
      ApiClient.get(ApiEndpoints.ollamaStatus, requiresAuth: true),
      throwsA(isA<UnauthorizedException>()),
    );

    await tester.pumpAndSettle();

    expect(await TokenStorage.getAccessToken(), isNull);
    expect(await TokenStorage.getRefreshToken(), isNull);
    expect(ExternalPdfIntentService.navigatorKey.currentContext, isNotNull);
    expect(find.text('Welcome to Vertex Docs'), findsOneWidget);
  });

  test('9. Public requests continue working without authentication', () async {
    FlutterSecureStorage.setMockInitialValues({});
    String? authHeader;

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        authHeader = request.headers['Authorization'];
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      }),
    );

    final res = await ApiClient.get(ApiEndpoints.health, requiresAuth: false);
    expect(res['status'], 'ok');
    expect(authHeader, isNull);
  });

  testWidgets(
    '10. Login uses 30s timeout, returns wake-up NetworkException on timeout, and skips refresh on 401',
    (tester) async {
      expect(ApiClient.loginTimeout, const Duration(seconds: 30));

      var loginCalls = 0;
      var refreshCalls = 0;
      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshCalls++;
            return http.Response(jsonEncode({'accessToken': 'new'}), 200);
          }
          if (request.url.path.endsWith('/auth/login')) {
            loginCalls++;
            if (loginCalls == 1) {
              await Future.delayed(const Duration(seconds: 35));
              return http.Response(jsonEncode({'status': 'too-late'}), 200);
            }
            return http.Response(
              jsonEncode({'message': 'Invalid email or password'}),
              401,
            );
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }),
      );

      Object? timeoutError;
      final slowLogin =
          ApiClient.post(
            ApiEndpoints.login,
            body: {'email': 'user@example.com', 'password': 'Password123!'},
            requiresAuth: false,
          ).then<void>(
            (_) {},
            onError: (Object error) {
              timeoutError = error;
            },
          );

      // Verify request stays pending past the old 15s default timeout.
      await tester.pump(const Duration(seconds: 20));
      expect(timeoutError, isNull);

      // Pump past 30s login timeout.
      await tester.pump(const Duration(seconds: 11));
      await slowLogin;
      expect(timeoutError, isA<NetworkException>());
      final msg = timeoutError.toString().toLowerCase();
      expect(msg, contains('timed out'));
      expect(msg, contains('wake up'));
      expect(msg, isNot(contains('invalid email or password')));

      // Drain remaining delayed MockClient future so no FakeAsync timer remains pending.
      await tester.pump(const Duration(seconds: 5));

      // Verify 401 on login never triggers /auth/refresh retry.
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'old_access',
        'refresh_token': 'old_refresh',
      });
      await expectLater(
        () => ApiClient.post(
          ApiEndpoints.login,
          body: {'email': 'user@example.com', 'password': 'WrongPassword!'},
          requiresAuth: false,
        ),
        throwsA(isA<ApiException>()),
      );
      expect(refreshCalls, 0);
      expect(loginCalls, 2);
    },
  );

  testWidgets(
    '11. AuthProvider login persists tokens and delays first heartbeat until 45s interval',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var heartbeatCalls = 0;

      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/login')) {
            return http.Response(
              jsonEncode({
                'accessToken': 'jwt_access_1',
                'refreshToken': 'jwt_refresh_1',
                'user': {
                  'id': 'user_1',
                  'email': 'user@example.com',
                  'fullName': 'Test User',
                  'role': 'USER',
                  'storagePlan': 'FREE',
                  'subscriptionStatus': 'NONE',
                  'hasCloudAccess': false,
                },
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/auth/heartbeat')) {
            heartbeatCalls++;
            return http.Response(jsonEncode({'status': 'ONLINE'}), 200);
          }
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }),
      );

      final authProvider = AuthProvider();
      final ok = await authProvider.login(
        email: 'user@example.com',
        password: 'Password123!',
      );
      expect(ok, isTrue);
      expect(await TokenStorage.getAccessToken(), 'jwt_access_1');
      expect(await TokenStorage.getRefreshToken(), 'jwt_refresh_1');

      // Backend login already recorded presence, so t=0 heartbeat must not fire immediately.
      await tester.pump(const Duration(seconds: 1));
      expect(heartbeatCalls, 0);

      // Periodic heartbeats fire at 45s and 90s.
      await tester.pump(const Duration(seconds: 44));
      expect(heartbeatCalls, 1);

      await tester.pump(const Duration(seconds: 45));
      expect(heartbeatCalls, 2);

      authProvider.dispose();
    },
  );

  test('12. Idempotent GET retries once on transient 503 while POST never retries and HTML 503 shows wake-up message', () async {
    ApiClient.retryDelays = [Duration.zero, Duration.zero];
    var getAttempts = 0;
    var postAttempts = 0;

    ApiClient.setHttpClientForTesting(
      MockClient((request) async {
        if (request.method == 'GET') {
          getAttempts++;
          if (getAttempts == 1) {
            return http.Response('<html><body>Waking up</body></html>', 503);
          }
          return http.Response(jsonEncode({'status': 'healthy'}), 200);
        }
        if (request.method == 'POST') {
          postAttempts++;
          return http.Response(
            '<html><body>503 Service Unavailable</body></html>',
            503,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    final res = await ApiClient.get(ApiEndpoints.health, requiresAuth: false);
    expect(res['status'], 'healthy');
    expect(getAttempts, 2);

    Object? postErr;
    try {
      await ApiClient.post(
        ApiEndpoints.paymentCreateOrder,
        body: {'planId': 'PRO_MONTHLY'},
        requiresAuth: false,
      );
    } catch (e) {
      postErr = e;
    }
    expect(postAttempts, 1);
    expect(postErr, isA<ApiException>());
    expect(postErr.toString().toLowerCase(), contains('waking up'));
    expect(postErr.toString(), isNot(contains('<html>')));

    ApiClient.resetHttpClientForTesting();
  });

  test('13. Cancelled idempotent GET aborts without sending request', () async {
    var calls = 0;
    ApiClient.setHttpClientForTesting(
      MockClient((_) async {
        calls++;
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    await expectLater(
      () => ApiClient.get(
        ApiEndpoints.health,
        requiresAuth: false,
        isCancelled: () => true,
      ),
      throwsA(
        predicate(
          (e) =>
              e is NetworkException &&
              e.message.toLowerCase().contains('cancelled'),
        ),
      ),
    );
    expect(calls, 0);
  });

  test('14. PreferenceStorage caches baseUrl and invalidates on setBaseUrl/resetBaseUrl', () async {
    PreferenceStorage.resetForTesting();
    final initial = await PreferenceStorage.getBaseUrl();
    expect(initial, ApiConfig.usbDefaultUrl);

    await PreferenceStorage.setBaseUrl('http://192.168.1.99:5000');
    expect(
      await PreferenceStorage.getBaseUrl(),
      'http://192.168.1.99:5000/api',
    );

    await PreferenceStorage.resetBaseUrl();
    expect(await PreferenceStorage.getBaseUrl(), ApiConfig.usbDefaultUrl);
  });
}
