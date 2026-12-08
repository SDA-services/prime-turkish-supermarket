import 'package:material_ui/material_ui.dart';

import '../server.dart';

/// Lets the user point the app at another server, e.g. a demo server on a PC
/// in the same Wi-Fi (http://192.168.1.20:8787). Returns true when the
/// address changed.
Future<bool> showServerDialog(BuildContext context) async {
  final controller = TextEditingController(text: Server.url);
  String? error;
  var busy = false;
  final changed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> save() async {
            setState(() {
              busy = true;
              error = null;
            });
            final problem = await Server.change(controller.text);
            if (!context.mounted) {
              return;
            }
            if (problem == null) {
              Navigator.of(dialogContext).pop(true);
            } else {
              setState(() {
                busy = false;
                error = problem;
              });
            }
          }

          return AlertDialog(
            title: const Text('Server address'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('The address of the shop\'s server. For a demonstration: the address shown by "npm run demo" on the PC.'),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    hintText: Server.builtIn.isEmpty ? 'http://192.168.1.20:8787' : Server.builtIn,
                    errorText: error,
                    errorMaxLines: 4,
                  ),
                  onSubmitted: (_) => save(),
                ),
                if (Server.builtIn.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Leave empty for the built-in address.', style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
            actions: [
              TextButton(onPressed: busy ? null : () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
              FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Checking …' : 'Save')),
            ],
          );
        },
      );
    },
  );
  controller.dispose();
  return changed ?? false;
}
