import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/nav.dart';
import '../core/nav_sections.dart';
import '../core/theme.dart';
import '../data/app_settings.dart';
import '../data/tmdb.dart';
import '../data/watch_progress.dart';
import '../widgets/common.dart';
import '../widgets/continue_watching.dart';
import '../widgets/deck_hero.dart';
import '../widgets/media_rows.dart';
import '../widgets/page_scrollbar.dart';
import 'concept_c_hubs.dart';
import 'player_page.dart';

/// Atlas Concept C Home: sculptural 3D DeckHero over a cover-tinted atmospheric bokeh wash,
/// followed immediately above the fold by Continue Watching, optional Live TV shortcut, and shelves.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scroll = ScrollController();
  final _feed = HomeFeed.instance;
  final _tint = ValueNotifier<Color?>(null);
  late Future<List<Media>> _hero = _feed.hero();

  @override
  void dispose() {
    _scroll.dispose();
    _tint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final w = size.width;
    final inset = Layout.inset(context);
    final right = phone ? 16.0 : 44.0;
    final top = Layout.topChrome(context) + (phone ? 12 : 22);

    final scale = Layout.densityScale();
    final posterW = (switch (ff) {
          FormFactor.phone => 108.0,
          FormFactor.tablet => 128.0,
          FormFactor.desktop => (w * .106).clamp(140.0, 200.0),
        }) *
        scale;
    final landW = (switch (ff) {
          FormFactor.phone => 230.0,
          FormFactor.tablet => 250.0,
          FormFactor.desktop => (w * .2).clamp(250.0, 380.0),
        }) *
        scale;
    final topW = (switch (ff) {
          FormFactor.phone => 200.0,
          FormFactor.tablet => 210.0,
          FormFactor.desktop => (w * .14).clamp(200.0, 270.0),
        }) *
        scale;
    final heroStyle = AppSettings.homeHeroStyle.value;

    Widget posters(String title, Future<List<Media>> Function() load) => Shelf<Media>(
          title: title,
          load: load,
          itemWidth: posterW,
          itemHeight: posterW * 1.5,
          itemBuilder: (_, m, _) => PosterCard(media: m, heroTag: 'home/$title/${m.key}'),
        );
    Widget landscape(String title, Future<List<Media>> Function() load) => Shelf<Media>(
          title: title,
          load: load,
          itemWidth: landW,
          itemHeight: landW * 9 / 16,
          itemBuilder: (_, m, _) => LandscapeCard(media: m),
        );
    Widget top10(String title, Future<List<Media>> Function() load) => Shelf<Media>(
          title: title,
          load: load,
          maxItems: 10,
          itemWidth: topW,
          itemHeight: topW * 9 / 16,
          itemBuilder: (_, m, i) => Top10Card(media: m, rank: i + 1),
        );

    return ColoredBox(
      color: VyseColors.bg,
      child: Stack(children: [
        Positioned(top: 0, left: 0, right: 0, child: DeckGlow(tint: _tint)),
        PageScrollbar(
          controller: _scroll,
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.only(bottom: phone ? 110 + MediaQuery.paddingOf(context).bottom : 48),
            children: [
              // Concept C Home Hero — adapts to user preference: 'deck3d' | 'compact' | 'cinema'
              if (heroStyle != 'compact')
                Padding(
                  padding: EdgeInsets.fromLTRB(inset, top, right, phone ? 20 : 28),
                  child: FutureBuilder<List<Media>>(
                    future: _hero,
                    builder: (context, snap) {
                      if (snap.hasError) {
                        return _HeroError(onRetry: () => setState(() => _hero = _feed.hero()));
                      }
                      final items = (snap.data ?? const <Media>[]).where((m) => m.poster('w500') != null).take(8).toList();
                      if (items.isEmpty) {
                        return SizedBox(
                          height: phone ? 420 : 340,
                          child: Shimmer(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(VyseColors.cardRadius(24)),
                              child: ColoredBox(color: VyseColors.surface, child: const SizedBox.expand()),
                            ),
                          ),
                        );
                      }
                      if (heroStyle == 'cinema') {
                        return _CinemaSpotlight(media: items.first);
                      }
                      return DeckHero(
                        tint: _tint,
                        slides: [
                          for (final (i, m) in items.indexed)
                            DeckSlide(
                              key: 'home/hero/${m.key}',
                              image: m.poster('w500'),
                              label: 'In primo piano  ·  #${i + 1}',
                              title: m.title,
                              meta: [
                                if (m.rating > 0) '★ ${m.rating.toStringAsFixed(1)}',
                                m.kind,
                                if (m.year != null && m.year!.isNotEmpty) m.year!,
                              ].join('  ·  '),
                              overview: m.overview,
                              action: 'Guarda ora',
                              actionIcon: Icons.play_arrow_rounded,
                              onOpen: () => openPlayer(context, m, episode: m.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
                              secondaryAction: 'Dettagli',
                              secondaryIcon: Icons.info_outline_rounded,
                              onSecondary: () => openDetails(context, m),
                            ),
                        ],
                      );
                    },
                  ),
                )
              else
                SizedBox(height: top),
              // Subtle Live TV shortcut bar — hidden on Android TV or when TV Live is OFF
              ListenableBuilder(
                listenable: ModuleLayout.changes,
                builder: (context, _) {
                  if (isTvDevice || !ModuleLayout.isOn(SubModule.live)) return const SizedBox.shrink();
                  return Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, right, 18),
                    child: Pressable(
                      onTap: () => Navigator.of(context).push(ShellRoute(child: const WatchHubPage(initialTab: 'live'))),
                      builder: (context, hovered, _) => Glass(
                        radius: 20,
                        opacity: VyseColors.light ? .72 : (hovered ? .14 : .09),
                        borderColor: VyseColors.ink.withValues(alpha: hovered ? .22 : .13),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Row(children: [
                          Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFFF4D6D), shape: BoxShape.circle)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'TV in diretta · Partite live e canali IPTV',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VyseColors.text),
                            ),
                          ),
                          Text('Apri →', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: VyseColors.accent)),
                        ]),
                      ),
                    ),
                  );
                },
              ),
              if (HomeRowLayout.isOn(HomeRowKind.continueWatching)) const ContinueWatchingRow(),
              if (HomeRowLayout.isOn(HomeRowKind.trending)) landscape('Di tendenza ora', _feed.hero),
              if (HomeRowLayout.isOn(HomeRowKind.because)) _BecauseRow(hero: _hero, feed: _feed, posterWidth: posterW),
              if (HomeRowLayout.isOn(HomeRowKind.topMovies)) top10("I 10 film più visti oggi", _feed.topMoviesToday),
              if (HomeRowLayout.isOn(HomeRowKind.popularTv)) posters('Le serie che guardano tutti', _feed.popularTv),
              if (HomeRowLayout.isOn(HomeRowKind.providers))
                Shelf<WatchProvider>(
                  title: 'Servizi di streaming',
                  load: _feed.providers,
                  itemWidth: phone ? 120 : 172,
                  itemHeight: phone ? 92 : 118,
                  maxItems: 40,
                  itemBuilder: (_, p, _) => PlatformTile(provider: p),
                ),
              if (HomeRowLayout.isOn(HomeRowKind.nowPlaying)) landscape('Ora al cinema', _feed.nowPlaying),
              if (HomeRowLayout.isOn(HomeRowKind.anime))
                ListenableBuilder(
                  listenable: ModuleLayout.changes,
                  builder: (_, _) => ModuleLayout.isOn(SubModule.anime) ? posters('Anime consigliati', _feed.anime) : const SizedBox.shrink(),
                ),
              if (HomeRowLayout.isOn(HomeRowKind.topTv)) top10("Le 10 serie più viste oggi", _feed.topTvToday),
              if (HomeRowLayout.isOn(HomeRowKind.genres)) const GenreGrid(),
              if (HomeRowLayout.isOn(HomeRowKind.topRated)) posters('I grandi di sempre', _feed.topRated),
              if (HomeRowLayout.isOn(HomeRowKind.upcoming)) landscape('In arrivo', _feed.upcoming),
              const _Footer(),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Alternative 16:9 Cinema Spotlight hero when Settings → Aspetto → Stile cima Home = Banner 16:9.
