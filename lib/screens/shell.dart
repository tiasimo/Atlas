import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core/layout.dart';
import '../core/nav.dart';
import '../core/nav_sections.dart';
import '../core/theme.dart';
import '../data/account.dart';
import '../data/app_settings.dart';
import '../data/debrid/debrid.dart' show Debrid;
import '../data/discover.dart';
import '../data/party/alerts.dart';
import '../data/party/dms.dart';
import '../data/party/friends.dart';
import '../data/party/party_music.dart';
import '../data/party/rooms.dart';
import '../data/party/voice.dart';
import '../data/party/watch_party.dart';
import '../data/updater.dart';
import '../widgets/audiobook_widgets.dart';
import '../widgets/common.dart';
import '../widgets/p2p_consent.dart';
import '../widgets/update_dialog.dart';
import 'anime_page.dart';
import 'concept_c_hubs.dart';
import 'discover_page.dart';
import 'floating.dart';
import 'home_page.dart';
import 'live_tv_page.dart';
import 'party/dm_page.dart' show openDm, MiniChat;
import 'party/party_page.dart';
import 'party/party_widgets.dart' show PartyAvatar;
import 'party/rooms_view.dart' show openRoom;
import 'profile_page.dart';
import 'search_page.dart';

/// The update box is offered once per app start.
bool _updateOffered = false;

