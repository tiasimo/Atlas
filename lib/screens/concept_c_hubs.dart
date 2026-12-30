import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/nav_sections.dart';
import '../core/theme.dart';
import '../data/discover.dart';
import '../data/manga_library.dart';
import '../services/manga/comics_source.dart';
import '../widgets/common.dart';
import '../widgets/page_scrollbar.dart';
import '../widgets/section_chrome.dart';
import 'anime_page.dart';
import 'audiobooks_page.dart';
import 'discover_page.dart';
import 'downloads_page.dart';
import 'history_page.dart';
import 'live_tv_page.dart';
import 'manga_page.dart';
import 'manga_reader_page.dart';
import 'music/music_shell.dart';
import 'my_list_page.dart';
import 'servers/servers_page.dart';

typedef _HubTab = ({String id, String label, IconData icon});

/// Shared Concept C sub-tab switcher bar tucked neatly below the floating top capsule.
/// On smartphone & tablet it also acts as a quick horizontal trackpad for switching sub-categories.
class _HubSwitchBar extends StatelessWidget {
  const _HubSwitchBar({
    required this.tabs,
    required this.selected,
    required this.onSelect,
    this.enableSwipe = false,
    this.onStep,
  });

  final List<_HubTab> tabs;
  final String selected;
  final ValueChanged<String> onSelect;
  final bool enableSwipe;
  final ValueChanged<int>? onStep;

  @override
  Widget build(BuildContext context) {
    final inset = Layout.inset(context);
    final right = pageRight(context);
    final top = Layout.topChrome(context) + (Layout.isPhone(context) ? 4 : 6);

    Widget bar = Glass(
      radius: 999,
      opacity: VyseColors.light ? .72 : .10,
      borderColor: VyseColors.ink.withValues(alpha: .14),
      padding: const EdgeInsets.all(4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final t in tabs) _HubPill(label: t.label, icon: t.icon, selected: t.id == selected, onTap: () => onSelect(t.id)),
      ]),
    );

    if (enableSwipe && onStep != null) {
      bar = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -180) {
            onStep!(1);
          } else if (v > 180) {
            onStep!(-1);
          }
        },
        child: bar,
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, top, right, 6),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: bar,
          ),
        ),
      ]),
    );
  }
}