class _CinemaSpotlight extends StatelessWidget {
  const _CinemaSpotlight({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final r = VyseColors.cardRadius(24);
    final artUrl = media.backdrop('w1280') ?? media.poster('w500');
    return Pressable(
      onTap: () => openDetails(context, media),
      builder: (context, hovered, _) => ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: Container(
          height: phone ? 235 : 320,
          decoration: BoxDecoration(
            color: VyseColors.surface,
            border: Border.all(color: hovered ? VyseColors.accent : VyseColors.stroke),
            borderRadius: BorderRadius.circular(r),
          ),
          child: Stack(fit: StackFit.expand, children: [
            if (artUrl != null)
              CachedNetworkImage(imageUrl: artUrl, fit: BoxFit.cover, errorWidget: (_, _, _) => const SizedBox.shrink()),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xE8000000), Color(0x55000000), Color(0x12000000)],
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 22,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(
                  [media.kind.toUpperCase(), if (media.year != null) media.year!, if (media.rating > 0) '★ ${media.rating.toStringAsFixed(1)}'].join('  ·  '),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xDDFFFFFF), letterSpacing: 1),
                ),
                const SizedBox(height: 6),
                Text(
                  media.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: phone ? 26 : 36, fontWeight: FontWeight.w900, letterSpacing: -1, height: 1.05, color: Colors.white),
                ),
                const SizedBox(height: 14),
                Wrap(spacing: 10, children: [
                  PillButton(
                    label: 'Guarda ora',
                    icon: Icons.play_arrow_rounded,
                    primary: true,
                    onTap: () => openPlayer(context, media, episode: media.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
                  ),
                  PillButton(label: 'Dettagli', icon: Icons.info_outline_rounded, onTap: () => openDetails(context, media)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _HeroError extends StatelessWidget {
  const _HeroError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 320,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 36, color: VyseColors.textFaint),
              const SizedBox(height: 12),
              Text("Impossibile raggiungere TMDB. Controlla la connessione.", style: TextStyle(color: VyseColors.textDim)),
              const SizedBox(height: 14),
              TextButton(onPressed: onRetry, child: const Text('Riprova')),
            ],
          ),
        ),
      );
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(Layout.inset(context), 18, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(height: 1, color: VyseColors.stroke),
            const SizedBox(height: 22),
            const Row(children: [VyseMark(size: 24), SizedBox(width: 10), VyseWordmark(fontSize: 15)]),
            const SizedBox(height: 14),
            Text(
              'Questo prodotto usa le API di TMDB ma non è approvato né certificato da TMDB.',
              style: TextStyle(fontSize: 11, color: VyseColors.textFaint),
            ),
          ],
        ),
      );
}

