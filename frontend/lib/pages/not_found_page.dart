import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../widgets/brand_logo.dart';
import '../widgets/ui.dart';

class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BrandLogo(size: 40),
                  const SizedBox(height: 20),
                  EmptyState(
                    icon: Icons.explore_off_rounded,
                    title: context.tr('not_found_title'),
                    subtitle: context.tr('not_found_sub'),
                    actionLabel: context.tr('go_home'),
                    onAction: () => context.go('/'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
