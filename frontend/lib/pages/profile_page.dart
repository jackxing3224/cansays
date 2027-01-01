import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/error_text.dart';
import '../core/formatters.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/auth_prompt.dart';
import '../widgets/language_sheet.dart';
import '../widgets/ui.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  MeResult? _me;
  String? _loadedKey;
  bool _savingName = false;

  void _ensureKey(AppState state) {
    final key = '${state.token ?? ''}|${state.profileRevision}|${state.favoritesRevision}|${state.historyRevision}';
    if (key == _loadedKey) return;
    _loadedKey = key;
    if (!state.isLoggedIn) {
      _me = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMe());
  }

  Future<void> _loadMe() async {
    final state = context.read<AppState>();
    final token = state.token;
    if (token == null) return;
    try {
      final result = await state.api.me(token);
      if (!mounted || state.token != token) return;
      setState(() => _me = result);
    } catch (_) {
      // Keep previously loaded counts if a background refresh fails.
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editNickname() async {
    final state = context.read<AppState>();
    final user = state.user;
    if (user == null || _savingName) return;
    final nextName = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(initial: user.nickname),
    );
    if (nextName == null || !mounted) return;
    final trimmed = nextName.trim();
    if (trimmed.isEmpty || trimmed == user.nickname) return;
    setState(() => _savingName = true);
    try {
      final updated = await state.api.updateProfile(state.token!, nickname: trimmed);
      if (!mounted) return;
      await state.updateUser(updated);
      if (!mounted) return;
      setState(() => _savingName = false);
      _showSnack(context.tr('profile_saved'));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _savingName = false);
      _showSnack(localizedError(context, e));
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('profile_sign_out_confirm')),
        content: Text(context.tr('profile_sign_out_sub')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(context.tr('action_cancel'))),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.danger,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(context.tr('profile_sign_out')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<AppState>().signOut();
    }
  }

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(context.tr('profile_about'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('profile_about_body')),
            const SizedBox(height: 14),
            Text(
              'Flutter · FastAPI · MySQL · DHT · HTTP Range streaming',
              style: TextStyle(fontSize: 12.5, color: context.palette.inkFaint, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(context.tr('action_close'))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    _ensureKey(state);
    if (!state.isLoggedIn || state.user == null) {
      return AuthPrompt(
        icon: Icons.person_rounded,
        title: context.tr('profile_login_title'),
        subtitle: context.tr('profile_login_sub'),
        nextPath: '/profile',
      );
    }
    final user = state.user!;
    final p = context.palette;
    final wide = MediaQuery.sizeOf(context).width >= 980;

    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Padding(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 16, wide ? 28 : 16, wide ? 28 : 16, 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(user),
                const SizedBox(height: 18),
                _buildStats(),
                const SizedBox(height: 26),
                _SectionLabel(text: context.tr('profile_preferences')),
                const SizedBox(height: 10),
                SurfaceCard(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                  child: Column(
                    children: [
                      _MenuTile(
                        icon: Icons.language_rounded,
                        color: const Color(0xFF0EA5E9),
                        title: context.tr('profile_language'),
                        trailing: Text(
                          nativeLanguageName(state.localeCode),
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.inkSoft),
                        ),
                        onTap: () => showLanguageSheet(context),
                      ),
                      _MenuDivider(),
                      _MenuTile(
                        icon: Icons.brightness_6_rounded,
                        color: const Color(0xFFF59E0B),
                        title: context.tr('profile_appearance'),
                        onTap: () {},
                        trailing: PopupMenuButton<ThemeMode>(
                          tooltip: context.tr('theme_title'),
                          onSelected: (mode) => state.setThemeMode(mode),
                          itemBuilder: (_) => [
                            for (final mode in ThemeMode.values)
                              PopupMenuItem<ThemeMode>(
                                value: mode,
                                child: Row(
                                  children: [
                                    Icon(
                                      mode == state.themeMode ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                                      size: 18,
                                      color: mode == state.themeMode ? p.primary : p.inkFaint,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      context.tr(switch (mode) {
                                        ThemeMode.system => 'theme_system',
                                        ThemeMode.light => 'theme_light',
                                        ThemeMode.dark => 'theme_dark',
                                      }),
                                      style: TextStyle(
                                        fontWeight: mode == state.themeMode ? FontWeight.w800 : FontWeight.w600,
                                        color: mode == state.themeMode ? p.primary : p.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                context.tr(switch (state.themeMode) {
                                  ThemeMode.system => 'theme_system',
                                  ThemeMode.light => 'theme_light',
                                  ThemeMode.dark => 'theme_dark',
                                }),
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.inkSoft),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.expand_more_rounded, size: 18, color: p.inkFaint),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _SectionLabel(text: context.tr('profile_title')),
                const SizedBox(height: 10),
                SurfaceCard(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                  child: Column(
                    children: [
                      _MenuTile(
                        icon: Icons.badge_outlined,
                        color: const Color(0xFF6366F1),
                        title: context.tr('profile_edit_name'),
                        trailing: _savingName
                            ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.primary))
                            : null,
                        onTap: _editNickname,
                      ),
                      _MenuDivider(),
                      _MenuTile(
                        icon: Icons.history_rounded,
                        color: const Color(0xFF10B981),
                        title: context.tr('profile_history'),
                        onTap: () => context.push('/history'),
                      ),
                      _MenuDivider(),
                      _MenuTile(
                        icon: Icons.info_outline_rounded,
                        color: const Color(0xFF64748B),
                        title: context.tr('profile_about'),
                        onTap: _showAbout,
                      ),
                      _MenuDivider(),
                      _MenuTile(
                        icon: Icons.logout_rounded,
                        color: p.danger,
                        title: context.tr('profile_sign_out'),
                        danger: true,
                        onTap: _confirmSignOut,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(UserModel user) {
    final p = context.palette;
    final narrow = MediaQuery.sizeOf(context).width < 620;
    final avatar = Container(
      width: narrow ? 62 : 78,
      height: narrow ? 62 : 78,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: kBrandGradient,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: const Color(0xFF4F46E5).withValues(alpha: 0.28), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Text(
        user.initial,
        style: TextStyle(color: Colors.white, fontSize: narrow ? 26 : 32, fontWeight: FontWeight.w800),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          user.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: narrow ? 24 : 28),
        ),
        const SizedBox(height: 4),
        Text(user.email, style: TextStyle(fontSize: 14.5, color: p.inkSoft, fontWeight: FontWeight.w500)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            InfoPill(icon: Icons.verified_rounded, label: context.tr('profile_verified'), color: p.success, dense: true),
            InfoPill(
              icon: Icons.calendar_month_rounded,
              label: context.tr('profile_member_since', {'date': formatDate(user.createdAt)}),
              dense: true,
            ),
          ],
        ),
      ],
    );
    final editButton = OutlinedButton.icon(
      onPressed: _editNickname,
      icon: _savingName
          ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: p.primary))
          : const Icon(Icons.edit_outlined, size: 17),
      label: Text(context.tr('profile_edit_name')),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 15),
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    );

    return SurfaceCard(
      padding: EdgeInsets.all(narrow ? 20 : 26),
      radius: 26,
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [avatar, const SizedBox(width: 16), Expanded(child: info)]),
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: editButton),
              ],
            )
          : Row(
              children: [
                avatar,
                const SizedBox(width: 20),
                Expanded(child: info),
                const SizedBox(width: 16),
                editButton,
              ],
            ),
    );
  }

  Widget _buildStats() {
    final p = context.palette;
    final favorites = _me?.favoriteCount;
    final history = _me?.historyCount;
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: Icons.favorite_rounded,
            color: const Color(0xFFE5487C),
            value: favorites == null ? '—' : formatCount(favorites),
            label: context.tr('profile_favorites'),
            onTap: () => context.go('/favorites'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _StatCard(
            icon: Icons.history_rounded,
            color: p.primary,
            value: history == null ? '—' : formatCount(history),
            label: context.tr('profile_history'),
            onTap: () => context.push('/history'),
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.icon, required this.color, required this.value, required this.label, required this.onTap});
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      radius: 20,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: p.isDark ? 0.2 : 0.11),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink, height: 1.1, letterSpacing: -0.5),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.inkSoft),
                ),
              ],
            ),
          ),
          Icon(Icons.arrow_forward_ios_rounded, size: 14, color: p.inkFaint),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: context.palette.inkFaint),
      ),
    );
  }
}

class _MenuDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Divider(height: 1, color: context.palette.border.withValues(alpha: 0.75)),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.trailing,
    this.danger = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: p.isDark ? 0.2 : 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: danger ? p.danger : p.ink),
                ),
              ),
              ?trailing,
              if (trailing == null) Icon(Icons.chevron_right_rounded, size: 20, color: p.inkFaint) else const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initial});
  final String initial;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = context.tr('field_nickname_hint'));
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('profile_edit_name')),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 40,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            hintText: context.tr('field_nickname_hint'),
            errorText: _error,
            counterText: '',
            prefixIcon: const Icon(Icons.face_rounded, size: 20),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.tr('action_cancel'))),
        FilledButton(
          onPressed: _save,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          child: Text(context.tr('action_save')),
        ),
      ],
    );
  }
}
