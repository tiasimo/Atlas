import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/app_settings.dart';

/// Atlas: the app's colours for night (Night Blue, Pure OLED Black, or Warm Graphite) and day.
class VyseColors {
  static bool light = false;

  static String get _canvas => AppSettings.canvasStyle.value;

  static Color get bg {
    if (light) return const Color(0xFFF3F4FB);
    return switch (_canvas) {
      'oled' => const Color(0xFF000000),
      'graphite' => const Color(0xFF101116),
      _ => const Color(0xFF080C18),
    };
  }

  static Color get surface {
    if (light) return const Color(0xFFFFFFFF);
    return switch (_canvas) {
      'oled' => const Color(0xFF0B0B0F),
      'graphite' => const Color(0xFF171820),
      _ => const Color(0xFF0F1529),
    };
  }

  static Color get surfaceHi {
    if (light) return const Color(0xFFE7E9F6);
    return switch (_canvas) {
      'oled' => const Color(0xFF16161C),
      'graphite' => const Color(0xFF222430),
      _ => const Color(0xFF19203B),
    };
  }

  static Color get stroke => light ? const Color(0x1A0B1030) : const Color(0x18FFFFFF);
  static Color get strokeHi => light ? const Color(0x400B1030) : const Color(0x38FFFFFF);
  static Color get text => light ? const Color(0xFF121528) : const Color(0xFFF2F4FF);
  static Color get textDim => light ? const Color(0xFF4A4F6E) : const Color(0xFFA6ADCC);
  static Color get textFaint => light ? const Color(0xFF7E84A6) : const Color(0xFF656D92);

  /// User-configured card corner radius (Settings → Aspetto → Stile angoli).
  static bool get sharpCorners => AppSettings.cornerStyle.value == 'sharp';
  static double cardRadius([double round = 14.0]) => sharpCorners ? (round * .42).clamp(4.0, 10.0) : round;

  /// The Appearance theme's colour (Settings → Aspetto), set from main.
  static Color Function() themeColor = () => const Color(0xFF8C7CFF);
  static Color? Function() themeHot = () => const Color(0xFFC77DFF);

  static Color _day(Color c) {
    final h = HSLColor.fromColor(c);
    return h.withLightness((h.lightness - .14).clamp(.28, .5)).withSaturation((h.saturation + .05).clamp(0.0, 1.0)).toColor();
  }

  static Color get accent => light ? _day(themeColor()) : themeColor();
  static Color get accentHot {
    final hot = themeHot() ?? HSLColor.fromColor(themeColor()).withLightness(.45).toColor();
    return light ? _day(hot) : hot;
  }

  static const violet = Color(0xFF7A5CFF);
  static const star = Color(0xFFFFC23A);

  static Color get ink => light ? Colors.black : Colors.white;
  static Color get strong => light ? const Color(0xFF15161F) : Colors.white;
  static Color get onStrong => light ? Colors.white : Colors.black;

  static Color pick(int night, int day) => Color(light ? day : night);
}

class ThemeModeController {
  static final mode = ValueNotifier<String>('dark');

  static bool resolveLight(String mode, Brightness platform) => switch (mode) {
        'light' => true,
        'dark' => false,
        _ => platform == Brightness.light,
      };
}

ThemeData buildVyseTheme() {
  final base = ThemeData(
    brightness: VyseColors.light ? Brightness.light : Brightness.dark,
    useMaterial3: true,
    fontFamily: GoogleFonts.inter().fontFamily,
    scaffoldBackgroundColor: VyseColors.bg,
    colorScheme: VyseColors.light
        ? ColorScheme.light(primary: VyseColors.accent, secondary: VyseColors.violet, surface: VyseColors.surface)
        : ColorScheme.dark(primary: VyseColors.accent, secondary: VyseColors.violet, surface: VyseColors.surface),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: VyseColors.text, displayColor: VyseColors.text),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: VyseColors.surfaceHi,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: VyseColors.stroke),
      ),
      textStyle: TextStyle(color: VyseColors.text, fontSize: 12),
    ),
  );
}

class VyseScrollBehavior extends MaterialScrollBehavior {
  const VyseScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
