import 'package:flutter/material.dart';

/// Shared spacing, radius, and control-height tokens for Offbeat (8px grid).
class OffbeatDesign {
  OffbeatDesign._();

  static const double space4 = 4;
  static const double space8 = 8;
  static const double space16 = 16;
  static const double space24 = 24;
  static const double space32 = 32;

  static const double radiusRow = 12;
  static const double radiusCard = 12;
  static const double radiusContainer = 20;
  static const double radiusPill = 999;

  static const double buttonHeight = 40;
  static const double settingsMaxWidth = 720;
}

/// Semantic Material 3 Expressive color tokens for Offbeat with Dynamic Cover Color support.
@immutable
class OffbeatPalette extends ThemeExtension<OffbeatPalette> {
  const OffbeatPalette({
    required this.canvas,
    required this.card,
    required this.secondary,
    required this.sidebar,
    required this.ink,
    required this.mutedInk,
    required this.border,
    required this.waveRing,
    required this.onInk,
    required this.accent,
    required this.onAccent,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.surfaceHighest,
  });

  final Color canvas;
  final Color card;
  final Color secondary;
  final Color sidebar;
  final Color ink;
  final Color mutedInk;
  final Color border;
  final Color waveRing;
  final Color onInk;
  final Color accent;
  final Color onAccent;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiary;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;
  final Color surfaceHighest;

  static const Color defaultSeed = Color(0xFF14B8A6);

  static OffbeatPalette fromColorScheme(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return OffbeatPalette(
      canvas: scheme.surface,
      card: scheme.surfaceContainerLow,
      secondary: scheme.surfaceContainerHigh,
      sidebar: scheme.surfaceContainer,
      ink: scheme.onSurface,
      mutedInk: scheme.onSurfaceVariant,
      border: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.72),
      waveRing: scheme.primary.withValues(alpha: isDark ? 0.38 : 0.28),
      onInk: scheme.surface,
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      primaryContainer: scheme.primaryContainer,
      onPrimaryContainer: scheme.onPrimaryContainer,
      secondaryContainer: scheme.secondaryContainer,
      onSecondaryContainer: scheme.onSecondaryContainer,
      tertiary: scheme.tertiary,
      tertiaryContainer: scheme.tertiaryContainer,
      onTertiaryContainer: scheme.onTertiaryContainer,
      surfaceHighest: scheme.surfaceContainerHighest,
    );
  }

  static final light = fromColorScheme(
    OffbeatTheme.buildColorScheme(isDark: false),
  );

  static final dark = fromColorScheme(
    OffbeatTheme.buildColorScheme(isDark: true),
  );

  OffbeatPalette withDynamicAccent(Color? coverColor, {required bool isDark}) {
    if (coverColor == null) return this;
    return fromColorScheme(
      OffbeatTheme.buildColorScheme(
        isDark: isDark,
        dynamicAccent: coverColor,
      ),
    );
  }

  @override
  OffbeatPalette copyWith({
    Color? canvas,
    Color? card,
    Color? secondary,
    Color? sidebar,
    Color? ink,
    Color? mutedInk,
    Color? border,
    Color? waveRing,
    Color? onInk,
    Color? accent,
    Color? onAccent,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? secondaryContainer,
    Color? onSecondaryContainer,
    Color? tertiary,
    Color? tertiaryContainer,
    Color? onTertiaryContainer,
    Color? surfaceHighest,
  }) {
    return OffbeatPalette(
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      secondary: secondary ?? this.secondary,
      sidebar: sidebar ?? this.sidebar,
      ink: ink ?? this.ink,
      mutedInk: mutedInk ?? this.mutedInk,
      border: border ?? this.border,
      waveRing: waveRing ?? this.waveRing,
      onInk: onInk ?? this.onInk,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      secondaryContainer: secondaryContainer ?? this.secondaryContainer,
      onSecondaryContainer: onSecondaryContainer ?? this.onSecondaryContainer,
      tertiary: tertiary ?? this.tertiary,
      tertiaryContainer: tertiaryContainer ?? this.tertiaryContainer,
      onTertiaryContainer: onTertiaryContainer ?? this.onTertiaryContainer,
      surfaceHighest: surfaceHighest ?? this.surfaceHighest,
    );
  }

  @override
  OffbeatPalette lerp(ThemeExtension<OffbeatPalette>? other, double t) {
    if (other is! OffbeatPalette) return this;
    return OffbeatPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      mutedInk: Color.lerp(mutedInk, other.mutedInk, t)!,
      border: Color.lerp(border, other.border, t)!,
      waveRing: Color.lerp(waveRing, other.waveRing, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      primaryContainer: Color.lerp(primaryContainer, other.primaryContainer, t)!,
      onPrimaryContainer: Color.lerp(onPrimaryContainer, other.onPrimaryContainer, t)!,
      secondaryContainer: Color.lerp(secondaryContainer, other.secondaryContainer, t)!,
      onSecondaryContainer: Color.lerp(onSecondaryContainer, other.onSecondaryContainer, t)!,
      tertiary: Color.lerp(tertiary, other.tertiary, t)!,
      tertiaryContainer: Color.lerp(tertiaryContainer, other.tertiaryContainer, t)!,
      onTertiaryContainer: Color.lerp(onTertiaryContainer, other.onTertiaryContainer, t)!,
      surfaceHighest: Color.lerp(surfaceHighest, other.surfaceHighest, t)!,
    );
  }
}