Widget _tabRoot(NavItem item) => switch (item.id) {
      'home' => const HomePage(),
      'watch' => const WatchHubPage(),
      'movies' => const DiscoverPage(
          title: 'Film',
          subtitle: 'Tutti i film su TMDB',
          initial: DiscoverQuery(type: MediaType.movie),
        ),
      'tv' => const DiscoverPage(
          title: 'Serie TV',
          subtitle: 'Serie da tutto il mondo',
          initial: DiscoverQuery(type: MediaType.tv),
        ),
      'anime' => const AnimePage(),
      'live' => const LiveTvPage(),
      'read' => const ReadHubPage(),
      'listen' => const ListenHubPage(),
      'library' => const LibraryHubPage(),
      'search' => const SearchPage(),
      'party' => const PartyPage(),
      _ => const HomePage(),
    };

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String _current = NavLayout.visible.first.id;
  bool _inBar = true;
  int _settingsOpen = 0;
  StreamSubscription<(String, DmMessage)>? _dms;
  StreamSubscription<String>? _p2pAsks;
  WatchState? _lastWatch;
  Set<String>? _requests;

  // Android TV bidirectional D-Pad focus bridge between the active page and top bar
  final _topBarScope = FocusScopeNode(debugLabel: 'tvTopBar');
  final _pageScope = FocusScopeNode(debugLabel: 'tvPage');
  final _tabFocusNodes = <String, FocusNode>{};
  FocusNode _tabNode(String id) => _tabFocusNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'tvTab/$id'));

  void _focusTopBar() {
    final target = _tabFocusNodes[_current];
    if (target != null && target.canRequestFocus) {
      target.requestFocus();
    } else {
      _topBarScope.requestFocus();
    }
  }

  void _focusPage({bool fromTop = false}) {
    if (!fromTop) {
      final prev = _pageScope.focusedChild;
      if (prev != null && prev.canRequestFocus && prev.context != null) {
        prev.requestFocus();
        return;
      }
    }
    final first = _pageScope.traversalDescendants
        .where((n) => n.canRequestFocus && !n.skipTraversal && n.context != null)
        .firstOrNull;
    if (first != null) {
      first.requestFocus();
    } else {
      _pageScope.requestFocus();
    }
  }

  KeyEventResult _onPageKey(FocusNode node, KeyEvent event) {
    if (!isTvDevice || fullWindow.value > 0) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    // Never intercept keys if a modal dialog or root route sits above AppShell
    if (ModalRoute.of(context)?.isCurrent == false) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final current = FocusManager.instance.primaryFocus;
      if (current != null && current.focusInDirection(TraversalDirection.up)) {
        return KeyEventResult.handled;
      }
      // Only jump to the top bar on a deliberate fresh UP press (prevents overshooting while holding UP)
      if (event is KeyDownEvent) {
        _focusTopBar();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onTopBarKey(FocusNode node, KeyEvent event) {
    if (!isTvDevice) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent == false) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      // Always start at the top of the page (e.g. Libreria sub-tabs: La mia lista / Cronologia / Download / Server)
      _focusPage(fromTop: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final cur = FocusManager.instance.primaryFocus;
      if (cur == null || !cur.focusInDirection(TraversalDirection.left)) {
        _topBarScope.previousFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final cur = FocusManager.instance.primaryFocus;
      if (cur == null || !cur.focusInDirection(TraversalDirection.right)) {
        _topBarScope.nextFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _updateChanged() {
    final u = Updater.instance.newer;
    if (u == null || Updater.instance.stage != UpdateStage.available || _updateOffered || !Updater.instance.shouldOffer(u)) return;
    _updateOffered = true;
    void offer([int tries = 0]) {
      if (!mounted || Updater.instance.shownThisRun || Updater.instance.newer == null || Updater.instance.busy) return;
      if (Navigator.of(context, rootNavigator: true).canPop()) {
        if (tries < 40) Timer(const Duration(minutes: 3), () => offer(tries + 1));
        return;
      }
      showUpdateDialog(context);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => offer());
  }

  void _friendsChanged() {
    final lists = Friends.lists.value;
    if (identical(lists, FriendLists.empty)) {
      _requests = null;
      return;
    }
    final was = _requests;
    _requests = {for (final p in lists.incoming) p.id};
    if (was == null || !mounted || Account.user.value?.statusMode == 'dnd') return;
    final fresh = [for (final p in lists.incoming) if (!was.contains(p.id)) p];
    if (fresh.isEmpty) return;
    showToast(
      context,
      Text(
        fresh.length == 1 ? '${fresh.first.name} sent you a friend request' : '${fresh.length} nuove richieste di amicizia',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.person_add_alt_1_rounded,
    );
  }

  void _watchChanged() {
    final s = WatchParty.state.value, was = _lastWatch;
    _lastWatch = s;
    if (s == null || s.mine || WatchParty.playerOpen > 0 || s.sameTitle(was) || !mounted) return;
    if (s.isMusic && (was?.isMusic == true || PartyMusic.listening.value)) return;
    showToast(
      context,
      Text(
        s.isMusic ? 'Music is on in your room. Open the room to listen along.' : '${s.media.title} is on in your room. Open the room to watch together.',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.groups_rounded,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => FloatingLayer.attach());
    WatchParty.state.addListener(_watchChanged);
    _p2pAsks = WatchParty.p2pAsks.listen((who) async {
      if (!mounted) return;
      unawaited(WatchParty.replyP2p(Debrid.active || await allowP2p(context, who: who)));
    });
    Friends.lists.addListener(_friendsChanged);
    NavLayout.changes.addListener(_layoutChanged);
    Updater.instance.addListener(_updateChanged);
    unawaited(Updater.instance.initialize());
    PartyAlerts.onOpen = (target) {
      if (!mounted) return;
      if (_current != 'party') _go('party');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = _nav('party').currentState;
        if (nav == null) return;
        if (target == 'room') {
          openRoom(nav);
        } else if (target.startsWith('dm:')) {
          final p = Dms.threads.value.where((t) => t.partner.id == target.substring(3)).firstOrNull?.partner;
          if (p != null && Dms.openWith != p.id) openDm(nav, p);
        }
      });
    };
    _dms = Dms.events.listen((ev) {
      final (action, m) = ev;
      if (action != 'create' || m.mine || Dms.openWith == m.sender || Account.user.value?.statusMode == 'dnd' || PartyMutes.has(m.sender) || !mounted) {
        return;
      }
      final from = Dms.threads.value.where((t) => t.partner.id == m.sender).firstOrNull?.partner;
      final who = from?.name ?? 'Un amico';
      showToast(
        context,
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '$who  ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: m.body.replaceAll('\n', ' '), style: TextStyle(color: VyseColors.textDim)),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: VyseColors.text),
        ),
        icon: Icons.chat_bubble_rounded,
        onTap: from == null ? null : () => MiniChat.open(from),
      );
    });
  }

  @override
  void dispose() {
    FloatingLayer.detach();
    WatchParty.state.removeListener(_watchChanged);
    Friends.lists.removeListener(_friendsChanged);
    NavLayout.changes.removeListener(_layoutChanged);
    Updater.instance.removeListener(_updateChanged);
    _dms?.cancel();
    _p2pAsks?.cancel();
    _topBarScope.dispose();
    _pageScope.dispose();
    for (final n in _tabFocusNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  final _navigators = <String, GlobalKey<NavigatorState>>{};
  GlobalKey<NavigatorState> _nav(String id) => _navigators.putIfAbsent(id, GlobalKey<NavigatorState>.new);

  void _go(String id) => setState(() {
        _current = id;
        _inBar = NavLayout.shows(id);
        _settingsOpen = 0;
      });

  void _select(String id) {
    if (id == _current) {
      _nav(id).currentState?.popUntil((r) => r.isFirst);
      if (isTvDevice) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPage() : null);
      return;
    }
    _go(id);
  }

  void _layoutChanged() {
    if (!mounted) return;
    setState(() {});
    _settle();
  }

  void _settle() {
    if (!mounted) return;
    if (NavLayout.shows(_current)) {
      _inBar = true;
    } else if (_inBar && _settingsOpen == 0) {
      _go(NavLayout.visible.first.id);
    }
  }

  void _settingsRoute(String id, bool opened) {
    if (id != _current) return;
    if (opened) {
      _settingsOpen++;
    } else {
      if (_settingsOpen > 0) _settingsOpen--;
      scheduleMicrotask(_settle);
    }
  }

  /// Profile & integrated settings open inside the current tab from the circular top-left avatar.
  void _openProfile() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    var open = false;
    nav.popUntil((r) {
      open = r.settings.name == ProfilePage.route;
      return true;
    });
    if (!open) nav.push(ShellRoute(settings: const RouteSettings(name: ProfilePage.route), child: const ProfilePage()));
    if (isTvDevice) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPage() : null);
  }

  /// Global search opens cleanly from the circular search button beside the navigation capsule.
  void _openSearch() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    var open = false;
    nav.popUntil((r) {
      open = r.settings.name == 'search';
      return true;
    });
    if (!open) nav.push(ShellRoute(settings: const RouteSettings(name: 'search'), child: const SearchPage()));
    if (isTvDevice) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPage() : null);
  }

  void _onSystemBack() {
    final nav = _nav(_current).currentState;
    final home = NavLayout.visible.first.id;
    if (nav != null && nav.canPop()) {
      nav.pop();
      if (isTvDevice) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusPage() : null);
    } else if (isTvDevice && !_topBarScope.hasFocus) {
      // Standard Android TV UX: first Back press jumps focus cleanly to the Top Bar instead of killing the app
      _focusTopBar();
    } else if (_current != home) {
      _go(home);
      if (isTvDevice) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focusTopBar() : null);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final id = _current;

    final page = AnimatedSwitcher(
      duration: Duration(milliseconds: isTvDevice ? 160 : 340),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
      child: _TabNavigator(
        key: ValueKey(id),
        navigatorKey: _nav(id),
        root: _tabRoot(navItem(id)),
        onSettings: (opened) => _settingsRoute(id, opened),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: _scaffold(context, phone, page),
    );
  }

  Widget _scaffold(BuildContext context, bool phone, Widget page) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final sections = NavLayout.visible;
    if (isTvDevice) {
      return Scaffold(
        backgroundColor: VyseColors.bg,
        body: ValueListenableBuilder<int>(
          valueListenable: fullWindow,
          builder: (context, full, _) => Stack(children: [
            if (full == 0) const Positioned.fill(child: RepaintBoundary(child: _AmbientGlow())),
            Column(children: [
              if (full == 0)
                FocusScope(
                  node: _topBarScope,
                  onKeyEvent: _onTopBarKey,
                  child: FocusTraversalGroup(
                    policy: ReadingOrderTraversalPolicy(),
                    child: _ConceptCTopBar(
                      items: sections,
                      selected: _current,
                      profileActive: _settingsOpen > 0,
                      tabNode: _tabNode,
                      onSelect: _select,
                      onHome: () => _select(NavLayout.visible.first.id),
                      onProfile: _openProfile,
                      onSearch: _openSearch,
                    ),
                  ),
                ),
              Expanded(
                child: FocusScope(
                  node: _pageScope,
                  autofocus: true,
                  onKeyEvent: _onPageKey,
                  child: page,
                ),
              ),
            ]),
          ]),
        ),
      );
    }
    return Scaffold(
      backgroundColor: VyseColors.bg,
      body: ValueListenableBuilder<int>(
        valueListenable: fullWindow,
        builder: (context, full, _) => Stack(children: [
          Positioned.fill(child: page),
          if (full == 0) ...[
            const Positioned.fill(child: RepaintBoundary(child: _AmbientGlow())),
            // Concept C Floating Top Bar (Desktop, Tablet & Phone)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: phone
                  ? _PhoneTopBar(
                      profileActive: _settingsOpen > 0,
                      onHome: () => _select(NavLayout.visible.first.id),
                      onProfile: _openProfile,
                      onSearch: _openSearch,
                    )
                  : _ConceptCTopBar(
                      items: sections,
                      selected: _current,
                      profileActive: _settingsOpen > 0,
                      onSelect: _select,
                      onHome: () => _select(NavLayout.visible.first.id),
                      onProfile: _openProfile,
                      onSearch: _openSearch,
                    ),
            ),
            // Mini player: above floating dock on phones, bottom-center elsewhere
            if (phone)
              Positioned(left: 12, right: 12, bottom: 82 + MediaQuery.paddingOf(context).bottom, child: const ActiveMiniPlayer())
            else if (!(_current == 'listen' && Layout.of(context) == FormFactor.desktop))
              const Positioned(
                left: 24,
                right: 24,
                bottom: 20,
                child: Center(child: SizedBox(width: 560, child: ActiveMiniPlayer())),
              ),
            // Concept C Adaptive Floating Bottom Capsule on Phones (auto-centers 3/4/5 items!)
            if (phone)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ValueListenableBuilder<int>(
                  valueListenable: hideBottomBar,
                  builder: (_, hiders, _) => hiders > 0 || keyboardOpen
                      ? const SizedBox.shrink()
                      : _FloatingBottomDock(items: sections, selected: _current, onSelect: _select),
                ),
              ),
            if (isDesktopNative) const Positioned(top: 0, left: 0, right: 0, child: WindowBar()),
            Positioned(top: Layout.windowChrome(context) + 10, right: phone ? 62 : 22, child: _VoiceDots(onTap: () => PartyAlerts.onOpen?.call('room'))),
          ],
        ]),
      ),
    );
  }
}

