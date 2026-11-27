import 'dart:io';
import 'dart:ui' as ui;

import 'package:campus_space/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Optional real fonts for human-reviewed previews; normal tests stay portable.
  const fontPath = String.fromEnvironment('UI_FONT_PATH');
  if (fontPath.isNotEmpty) {
    setUpAll(() async {
      final loader = FontLoader('Roboto')
        ..addFont(
          Future.value(ByteData.sublistView(File(fontPath).readAsBytesSync())),
        );
      await loader.load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
  }
  const paths = {
    'login': '/login',
    'registration': '/register',
    'catalog': '/rooms',
    'room': '/rooms/r1',
    'booking-form': '/rooms/r1/booking',
    'bookings': '/bookings',
    'booking-detail': '/bookings/B-1048',
    'favorites': '/favorites',
    'profile': '/profile',
  };
  for (final viewport in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(360, 800), 1.5),
  ]) {
    for (final page in paths.entries) {
      testWidgets('${page.key}: ${viewport.$1.width}px, text ${viewport.$2}', (
        tester,
      ) async {
        tester.view.physicalSize = viewport.$1;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = viewport.$2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final auth = await fixtureAuth(
          signedIn: page.value != '/login' && page.value != '/register',
        );
        final router = createRouter(auth: auth, initialLocation: page.value);
        addTearDown(router.dispose);
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: testRoot(auth: auth, routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        const output = String.fromEnvironment('UI_PREVIEW_DIR');
        if (output.isNotEmpty && viewport.$1.width == 390) {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            final directory = Directory(output)..createSync(recursive: true);
            File('${directory.path}/${page.key}.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }
}
