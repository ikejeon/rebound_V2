import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'api.dart';
import 'app_state.dart';
import 'beta_key.dart';
import 'local_store.dart';
import 'screens/home.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final state = AppState(await LocalStore.open());
    await state.load();
    final token = await BetaKey.read();
    runApp(
      ReboundApp(
        state: state,
        api: ReboundApi(betaToken: token),
      ),
    );
  } catch (_) {
    runApp(
      MaterialApp(
        theme: reboundTheme(),
        darkTheme: reboundTheme(Brightness.dark),
        scrollBehavior: const ReboundScrollBehavior(),
        home: const Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Rebound couldn\'t start. Close the app and open it again. If that doesn\'t help, tell the person who invited you.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReboundApp extends StatelessWidget {
  final AppState state;
  final ReboundApi api;
  const ReboundApp({super.key, required this.state, required this.api});
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: state),
      Provider.value(value: api),
    ],
    child: MaterialApp(
      title: 'Rebound',
      debugShowCheckedModeBanner: false,
      theme: reboundTheme(),
      darkTheme: reboundTheme(Brightness.dark),
      scrollBehavior: const ReboundScrollBehavior(),
      home: const HomeScreen(),
    ),
  );
}