// ───────────────────────── Concept C Desktop & Tablet Floating Top Bar ─────────────────────────

class _ConceptCTopBar extends StatelessWidget {
  const _ConceptCTopBar({
    required this.items,
    required this.selected,
    required this.profileActive,
    required this.onSelect,
    required this.onHome,
    required this.onProfile,
    required this.onSearch,
    this.tabNode,
  });

  final List<NavItem> items;
  final String selected;
  final bool profileActive;
  final ValueChanged<String> onSelect;
  final VoidCallback onHome;
  final VoidCallback onProfile;
  final VoidCallback onSearch;
  final FocusNode Function(String id)? tabNode;

  @override
  Widget build(BuildContext context) {
    final top = Layout.windowChrome(context);
    final inset = Layout.inset(context);
    return Container(
      padding: EdgeInsets.fromLTRB(inset, top + (isTvDevice ? 10 : 12), inset, 10),
      decoration: BoxDecoration(
        color: isTvDevice ? VyseColors.bg.withValues(alpha: .92) : null,
        gradient: isTvDevice
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [VyseColors.bg.withValues(alpha: .88), VyseColors.bg.withValues(alpha: 0)],
              ),
      ),
      child: SizedBox(
        height: 48,
        child: Stack(alignment: Alignment.center, children: [
          // Far-left: Circular Profile Avatar ONLY + ATLAS wordmark
          Align(
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _CircularProfileButton(size: 38, active: profileActive, onTap: onProfile),
              const SizedBox(width: 14),
              Pressable(
                canRequestFocus: !isTvDevice,
                onTap: onHome,
                builder: (_, _, _) => const VyseWordmark(fontSize: 18),
              ),
            ]),
          ),
          // Center: Concept C Frosted Glass Navigation Capsule + Search Circle
          Row(mainAxisSize: MainAxisSize.min, children: [
            Glass(
              radius: 999,
              opacity: VyseColors.light ? .78 : .11,
              blur: 24,
              borderColor: VyseColors.ink.withValues(alpha: VyseColors.light ? .12 : .16),
              padding: const EdgeInsets.all(4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final item in items)
                  _CapsuleTab(
                    label: NavLayout.labelOf(item),
                    active: !profileActive && item.id == selected,
                    focusNode: tabNode?.call(item.id),
                    onTap: () => onSelect(item.id),
                  ),
              ]),
            ),
            const SizedBox(width: 10),
            GlassIconButton(icon: Icons.search_rounded, label: 'Cerca', size: 42, onTap: onSearch),
          ]),
          // Far-right: Discreet living-room clock on Android TV
          if (isTvDevice && AppSettings.showTvClock.value)
            const Align(alignment: Alignment.centerRight, child: _TvClock()),
        ]),
      ),
    );
  }
}

