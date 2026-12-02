part of 'composer_sheets.dart';

/// 「+」更多面板：图片 / 视频 / 文件 / 文件夹等；可选「表情与贴纸」；后续可扩音视频通话等入口。
Future<void> showComposerAttachSheet(
  BuildContext context, {
  required void Function(ComposerPickMediaKind kind) onPick,
  required FlareComposerCopy i18n,
  VoidCallback? onOpenEmojiSticker,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: true,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(top: 8, bottom: 12),
                  decoration: BoxDecoration(
                    color: kit_theme.FlareColors.of(context).borderPrimary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  i18n.more,
                  style: TextStyle(
                    fontSize: kit_sizes.FlareSizes.fontSize2xl,
                    fontWeight: FontWeight.w600,
                    color: kit_theme.FlareColors.of(context).textPrimary,
                  ),
                ),
              ),
              if (onOpenEmojiSticker != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: kit_theme.FlareColors.of(
                          context,
                        ).borderSecondary,
                      ),
                    ),
                    leading: Icon(
                      Icons.emoji_emotions_outlined,
                      color: kit_theme.FlareColors.of(context).textSecondary,
                    ),
                    title: Text(i18n.emojiSticker),
                    subtitle: Text(
                      i18n.emojiStickerDesc,
                      style: TextStyle(
                        fontSize: kit_sizes.FlareSizes.fontSizeSm,
                        color: kit_theme.FlareColors.of(
                          context,
                        ).textSecondary.withValues(alpha: 0.9),
                      ),
                    ),
                    onTap: () {
                      final nav = Navigator.of(ctx, rootNavigator: true);
                      if (nav.canPop()) nav.pop();
                      onOpenEmojiSticker();
                    },
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _AttachTile(
                            icon: Icons.image_outlined,
                            label: i18n.image,
                            onTap: () {
                              final nav = Navigator.of(
                                ctx,
                                rootNavigator: true,
                              );
                              if (nav.canPop()) nav.pop();
                              onPick(ComposerPickMediaKind.image);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _AttachTile(
                            icon: Icons.videocam_outlined,
                            label: i18n.video,
                            onTap: () {
                              final nav = Navigator.of(
                                ctx,
                                rootNavigator: true,
                              );
                              if (nav.canPop()) nav.pop();
                              onPick(ComposerPickMediaKind.video);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _AttachTile(
                            icon: Icons.insert_drive_file_outlined,
                            label: i18n.file,
                            onTap: () {
                              final nav = Navigator.of(
                                ctx,
                                rootNavigator: true,
                              );
                              if (nav.canPop()) nav.pop();
                              onPick(ComposerPickMediaKind.file);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _AttachTile(
                            icon: Icons.photo_library_outlined,
                            label: i18n.album,
                            subtitle: i18n.imageAndVideo,
                            onTap: () {
                              final nav = Navigator.of(
                                ctx,
                                rootNavigator: true,
                              );
                              if (nav.canPop()) nav.pop();
                              onPick(ComposerPickMediaKind.imageOrVideo);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _AttachTile(
                            icon: Icons.folder_open_outlined,
                            label: i18n.folder,
                            onTap: () {
                              final nav = Navigator.of(
                                ctx,
                                rootNavigator: true,
                              );
                              if (nav.canPop()) nav.pop();
                              onPick(ComposerPickMediaKind.folder);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _AttachTile extends StatelessWidget {
  const _AttachTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kit_theme.FlareColors.of(context).bgTertiary,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 28,
                color: kit_theme.FlareColors.of(context).textSecondary,
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: kit_sizes.FlareSizes.fontSizeMd,
                  fontWeight: FontWeight.w500,
                  color: kit_theme.FlareColors.of(context).textPrimary,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kit_sizes.FlareSizes.fontSizeXs,
                      color: kit_theme.FlareColors.of(
                        context,
                      ).textSecondary.withValues(alpha: 0.95),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
