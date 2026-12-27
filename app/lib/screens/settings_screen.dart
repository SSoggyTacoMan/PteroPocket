import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'connect_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppBar.large(
                title: const Text('Settings'),
                backgroundColor: Palette.bg,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionLabel('Accounts'),
                      for (final account in app.accounts) ...[
                        _AccountCard(app: app, account: account),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 2),
                      GhostButton(
                        label: 'Add another panel',
                        icon: Icons.add_rounded,
                        tint: Palette.accent,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (context) =>
                                ConnectScreen(app: app, asAddFlow: true),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      const SectionLabel('About'),
                      PCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Column(
                          children: const [
                            InfoRow(label: 'Version', value: '1.0.0'),
                            InfoRow(label: 'API', value: 'Pterodactyl client'),
                            InfoRow(
                              label: 'Works with',
                              value: 'Pterodactyl · Hydrodactyl',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PCard(
                        color: Palette.surface,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.lock_outline_rounded,
                                size: 15,
                                color: Palette.textMuted,
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'API keys are stored in this device\'s secure storage and are sent '
                                'only to the panel you configured. A client key has full access to '
                                'your panel account, so revoke it in the panel if this phone is lost.',
                                style: T.small,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      GhostButton(
                        label: 'Remove all accounts',
                        icon: Icons.logout_rounded,
                        tint: Palette.danger,
                        onPressed: () => _confirmForget(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmForget(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove all accounts?'),
        content: const Text(
          'Your panel addresses and API keys will be deleted from this device. '
          'Nothing on the panel itself is changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Palette.textDim),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(
                color: Palette.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final navigator = Navigator.of(context);
    await app.forgetEverything();
    // Back to the connect screen underneath.
    navigator.popUntil((route) => route.isFirst);
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.app, required this.account});

  final AppState app;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final active = app.activeAccountId == account.id;

    return PCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
      borderColor: active ? Palette.accentBorder : Palette.border,
      onTap: active ? null : () => app.setActiveAccount(account.id),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? Palette.accentSoft : Palette.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active ? Palette.accentBorder : Palette.border,
              ),
            ),
            child: Icon(
              active ? Icons.check_rounded : Icons.dns_outlined,
              size: 16,
              color: active ? Palette.accent : Palette.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle,
                ),
                const SizedBox(height: 2),
                Text(
                  account.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: kMono,
                    fontSize: 11,
                    color: Palette.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  account.maskedKey,
                  style: TextStyle(
                    fontFamily: kMono,
                    fontSize: 10.5,
                    color: Palette.textMuted.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          if (active)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text('active', style: T.tiny),
            ),
          IconButton(
            onPressed: () => _remove(context),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            color: Palette.textMuted,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Future<void> _remove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${account.label}?'),
        content: const Text(
          'The saved API key for this panel is deleted from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Palette.textDim),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(
                color: Palette.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    HapticFeedback.lightImpact();
    final navigator = Navigator.of(context);
    await app.removeAccount(account.id);
    if (app.accounts.isEmpty) navigator.popUntil((route) => route.isFirst);
  }
}