class _HubPill extends StatelessWidget {
  const _HubPill({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .95 : (tvFocus ? 1.06 : 1),
            duration: const Duration(milliseconds: 140),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: selected
                    ? VyseColors.strong
                    : (tvFocus
                        ? VyseColors.accent.withValues(alpha: .22)
                        : (hovered ? VyseColors.ink.withValues(alpha: .08) : Colors.transparent)),
                border: Border.all(
                  color: tvFocus ? VyseColors.accent : Colors.transparent,
                  width: tvFocus ? 2.2 : 1,
                ),
                boxShadow: tvFocus ? [BoxShadow(color: VyseColors.accent.withValues(alpha: .40), blurRadius: 14)] : null,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15, color: selected ? VyseColors.onStrong : (tvFocus ? VyseColors.text : VyseColors.textDim)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected || tvFocus ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? VyseColors.onStrong : (tvFocus ? VyseColors.text : VyseColors.textDim),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

/// Conflict-free horizontal swipe container for sub-categories on Smartphone & Tablet ONLY.
/// - On Android TV & Desktop: uses clean AnimatedSwitcher (no swipe).
/// - On Smartphone & Tablet:
///   1. DeckHero 3D keeps its own horizontal drag arena so swiping cards never flips the tab.
///   2. Swiping the poster grid, headers, empty space, or pill bar switches sub-categories 1:1.
///   3. Inner horizontal sort/filter chips scroll first and pass through on deliberate overscroll.
///   4. 24px left/right edge-pass strips allow switching sub-category even alongside a DeckHero.
class _SwipeableHubView extends StatefulWidget {
  const _SwipeableHubView({
    required this.tabs,
    required this.selectedId,
    required this.onSelect,
    required this.pageBuilder,
  });

  final List<_HubTab> tabs;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final Widget Function(String id) pageBuilder;

  @override
  State<_SwipeableHubView> createState() => _SwipeableHubViewState();
}

class _SwipeableHubViewState extends State<_SwipeableHubView> {
  late PageController _pager;
  double _overscroll = 0;
  DateTime _lastStepAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _animatingToTab = false;

  int _indexOf(String id) {
    final i = widget.tabs.indexWhere((t) => t.id == id);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    _pager = PageController(initialPage: _indexOf(widget.selectedId));
  }

  @override
  void didUpdateWidget(_SwipeableHubView old) {
    super.didUpdateWidget(old);
    final idx = _indexOf(widget.selectedId);
    final listChanged = old.tabs.length != widget.tabs.length ||
        [for (final t in old.tabs) t.id].join(',') != [for (final t in widget.tabs) t.id].join(',');

    if (listChanged) {
      if (_pager.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pager.hasClients) _pager.jumpToPage(idx);
        });
      } else {
        _pager.dispose();
        _pager = PageController(initialPage: idx);
      }
      return;
    }

    if (old.selectedId != widget.selectedId && _pager.hasClients) {
      final currentPage = _pager.page?.round() ?? _pager.initialPage;
      if (currentPage != idx) {
        _animatingToTab = true;
        _pager
            .animateToPage(idx, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic)
            .whenComplete(() => _animatingToTab = false);
      }
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final now = DateTime.now();
    if (now.difference(_lastStepAt).inMilliseconds < 320) return;
    final current = _indexOf(widget.selectedId);
    final target = (current + delta).clamp(0, widget.tabs.length - 1);
    if (target == current) return;
    _lastStepAt = now;
    widget.onSelect(widget.tabs[target].id);
  }

  @override
  Widget build(BuildContext context) {
    final enableSwipe = !isTvDevice && Layout.of(context) != FormFactor.desktop && widget.tabs.length > 1;
    final currentIndex = _indexOf(widget.selectedId);

    return ColoredBox(
      color: VyseColors.bg,
      child: Column(children: [
        if (widget.tabs.length > 1)
          _HubSwitchBar(
            tabs: widget.tabs,
            selected: widget.selectedId,
            onSelect: widget.onSelect,
            enableSwipe: enableSwipe,
            onStep: _step,
          ),
        Expanded(
          child: LayoutFrame(
            inset: Layout.inset(context),
            child: !enableSwipe
                ? AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: widget.pageBuilder(widget.selectedId),
                  )
                : Stack(children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n.depth > 0 && n.metrics.axis == Axis.horizontal) {
                          if (n is OverscrollNotification) {
                            _overscroll += n.overscroll;
                            if (_overscroll > 54) {
                              _overscroll = 0;
                              _step(1);
                            } else if (_overscroll < -54) {
                              _overscroll = 0;
                              _step(-1);
                            }
                          } else if (n is ScrollEndNotification) {
                            _overscroll = 0;
                          }
                        }
                        return false;
                      },
                      child: PageView.builder(
                        controller: _pager,
                        physics: const BouncingScrollPhysics(),
                        itemCount: widget.tabs.length,
                        onPageChanged: (i) {
                          if (_animatingToTab) return;
                          if (i >= 0 && i < widget.tabs.length && widget.tabs[i].id != widget.selectedId) {
                            widget.onSelect(widget.tabs[i].id);
                          }
                        },
                        itemBuilder: (_, i) => _KeepAlivePage(
                          key: ValueKey('hubpage/${widget.tabs[i].id}'),
                          child: widget.pageBuilder(widget.tabs[i].id),
                        ),
                      ),
                    ),
                    // 24px Edge-Pass strips: lets the user switch sub-category from the screen edges even next to DeckHero
                    if (currentIndex > 0)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: 0,
                        width: 24,
                        child: _EdgeSwipeStrip(expectedSign: 1, onTrigger: () => _step(-1)),
                      ),
                    if (currentIndex < widget.tabs.length - 1)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: 24,
                        child: _EdgeSwipeStrip(expectedSign: -1, onTrigger: () => _step(1)),
                      ),
                    // Subtle live edge-peek label showing the incoming sub-category while dragging
                    IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _pager,
                        builder: (context, _) {
                          if (!_pager.hasClients || !_pager.position.haveDimensions) return const SizedBox.shrink();
                          final page = _pager.page ?? currentIndex.toDouble();
                          final delta = page - currentIndex;
                          if (delta > 0.08 && currentIndex + 1 < widget.tabs.length) {
                            final opacity = ((delta - 0.08) / 0.28).clamp(0.0, 1.0);
                            return Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: Opacity(
                                  opacity: opacity,
                                  child: _EdgePeekPill(label: '${widget.tabs[currentIndex + 1].label} →'),
                                ),
                              ),
                            );
                          }
                          if (delta < -0.08 && currentIndex - 1 >= 0) {
                            final opacity = ((-delta - 0.08) / 0.28).clamp(0.0, 1.0);
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Opacity(
                                  opacity: opacity,
                                  child: _EdgePeekPill(label: '← ${widget.tabs[currentIndex - 1].label}'),
                                ),
                              ),
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                  ]),
          ),
        ),
      ]),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({super.key, required this.child});
  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _EdgeSwipeStrip extends StatefulWidget {
  const _EdgeSwipeStrip({required this.expectedSign, required this.onTrigger});
  final int expectedSign; // +1 for left edge (drag right), -1 for right edge (drag left)
  final VoidCallback onTrigger;

  @override
  State<_EdgeSwipeStrip> createState() => _EdgeSwipeStripState();
}

