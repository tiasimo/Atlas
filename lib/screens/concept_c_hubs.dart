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

/// Shared Concept C sub-tab switcher bar tucked neatly below the floating top capsule.
class _HubSwitchBar extends StatelessWidget {
  const _HubSwitchBar({required this.tabs, required this.selected, required this.onSelect, this.trailing});

  final List<({String id, String label, IconData icon})> tabs;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final inset = Layout.inset(context);
    final right = pageRight(context);
    final top = Layout.topChrome(context) + (Layout.isPhone(context) ? 4 : 6);

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, top, right, 6),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Glass(
              radius: 999,
              opacity: VyseColors.light ? .72 : .10,
              borderColor: VyseColors.ink.withValues(alpha: .14),
              padding: const EdgeInsets.all(4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final t in tabs) _HubPill(label: t.label, icon: t.icon, selected: t.id == selected, onTap: () => onSelect(t.id)),
              ]),
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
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
          final tabs = <({String id, String label, IconData icon})>[
            (id: 'all', label: 'Tutti', icon: Icons.explore_rounded),
            (id: 'movies', label: 'Film', icon: Icons.movie_creation_rounded),
            (id: 'tv', label: 'Serie TV', icon: Icons.tv_rounded),
            if (ModuleLayout.isOn(SubModule.anime)) (id: 'anime', label: 'Anime', icon: Icons.animation_rounded),
            if (ModuleLayout.isOn(SubModule.live)) (id: 'live', label: 'TV Live', icon: Icons.live_tv_rounded),
          ];
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          final child = switch (_tab) {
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
          };

          return ColoredBox(
            color: VyseColors.bg,
            child: Column(children: [
              _HubSwitchBar(tabs: tabs, selected: _tab, onSelect: (id) => setState(() => _tab = id)),
              Expanded(
                child: LayoutFrame(
                  inset: Layout.inset(context),
                  child: AnimatedSwitcher(duration: const Duration(milliseconds: 240), child: child),
                ),
              ),
            ]),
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

          final tabs = <({String id, String label, IconData icon})>[
            if (hasManga && hasComics) (id: 'reading', label: 'In lettura', icon: Icons.chrome_reader_mode_rounded),
            if (hasManga) (id: 'manga', label: 'Manga', icon: Icons.menu_book_rounded),
            if (hasComics) (id: 'comics', label: 'Fumetti', icon: Icons.auto_stories_rounded),
          ];
          if (tabs.isEmpty) {
            return const SizedBox.shrink();
          }
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          final child = switch (_tab) {
            'manga' => const MangaPage(key: ValueKey('read/manga'), comics: false),
            'comics' => const MangaPage(key: ValueKey('read/comics'), comics: true),
            _ => _ReadingDesk(
                key: const ValueKey('read/desk'),
                onOpenManga: () => setState(() => _tab = 'manga'),
                onOpenComics: () => setState(() => _tab = 'comics'),
              ),
          };

          return ColoredBox(
            color: VyseColors.bg,
            child: Column(children: [
              if (tabs.length > 1) _HubSwitchBar(tabs: tabs, selected: _tab, onSelect: (id) => setState(() => _tab = id)),
              Expanded(
                child: LayoutFrame(
                  inset: Layout.inset(context),
                  child: AnimatedSwitcher(duration: const Duration(milliseconds: 240), child: child),
                ),
              ),
            ]),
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

          final tabs = const <({String id, String label, IconData icon})>[
            (id: 'music', label: 'Musica', icon: Icons.music_note_rounded),
            (id: 'audiobooks', label: 'Audiolibri', icon: Icons.headphones_rounded),
          ];

          final child = _tab == 'audiobooks'
              ? const AudiobooksPage(key: ValueKey('listen/books'))
              : const MusicShell(key: ValueKey('listen/music'));

          return ColoredBox(
            color: VyseColors.bg,
            child: Column(children: [
              _HubSwitchBar(tabs: tabs, selected: _tab, onSelect: (id) => setState(() => _tab = id)),
              Expanded(
                child: LayoutFrame(
                  inset: Layout.inset(context),
                  child: AnimatedSwitcher(duration: const Duration(milliseconds: 240), child: child),
                ),
              ),
            ]),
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
          final tabs = <({String id, String label, IconData icon})>[
            (id: 'list', label: 'La mia lista', icon: Icons.bookmark_rounded),
            (id: 'history', label: 'Cronologia', icon: Icons.history_rounded),
            if (ModuleLayout.isOn(SubModule.downloads)) (id: 'downloads', label: 'Download', icon: Icons.download_rounded),
            if (ModuleLayout.isOn(SubModule.servers)) (id: 'servers', label: 'Server', icon: Icons.dns_rounded),
          ];
          if (!tabs.any((t) => t.id == _tab)) _tab = tabs.first.id;

          final child = switch (_tab) {
            'history' => const HistoryPage(key: ValueKey('lib/history')),
            'downloads' => const DownloadsPage(key: ValueKey('lib/downloads')),
            'servers' => const ServersPage(key: ValueKey('lib/servers')),
            _ => const MyListPage(key: ValueKey('lib/list')),
          };

          return ColoredBox(
            color: VyseColors.bg,
            child: Column(children: [
              _HubSwitchBar(tabs: tabs, selected: _tab, onSelect: (id) => setState(() => _tab = id)),
              Expanded(
                child: LayoutFrame(
                  inset: Layout.inset(context),
                  child: AnimatedSwitcher(duration: const Duration(milliseconds: 240), child: child),
                ),
              ),
            ]),
          );
        },
      );
}
