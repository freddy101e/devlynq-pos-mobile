
import 'package:flutter/material.dart';

/// The "Cup Label" world from DESIGN.md, bound to each store's Theming tokens.
///
/// Every colour here comes from the store (Settings → Theming, light and dark),
/// except the fixed sticker hues, Sticker Ink and Accent Ink.
@immutable
class StorePalette {
  const StorePalette({
    required this.accent,
    required this.ground,
    required this.panel,
    required this.field,
    required this.ink,
    required this.muted,
    required this.tint,
    required this.hairline,
  });

  final Color accent;
  final Color ground;
  final Color panel;
  final Color field;
  final Color ink;
  final Color muted;
  final Color tint;
  final Color hairline;

  static const defaultLight = StorePalette(
    accent: Color(0xFF086C9E),
    ground: Color(0xFFF1F5F9),
    panel: Color(0xFFFFFFFF),
    field: Color(0xFFFCFDFE),
    ink: Color(0xFF17263C),
    muted: Color(0xFF52667E),
    tint: Color(0xFFEAF2F8),
    hairline: Color(0xFFD8E2EC),
  );

  static const defaultDark = StorePalette(
    accent: Color(0xFF086C9E),
    ground: Color(0xFF0E1724),
    panel: Color(0xFF162233),
    field: Color(0xFF111D2D),
    ink: Color(0xFFE9F1FC),
    muted: Color(0xFFADBED2),
    tint: Color(0xFF1C2D41),
    hairline: Color(0xFF2D4055),
  );

  factory StorePalette.fromJson(Map<String, dynamic>? json, StorePalette fallback) {
    if (json == null) return fallback;
    Color pick(String key, Color other) => parseHex(json[key]) ?? other;
    return StorePalette(
      accent: pick('accent', fallback.accent),
      ground: pick('canvas', fallback.ground),
      panel: pick('panel', fallback.panel),
      field: pick('field', fallback.field),
      ink: pick('text', fallback.ink),
      muted: pick('muted', fallback.muted),
      tint: pick('tint', fallback.tint),
      hairline: pick('border', fallback.hairline),
    );
  }

  static Color? parseHex(Object? value) {
    final text = value?.toString() ?? '';
    final match = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(text);
    if (match == null) return null;
    return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
  }
}

/// Roles the screens use. Raised, Pressed and Soft Hairline are mixed from the
/// store tokens exactly as the web POS mixes them.
@immutable
class Pos extends ThemeExtension<Pos> {
  const Pos({
    required this.palette,
    required this.brightness,
    required this.radius,
  });

  final StorePalette palette;
  final Brightness brightness;
  final double radius;

  Color get accent => palette.accent;
  Color get accentInk => Colors.white;
  Color get ground => palette.ground;
  Color get panel => palette.panel;
  Color get field => palette.field;
  Color get ink => palette.ink;
  Color get muted => palette.muted;
  Color get tint => palette.tint;
  Color get hairline => palette.hairline;
  Color get raised => Color.lerp(palette.panel, palette.ink, 0.12)!;
  Color get pressed => Color.lerp(palette.panel, palette.ink, 0.20)!;
  Color get softHairline => Color.lerp(palette.panel, palette.hairline, 0.6)!;
  Color get accentTint => Color.alphaBlend(palette.accent.withValues(alpha: 0.14), palette.panel);
  Color get danger => brightness == Brightness.dark ? const Color(0xFFFF6467) : const Color(0xFFC81E1E);
  Color get positive => brightness == Brightness.dark ? const Color(0xFF05DF72) : const Color(0xFF0E7A3D);
  double get radiusSm => radius * 0.75;

  static Pos of(BuildContext context) => Theme.of(context).extension<Pos>()!;

  @override
  Pos copyWith({StorePalette? palette, Brightness? brightness, double? radius}) => Pos(
        palette: palette ?? this.palette,
        brightness: brightness ?? this.brightness,
        radius: radius ?? this.radius,
      );

  @override
  Pos lerp(ThemeExtension<Pos>? other, double t) => t < 0.5 || other is! Pos ? this : other;
}

/// Tabular figures for every price and quantity (The Tabular Rule).
const tabular = [FontFeature.tabularFigures()];

double radiusFor(String? corners) => switch (corners) {
      'square' => 4,
      'round' => 18,
      _ => 12,
    };