/// Discreet living-room clock shown top-right on Android TV.
class _TvClock extends StatefulWidget {
  const _TvClock();

  @override
  State<_TvClock> createState() => _TvClockState();
}

class _TvClockState extends State<_TvClock> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    return Glass(
      radius: 999,
      opacity: VyseColors.light ? .72 : .10,
      borderColor: VyseColors.ink.withValues(alpha: .14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Text('$hh:$mm', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: VyseColors.textDim)),
    );
  }
}

class _CapsuleTab extends StatelessWidget {
  const _CapsuleTab({required this.label, required this.active, required this.onTap, this.focusNode});
  final String label;
  final bool active;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
        focusNode: focusNode,
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .95 : (tvFocus ? 1.07 : 1),
            duration: const Duration(milliseconds: 140),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: tvFocus
                    ? VyseColors.accent
                    : active
                        ? VyseColors.ink.withValues(alpha: VyseColors.light ? .12 : .20)
                        : (hovered ? VyseColors.ink.withValues(alpha: .07) : Colors.transparent),
                border: Border.all(
                  color: tvFocus ? Colors.white : (active && isTvDevice ? VyseColors.accent.withValues(alpha: .65) : Colors.transparent),
                  width: tvFocus ? 2.6 : 1.4,
                ),
                boxShadow: tvFocus
                    ? [BoxShadow(color: VyseColors.accent.withValues(alpha: .68), blurRadius: 22, spreadRadius: 1)]
                    : null,
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 13.5,
                  letterSpacing: -.1,
                  fontWeight: active || tvFocus ? FontWeight.w900 : FontWeight.w600,
                  color: tvFocus ? Colors.black : (active || hovered ? VyseColors.text : VyseColors.textDim),
                ),
              ),
            ),
          );
        },
      );
}