class _BecauseRow extends StatefulWidget {
  const _BecauseRow({required this.hero, required this.feed, required this.posterWidth});
  final Future<List<Media>> hero;
  final HomeFeed feed;
  final double posterWidth;

  @override
  State<_BecauseRow> createState() => _BecauseRowState();
}

class _BecauseRowState extends State<_BecauseRow> {
  String? _pickedKey;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<WatchEntry>>(
        valueListenable: WatchProgress.entries,
        builder: (context, entries, _) => FutureBuilder<List<Media>>(
          future: widget.hero,
          builder: (context, snap) {
            final watching = [for (final e in entries) if (e.inContinue && !e.media.anime) e.media];
            final keys = {for (final m in watching) m.key};
            final trending = [for (final m in snap.data ?? const <Media>[]) if (!keys.contains(m.key)) m].take(8).toList();
            final all = [...watching, ...trending];
            if (all.isEmpty) return const SizedBox.shrink();
            final seed = all.where((m) => m.key == _pickedKey).firstOrNull ?? all.first;
            final w = widget.posterWidth;
            return Shelf<Media>(
              key: ValueKey('because/${seed.key}'),
              title: 'Se ti è piaciuto ${seed.title}',
              titleWidget: _SeedPicker(
                seed: seed,
                watching: watching,
                trending: trending,
                onPick: (m) => setState(() => _pickedKey = m.key),
              ),
              load: () => widget.feed.because(seed),
              itemWidth: w,
              itemHeight: w * 1.5,
              itemBuilder: (_, m, _) => PosterCard(media: m, heroTag: 'home/because/${seed.key}/${m.key}'),
            );
          },
        ),
      );
}

