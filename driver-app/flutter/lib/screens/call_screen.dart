import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data.dart';
import '../shop.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets/controls.dart';

/// Full-screen call view, shown on top of everything while a call is running.
///
/// Stand-in: the buttons only change what is shown. The real app needs an
/// in-app calling service so that rider and customer never see each other's
/// phone number.
class CallScreen extends StatelessWidget {
  const CallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final team = TeamScope.of(context);
    final call = team.call;
    if (call == null) {
      return const SizedBox.shrink();
    }
    final order = team.order(call.orderId);
    final status = switch (call.phase) {
      CallPhase.incoming => 'Incoming call',
      CallPhase.outgoing => 'Calling…',
      CallPhase.active => call.clock,
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: AppColors.night,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
            child: Column(
              children: [
                Text(
                  '${Shop.shortName} call · your number stays hidden',
                  style: body(15, color: AppColors.nightSoft),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 36),
                Avatar(order.initials, size: 104, fontSize: 36),
                const SizedBox(height: 18),
                Text(order.customer, style: display(30, color: AppColors.white), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Semantics(liveRegion: true, child: Text(status, style: body(17, color: AppColors.nightSoft))),
                const SizedBox(height: 14),
                Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(13)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Order #${order.id} · ${order.stage.label}',
                          style: body(13, color: AppColors.brand, weight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (call.phase == CallPhase.incoming)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _CallButton(icon: 'phone', label: 'Decline', color: const Color(0xFFE5372B), turned: true, onTap: team.hangUp),
                      const SizedBox(width: 72),
                      _CallButton(icon: 'phone', label: 'Accept', color: const Color(0xFF19A857), onTap: team.answer),
                    ],
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _CallButton(icon: 'mic_off', label: 'Mute', selected: call.muted, onTap: team.toggleMute),
                      const SizedBox(width: 28),
                      _CallButton(icon: 'phone', label: 'End', color: const Color(0xFFE5372B), turned: true, onTap: team.hangUp),
                      const SizedBox(width: 28),
                      _CallButton(icon: 'speaker', label: 'Speaker', selected: call.speaker, onTap: team.toggleSpeaker),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({required this.icon, required this.label, required this.onTap, this.color, this.selected, this.turned = false});

  final String icon;
  final String label;
  final VoidCallback onTap;

  /// Fill of the round button. Dark grey when null.
  final Color? color;

  /// For Mute and Speaker: whether it is switched on.
  final bool? selected;

  /// Turns the phone icon into the "hang up" position.
  final bool turned;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    final glyph = AppIcon(icon, size: 28, color: on ? AppColors.ink : AppColors.white);
    return Pressable(
      onTap: onTap,
      label: label,
      selected: selected,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? AppColors.white : (color ?? const Color(0xFF26332C)), shape: BoxShape.circle),
            child: turned ? Transform.rotate(angle: 2.356, child: glyph) : glyph,
          ),
          const SizedBox(height: 8),
          Text(label, style: body(13, color: AppColors.nightSoft)),
        ],
      ),
    );
  }
}