// ───────────────────────── Concept C Phone Top Bar + Adaptive Floating Dock ─────────────────────────

class _PhoneTopBar extends StatelessWidget {
  const _PhoneTopBar({
    required this.profileActive,
    required this.onHome,
    required this.onProfile,
    required this.onSearch,
  });

  final bool profileActive;
  final VoidCallback onHome;
  final VoidCallback onProfile;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(16, top + 8, 16, 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [VyseColors.bg.withValues(alpha: .90), VyseColors.bg.withValues(alpha: 0)],
        ),
      ),
      child: Row(children: [
        _CircularProfileButton(size: 34, active: profileActive, onTap: onProfile),
        const SizedBox(width: 12),
        Pressable(onTap: onHome, builder: (_, _, _) => const VyseWordmark(fontSize: 17)),
        const Spacer(),
        GlassIconButton(icon: Icons.search_rounded, label: 'Cerca', size: 38, onTap: onSearch),
      ]),
    );
  }
}

/// Pure circular user-chosen avatar button (no text, no gear icon).
class _CircularProfileButton extends StatelessWidget {
  const _CircularProfileButton({required this.size, required this.active, required this.onTap});
  final double size;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        tooltip: 'Profilo e impostazioni',
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final tvFocus = isTvDevice && hovered;
          return AnimatedScale(
            scale: pressed ? .92 : (tvFocus ? 1.14 : (hovered ? 1.06 : 1)),
            duration: const Duration(milliseconds: 140),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active || tvFocus ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .55 : .28),
                  width: tvFocus ? 2.8 : (active ? 2 : 1.5),
                ),
                boxShadow: [
                  BoxShadow(
                    color: (active || tvFocus ? VyseColors.accent : Colors.black).withValues(alpha: tvFocus ? .55 : .35),
                    blurRadius: tvFocus ? 18 : 12,
                    offset: Offset(0, tvFocus ? 0 : 4),
                  ),
                ],
              ),
              child: ProfileAvatar(size: size - 4),
            ),
          );
        },
      );
}