extension OffbeatThemeContext on BuildContext {
  OffbeatPalette get palette {
    final theme = Theme.of(this);
    return theme.extension<OffbeatPalette>() ??
        (theme.brightness == Brightness.dark
            ? OffbeatPalette.dark
            : OffbeatPalette.light);
  }

  ColorScheme get m3 => Theme.of(this).colorScheme;
}

class OffbeatTheme {
  /// Normalizes extracted artwork colors so themes stay vibrant, clean, and legible.
  static Color sanitizeSeedColor(Color raw) {
    final hsl = HSLColor.fromColor(raw);
    if (hsl.saturation < 0.10) {
      return OffbeatPalette.defaultSeed;
    }

    var hue = hsl.hue;
    var sat = hsl.saturation.clamp(0.46, 0.80);
    final light = hsl.lightness.clamp(0.42, 0.56);

    // Nudge murky olive/yellow-green seeds toward clean warm amber or fresh emerald
    // unless already vividly saturated.
    if (hue >= 64 && hue <= 102 && hsl.saturation < 0.72) {
      hue = hue < 82 ? 44.0 : 146.0;
      sat = sat.clamp(0.55, 0.76);
    }

    return HSLColor.fromAHSL(1.0, hue, sat, light).toColor();
  }

  /// Builds a cohesive Material 3 ColorScheme with neutral surfaces and a single
  /// harmonious accent family (no clashing expressive secondary hues).
  static ColorScheme buildColorScheme({
    required bool isDark,
    Color? dynamicAccent,
  }) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final seed = sanitizeSeedColor(dynamicAccent ?? OffbeatPalette.defaultSeed);
    final hsl = HSLColor.fromColor(seed);

