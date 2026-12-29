import 'package:flutter/material.dart';

import '../data/app_settings.dart';

/// One primary pillar of the Atlas Concept C navigation capsule / floating bottom dock.
class NavItem {
  const NavItem(this.id, this.label, this.icon, this.activeIcon, {this.glyph});

  /// Stable id used by saved order and hidden lists.
  final String id;
  final String label;
  final IconData icon;
  final IconData activeIcon;

  /// Kept for backward compatibility; Atlas uses clean native icons throughout.
  final String? glyph;
}

/// The 5 Concept C pillars in their default order.
const navItems = [
  NavItem('home', 'Home', Icons.home_outlined, Icons.home_rounded),
  NavItem('watch', 'Guarda', Icons.play_circle_outline_rounded, Icons.play_circle_rounded),
  NavItem('read', 'Leggi', Icons.auto_stories_outlined, Icons.auto_stories_rounded),
  NavItem('listen', 'Ascolta', Icons.music_note_outlined, Icons.music_note_rounded),
  NavItem('library', 'Libreria', Icons.bookmark_border_rounded, Icons.bookmark_rounded),
];

NavItem navItem(String id) => navItems.firstWhere((s) => s.id == id, orElse: () => navItems.first);

/// Sub-sections inside the hubs that the user can toggle on or off in Profile → Aspetto → Navigazione.
enum SubModule {
  anime('anime', 'Anime', 'Sotto-sezione Anime (AniList) dentro Guarda', Icons.animation_rounded),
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

/// Visibility state of optional sub-modules (saved in [AppSettings.modulesOff]).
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

/// Settings → Aspetto → Navigazione: pillar order and hidden pillars, plus live adaptation
/// when sub-modules (like Manga + Fumetti) are switched off.
abstract final class NavLayout {
  /// Fires when pillar order, hidden pillars, or sub-modules change.
  static final Listenable changes = Listenable.merge([AppSettings.navOrder, AppSettings.navOff, AppSettings.modulesOff]);

  static List<String> _ids(String raw) => [for (final s in raw.split(',')) if (s.trim().isNotEmpty) s.trim()];

  /// Every primary pillar in the user's saved order, hidden ones included.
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

  /// Dynamic label for a pillar (e.g. "Leggi" becomes "Manga" if Fumetti is disabled).
  static String labelOf(NavItem item) {
    if (item.id == 'read') {
      final m = ModuleLayout.isOn(SubModule.manga);
      final c = ModuleLayout.isOn(SubModule.comics);
      if (m && !c) return 'Manga';
      if (!m && c) return 'Fumetti';
    }
    return item.label;
  }

  /// Visible pillars in order. Never empty.
  static List<NavItem> get visible {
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

  /// Shows or hides [s]. At least one pillar always stays visible.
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

  /// Restores the default 5 pillars and all sub-modules.
  static void reset() {
    AppSettings.navOrder.set('');
    AppSettings.navOff.set('');
    ModuleLayout.reset();
  }
}
