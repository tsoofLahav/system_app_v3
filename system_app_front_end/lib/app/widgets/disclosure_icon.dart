import 'package:flutter/material.dart';

import '../../infrastructure/ui/app_icons.dart';
import '../../infrastructure/ui/app_colors.dart';
import '../../infrastructure/ui/app_typography.dart';

/// Collapse/expand chevron at the leading edge of a row; mirrors in RTL.
class DisclosureIcon extends StatelessWidget {
  const DisclosureIcon({
    super.key,
    required this.expanded,
    this.size = 18,
    this.color,
  });

  final bool expanded;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final icon = AppIcon(
      expanded ? AppIcons.chevronDown : AppIcons.chevronRight,
      size: size,
      color: color,
    );
    if (expanded) return icon;

    final isRtl = Directionality.of(context) == TextDirection.rtl;
    if (!isRtl) return icon;

    return Transform.flip(flipX: true, child: icon);
  }
}

class SidebarDisclosure extends StatelessWidget {
  const SidebarDisclosure({
    super.key,
    required this.title,
    required this.expanded,
    required this.onTap,
  });
  final String title;
  final bool expanded;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    expanded: expanded,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 2),
        child: Row(
          children: [
            DisclosureIcon(expanded: expanded, color: AppColors.text),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                style: AppTypography.sidebarSectionStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
