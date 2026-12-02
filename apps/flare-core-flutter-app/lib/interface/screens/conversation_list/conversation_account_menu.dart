part of 'conversation_list_screen.dart';

mixin _ConversationAccountMenu on ConsumerState<ConversationListScreen> {
  ImOutboundFacade get _imOutbound;
  Future<void> _showBulkSyncDialog(List<String> initialIds);

  Future<void> _showMoreSheet(User? currentUser) async {
    final i18n = ref.read(flareMessagesProvider);
    final flareLocale = ref.read(flareLocaleProvider);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: FlareImDesign.mobileCanvas,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _AccountSheetHeader(user: currentUser, i18n: i18n),
                const SizedBox(height: 14),
                _MoreActionTile(
                  icon: Icons.home_work_outlined,
                  title: i18n.t('conversation.homeSnapshot'),
                  subtitle: i18n.t('conversation.homeSnapshotDesc'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final count = await _imOutbound
                        .conversationBootstrapHomeTimeline();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          i18n
                              .t('conversation.homeSnapshotLoaded')
                              .replaceAll('{count}', '$count'),
                        ),
                      ),
                    );
                  },
                ),
                _MoreActionTile(
                  icon: Icons.playlist_add_check_rounded,
                  title: i18n.t('conversation.batchSync'),
                  subtitle: i18n.t('conversation.batchSyncDesc'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final ids = ref
                        .read(conversationProvider)
                        .map((c) => c.conversationId)
                        .take(20)
                        .toList(growable: false);
                    unawaited(_showBulkSyncDialog(ids));
                  },
                ),
                _MoreActionTile(
                  icon: Icons.settings_outlined,
                  title: i18n.nav.settings,
                  subtitle: i18n.settings.appearance,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/settings');
                  },
                ),
                _MoreActionTile(
                  icon: Icons.search_rounded,
                  title: i18n.search.title,
                  subtitle: i18n.search.global,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/search');
                  },
                ),
                _MoreActionTile(
                  icon: Icons.language_rounded,
                  title: i18n.conversation.language,
                  subtitle: flareLocale == FlareLocale.zhCn
                      ? i18n.conversation.languageZh
                      : i18n.conversation.languageEn,
                  onTap: () async {
                    final next = flareLocale == FlareLocale.zhCn
                        ? FlareLocale.enUs
                        : FlareLocale.zhCn;
                    await ref
                        .read(flareLocaleProvider.notifier)
                        .setLocale(next);
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                ),
                _MoreActionTile(
                  icon: Icons.tune_rounded,
                  title: i18n.nav.sdkLab,
                  subtitle: i18n.conversation.sdkLabSubtitle,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/sdk-lab');
                  },
                ),
                _MoreActionTile(
                  icon: Icons.person_outline_rounded,
                  title: i18n.t('conversation.profile'),
                  subtitle: i18n.t('conversation.profileDesc'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(i18n.t('conversation.profileTodo')),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                _MoreActionTile(
                  icon: Icons.logout_rounded,
                  title: i18n.t('conversation.logout'),
                  subtitle: i18n.t('conversation.logoutDesc'),
                  danger: true,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _handleLogout();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleLogout() async {
    final i18n = ref.read(flareMessagesProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(i18n.t('conversation.logout')),
        content: Text(i18n.t('conversation.logoutConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(i18n.t('conversation.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(i18n.t('conversation.confirm')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _imOutbound.authLogout();
      if (mounted) {
        context.go('/login');
      }
    }
  }
}

class _AccountSheetHeader extends StatelessWidget {
  const _AccountSheetHeader({required this.user, required this.i18n});

  final User? user;
  final FlareMessages i18n;

  @override
  Widget build(BuildContext context) {
    final account = (user?.userId.trim().isNotEmpty ?? false)
        ? user!.userId.trim()
        : i18n.t('conversation.notLoggedIn');
    final name = user?.displayName.trim();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: FlareImDesign.mobileDivider),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: FlareImDesign.brandPurple.withValues(
                  alpha: 0.12,
                ),
                child: Text(
                  account.substring(0, 1).toUpperCase(),
                  style: const TextStyle(
                    color: FlareImDesign.brandPurple,
                    fontSize: kit_sizes.FlareSizes.fontSize4xl,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Positioned(
                right: -1,
                bottom: -1,
                child: FlarePresenceDot(
                  color: FlareImDesign.presenceOnline,
                  size: 13,
                  ringColor: Colors.white,
                  ringWidth: 2,
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  i18n.conversation.currentAccount,
                  style: const TextStyle(
                    color: FlareImDesign.mutedForeground,
                    fontSize: kit_sizes.FlareSizes.fontSizeSm,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  account,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FlareImDesign.foreground,
                    fontSize: kit_sizes.FlareSizes.fontSize2xl,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (name != null && name.isNotEmpty && name != account)
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: FlareImDesign.mutedForeground,
                      fontSize: kit_sizes.FlareSizes.fontSizeSm,
                    ),
                  ),
              ],
            ),
          ),
          const Icon(
            Icons.verified_user_outlined,
            size: 22,
            color: FlareImDesign.brandPurple,
          ),
        ],
      ),
    );
  }
}

class _MoreActionTile extends StatelessWidget {
  const _MoreActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? FlareImDesign.danger : FlareImDesign.foreground;
    final iconColor = danger ? FlareImDesign.danger : FlareImDesign.brandPurple;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontSize: kit_sizes.FlareSizes.fontSizeXl,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: FlareImDesign.mutedForeground,
                          fontSize: kit_sizes.FlareSizes.fontSizeSm,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: danger
                      ? FlareImDesign.danger.withValues(alpha: 0.68)
                      : FlareImDesign.mutedForeground.withValues(alpha: 0.72),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