class _SeedPicker extends StatelessWidget {
  const _SeedPicker({required this.seed, required this.watching, required this.trending, required this.onPick});
  final Media seed;
  final List<Media> watching;
  final List<Media> trending;
  final ValueChanged<Media> onPick;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    return Row(children: [
      const Text('Se ti è piaciuto '),
      Flexible(
        child: MenuAnchor(
          alignmentOffset: const Offset(0, 6),
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(VyseColors.pick(0xF7101118, 0xF7F2F3F8)),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(18),
            shadowColor: const WidgetStatePropertyAll(Color(0xCC000000)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 8)),
            maximumSize: WidgetStatePropertyAll(Size(phone ? 300 : 340, 440)),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: VyseColors.ink.withValues(alpha: .08))),
            ),
          ),
          menuChildren: [
            if (watching.isNotEmpty) ...[
              const _MenuLabel('CONTINUA A GUARDARE'),
              for (final m in watching) _SeedItem(media: m, selected: m.key == seed.key, onTap: () => onPick(m)),
            ],
            if (trending.isNotEmpty) ...[
              if (watching.isNotEmpty) Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), color: VyseColors.ink.withValues(alpha: .07)),
              const _MenuLabel('TRENDING'),
              for (final m in trending) _SeedItem(media: m, selected: m.key == seed.key, onTap: () => onPick(m)),
            ],
          ],
          builder: (context, controller, _) => Pressable(
            onTap: () => controller.isOpen ? controller.close() : controller.open(),
            builder: (context, hovered, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: VyseColors.accent.withValues(alpha: hovered || controller.isOpen ? .16 : .08),
                border: Border.all(color: VyseColors.accent.withValues(alpha: hovered || controller.isOpen ? .45 : .2)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(seed.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                AnimatedRotation(
                  turns: controller.isOpen ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: VyseColors.accent),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: VyseColors.textFaint)),
      );
}

class _SeedItem extends StatelessWidget {
  const _SeedItem({required this.media, required this.selected, required this.onTap});
  final Media media;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MenuItemButton(
        onPressed: onTap,
        style: ButtonStyle(
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
          overlayColor: WidgetStatePropertyAll(VyseColors.ink.withValues(alpha: .06)),
          minimumSize: const WidgetStatePropertyAll(Size(260, 0)),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              width: 30,
              height: 45,
              child: media.poster() == null
                  ? ColoredBox(color: VyseColors.surface)
                  : CachedNetworkImage(imageUrl: media.poster()!, fit: BoxFit.cover, errorWidget: (_, _, _) => ColoredBox(color: VyseColors.surface)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                media.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? VyseColors.strong : const Color(0xFFD5D7E2)),
              ),
              const SizedBox(height: 2),
              Text(
                [media.kind, media.year ?? ''].where((s) => s.isNotEmpty).join('  ·  '),
                style: TextStyle(fontSize: 11, color: VyseColors.textFaint),
              ),
            ]),
          ),
          if (selected) ...[
            const SizedBox(width: 8),
            Icon(Icons.check_rounded, size: 18, color: VyseColors.accent),
          ],
        ]),
      );
}