class _EdgeSwipeStripState extends State<_EdgeSwipeStrip> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => _dx = 0,
        onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          final matched = widget.expectedSign > 0 ? (_dx > 28 || v > 220) : (_dx < -28 || v < -220);
          _dx = 0;
          if (matched) widget.onTrigger();
        },
        child: const SizedBox.expand(),
      );
}

class _EdgePeekPill extends StatelessWidget {
  const _EdgePeekPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: VyseColors.surface.withValues(alpha: .92),
          border: Border.all(color: VyseColors.accent.withValues(alpha: .72), width: 1.2),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .45), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VyseColors.text)),
      );
}

// ───────────────────────── 1. GUARDA HUB (Film · Serie TV · Anime · TV Live) ─────────────────────────

class WatchHubPage extends StatefulWidget {
  const WatchHubPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<WatchHubPage> createState() => _WatchHubPageState();
}

class _WatchHubPageState extends State<WatchHubPage> {
  late String _tab = widget.initialTab ?? 'all';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ModuleLayout.changes,
        builder: (context, _) {
          final tabs = <_HubTab>[
            (id: 'all', label: 'Tutti', icon: Icons.explore_rounded),
            (id: 'movies', label: 'Film', icon: Icons.movie_creation_rounded),
            (id: 'tv', label: 'Serie TV', icon: Icons.tv_rounded),
            if (ModuleLayout.isOn(SubModule.anime)) (id: 'anime', label: 'Anime', icon: Icons.animation_rounded),
            if (ModuleLayout.isOn(SubModule.live)) (id: 'live', label: 'TV Live', icon: Icons.live_tv_rounded),
          ];
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          return _SwipeableHubView(
            tabs: tabs,
            selectedId: _tab,
            onSelect: (id) => setState(() => _tab = id),
            pageBuilder: (id) => switch (id) {
              'movies' => const DiscoverPage(
                  key: ValueKey('watch/movies'),
                  title: 'Film',
                  subtitle: 'Tutti i film su TMDB',
                  initial: DiscoverQuery(type: MediaType.movie),
                ),
              'tv' => const DiscoverPage(
                  key: ValueKey('watch/tv'),
                  title: 'Serie TV',
                  subtitle: 'Serie da tutto il mondo',
                  initial: DiscoverQuery(type: MediaType.tv),
                ),
              'anime' => const AnimePage(key: ValueKey('watch/anime')),
              'live' => const LiveTvPage(key: ValueKey('watch/live')),
              _ => const DiscoverPage(key: ValueKey('watch/all')),
            },
          );
        },
      );
}

// ───────────────────────── 2. LEGGI HUB (In lettura [2 corsie] | Manga | Fumetti) ─────────────────────────

class ReadHubPage extends StatefulWidget {
  const ReadHubPage({super.key});

  @override
  State<ReadHubPage> createState() => _ReadHubPageState();
}

