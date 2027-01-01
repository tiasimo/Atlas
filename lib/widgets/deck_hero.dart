import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../data/app_settings.dart';
import 'common.dart';

/// One card of a [DeckHero].
class DeckSlide {
  const DeckSlide({
    required this.key,
    required this.image,
    required this.label,
    required this.title,
    required this.onOpen,
    this.meta = '',
    this.overview = '',
    this.action = 'Apri',
    this.actionIcon = Icons.arrow_forward_rounded,
    this.secondaryAction,
    this.secondaryIcon = Icons.add_rounded,
    this.onSecondary,
  });

  final String key;
  final String? image;
  final String label;
  final String title;
  final String meta;
  final String overview;
  final String action;
  final IconData actionIcon;
  final VoidCallback onOpen;

  /// Optional secondary frosted-glass button (e.g. "+ Lista" / "Dettagli" on Home).
  final String? secondaryAction;
  final IconData secondaryIcon;
  final VoidCallback? onSecondary;
}

/// Atlas Concept C — 3D Deck Gallery Hero.
/// Desktop & Tablet: editorial title, metadata, glowing primary CTA and controls on the left;
/// sculptural 3D perspective overlapping poster deck on the right.
/// Phone: centered tilted 3D deck above clean editorial info and controls.
/// [tint] receives the front poster's dominant colour for the page's atmospheric [DeckGlow].
class DeckHero extends StatefulWidget {
  const DeckHero({super.key, required this.slides, this.tint});

  final List<DeckSlide> slides;
  final ValueNotifier<Color?>? tint;

  @override
  State<DeckHero> createState() => _DeckHeroState();
}

class _DeckHeroState extends State<DeckHero> {
  static const _turn = Duration(seconds: 9);
  static const _move = Duration(milliseconds: 540);
  int _i = 0;
  Timer? _auto;
  double _drag = 0;

  int get _n => widget.slides.length;

