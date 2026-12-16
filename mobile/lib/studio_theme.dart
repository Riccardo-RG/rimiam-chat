import 'package:material_ui/material_ui.dart';

import 'ui_language.dart';

enum StudioAccent {
  neutral('Grafite', Color(0xff282b27), Color(0xffeeeee8)),
  ocean('Oceano', Color(0xff255486), Color(0xffa6c7ee)),
  forest('Foresta', Color(0xff285e4b), Color(0xffa0ceba)),
  plum('Prugna', Color(0xff694870), Color(0xffd8b8df));

  const StudioAccent(this.label, this.light, this.dark);
  final String label;
  final Color light, dark;
  Color color(Brightness value) => value == Brightness.dark ? dark : light;
}

ThemeData studioTheme(
  Brightness brightness, {
  StudioAccent accent = StudioAccent.neutral,
}) {
  final dark = brightness == Brightness.dark;
  final canvas = dark ? const Color(0xff222321) : const Color(0xfffdfdfc);
  final text = dark ? const Color(0xffefefeb) : const Color(0xff20211e);
  final secondary = dark ? const Color(0xffc6d3d8) : const Color(0xff43545b);
  final colors =
      ColorScheme.fromSeed(
        seedColor: secondary,
        brightness: brightness,
      ).copyWith(
        surface: canvas,
        primary: accent.color(brightness),
        onSurface: text,
        onPrimary: canvas,
        secondary: secondary,
        secondaryContainer: dark
            ? const Color(0xff393c36)
            : const Color(0xffe9ebe5),
        onSecondaryContainer: text,
        onSurfaceVariant: dark
            ? const Color(0xffa5a79f)
            : const Color(0xff646660),
        surfaceContainer: dark
            ? const Color(0xff2e302c)
            : const Color(0xfff1f2ee),
        surfaceContainerLow: dark
            ? const Color(0xff282926)
            : const Color(0xfff6f7f4),
        surfaceContainerHigh: dark
            ? const Color(0xff343631)
            : const Color(0xffedeee9),
        surfaceContainerHighest: dark
            ? const Color(0xff393c36)
            : const Color(0xffe6e8e2),
        outlineVariant: dark
            ? const Color(0xff41423e)
            : const Color(0xffdedfd9),
      );
  final base = ThemeData(colorScheme: colors);
  return base.copyWith(
    scaffoldBackgroundColor: canvas,
    appBarTheme: AppBarThemeData(
      backgroundColor: canvas,
      foregroundColor: text,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        fontSize: 20,
        height: 1.18,
        letterSpacing: -.4,
        fontWeight: FontWeight.w700,
        color: text,
      ),
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      elevation: 0,
      indicatorColor: colors.primary.withValues(alpha: .10),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: colors.surfaceContainerLow),
    listTileTheme: ListTileThemeData(
      minLeadingWidth: 24,
      horizontalTitleGap: 12,
      iconColor: colors.onSurfaceVariant,
      subtitleTextStyle: base.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.35,
        color: colors.onSurfaceVariant,
      ),
      titleTextStyle: base.textTheme.bodyLarge?.copyWith(
        fontSize: 16,
        height: 1.32,
        fontWeight: FontWeight.w500,
        color: text,
      ),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      collapsedShape: const Border(),
      shape: const Border(),
      collapsedIconColor: colors.onSurfaceVariant,
      iconColor: colors.primary,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? colors.surfaceContainerLow : canvas,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -.3,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      floatingLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
    popupMenuTheme: PopupMenuThemeData(
      surfaceTintColor: Colors.transparent,
      color: dark ? colors.surfaceContainer : colors.surface,
      elevation: 3,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      modalBackgroundColor: dark ? const Color(0xff292b27) : canvas,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: colors.onSurfaceVariant,
      dragHandleSize: const Size(32, 4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: const Size(64, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: const Size(64, 44),
      ),
    ),
    dividerTheme: DividerThemeData(thickness: 1, color: colors.outlineVariant),
    dividerColor: colors.outlineVariant,
  );
}

class StudioTool {
  const StudioTool(this.value, this.label, this.icon, {this.enabled = true});
  final String value, label;
  final IconData icon;
  final bool enabled;
}

/// A null entry separates groups. The sheet and anchored menu share the same
/// ordering and availability rules, including in narrow split-screen windows.
class StudioToolsMenu extends StatelessWidget {
  const StudioToolsMenu({
    super.key,
    required this.tooltip,
    required this.onSelected,
    required this.tools,
    this.enabled = true,
  });
  final String tooltip;
  final ValueChanged<String> onSelected;
  final bool enabled;
  final List<StudioTool?> tools;