class _ReadHubPageState extends State<ReadHubPage> {
  String _tab = 'reading';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ModuleLayout.changes,
        builder: (context, _) {
          final hasManga = ModuleLayout.isOn(SubModule.manga);
          final hasComics = ModuleLayout.isOn(SubModule.comics);

          final tabs = <_HubTab>[
            if (hasManga && hasComics) (id: 'reading', label: 'In lettura', icon: Icons.chrome_reader_mode_rounded),
            if (hasManga) (id: 'manga', label: 'Manga', icon: Icons.menu_book_rounded),
            if (hasComics) (id: 'comics', label: 'Fumetti', icon: Icons.auto_stories_rounded),
          ];
          if (tabs.isEmpty) return const SizedBox.shrink();
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          return _SwipeableHubView(
            tabs: tabs,
            selectedId: _tab,
            onSelect: (id) => setState(() => _tab = id),
            pageBuilder: (id) => switch (id) {
              'manga' => const MangaPage(key: ValueKey('read/manga'), comics: false),
              'comics' => const MangaPage(key: ValueKey('read/comics'), comics: true),
              _ => _ReadingDesk(
                  key: const ValueKey('read/desk'),
                  onOpenManga: () => setState(() => _tab = 'manga'),
                  onOpenComics: () => setState(() => _tab = 'comics'),
                ),
            },
          );
        },
      );
}

/// "In lettura": cleanly separated two-lane desk keeping Manga (Dx → Sx) and Fumetti (Sx → Dx) distinct.
class _ReadingDesk extends StatefulWidget {
  const _ReadingDesk({super.key, required this.onOpenManga, required this.onOpenComics});
  final VoidCallback onOpenManga;
  final VoidCallback onOpenComics;

  @override
  State<_ReadingDesk> createState() => _ReadingDeskState();
}

class _ReadingDeskState extends State<_ReadingDesk> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final inset = Layout.inset(context);
    final right = pageRight(context);

    return PageScrollbar(
      controller: _scroll,
      child: ValueListenableBuilder<int>(
        valueListenable: MangaHistory.revision,
        builder: (context, rev, _) => FutureBuilder<List<MangaProgress>>(
          key: ValueKey(rev),
          future: MangaHistory.load(),
          builder: (context, snap) {
            final all = snap.data ?? const <MangaProgress>[];
            final mangaRows = [for (final p in all) if (!ComicsSource.owns(p.manga.id)) p];
            final comicRows = [for (final p in all) if (ComicsSource.owns(p.manga.id)) p];

            final mangaLane = _ReadingLane(
              eyebrow: 'MONDO MANGA · DX → SX',
              title: 'Manga in lettura',
              accent: const Color(0xFFFB7185),
              items: mangaRows,
              emptyText: 'Nessun manga iniziato. Esplora MangaWorld e MangaDex.',
              ctaLabel: 'Esplora Manga',
              onExplore: widget.onOpenManga,
            );

            final comicsLane = _ReadingLane(
              eyebrow: 'MONDO FUMETTI · SX → DX',
              title: 'Fumetti in lettura',
              accent: const Color(0xFF4FD8F0),
              items: comicRows,
              emptyText: 'Nessun fumetto iniziato. Esplora Marvel, DC, Image e altro.',
              ctaLabel: 'Esplora Fumetti',
              onExplore: widget.onOpenComics,
            );

            return ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(inset, 14, right, pageBottom(context)),
              children: [
                const SectionHeader(
                  title: 'In lettura',
                  subtitle: 'Manga e Fumetti tenuti separati, pronti da riprendere alla pagina esatta',
                ),
                const SizedBox(height: 24),
                if (phone) ...[
                  mangaLane,
                  const SizedBox(height: 20),
                  comicsLane,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: mangaLane),
                      const SizedBox(width: 20),
                      Expanded(child: comicsLane),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReadingLane extends StatelessWidget {
  const _ReadingLane({
    required this.eyebrow,
    required this.title,
    required this.accent,
    required this.items,
    required this.emptyText,
    required this.ctaLabel,
    required this.onExplore,
  });

  final String eyebrow;
  final String title;
  final Color accent;
  final List<MangaProgress> items;
  final String emptyText;
  final String ctaLabel;
  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) => Glass(
        radius: 26,
        opacity: VyseColors.light ? .75 : .10,
        borderColor: VyseColors.ink.withValues(alpha: .14),
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(eyebrow, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: accent)),
                const SizedBox(height: 4),
                Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4, color: VyseColors.text)),
              ]),
            ),
            TextButton(
              onPressed: onExplore,
              child: Text('$ctaLabel →', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: accent)),
            ),
          ]),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(emptyText, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                const SizedBox(height: 14),
                PillButton(label: ctaLabel, icon: Icons.arrow_forward_rounded, onTap: onExplore),
              ]),
            )
          else
            Column(children: [
              for (final p in items.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Pressable(
                    onTap: () => resumeReading(context, p),
                    builder: (context, hovered, _) => AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: VyseColors.ink.withValues(alpha: hovered ? .10 : .05),
                        border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .18 : .08)),
                      ),
                      child: Row(children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 48,
                            height: 68,
                            child: NetImage(url: p.manga.cover, fallback: Icons.menu_book_rounded),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.manga.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: VyseColors.text)),
                            const SizedBox(height: 4),
                            Text(
                              p.chapterLabel ?? 'Capitolo ${p.chapterIndex + 1}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accent),
                            ),
                            if (p.page > 0) ...[
                              const SizedBox(height: 2),
                              Text('Pagina ${p.page + 1}', style: TextStyle(fontSize: 11, color: VyseColors.textFaint)),
                            ],
                          ]),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(color: VyseColors.strong, borderRadius: BorderRadius.circular(999)),
                          child: Text('Leggi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VyseColors.onStrong)),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
        ]),
      );
}

