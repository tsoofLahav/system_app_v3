import 'package:flutter/material.dart';
import '../../platform/app_form_factor.dart';
import '../app_colors.dart';
import '../app_icons.dart';
import '../glass_surface.dart';

class WindowBar extends StatelessWidget {
  const WindowBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GlassBarSegment(
      style: isPhoneLayout ? AppGlassStyle.phoneFloating : null,
      height: isPhoneLayout ? 42 : 44,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      tightShadow: false,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class WindowBarButton extends StatelessWidget {
  const WindowBarButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.onPressed,
    this.active = false,
    this.enabled = true,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active && enabled
            ? AppColors.primaryBright.withValues(alpha: 0.22)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: AppIcon(
              icon,
              size: isPhoneLayout ? 24 : 20.0,
              weight: isPhoneLayout ? AppIcon.phoneBarWeight : 200,
              enabled: enabled,
              color: !enabled
                  ? null
                  : active
                  ? AppColors.primary.withValues(alpha: 0.95)
                  : (isPhoneLayout ? AppColors.text : null),
            ),
          ),
        ),
      ),
    );
  }
}
