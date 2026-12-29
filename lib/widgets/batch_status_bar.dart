import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../data/tmdb.dart';
import 'common.dart';

IconData _statusIcon(WatchStatus s) => switch (s) {
      WatchStatus.planning => Icons.bookmark_add_outlined,
      WatchStatus.watching => Icons.play_circle_outline_rounded,
      WatchStatus.completed => Icons.check_circle_outline_rounded,
      WatchStatus.dropped => Icons.cancel_outlined,
    };

/// Compact pill button placed beside "Filtri" in Guarda (Film, Serie TV, Anime) to toggle
/// multi-select batch status editing on smartphones and tablets.
class BatchSelectButton extends StatelessWidget {
  const BatchSelectButton({super.key, required this.active, required this.count, required this.onTap});
  final bool active;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (isTvDevice) return const SizedBox.shrink();
    return Pressable(
      tooltip: active ? 'Termina selezione multipla' : 'Seleziona più titoli per cambiare stato',
      onTap: onTap,
      builder: (context, hovered, pressed) => AnimatedScale(
        scale: pressed ? .95 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: active
                ? VyseColors.accent.withValues(alpha: .22)
                : VyseColors.ink.withValues(alpha: hovered ? .14 : .08),
            border: Border.all(color: active ? VyseColors.accent : VyseColors.stroke),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(active ? Icons.close_rounded : Icons.checklist_rounded, size: 16, color: active ? VyseColors.accent : VyseColors.text),
            const SizedBox(width: 6),
            Text(
              active ? (count > 0 ? 'Fine ($count)' : 'Fine') : 'Seleziona',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: active ? VyseColors.accent : VyseColors.text),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Wraps any poster card in Guarda to enable long-press multi-selection and tap-to-toggle with
/// luminous selection state + current WatchStatus badge.
class BatchSelectablePoster extends StatelessWidget {
  const BatchSelectablePoster({
    super.key,
    required this.media,
    required this.selecting,
    required this.selected,
    required this.onLongPress,
    required this.onToggle,
    required this.child,
  });

  final Media media;
  final bool selecting;
  final bool selected;
  final VoidCallback onLongPress;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final r = VyseColors.cardRadius(12);
    final status = MyList.statusOf(media);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: isTvDevice ? null : onLongPress,
      onTap: selecting ? onToggle : null,
      child: Stack(fit: StackFit.expand, children: [
        AbsorbPointer(absorbing: selecting, child: child),
        if (selecting)
          IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                color: selected ? VyseColors.accent.withValues(alpha: .16) : Colors.black.withValues(alpha: .22),
                border: Border.all(
                  color: selected ? VyseColors.accent : Colors.white.withValues(alpha: .28),
                  width: selected ? 2.5 : 1.2,
                ),
              ),
            ),
          ),
        // Show current status pill while selecting so the user sees what state each title currently has
        if (selecting && status != null)
          Positioned(
            left: 6,
            bottom: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .76),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white.withValues(alpha: .18)),
                ),
                child: Text(status.label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        // Selection checkmark circle
        if (selecting)
          Positioned(
            top: 7,
            right: 7,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? VyseColors.accent : Colors.black.withValues(alpha: .55),
                  border: Border.all(color: selected ? VyseColors.accent : Colors.white.withValues(alpha: .8), width: 1.6),
                ),
                child: selected ? const Icon(Icons.check_rounded, size: 15, color: Colors.black) : null,
              ),
            ),
          ),
      ]),
    );
  }
}

/// Floating Concept C frosted-glass action bar for changing WatchStatus on multiple selected titles at once.
class BatchStatusBar extends StatelessWidget {
  const BatchStatusBar({
    super.key,
    required this.selected,
    required this.onDone,
    required this.onClear,
  });

  final List<Media> selected;
  final VoidCallback onDone;
  final VoidCallback onClear;

  void _apply(BuildContext context, WatchStatus status) {
    if (selected.isEmpty) return;
    final map = {for (final m in selected) m.key: status};
    MyList.setStatuses(map, add: selected);
    final n = selected.length;
    onDone();
    showToast(
      context,
      Text(
        n == 1 ? '1 titolo impostato su "${status.label}"' : '$n titoli impostati su "${status.label}"',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      icon: _statusIcon(status),
    );
  }

  void _remove(BuildContext context) {
    if (selected.isEmpty) return;
    final keys = {for (final m in selected) m.key};
    MyList.removeAll(keys);
    final n = selected.length;
    onDone();
    showToast(
      context,
      Text(
        n == 1 ? '1 titolo rimosso da La mia lista' : '$n titoli rimossi da La mia lista',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      icon: Icons.delete_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final bottom = phone ? 86.0 + MediaQuery.paddingOf(context).bottom : 24.0;
    final anySaved = selected.any((m) => MyList.statusOf(m) != null);

    return Positioned(
      left: phone ? 12 : 24,
      right: phone ? 12 : 24,
      bottom: bottom,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Glass(
            radius: 26,
            opacity: VyseColors.light ? .92 : .86,
            blur: 24,
            borderColor: VyseColors.accent.withValues(alpha: .42),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: VyseColors.accent.withValues(alpha: .22), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    selected.isEmpty ? 'Tocca i titoli da selezionare' : '${selected.length} selezionat${selected.length == 1 ? 'o' : 'i'}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VyseColors.accent),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onClear,
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text('Annulla', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseColors.textDim)),
                ),
              ]),
              if (selected.isNotEmpty) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final st in WatchStatus.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Pressable(
                          onTap: () => _apply(context, st),
                          builder: (_, hovered, pressed) => AnimatedScale(
                            scale: pressed ? .95 : 1,
                            duration: const Duration(milliseconds: 110),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                              decoration: BoxDecoration(
                                color: hovered ? VyseColors.strong : VyseColors.ink.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: VyseColors.ink.withValues(alpha: .16)),
                              ),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(_statusIcon(st), size: 15, color: hovered ? VyseColors.onStrong : VyseColors.text),
                                const SizedBox(width: 6),
                                Text(st.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: hovered ? VyseColors.onStrong : VyseColors.text)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    if (anySaved)
                      Pressable(
                        onTap: () => _remove(context),
                        builder: (_, hovered, pressed) => AnimatedScale(
                          scale: pressed ? .95 : 1,
                          duration: const Duration(milliseconds: 110),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF26B6B).withValues(alpha: hovered ? .28 : .14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: const Color(0xFFF26B6B).withValues(alpha: .42)),
                            ),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.delete_outline_rounded, size: 15, color: Color(0xFFF26B6B)),
                              SizedBox(width: 6),
                              Text('Rimuovi', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFF26B6B))),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
