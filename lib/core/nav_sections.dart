import 'package:flutter/material.dart';

import '../data/app_settings.dart';
import 'layout.dart' show isTvDevice;

/// One primary pillar of the Atlas Concept C navigation capsule / floating bottom dock.
class NavItem {
  const NavItem(this.id, this.label, this.icon, this.activeIcon, {this.glyph});

  final String id;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String? glyph;
}

/// The 5 Concept C pillars for Phone, Tablet & Desktop.
const navItems = [
  NavItem('home', 'Home', Icons.home_outlined, Icons.home_rounded),
  NavItem('watch', 'Guarda', Icons.play_circle_outline_rounded, Icons.play_circle_rounded),
  NavItem('read', 'Leggi', Icons.auto_stories_outlined, Icons.auto_stories_rounded),
  NavItem('listen', 'Ascolta', Icons.music_note_outlined, Icons.music_note_rounded),
  NavItem('library', 'Libreria', Icons.bookmark_border_rounded, Icons.bookmark_rounded),
];

/// Living-room Android TV pillars: clean cinema focus (Home, Film, Serie TV, Anime, Libreria).
const tvNavItems = [
  NavItem('home', 'Home', Icons.home_outlined, Icons.home_rounded),
  NavItem('movies', 'Film', Icons.movie_creation_outlined, Icons.movie_creation_rounded),
  NavItem('tv', 'Serie TV', Icons.tv_outlined, Icons.tv_rounded),
  NavItem('anime', 'Anime', Icons.animation_outlined, Icons.animation_rounded),
  NavItem('library', 'Libreria', Icons.bookmark_border_rounded, Icons.bookmark_rounded),
];

NavItem navItem(String id) {
  for (final s in tvNavItems) {
    if (s.id == id) return s;
  }
  return navItems.firstWhere((s) => s.id == id, orElse: () => navItems.first);
}

/// Sub-sections inside the hubs that the user can toggle on or off in Profile → Aspetto → Navigazione.
enum SubModule {
  anime('anime', 'Anime', 'Sotto-sezione Anime (AniList) dentro Guarda e su Android TV', Icons.animation_rounded),
  live('live', 'TV Live', 'Partite e canali IPTV dentro Guarda e fascia rapida in Home', Icons.live_tv_rounded),
  manga('manga', 'Manga', 'Mondo Manga (MangaWorld / MangaDex) dentro Leggi', Icons.menu_book_rounded),
  comics('comics', 'Fumetti', 'Mondo Fumetti (ReadComicsOnline / ComicHub) dentro Leggi', Icons.auto_stories_rounded),
  audiobooks('audiobooks', 'Audiolibri', 'Sotto-sezione Audiolibri dentro Ascolta', Icons.headphones_rounded),
  downloads('downloads', 'Download', 'Sotto-sezione Download offline dentro Libreria', Icons.download_rounded),
  servers('servers', 'Server', 'Server personali (Plex, Jellyfin, Emby) dentro Libreria', Icons.dns_rounded);

  const SubModule(this.id, this.label, this.subtitle, this.icon);
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
}

/// Home page rows that can be individually shown or hidden (Settings → Aspetto → Righe in Home).
enum HomeRowKind {
  continueWatching('continue', 'Continua a guardare'),
  trending('trending', 'Di tendenza ora'),
  because('because', 'Se ti è piaciuto…'),
  topMovies('topMovies', 'I 10 film più visti oggi'),
  popularTv('popularTv', 'Le serie che guardano tutti'),
  providers('providers', 'Servizi di streaming'),
  nowPlaying('nowPlaying', 'Ora al cinema'),
  anime('anime', 'Anime consigliati'),
  topTv('topTv', 'Le 10 serie più viste oggi'),
  genres('genres', 'Generi'),
  topRated('topRated', 'I grandi di sempre'),
  upcoming('upcoming', 'In arrivo');

  const HomeRowKind(this.id, this.label);
  final String id;
  final String label;
}

abstract final class HomeRowLayout {
  static final Listenable changes = AppSettings.homeRowsOff;

  static Set<String> _off() => {for (final s in AppSettings.homeRowsOff.value.split(',')) if (s.trim().isNotEmpty) s.trim()};

