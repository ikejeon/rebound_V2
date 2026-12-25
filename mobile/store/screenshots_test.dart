// Draws the store pictures from the real screens. Run render.sh, which also
// puts them in the format that the stores accept.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:rebound_v2/api.dart';
import 'package:rebound_v2/app_state.dart';
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/compare.dart';
import 'package:rebound_v2/screens/profile.dart';
import 'package:rebound_v2/screens/result.dart';
import 'package:rebound_v2/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A picture that a store asks for. Sizes are in logical pixels.
typedef Device = ({
  String name,
  TargetPlatform platform,
  Size size,
  double pixelRatio,
  double tagline,
  double margin,
});

const devices = <Device>[
  (
    name: 'iphone-6.9',
    platform: TargetPlatform.iOS,
    size: Size(440, 956),
    pixelRatio: 3,
    tagline: 38,
    margin: 20,
  ),
  (
    name: 'ipad-13',
    platform: TargetPlatform.iOS,
    size: Size(1032, 1376),
    pixelRatio: 2,
    tagline: 60,
    margin: 96,
  ),
  (
    name: 'android-phone',
    platform: TargetPlatform.android,
    size: Size(450, 800),
    pixelRatio: 3.2,
    tagline: 36,
    margin: 20,
  ),
];

final answers = Json.from(
  jsonDecode(File('store/answers.json').readAsStringSync()),
);

AssessmentResult result(String key, {bool explained = false}) {
  final data = Json.from(jsonDecode(jsonEncode(answers['results'][key])));
  if (explained) data['explanation'] = answers['explanation'];
  return AssessmentResult(data);
}

final screens =
    <
      ({
        String name,
        String tagline,
        Widget Function() screen,
        Future<void> Function(WidgetTester tester)? prepare,
      })
    >[
      (
        name: '1-avoided',
        tagline: 'Finds the ingredients\nyou avoid',
        screen: () => ResultScreen(result: result('avoided')),
        prepare: null,
      ),
      (
        name: '2-clear',
        tagline: 'Clear answers,\nno made-up scores',
        screen: () => ResultScreen(result: result('clear')),
        prepare: null,
      ),
      (
        name: '3-explained',
        tagline: 'Facts that link\nto their source',
        screen: () =>
            ResultScreen(result: result('explained', explained: true)),
        prepare: (tester) async {
          // Leaves the heading just below the title bar, unless the screen is so
          // tall that the list can't go that far.
          final heading = find.text('What the ingredients do');
          final gap =
              tester.getTopLeft(heading).dy -
              tester.getBottomLeft(find.byType(AppBar)).dy;
          final list = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          if (gap - 8 <= list.position.maxScrollExtent) {
            list.position.jumpTo(gap - 8);
          }
        },
      ),
      (
        name: '4-your-list',
        tagline: 'Your list,\nnot ours',
        screen: () => const ProfileScreen(),
        prepare: (tester) async {
          await tester.enterText(
            find.byKey(const Key('avoid-input')),
            answers['typed'] as String,
          );
          await tester.pump(const Duration(seconds: 1));
          FocusManager.instance.primaryFocus?.unfocus();
        },
      ),
      (
        name: '5-compare',
        tagline: 'See what two\nproducts share',
        screen: () =>
            CompareScreen(results: [result('avoided'), result('clear')]),
        prepare: null,
      ),
    ];

const green = Color(0xFF0B5D4C);
const cream = Color(0xFFF7F8F4);