  Future<void> _open(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .89,
      ),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioSheetHeader(
                title: tooltip,
                onClose: () => Navigator.pop(context),
              ),
              const SizedBox(height: 4),
              for (final item in tools)
                if (item == null)
                  const Divider(indent: 20, endIndent: 20)
                else
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    minTileHeight: 48,
                    horizontalTitleGap: 14,
                    minLeadingWidth: 22,
                    enabled: item.enabled,
                    leading: Icon(item.icon, size: 21),
                    title: Text(item.label),
                    onTap: item.enabled
                        ? () => Navigator.pop(context, item.value)
                        : null,
                  ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (selected != null && context.mounted) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width < 600) {
      return IconButton(
        tooltip: tooltip,
        onPressed: enabled ? () => _open(context) : null,
        icon: const Icon(Icons.tune),
      );
    }
    return PopupMenuButton<String>(
      enabled: enabled,
      tooltip: tooltip,
      icon: const Icon(Icons.tune),
      constraints: BoxConstraints(
        minWidth: 248,
        maxWidth: 320,
        maxHeight: size.height * .83,
      ),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final item in tools)
          if (item == null)
            const PopupMenuDivider()
          else
            PopupMenuItem(
              value: item.value,
              enabled: item.enabled,
              child: Row(
                children: [
                  Icon(item.icon, size: 20),
                  const SizedBox(width: 12),
                  Expanded(child: Text(item.label)),
                ],
              ),
            ),
      ],
    );
  }
}

class StudioSectionTitle extends StatelessWidget {
  const StudioSectionTitle(this.title, {super.key, this.icon, this.trailing});
  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.2,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

class StudioGroup extends StatelessWidget {
  const StudioGroup({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: MediaQuery.highContrastOf(context)
            ? BorderSide(color: colors.outline)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A compact neutral mark inside a full-size, keyboard-focusable touch target.
/// Use for dismissing a surface. Navigation, removal and cancellation keep
/// their own icons or action labels.
class StudioPanelClose extends StatelessWidget {
  const StudioPanelClose({super.key, required this.onPressed, this.label});
  final VoidCallback? onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: label ?? uiText(context, 'Chiudi'),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        foregroundColor: MediaQuery.highContrastOf(context)
            ? colors.onSurface
            : colors.onSurfaceVariant,
      ),
      icon: Ink(
        width: 30,
        height: 30,
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: colors.secondaryContainer,
        ),
        child: const Icon(Icons.close_rounded, size: 21),
      ),
    );
  }
}

/// Keep the native interaction and disabled states on a primary action.
const studioPrimaryAction = ButtonStyle(backgroundBuilder: _primaryActionFill);

Widget _primaryActionFill(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  if (states.isNotEmpty || MediaQuery.highContrastOf(context)) {
    return child ?? const SizedBox.shrink();
  }
  final colors = Theme.of(context).colorScheme;
  final end = Color.lerp(
    colors.primary,
    colors.brightness == Brightness.dark ? Colors.black : Colors.white,
    .16,
  )!;
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [colors.primary, end],
      ),
    ),
    child: child,
  );
}

class StudioPanelHeaderSurface extends StatelessWidget {
  const StudioPanelHeaderSurface({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final decoration = BoxDecoration(
      color: colors.surface,
      border: Border(
        bottom: BorderSide(
          color: highContrast ? colors.onSurface : colors.outlineVariant,
        ),
      ),
    );
    return DecoratedBox(
      decoration: decoration,
      child: child == null
          ? const SizedBox.expand()
          : Material(type: MaterialType.transparency, child: child),
    );
  }
}

class StudioSheetHeader extends StatelessWidget {
  const StudioSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
  });
  final String title;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => StudioPanelHeaderSurface(
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 2, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          StudioPanelClose(onPressed: onClose),
        ],
      ),
    ),
  );
}

const emmeIcon = AssetImage('assets/emme.png');
const spaceIcon = AssetImage('assets/space.png');

InputDecoration studioSearchField(
  BuildContext context,
  String hint, {
  Widget? suffixIcon,
}) {
  final colors = Theme.of(context).colorScheme;
  final shape = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide.none,
  );
  return InputDecoration(
    hintText: hint,
    hintMaxLines: 1,
    filled: true,
    fillColor: colors.surfaceContainerLow,
    prefixIcon: const Icon(Icons.search_rounded, size: 22),
    suffixIcon: suffixIcon,
    border: shape,
    focusedBorder: shape.copyWith(
      borderSide: BorderSide(color: colors.primary),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  );
}

/// Quiet, static fallback for empty timelines and collections. The mark is
/// decorative and yields its place to the label under a small keyboard.
class StudioEmpty extends StatelessWidget {
  const StudioEmpty({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (_, bounds) {
        final message = Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bounds.maxHeight >= 130) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.surfaceContainer,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Icon(
                        icon,
                        size: 23,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
        return bounds.hasBoundedHeight
            ? SingleChildScrollView(primary: false, child: message)
            : message;
      },
    );
  }
}

class StudioLoading extends StatelessWidget {
  const StudioLoading({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/brand.png', width: 40, height: 40),
            const SizedBox(height: 8),
            if (MediaQuery.disableAnimationsOf(context))
              Text(label, style: Theme.of(context).textTheme.bodySmall)
            else
              SizedBox(
                width: 54,
                child: LinearProgressIndicator(
                  minHeight: 2,
                  borderRadius: BorderRadius.circular(2),
                  backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