/// Floating frosted-glass bottom capsule on phones: adapts cleanly to 3, 4, or 5 visible pillars
/// with zero horizontal scrolling and zero empty gaps.
class _FloatingBottomDock extends StatelessWidget {
  const _FloatingBottomDock({required this.items, required this.selected, required this.onSelect});
  final List<NavItem> items;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final n = items.length;
    final horizontalPad = n <= 3 ? 34.0 : (n == 4 ? 20.0 : 12.0);

    final capsule = Glass(
      radius: 32,
      opacity: VyseColors.light ? .86 : .72,
      blur: 24,
      borderColor: VyseColors.ink.withValues(alpha: .16),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(children: [
        for (final item in items)
          Expanded(
            child: _DockItem(
              item: item,
              label: NavLayout.labelOf(item),
              active: item.id == selected,
              onTap: () => onSelect(item.id),
            ),
          ),
      ]),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 0, horizontalPad, bottom + 12),
      child: capsule,
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({required this.item, required this.label, required this.active, required this.onTap});
  final NavItem item;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, _, pressed) => AnimatedScale(
          scale: pressed ? .90 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: active ? VyseColors.ink.withValues(alpha: VyseColors.light ? .10 : .15) : Colors.transparent,
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(active ? item.activeIcon : item.icon, size: 20, color: active ? VyseColors.text : VyseColors.textDim),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                  color: active ? VyseColors.text : VyseColors.textFaint,
                ),
              ),
            ]),
          ),
        ),
      );
}

// ───────────────────────── Supporting Shell Widgets ─────────────────────────

class _VoiceDots extends StatelessWidget {
  const _VoiceDots({required this.onTap});
  final VoidCallback onTap;

