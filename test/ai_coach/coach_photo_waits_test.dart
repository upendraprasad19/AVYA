// The photo path of the coach, whole: a real screen, a stand-in picker and a
// loopback server for Storage (diagnose c4a7e2). A photo that is ready while
// the coach answers is sent after the answer, never on another account; while
// it is under way nothing typed is lost and no second one starts.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/coach_opening_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/prompt_chip.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

final _photos = <String>[];
String? _opening;
final _texts = <String>[];

class _Send extends SendMessageNotifier {
  @override
  Future<void> send(String message, {String? existingCoachKey, String? opening}) async =>
      _texts.add(message);
  @override
  Future<void> sendWithMedia(String message,
      {required String mediaUrl,
      String mediaType = 'image',
      String? mediaStoragePath, String? opening}) async {
    if (state) return; // as the real one
    _photos.add(message);
    _opening = opening;
  }

  void busy(bool value) => state = value;
}

/// Its bytes come when the test says so: until then the upload is under way.
class _SlowPhoto extends XFile {
  _SlowPhoto(this.bytes) : super('photo.jpg');
  final Future<Uint8List> bytes;
  @override
  Future<Uint8List> readAsBytes() => bytes;
}

class _Picker extends ImagePickerPlatform with MockPlatformInterfaceMixin {
  int picks = 0;
  late Completer<XFile?> choice;
  @override
  Future<XFile?> getImageFromSource(
      {required ImageSource source,
      ImagePickerOptions options = const ImagePickerOptions()}) {
    picks++;
    return (choice = Completer<XFile?>()).future;
  }
}

void main() {
  final rig = RealScreenBoot('coach_photo_waits_');
  rig.install();
  tearDown(() => PurchaseMode.debugOverrideForTests = null);

  testWidgets('a photo waits for its turn, and nothing is dropped meanwhile',
      (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    await rig.boot(tester,
        home: const AiCoachScreen(),
        profile: kPlanOnlyState.profile,
        size: const Size(412, 915),
        overrides: [
          sendMessageProvider.overrideWith(_Send.new),
          coachOpeningProvider
              .overrideWith((ref) => (text: 'Push day.', actions: const [])),
        ]);
    final picker = _Picker();
    ImagePickerPlatform.instance = picker;

    var uploads = 0;
    late HttpServer server;
    Future<SupabaseClient> clientOf(String id) async {
      final client = SupabaseClient(
          'http://127.0.0.1:${server.port}', 'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false));
      await client.auth.setInitialSession(jsonEncode({
        'access_token': 'stub',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
        'refresh_token': 'stub',
        'user': {
          'id': id,
          'aud': 'authenticated',
          'app_metadata': <String, Object>{},
          'user_metadata': <String, Object>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }));
      return client;
    }

    late SupabaseClient mine, other;
    await tester.runAsync(() async {
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        await req.drain<void>();
        final path = req.uri.path;
        final sign = path.contains('/object/sign/');
        final storage = path.contains('/storage/');
        if (storage && !sign) uploads++;
        req.response.statusCode = storage ? 200 : 404;
        // No kept connection: its idle timer would outlive the test.
        req.response.persistentConnection = false;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(!storage
            ? <String, Object>{}
            : sign
                ? {'signedURL': '/object/sign/chat-media/x.jpg?token=t'}
                : {'Key': 'chat-media/x.jpg', 'Id': 'x'}));
        await req.response.close();
      });
      mine = await clientOf(kRealScreenUser);
      other = await clientOf('cdcd8888-ffff-ffff-ffff-ffffffffffff');
      // Not awaited: the value is readable at once, and the file write waits
      // behind those the screen started in the test's own clock.
      unawaited(MigratedKey.write('isPro', true));
      unawaited(MigratedKey.write(
          'expiresAt',
          DateTime.now()
              .add(const Duration(days: 20))
              .toUtc()
              .toIso8601String()));
    });
    SupabaseService.clientOverrideForTest = mine;
    SupabaseService.instance.markInitializedForTest();
    addTearDown(SupabaseService.instance.resetForTest);
    addTearDown(() => tester.runAsync(() => server.close(force: true)));

    final c =
        ProviderScope.containerOf(tester.element(find.byType(AiCoachScreen)));
    final sender = c.read(sendMessageProvider.notifier) as _Send;
    String field() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    Future<void> settle() async {
      await rig.settle(tester);
      await rig.settle(tester);
    }

    // A photo that failed: its tile opens the picker at any time. And an
    // answer that failed, with its RETRY.
    final chat = c.read(chatHistoryProvider.notifier);
    chat.addMessage(ChatMessage(
        text: 'my plate',
        isUser: true,
        timestamp: DateTime.now(),
        mediaUrl: 'http://127.0.0.1:1/gone.jpg',
        mediaType: 'image',
        mediaFailed: true));
    chat.addMessage(ChatMessage(
        text: 'That did not go through.',
        isUser: false,
        isError: true,
        retryUserMessage: 'my old question',
        coachKey: 'coach_1',
        timestamp: DateTime.now()));
    await settle();
    expect(find.text('RETRY'), findsOneWidget);

    Future<Completer<Uint8List>> pick() async {
      final before = picker.picks;
      await tester.tap(find.text('PHOTO FAILED'));
      await settle();
      expect(picker.picks, before + 1);
      // A second tap while the system picker is open starts nothing.
      await tester.tap(find.text('PHOTO FAILED'));
      await settle();
      expect(picker.picks, before + 1);
      final bytes = Completer<Uint8List>();
      picker.choice.complete(_SlowPhoto(bytes.future));
      await settle();
      return bytes;
    }

    // ── While the photo is on its way: words stay, nothing else can be sent.
    var bytes = await pick();
    expect(find.text('RETRY'), findsNothing);
    expect(find.byType(PromptChip), findsNothing);
    await tester.enterText(find.byType(TextField), 'is this enough?');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    tester.widget<CoachComposer>(find.byType(CoachComposer)).onSend('a chip');
    await settle();
    expect(_texts, isEmpty);
    expect(field(), 'is this enough?');

    // ── It is ready while the coach answers: it waits, then goes with the
    // words, and the field is empty.
    sender.busy(true);
    bytes.complete(Uint8List.fromList(const [1, 2, 3]));
    for (var i = 0; i < 20 && uploads == 0; i++) {
      await settle();
    }
    await settle();
    expect(uploads, 1);
    expect(_photos, isEmpty);
    expect(field(), 'is this enough?');
    sender.busy(false);
    await settle();
    expect(_photos, ['is this enough?']);
    expect(_opening, 'Push day.', reason: 'the line it answers');
    expect(field(), isEmpty);
    expect(find.text('RETRY'), findsOneWidget, reason: 'the turn is over');

    // ── Another account signs in while it waits: it is not sent, and the
    // words stay.
    bytes = await pick();
    await tester.enterText(find.byType(TextField), 'mine');
    sender.busy(true);
    bytes.complete(Uint8List.fromList(const [1, 2, 3]));
    for (var i = 0; i < 20 && uploads == 1; i++) {
      await settle();
    }
    await settle();
    expect(uploads, 2);
    SupabaseService.clientOverrideForTest = other;
    sender.busy(false);
    await settle();
    expect(_photos, hasLength(1));
    expect(field(), 'mine');
  });
}
