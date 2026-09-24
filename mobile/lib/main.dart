import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api.dart';
import 'app_state.dart';
import 'local_store.dart';
import 'screens/home.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final state = AppState(await LocalStore.open());
    await state.load();
    String? token;
    try {
      token = await const FlutterSecureStorage().read(key: 'beta_token');
    } catch (_) {
      token = null;
    }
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
        scrollBehavior: const ReboundScrollBehavior(),
        home: const Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Rebound could not open its local data or service configuration. Restart the app; if this continues, contact the beta maintainer.',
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
      scrollBehavior: const ReboundScrollBehavior(),
      home: const HomeScreen(),
    ),
  );
}
