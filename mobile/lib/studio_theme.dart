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
        outlineVariant: dark
            ? const Color(0xff41423e)
            : const Color(0xffdedfd9),
      );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: text,
      centerTitle: false,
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
    dividerColor: colors.outlineVariant,
  );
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
              const SizedBox(
                width: 44,
                child: LinearProgressIndicator(minHeight: 2),
              ),
          ],
        ),
      ),
    ),
  );
}
