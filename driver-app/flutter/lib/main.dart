import 'package:material_ui/material_ui.dart';

import 'push.dart';
import 'screens/call_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'server.dart';
import 'shop.dart';
import 'team.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Server.init();
  // Push messages, if the shop has a Firebase project (shop.json "push").
  await Push.init().timeout(const Duration(seconds: 6), onTimeout: () {});
  runApp(const TeamApp());
}

/// The app for riders and store staff.
class TeamApp extends StatefulWidget {
  const TeamApp({super.key});

  @override
  State<TeamApp> createState() => _TeamAppState();
}

class _TeamAppState extends State<TeamApp> {
  final TeamModel _team = TeamModel();

  @override
  void initState() {
    super.initState();
    // Stay logged in between app starts.
    _team.restore();
  }

  @override
  void dispose() {
    _team.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TeamScope(
      team: _team,
      child: MaterialApp(
        title: Shop.appName,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brand),
          scaffoldBackgroundColor: AppColors.background,
        ),
        // Calls and short confirmations lie on top of every screen and sheet.
        builder: (context, child) => _Overlays(child: child ?? const SizedBox.shrink()),
        home: const _Start(),
      ),
    );
  }
}

/// Login first, the three tabs after that.
class _Start extends StatelessWidget {
  const _Start();

  @override
  Widget build(BuildContext context) {
    return TeamScope.of(context).loggedIn ? const HomeShell() : const LoginScreen();
  }
}

class _Overlays extends StatelessWidget {
  const _Overlays({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final toast = team.toast;
    return Stack(
      children: [
        child,
        if (team.call != null) const Positioned.fill(child: CallScreen()),
        if (toast != null)
          Positioned(
            left: 20,
            right: 20,
            top: MediaQuery.paddingOf(context).top + 14,
            child: IgnorePointer(
              child: Center(
                child: Material(
                  type: MaterialType.transparency,
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(22)),
                      child: Text(
                        toast,
                        style: body(15, color: AppColors.white, weight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