  static bool isOn(HomeRowKind k) => !_off().contains(k.id);

  static void setOn(HomeRowKind k, bool on) {
    final off = _off();
    if (on) {
      off.remove(k.id);
    } else {
      off.add(k.id);
    }
    AppSettings.homeRowsOff.set(off.join(','));
  }

  static void reset() => AppSettings.homeRowsOff.set('');
}

abstract final class ModuleLayout {
  static final Listenable changes = AppSettings.modulesOff;

  static Set<String> _off() => {for (final s in AppSettings.modulesOff.value.split(',')) if (s.trim().isNotEmpty) s.trim()};

  static bool isOn(SubModule m) => !_off().contains(m.id);

  static void setOn(SubModule m, bool on) {
    final off = _off();
    if (on) {
      off.remove(m.id);
    } else {
      off.add(m.id);
    }
    AppSettings.modulesOff.set(off.join(','));
  }

  static void reset() => AppSettings.modulesOff.set('');
}

abstract final class NavLayout {
  static final Listenable changes = Listenable.merge([
    AppSettings.navOrder,
    AppSettings.navOff,
    AppSettings.modulesOff,
    AppSettings.tvModePreview,
  ]);

  static List<String> _ids(String raw) => [for (final s in raw.split(',')) if (s.trim().isNotEmpty) s.trim()];

  static List<NavItem> get all {
    final byId = {for (final s in navItems) s.id: s};
    final out = <NavItem>[];
    for (final id in _ids(AppSettings.navOrder.value)) {
      final s = byId[id];
      if (s != null && !out.contains(s)) out.add(s);
    }
    for (var i = 0; i < navItems.length; i++) {
      if (out.contains(navItems[i])) continue;
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final k = out.indexOf(navItems[j]);
        if (k >= 0) {
          at = k + 1;
          break;
        }
      }
      out.insert(at, navItems[i]);
    }
    return out;
  }

  static String labelOf(NavItem item) {
    if (item.id == 'read') {
      final m = ModuleLayout.isOn(SubModule.manga);
      final c = ModuleLayout.isOn(SubModule.comics);
      if (m && !c) return 'Manga';
      if (!m && c) return 'Fumetti';
    }
    return item.label;
  }

  /// Visible pillars in order. On Android TV, restricts automatically to the living-room
  /// essentials: Home, Film, Serie TV, Anime (when enabled), and Libreria.
  static List<NavItem> get visible {
    if (isTvDevice) {
      return [
        for (final s in tvNavItems)
          if (s.id != 'anime' || ModuleLayout.isOn(SubModule.anime)) s,
      ];
    }
    final list = all, off = _ids(AppSettings.navOff.value).toSet();
    final hasRead = ModuleLayout.isOn(SubModule.manga) || ModuleLayout.isOn(SubModule.comics);
    final on = [
      for (final s in list)
        if (!off.contains(s.id) && (s.id != 'read' || hasRead)) s,
    ];
    return on.isEmpty ? [list.first] : on;
  }

  static bool shows(String id) => visible.any((s) => s.id == id);

  static void setOrder(List<NavItem> order) {
    final ids = [for (final s in order) s.id].join(',');
    AppSettings.navOrder.set(ids == [for (final s in navItems) s.id].join(',') ? '' : ids);
  }

  static void setOn(NavItem s, bool on) {
    final shown = visible;
    if (on == shown.contains(s)) return;
    if (!on && shown.length == 1) return;
    final off = _ids(AppSettings.navOff.value)..remove(s.id);
    if (!on) off.add(s.id);
    AppSettings.navOff.set(off.join(','));
    if (on && s.id == 'read' && !ModuleLayout.isOn(SubModule.manga) && !ModuleLayout.isOn(SubModule.comics)) {
      ModuleLayout.setOn(SubModule.manga, true);
    }
  }

  static bool get isDefault => AppSettings.navOrder.value.isEmpty && AppSettings.navOff.value.isEmpty && AppSettings.modulesOff.value.isEmpty;

  static void reset() {
    AppSettings.navOrder.set('');
    AppSettings.navOff.set('');
    ModuleLayout.reset();
    HomeRowLayout.reset();
  }
}