  @override
  void initState() {
    super.initState();
    _schedule();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tintNow());
  }

  @override
  void didUpdateWidget(DeckHero old) {
    super.didUpdateWidget(old);
    if (_i >= _n) _i = 0;
    if (old.slides.isEmpty || _n == 0 || old.slides.first.key != widget.slides.first.key) {
      _i = 0;
      _tintNow();
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    super.dispose();
  }

  void _schedule() {
    _auto?.cancel();
    _auto = Timer.periodic(_turn, (_) {
      if (mounted && _n > 1) _go(1);
    });
  }

  void _go(int by) {
    if (_n == 0) return;
    setState(() => _i = (_i + by) % _n);
    _tintNow();
  }

  void _jump(int index) {
    if (_n == 0) return;
    setState(() => _i = index.clamp(0, _n - 1));
    _tintNow();
    _schedule();
  }

  static final _tints = <String, Color>{};

  Future<void> _tintNow() async {
    final t = widget.tint;
    if (t == null || _n == 0) return;
    final s = widget.slides[_i];
    final url = s.image;
    if (url == null) return;
    final known = _tints[url];
    if (known != null) {
      t.value = known;
      return;
    }
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: CachedNetworkImageProvider(url, maxWidth: 120),
        brightness: Brightness.dark,
      );
      final c = scheme.primary;
      _tints[url] = c;
      if (mounted && widget.slides.isNotEmpty && widget.slides[_i].image == url) t.value = c;
    } catch (_) {}
  }

  Widget _deckStack(double cardW, double cardH, double step, {required bool is3d}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.slides[_i].onOpen,
        onHorizontalDragStart: (_) {
          _auto?.cancel();
          _drag = 0;
        },
        onHorizontalDragUpdate: (d) => _drag += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (_drag < -24 || v < -220) {
            _go(1);
          } else if (_drag > 24 || v > 220) {
            _go(-1);
          }
          _drag = 0;
          _schedule();
        },
        onHorizontalDragCancel: () {
          _drag = 0;
          _schedule();
        },
        child: SizedBox(
          height: cardH + 16,
          width: cardW + step * 3 + 12,
          child: Stack(clipBehavior: Clip.none, children: _cards(cardW, cardH, step, is3d: is3d)),
        ),
      );

  Widget _info(DeckSlide s, {required bool phone, required double maxTextW}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: c),
            ),
            layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
            child: Column(
              key: ValueKey(s.key),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (s.label.isNotEmpty)
                  Text(
                    s.label.toUpperCase(),
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: VyseColors.accent),
                  ),
                const SizedBox(height: 8),
                Text(
                  s.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: phone ? 30 : 44,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.3,
                    height: 1.03,
                    color: VyseColors.text,
                  ),
                ),
                if (s.meta.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(s.meta, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
                ],
                if (s.overview.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: maxTextW,
                    child: Text(
                      s.overview,
                      maxLines: phone ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.45, color: VyseColors.textDim),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _PrimaryPill(label: s.action, icon: s.actionIcon, onTap: s.onOpen),
              if (s.secondaryAction != null && s.onSecondary != null)
                _SecondaryGlassPill(label: s.secondaryAction!, icon: s.secondaryIcon, onTap: s.onSecondary!),
            ],
          ),
          const SizedBox(height: 18),
          Row(children: [
            _RoundGlass(
              icon: Icons.chevron_left_rounded,
              onTap: () {
                _go(-1);
                _schedule();
              },
            ),
            const SizedBox(width: 8),
            _RoundGlass(
              icon: Icons.chevron_right_rounded,
              onTap: () {
                _go(1);
                _schedule();
              },
            ),
            const SizedBox(width: 14),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (var k = 0; k < _n; k++)
                    GestureDetector(
                      onTap: () => _jump(k),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        margin: const EdgeInsets.only(right: 6),
                        width: k == _i ? 26 : 10,
                        height: 5,
                        decoration: BoxDecoration(
                          color: k == _i ? VyseColors.strong : VyseColors.pick(0x38FFFFFF, 0x26000000),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_n == 0) return const SizedBox.shrink();
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final s = widget.slides[_i];

    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      if (phone || w < 680) {
        final cardW = (w * .50).clamp(155.0, 210.0);
        final cardH = cardW * 1.48;
        final step = cardW * .21;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: _deckStack(cardW, cardH, step, is3d: true)),
          const SizedBox(height: 22),
          _info(s, phone: true, maxTextW: w),
        ]);
      }

      // Desktop & Android Tablet: Concept C asymmetric 2-column 3D Gallery!
      final cardW = (w * (ff == FormFactor.tablet ? .23 : .205)).clamp(185.0, 255.0);
      final cardH = cardW * 1.48;
      final step = cardW * .24;
      final deckTotalW = cardW + step * 3 + 12;
      final textMaxW = (w - deckTotalW - 44).clamp(280.0, 560.0);

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: _info(s, phone: false, maxTextW: textMaxW)),
            const SizedBox(width: 32),
            _deckStack(cardW, cardH, step, is3d: true),
          ],
        ),
      );
    });
  }

  /// Back to front: up to three behind, the front one, and the one that just left (fading out).
  List<Widget> _cards(double w, double h, double step, {required bool is3d}) {
    final used = <int>{};
    final order = <int>[];
    for (final p in [0, 1, 2, 3, -1]) {
      final k = ((_i + p) % _n + _n) % _n;
      if (used.add(k)) order.add(p);
    }
    order.sort((a, b) => (b < 0 ? 4 : b).compareTo(a < 0 ? 4 : a));
    return [for (final p in order) _card(p, w, h, step, is3d: is3d)];
  }

  Widget _card(int p, double w, double h, double step, {required bool is3d}) {
    final k = ((_i + p) % _n + _n) % _n;
    final s = widget.slides[k];
    final scale = p <= 0 ? 1.0 : 1 - .09 * p;
    final left = p < 0 ? -w * .32 : (p == 0 ? 0.0 : w - w * scale + step * p);
    final top = (h - h * scale) / 2 + 6;
    final radius = VyseColors.cardRadius(24.0 * scale);

    final matrix = Matrix4.identity();
    if (is3d && AppSettings.deckTilt3d.value) {
      matrix
        ..setEntry(3, 2, 0.0012)
        ..rotateY(p < 0 ? -0.35 : (-0.20 - 0.03 * p));
    }

    return AnimatedPositioned(
      key: ValueKey('deck/${s.key}'),
      duration: _move,
      curve: Curves.easeOutCubic,
      left: left,
      top: top,
      width: w * scale,
      height: h * scale,
      child: AnimatedOpacity(
        duration: _move,
        opacity: p < 0 ? 0 : (1.0 - (p > 0 ? p * 0.14 : 0)).clamp(0.4, 1.0),
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: GestureDetector(
            onTap: p == 0
                ? s.onOpen
                : () {
                    _go(p);
                    _schedule();
                  },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: Colors.white.withValues(alpha: p == 0 ? .26 : .12),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: p == 0 ? .58 : .34),
                    blurRadius: p == 0 ? 34 : 20,
                    offset: Offset(p == 0 ? -8 : -4, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: VyseColors.surfaceHi),
                  if (s.image != null)
                    CachedNetworkImage(
                      imageUrl: s.image!,
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 200),
                      errorWidget: (_, _, _) => const SizedBox.shrink(),
                    ),
                  if (p > 0) ColoredBox(color: Colors.black.withValues(alpha: .16 * p)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryPill extends StatelessWidget {
  const _PrimaryPill({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .96 : (tvFocus ? 1.08 : (hovered ? 1.03 : 1)),
            duration: const Duration(milliseconds: 140),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              decoration: BoxDecoration(
                color: tvFocus ? VyseColors.accent : VyseColors.strong,
                borderRadius: BorderRadius.circular(999),
                border: tvFocus ? Border.all(color: Colors.white, width: 3) : null,
                boxShadow: [
                  BoxShadow(
                    color: (tvFocus ? VyseColors.accent : VyseColors.strong)
                        .withValues(alpha: tvFocus ? .72 : (VyseColors.light ? .22 : (hovered ? .38 : .24))),
                    blurRadius: tvFocus ? 28 : (hovered ? 28 : 20),
                    spreadRadius: tvFocus ? 2 : 0,
                    offset: Offset(0, tvFocus ? 0 : 8),
                  ),
                ],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 19, color: tvFocus ? Colors.black : VyseColors.onStrong),
                const SizedBox(width: 9),
                Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: tvFocus ? Colors.black : VyseColors.onStrong)),
              ]),
            ),
          );
        },
      );
}

