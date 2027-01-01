import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/app_settings.dart';

bool get isDesktopNative =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isMacNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

/// True when running on an Android TV / Leanback device (detected natively via TvDetection).
bool _nativeAndroidTv = false;

/// Effective Android TV mode: automatic on real Android TV, or toggled manually in Settings.
bool get isTvDevice => _nativeAndroidTv || AppSettings.tvModePreview.value;

/// Queries the Android host once on startup to detect Android TV (Leanback / UI_MODE_TYPE_TELEVISION).
Future<void> initDeviceType() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    const ch = MethodChannel('atlas/device');
    _nativeAndroidTv = (await ch.invokeMethod<bool>('isTv')) == true;
  } catch (_) {
    _nativeAndroidTv = false;
  }
}

/// Opens a native Android TV EditText dialog so Gboard TV, the Google TV phone keyboard,
/// and voice input work cleanly without Flutter's TextField D-Pad focus trap.
Future<String?> tvPromptInput({
  required String title,
  String hint = '',
  String initial = '',
  bool obscure = false,
}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    const ch = MethodChannel('atlas/device');
    return await ch.invokeMethod<String>('tvPromptInput', {
      'title': title,
      'hint': hint,
      'initial': initial,
      'obscure': obscure,
    });
  } catch (_) {
    return null;
  }
}

/// Windows and Linux draw their own min/max/close; macOS keeps its traffic lights.
bool get hasCustomWindowButtons => isDesktopNative && !isMacNative;

/// Whether the Mac window is full screen, from the window's own events (main.dart).
final macFullScreen = ValueNotifier<bool>(false);

class MacFullScreenScope extends InheritedNotifier<ValueNotifier<bool>> {
  MacFullScreenScope({super.key, required super.child}) : super(notifier: macFullScreen);

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MacFullScreenScope>()?.notifier?.value ?? false;
}

enum FormFactor { phone, tablet, desktop }

final hideBottomBar = ValueNotifier<int>(0);
final fullWindow = ValueNotifier<int>(0);

class LayoutFrame extends InheritedWidget {
  const LayoutFrame({super.key, required this.inset, required super.child});
  final double inset;

  static LayoutFrame? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LayoutFrame>();

  @override
  bool updateShouldNotify(LayoutFrame old) => old.inset != inset;
}

class Layout {
  /// Atlas Concept C: navigation lives in the floating top capsule (desktop/tablet/TV)
  /// and adaptive bottom capsule (phone), so no left rail eats horizontal space.
  static const railCollapsed = 0.0;
  static const railExpanded = 260.0;

  static FormFactor of(BuildContext context) {
    if (isTvDevice) return FormFactor.desktop;
    final w = MediaQuery.sizeOf(context).width;
    if (w < 640) return FormFactor.phone;
    if (w < 1100) return FormFactor.tablet;
    return FormFactor.desktop;
  }

  static bool isPhone(BuildContext context) => of(context) == FormFactor.phone;

  /// Horizontal page inset: generous breathing room (extra TV overscan safety on Android TV).
  static double inset(BuildContext context) => LayoutFrame.of(context)?.inset ?? switch (of(context)) {
        FormFactor.phone => 16,
        FormFactor.tablet => 28,
        FormFactor.desktop => isTvDevice ? 48 : 44,
      };

  /// Height reserved at the top for the floating Atlas Concept C top bar.
  /// On Android TV the top bar occupies its own Column slot above the page so scrolled content
  /// never collides behind ATLAS, hence topChrome is 0 on TV.
  static double topChrome(BuildContext context) =>
      LayoutFrame.of(context) != null || isTvDevice ? 0 : windowChrome(context) + (isPhone(context) ? 58 : 74);

  /// Poster width multiplier driven by Settings → Aspetto → Densità poster.
  static double densityScale() => switch (AppSettings.posterDensity.value) {
        'compact' => .86,
        'large' => 1.18,
        _ => isTvDevice ? 1.12 : 1.0,
      };

  /// Native window bar or mobile status bar height.
  static double windowChrome(BuildContext context) {
    if (isTvDevice) return 12;
    if (hasCustomWindowButtons) return 36;
    if (isMacNative) return MacFullScreenScope.of(context) ? 0 : 28;
    return MediaQuery.paddingOf(context).top;
  }
}
