import 'package:material_ui/material_ui.dart';

import '../team.dart';
import '../theme.dart';
import '../widgets/controls.dart';

/// Login with the staff ID and password the store owner created in the
/// dashboard. There is no sign-up and no password reset in this app.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Filled in so the prototype can be tried with one tap.
  final TextEditingController _staffId = TextEditingController(text: 'RK-1042');
  final TextEditingController _password = TextEditingController(text: 'demo1234');
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _staffId.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    final error = TeamScope.read(context).logIn(_staffId.text, _password.text);
    if (error != null) {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          HeroHeader(
            radius: 32,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text('baqala', style: display(28, color: AppColors.white)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.circular(12)),
                            child: Text('Team', style: body(14, weight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 230),
                        child: Text('Pack it. Drive it. Done.', style: display(30, color: AppColors.white)),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 210),
                        child: Text('For riders and store staff.', style: body(16, color: AppColors.mint)),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
                Positioned(
                  right: -10,
                  bottom: -14,
                  child: Image.asset(
                    'assets/images/hero-bag.png',
                    width: 128,
                    height: 120,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
              children: [
                Semantics(header: true, child: Text('Log in', style: display(22))),
                const FieldLabel('Staff ID or mobile number'),
                TextField(
                  controller: _staffId,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  style: body(16),
                  decoration: fieldDecoration('e.g. RK-1042'),
                ),
                const FieldLabel('Password'),
                TextField(
                  controller: _password,
                  obscureText: _hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  style: body(16),
                  decoration: fieldDecoration(
                    'Your password',
                    suffix: Pressable(
                      onTap: () => setState(() => _hidden = !_hidden),
                      label: _hidden ? 'Show password' : 'Hide password',
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(child: AppIcon('eye', size: 20, color: AppColors.secondary)),
                      ),
                    ),
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: AppColors.warnSoft, borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            const AppIcon('alert', size: 18, color: AppColors.warn),
                            const SizedBox(width: 8),
                            Expanded(child: Text(error, style: body(15, color: AppColors.warn, weight: FontWeight.w600))),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                ActionButton(label: 'Log In', onTap: _submit),
                const SizedBox(height: 18),
                const SectionCard(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Column(
                    children: [
                      _Hint(
                        icon: 'shop',
                        title: 'No account yet?',
                        text: 'Your store owner creates it in the dashboard and gives you the staff ID and password.',
                      ),
                      SizedBox(height: 12),
                      _Hint(
                        icon: 'lock',
                        title: 'Forgot your password?',
                        text: 'Ask your store owner to reset it. You cannot reset it yourself.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.title, required this.text});

  final String icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: AppIcon(icon, size: 22, color: AppColors.brand)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: body(16, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(text, style: body(15, color: AppColors.secondary)),
            ],
          ),
        ),
      ],
    );
  }
}