class _SecondaryGlassPill extends StatelessWidget {
  const _SecondaryGlassPill({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .96 : (tvFocus ? 1.06 : 1),
            duration: const Duration(milliseconds: 140),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: tvFocus ? Border.all(color: VyseColors.accent, width: 2.4) : null,
                boxShadow: tvFocus ? [BoxShadow(color: VyseColors.accent.withValues(alpha: .42), blurRadius: 18)] : null,
              ),
              child: Glass(
                radius: 999,
                opacity: hovered ? .22 : .12,
                borderColor: tvFocus ? Colors.transparent : VyseColors.ink.withValues(alpha: hovered ? .28 : .16),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 18, color: VyseColors.text),
                  const SizedBox(width: 8),
                  Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: VyseColors.text)),
                ]),
              ),
            ),
          );
        },
      );
}

class _RoundGlass extends StatelessWidget {
  const _RoundGlass({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .92 : (tvFocus ? 1.12 : 1),
            duration: const Duration(milliseconds: 120),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tvFocus ? VyseColors.accent.withValues(alpha: .28) : VyseColors.ink.withValues(alpha: hovered ? .18 : .09),
                border: Border.all(
                  color: tvFocus ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .28 : .14),
                  width: tvFocus ? 2.4 : 1,
                ),
                boxShadow: tvFocus ? [BoxShadow(color: VyseColors.accent.withValues(alpha: .45), blurRadius: 14)] : null,
              ),
              child: Icon(icon, size: 22, color: VyseColors.text),
            ),
          );
        },
      );
}

/// Concept C atmospheric bokeh wash tinted dynamically from the front poster's dominant colour.
class DeckGlow extends StatelessWidget {
  const DeckGlow({super.key, required this.tint});
  final ValueNotifier<Color?> tint;

  @override
  Widget build(BuildContext context) {
    final level = AppSettings.bokehIntensity.value;
    if (level == 'off') return const SizedBox.shrink();
    final factor = switch (level) {
      'soft' => .55,
      'vivid' => 1.45,
      _ => 1.0,
    };
    return IgnorePointer(
      child: ValueListenableBuilder<Color?>(
        valueListenable: tint,
        builder: (context, c, _) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: c ?? VyseColors.accent),
          duration: const Duration(milliseconds: 900),
          builder: (context, col, _) {
            final tone = col ?? VyseColors.accent;
            final a1 = ((VyseColors.light ? .20 : .32) * factor).clamp(0.0, .65);
            final a2 = ((VyseColors.light ? .07 : .10) * factor).clamp(0.0, .28);
            return Container(
              height: 920,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(.42, -.35),
                  radius: 1.15,
                  colors: [tone.withValues(alpha: a1), tone.withValues(alpha: a2), tone.withValues(alpha: 0)],
                  stops: const [0, .48, 1],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
