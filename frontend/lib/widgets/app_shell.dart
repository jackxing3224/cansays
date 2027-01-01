import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import 'brand_logo.dart';
import 'top_actions.dart';

/// Adaptive navigation shell: bottom navigation on phones, top navigation on wide screens.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 980;
    if (wide) {
      return Scaffold(
        body: Column(
          children: [
            _DesktopTopBar(currentIndex: navigationShell.currentIndex, onSelect: _goBranch),
            Expanded(child: navigationShell),
          ],
        ),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          const _MobileTopBar(),
          Expanded(child: navigationShell),
        ],
      ),
      bottomNavigationBar: MobileBottomNav(
        currentIndex: navigationShell.currentIndex,
        onSelect: _goBranch,
      ),
    );
  }
}

class _BarSurface extends StatelessWidget {
  const _BarSurface({required this.child, required this.height});
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: p.bg.withValues(alpha: p.isDark ? 0.86 : 0.82),
            border: Border(bottom: BorderSide(color: p.border.withValues(alpha: 0.8))),
          ),
          child: SafeArea(bottom: false, child: child),
        ),
      ),
    );
  }
}

class _DesktopTopBar extends StatelessWidget {
  const _DesktopTopBar({required this.currentIndex, required this.onSelect});
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return _BarSurface(
      height: 76,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Row(
              children: [
                BrandLogo(size: 36, onTap: () => onSelect(0)),
                const SizedBox(width: 36),
                _NavTab(
                  label: context.tr('nav_discover'),
                  icon: Icons.explore_rounded,
                  selected: currentIndex == 0,
                  onTap: () => onSelect(0),
                ),
                const SizedBox(width: 6),
                _NavTab(
                  label: context.tr('nav_favorites'),
                  icon: Icons.favorite_rounded,
                  selected: currentIndex == 1,
                  onTap: () => onSelect(1),
                ),
                const SizedBox(width: 6),
                _NavTab(
                  label: context.tr('nav_profile'),
                  icon: Icons.person_rounded,
                  selected: currentIndex == 2,
                  onTap: () => onSelect(2),
                ),
                const Spacer(),
                const LanguageActionButton(),
                const SizedBox(width: 10),
                const ThemeActionButton(),
                const SizedBox(width: 10),
                const AuthActionButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.primarySoft : Colors.transparent,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: selected ? p.primary : p.inkSoft),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? p.primary : p.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileTopBar extends StatelessWidget {
  const _MobileTopBar();

  @override
  Widget build(BuildContext context) {
    return _BarSurface(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            BrandLogo(size: 30, onTap: () => context.go('/')),
            const Spacer(),
            const LanguageActionButton(compact: true),
            const SizedBox(width: 8),
            const ThemeActionButton(),
            const SizedBox(width: 8),
            const AuthActionButton(compact: true),
          ],
        ),
      ),
    );
  }
}

/// Bottom navigation used on phones inside AppShell.
class MobileBottomNav extends StatelessWidget {
  const MobileBottomNav({super.key, required this.currentIndex, required this.onSelect});
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: onSelect,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.explore_outlined),
            selectedIcon: const Icon(Icons.explore_rounded),
            label: context.tr('nav_discover'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.favorite_border_rounded),
            selectedIcon: const Icon(Icons.favorite_rounded),
            label: context.tr('nav_favorites'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline_rounded),
            selectedIcon: const Icon(Icons.person_rounded),
            label: context.tr('nav_profile'),
          ),
        ],
      ),
    );
  }
}