ThemeData buildTheme({
  required StorePalette palette,
  required Brightness brightness,
  required double radius,
}) {
  final pos = Pos(palette: palette, brightness: brightness, radius: radius);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: palette.accent,
    onPrimary: Colors.white,
    secondary: palette.accent,
    onSecondary: Colors.white,
    error: pos.danger,
    onError: Colors.white,
    surface: palette.panel,
    onSurface: palette.ink,
    onSurfaceVariant: palette.muted,
    outline: palette.hairline,
    outlineVariant: pos.softHairline,
    surfaceContainerLowest: palette.ground,
    surfaceContainerLow: palette.ground,
    surfaceContainer: palette.panel,
    surfaceContainerHigh: pos.raised,
    surfaceContainerHighest: pos.pressed,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final text = base.textTheme.apply(bodyColor: palette.ink, displayColor: palette.ink);
  final sm = BorderRadius.circular(pos.radiusSm);
  final line = BorderSide(color: palette.hairline);

  return base.copyWith(
    extensions: [pos],
    scaffoldBackgroundColor: palette.ground,
    canvasColor: palette.ground,
    dividerColor: palette.hairline,
    splashFactory: InkSparkle.splashFactory,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2, fontFeatures: tabular),
      titleLarge: text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.15),
      titleMedium: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w500, fontFeatures: tabular),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w500, fontFeatures: tabular),
      bodySmall: text.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: palette.muted),
      labelSmall: text.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.2),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.ground,
      foregroundColor: palette.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w700, color: palette.ink),
      shape: Border(bottom: BorderSide(color: palette.hairline)),
    ),
    dividerTheme: DividerThemeData(color: pos.softHairline, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: palette.muted, size: 22),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFeatures: tabular),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.ink,
        minimumSize: const Size(44, 44),
        side: line,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: sm),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.ink,
        minimumSize: const Size(44, 44),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: sm),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: palette.muted, minimumSize: const Size(44, 44)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: TextStyle(color: palette.muted, fontWeight: FontWeight.w400),
      labelStyle: TextStyle(color: palette.muted),
      floatingLabelStyle: TextStyle(color: palette.accent),
      prefixIconColor: palette.muted,
      suffixIconColor: palette.muted,
      border: OutlineInputBorder(borderRadius: sm, borderSide: line),
      enabledBorder: OutlineInputBorder(borderRadius: sm, borderSide: line),
      focusedBorder: OutlineInputBorder(borderRadius: sm, borderSide: BorderSide(color: palette.accent, width: 1.5)),
      errorBorder: OutlineInputBorder(borderRadius: sm, borderSide: BorderSide(color: pos.danger)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: sm, borderSide: BorderSide(color: pos.danger, width: 1.5)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: pos.accentTint,
      side: line,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: palette.ink, fontWeight: FontWeight.w500, fontSize: 14),
      checkmarkColor: palette.accent,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.ground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: pos.accentTint,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? palette.ink : palette.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(color: states.contains(WidgetState.selected) ? palette.accent : palette.muted),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: palette.ground,
      indicatorColor: pos.accentTint,
      selectedIconTheme: IconThemeData(color: palette.accent),
      unselectedIconTheme: IconThemeData(color: palette.muted),
      selectedLabelTextStyle: TextStyle(color: palette.ink, fontWeight: FontWeight.w700, fontSize: 12),
      unselectedLabelTextStyle: TextStyle(color: palette.muted, fontWeight: FontWeight.w500, fontSize: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.panel,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: palette.panel,
      showDragHandle: true,
      dragHandleColor: palette.hairline,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(radius))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.ink,
      contentTextStyle: TextStyle(color: palette.panel, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: sm),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: palette.muted,
      textColor: palette.ink,
      minVerticalPadding: 12,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? palette.accent : pos.raised),
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : palette.muted),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.accent, linearTrackColor: palette.tint),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.accent,
      selectionColor: palette.accent.withValues(alpha: 0.28),
      selectionHandleColor: palette.accent,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: palette.muted,
        selectedBackgroundColor: pos.raised,
        selectedForegroundColor: palette.ink,
        side: line,
        minimumSize: const Size(44, 44),
      ),
    ),
  );
}

/// Category stickers (The One Sticker Per Item Rule): fixed hues in every store.
abstract final class Stickers {
  static const ink = Color(0xFF15171B);
  static const hues = [
    Color(0xFFE58FA9), // rose
    Color(0xFFE7C46A), // honey
    Color(0xFF7FC8A9), // mint
    Color(0xFF8DB4F0), // sky
    Color(0xFFF0A07A), // apricot
    Color(0xFFB9A3E8), // lilac
  ];
  static const unfiled = Color(0xFFA3A9B4);

  static Color hue(int? categoryId) => categoryId == null || categoryId <= 0 ? unfiled : hues[categoryId % hues.length];

  static String code(String? name) {
    final words = (name ?? '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '··';
    if (words.length == 1) {
      final w = words.first;
      return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }
}