    final base = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    );

    var primary = hsl
        .withSaturation(hsl.saturation.clamp(isDark ? 0.56 : 0.60, 0.80))
        .withLightness(isDark ? 0.67 : 0.28)
        .toColor();
    final whiteContrast = (1.05) / (primary.computeLuminance() + 0.05);
    const darkFg = Color(0xFF0C0D10);
    final darkFgLum = darkFg.computeLuminance();
    final darkContrast = (primary.computeLuminance() + 0.05) / (darkFgLum + 0.05);
    if (whiteContrast < 4.5 && darkContrast < 4.5) {
      primary = HSLColor.fromColor(primary)
          .withLightness(isDark ? 0.72 : 0.26)
          .toColor();
    }
    final onPrimary =
        ((1.05) / (primary.computeLuminance() + 0.05)) >=
                ((primary.computeLuminance() + 0.05) / (darkFgLum + 0.05))
            ? Colors.white
            : darkFg;

    final primaryContainer = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.22), const Color(0xFF181920))
        : Color.alphaBlend(primary.withValues(alpha: 0.14), Colors.white);
    final onPrimaryContainer = hsl
        .withSaturation(hsl.saturation.clamp(0.45, 0.78))
        .withLightness(isDark ? 0.88 : 0.20)
        .toColor();

    final secondaryContainer = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.15), const Color(0xFF1F212A))
        : Color.alphaBlend(primary.withValues(alpha: 0.11), const Color(0xFFEAECEF));
    final onSecondaryContainer = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.22), const Color(0xFFF3F4F8))
        : Color.alphaBlend(primary.withValues(alpha: 0.30), const Color(0xFF121419));

    final secondary = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.45), const Color(0xFFE2E5ED))
        : Color.alphaBlend(primary.withValues(alpha: 0.45), const Color(0xFF282C36));
    final onSecondary = isDark ? const Color(0xFF101217) : Colors.white;

    final tertiaryHsl = hsl.withHue((hsl.hue + 24) % 360);
    final tertiary = tertiaryHsl
        .withSaturation(tertiaryHsl.saturation.clamp(0.48, 0.72))
        .withLightness(isDark ? 0.70 : 0.32)
        .toColor();
    final onTertiary =
        tertiary.computeLuminance() > 0.185 ? const Color(0xFF0C0D10) : Colors.white;
    final tertiaryContainer = isDark
        ? Color.alphaBlend(tertiary.withValues(alpha: 0.20), const Color(0xFF181920))
        : Color.alphaBlend(tertiary.withValues(alpha: 0.14), Colors.white);
    final onTertiaryContainer = tertiaryHsl
        .withSaturation(tertiaryHsl.saturation.clamp(0.45, 0.72))
        .withLightness(isDark ? 0.88 : 0.22)
        .toColor();

    return base.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondary: secondary,
      onSecondary: onSecondary,
      secondaryContainer: secondaryContainer,
      onSecondaryContainer: onSecondaryContainer,
      tertiary: tertiary,
      onTertiary: onTertiary,
      tertiaryContainer: tertiaryContainer,
      onTertiaryContainer: onTertiaryContainer,
      surface: isDark ? const Color(0xFF0D0E12) : const Color(0xFFF7F8FA),
      surfaceContainerLowest:
          isDark ? const Color(0xFF090A0D) : const Color(0xFFFFFFFF),
      surfaceContainerLow:
          isDark ? const Color(0xFF16171D) : const Color(0xFFFFFFFF),
      surfaceContainer:
          isDark ? const Color(0xFF121318) : const Color(0xFFEFF1F5),
      surfaceContainerHigh:
          isDark ? const Color(0xFF1E2028) : const Color(0xFFE7EAF0),
      surfaceContainerHighest:
          isDark ? const Color(0xFF282B35) : const Color(0xFFDCE0E8),
      onSurface: isDark ? const Color(0xFFF3F4F8) : const Color(0xFF121419),
      onSurfaceVariant:
          isDark ? const Color(0xFF9EA4B3) : const Color(0xFF5C6270),
      outline: isDark ? const Color(0xFF6A7082) : const Color(0xFF767D8E),
      outlineVariant:
          isDark ? const Color(0xFF2B2E38) : const Color(0xFFD5D9E2),
      inverseSurface:
          isDark ? const Color(0xFFF2F3F7) : const Color(0xFF181A20),
      onInverseSurface:
          isDark ? const Color(0xFF14161C) : const Color(0xFFF4F5F8),
    );
  }

  static ThemeData buildTheme({
    required bool isDark,
    Color? dynamicAccent,
  }) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final scheme = buildColorScheme(
      isDark: isDark,
      dynamicAccent: dynamicAccent,
    );
    final p = OffbeatPalette.fromColorScheme(scheme);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [p],
      dividerColor: p.border,
      splashFactory: InkSparkle.splashFactory,
      focusColor: scheme.primary.withValues(alpha: isDark ? 0.24 : 0.16),
      hoverColor: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
      highlightColor: scheme.primary.withValues(alpha: 0.10),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.focused)) {
              return scheme.primary.withValues(alpha: 0.24);
            }
            if (states.contains(WidgetState.hovered)) {
              return scheme.onSurface.withValues(alpha: 0.08);
            }
            return null;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.focused)) {
              return BorderSide(color: scheme.primary, width: 2);
            }
            return BorderSide.none;
          }),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            letterSpacing: 0.1,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
          fontSize: 12.5,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: scheme.secondaryContainer,
        side: WidgetStateBorderSide.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return BorderSide(
            color: selected
                ? scheme.primary.withValues(alpha: 0.45)
                : scheme.outlineVariant.withValues(alpha: 0.75),
          );
        }),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: TextStyle(
          color: scheme.onSecondaryContainer,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        checkmarkColor: scheme.primary,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: WidgetStatePropertyAll(
          TextStyle(color: scheme.onSurface, fontSize: 14),
        ),
        hintStyle: WidgetStatePropertyAll(
          TextStyle(color: scheme.onSurfaceVariant, fontSize: 13.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.primary, width: 1.8),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.38),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      sliderTheme: SliderThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        stopIndicatorColor: Colors.transparent,
        stopIndicatorRadius: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return scheme.outlineVariant;
        }),
        thumbIcon: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Icon(Icons.check_rounded, size: 14, color: scheme.primary);
          }
          return null;
        }),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.55),
        thickness: 1,
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: scheme.onSurface,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
        ),
        titleLarge: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
        titleMedium: TextStyle(
          color: scheme.onSurface,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        bodyMedium: TextStyle(
          color: scheme.onSurface,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        bodySmall: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