  static const _green = Color(0xFF3DDC97);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Voice.state, Voice.inCall, Voice.speaking, Rooms.mine]),
        builder: (context, _) {
          final members = Rooms.mine.value?.members ?? const <RoomMember>[];
          final call = Voice.inCall.value, talking = Voice.speaking.value;
          final people = [for (final m in members) if (call.containsKey(m.id)) m];
          if (Voice.state.value != VoiceState.on || people.isEmpty) return const SizedBox.shrink();
          final shown = people.take(6).toList();
          return Pressable(
            tooltip: 'Apri la stanza',
            onTap: onTap,
            builder: (context, hovered, _) => Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: hovered ? .7 : .5), borderRadius: BorderRadius.circular(20)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final m in shown)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: talking.contains(m.id) ? _green : Colors.transparent, width: 2)),
                        child: PartyAvatar(url: m.avatarUrl, name: m.name, size: 24),
                      ),
                    ),
                  if (people.length > shown.length)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text('+${people.length - shown.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ValueListenableBuilder(
          valueListenable: AppSettings.themeId,
          builder: (context, _, _) {
            final t = AppSettings.theme;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: !t.glow
                  ? const SizedBox.expand()
                  : DecoratedBox(
                      key: ValueKey(t.id),
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(.7, -1.15),
                          radius: 1.25,
                          colors: [t.color.withValues(alpha: .14), t.color.withValues(alpha: .04), t.color.withValues(alpha: 0)],
                          stops: const [0, .45, 1],
                        ),
                      ),
                      child: const SizedBox.expand(),
                    ),
            );
          },
        ),
      );
}

class _TabNavigator extends StatefulWidget {
  const _TabNavigator({super.key, required this.navigatorKey, required this.root, required this.onSettings});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;
  final ValueChanged<bool> onSettings;

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator> {
  final _heroes = HeroController(createRectTween: (b, e) => MaterialRectArcTween(begin: b, end: e));
  late final _settings = _SettingsWatch((opened) => widget.onSettings(opened));

  @override
  void dispose() {
    _heroes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Navigator(
        key: widget.navigatorKey,
        observers: [_heroes, _settings],
        onGenerateInitialRoutes: (_, _) => [ShellRoute(child: widget.root)],
      );
}

class _SettingsWatch extends NavigatorObserver {
  _SettingsWatch(this.onChange);
  final ValueChanged<bool> onChange;

  void _report(Route<dynamic>? route, bool opened) {
    if (route?.settings.name == ProfilePage.route) onChange(opened);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, true);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _report(oldRoute, false);
    _report(newRoute, true);
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.size = 26});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VyseColors.ink.withValues(alpha: .35))),
        child: ProfileAvatar(size: size - 3),
      );
}

// ───────────────────────── Desktop window chrome ─────────────────────────

class WindowBar extends StatelessWidget {
  const WindowBar({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: Layout.windowChrome(context),
        child: Row(children: [
          const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
          if (hasCustomWindowButtons) ...[
            _WinButton(icon: Icons.remove_rounded, onTap: () => windowManager.minimize()),
            _WinButton(
              icon: Icons.crop_square_rounded,
              onTap: () async => await windowManager.isMaximized()
                  ? windowManager.unmaximize()
                  : windowManager.maximize(),
            ),
            _WinButton(icon: Icons.close_rounded, danger: true, onTap: () => windowManager.close()),
          ],
        ]),
      );
}

class _WinButton extends StatelessWidget {
  const _WinButton({required this.icon, required this.onTap, this.danger = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 40,
          height: 32,
          color: hovered
              ? (danger ? const Color(0xFFE5383B) : VyseColors.ink.withValues(alpha: .08))
              : Colors.transparent,
          child: Icon(icon, size: 13, color: hovered ? VyseColors.strong : VyseColors.pick(0xFF8B90A3, 0xFF6B7088)),
        ),
      );
}