// ───────────────────────── 3. ASCOLTA HUB (Musica | Audiolibri) ─────────────────────────

class ListenHubPage extends StatefulWidget {
  const ListenHubPage({super.key});

  @override
  State<ListenHubPage> createState() => _ListenHubPageState();
}

class _ListenHubPageState extends State<ListenHubPage> {
  String _tab = 'music';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ModuleLayout.changes,
        builder: (context, _) {
          final hasBooks = ModuleLayout.isOn(SubModule.audiobooks);
          if (!hasBooks) return const MusicShell();

          const tabs = <_HubTab>[
            (id: 'music', label: 'Musica', icon: Icons.music_note_rounded),
            (id: 'audiobooks', label: 'Audiolibri', icon: Icons.headphones_rounded),
          ];

          return _SwipeableHubView(
            tabs: tabs,
            selectedId: _tab,
            onSelect: (id) => setState(() => _tab = id),
            pageBuilder: (id) => id == 'audiobooks'
                ? const AudiobooksPage(key: ValueKey('listen/books'))
                : const MusicShell(key: ValueKey('listen/music')),
          );
        },
      );
}

// ───────────────────────── 4. LIBRERIA HUB (La mia lista | Cronologia | Download | Server) ─────────────────────────

class LibraryHubPage extends StatefulWidget {
  const LibraryHubPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<LibraryHubPage> createState() => _LibraryHubPageState();
}

class _LibraryHubPageState extends State<LibraryHubPage> {
  late String _tab = widget.initialTab ?? 'list';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ModuleLayout.changes,
        builder: (context, _) {
          final tabs = <_HubTab>[
            (id: 'list', label: 'La mia lista', icon: Icons.bookmark_rounded),
            (id: 'history', label: 'Cronologia', icon: Icons.history_rounded),
            if (ModuleLayout.isOn(SubModule.downloads)) (id: 'downloads', label: 'Download', icon: Icons.download_rounded),
            if (ModuleLayout.isOn(SubModule.servers)) (id: 'servers', label: 'Server', icon: Icons.dns_rounded),
          ];
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          return _SwipeableHubView(
            tabs: tabs,
            selectedId: _tab,
            onSelect: (id) => setState(() => _tab = id),
            pageBuilder: (id) => switch (id) {
              'history' => const HistoryPage(key: ValueKey('lib/history')),
              'downloads' => const DownloadsPage(key: ValueKey('lib/downloads')),
              'servers' => const ServersPage(key: ValueKey('lib/servers')),
              _ => const MyListPage(key: ValueKey('lib/list')),
            },
          );
        },
      );
}