/// Tests draw every letter as a box unless a font is loaded.
Future<void> loadFont(String family, Iterable<File> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

Future<void> savePicture(
  WidgetTester tester,
  GlobalKey picture,
  double pixelRatio,
  String name,
) => tester.runAsync(() async {
  final boundary =
      picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('store/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
});

void main() {
  final material = Directory(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  );
  // Only a Mac has the font of the iPhone and iPad.
  final apple = File('/System/Library/Fonts/SFNS.ttf');

  setUpAll(() async {
    sqfliteFfiInit();
    final roboto = [
      for (final weight in ['Regular', 'Medium', 'Bold'])
        File('${material.path}/Roboto-$weight.ttf'),
    ];
    await loadFont('Roboto', roboto);
    await loadFont('MaterialIcons', [
      File('${material.path}/MaterialIcons-Regular.otf'),
    ]);
    for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
      await loadFont(family, apple.existsSync() ? [apple] : roboto);
    }
  });

  // Google Play shows this one above the listing.
  testWidgets('google-play/feature-graphic', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 500);
    addTearDown(tester.view.reset);
    final picture = GlobalKey();
    final icon = MemoryImage(
      File(
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
      ).readAsBytesSync(),
    );
    final text = reboundTheme().textTheme.headlineLarge!.copyWith(color: cream);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: picture,
          child: ColoredBox(
            color: green,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image(image: icon, width: 340),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rebound', style: text.copyWith(fontSize: 84)),
                    const SizedBox(height: 12),
                    Text(
                      'Know what’s in\nyour skincare',
                      style: text.copyWith(
                        fontSize: 40,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(icon, tester.element(find.byType(Image))),
    );
    await tester.pump();
    await savePicture(tester, picture, 1, 'google-play/feature-graphic');
  });

  for (final device in devices) {
    for (final screen in screens) {
      testWidgets(
        '${device.name}/${screen.name}',
        variant: TargetPlatformVariant.only(device.platform),
        (tester) async {
          tester.view.devicePixelRatio = device.pixelRatio;
          tester.view.physicalSize = device.size * device.pixelRatio;
          addTearDown(tester.view.reset);
          final store = await LocalStore.open(
            factory: databaseFactoryFfiNoIsolate,
            databasePath: inMemoryDatabasePath,
          );
          addTearDown(store.close);
          final state = AppState(store);
          addTearDown(state.dispose);
          await state.updateProfile(
            SkinProfile.fromJson(Json.from(answers['profile'])),
          );
          final api = ReboundApi(
            baseUrl: 'https://store.invalid/api/v1',
            client: MockClient(
              (request) async => request.url.path.endsWith('/ingredients')
                  ? http.Response(jsonEncode(answers['suggestions']), 200)
                  : http.Response('{}', 404),
            ),
          );

          final picture = GlobalKey();
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: state),
                Provider.value(value: api),
              ],
              child: RepaintBoundary(
                key: picture,
                child: _Picture(
                  device: device,
                  tagline: screen.tagline,
                  navigator: navigator,
                ),
              ),
            ),
          );
          // On top of another page, so that the bar has its back button.
          navigator.currentState!.push(
            MaterialPageRoute<void>(builder: (_) => screen.screen()),
          );
          await tester.pumpAndSettle();
          await screen.prepare?.call(tester);
          await tester.pumpAndSettle();

          await savePicture(
            tester,
            picture,
            device.pixelRatio,
            '${device.name}/${screen.name}',
          );
        },
      );
    }
  }
}

/// The app below a line that says what it does.
class _Picture extends StatelessWidget {
  final Device device;
  final String tagline;
  final GlobalKey<NavigatorState> navigator;
  const _Picture({
    required this.device,
    required this.tagline,
    required this.navigator,
  });

  @override
  Widget build(BuildContext context) {
    final Device(:size, :margin) = device;
    // The stores want the words on a fifth of the picture at most.
    final band = size.height * 0.17;
    final app = Size(size.width - 2 * margin, size.height - band);
    final theme = reboundTheme();
    return ColoredBox(
      color: green,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Container(
              height: band,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: Text(
                tagline,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontSize: device.tagline,
                  color: cream,
                ),
              ),
            ),
            SizedBox.fromSize(
              size: app,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                child: MediaQuery(
                  data: MediaQueryData(
                    size: app,
                    devicePixelRatio: device.pixelRatio,
                  ),
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    navigatorKey: navigator,
                    theme: theme,
                    scrollBehavior: const ReboundScrollBehavior(),
                    home: const Scaffold(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
