part of 'composer_sheets.dart';

/// 展开大输入区（与主输入共用 [controller] / [focusNode]）。
/// 使用 [ComposerInlineTextField] 与主栏/表情草稿同款白底无描边样式；底部浅灰工具条。
/// 收起：点击 Sheet 上方空白（与表情面板一致）或系统遮罩。
Future<void> showComposerExpandedEditor(
  BuildContext context, {
  required TextEditingController controller,
  required FocusNode focusNode,
  required String placeholder,
  required int? maxLength,
  required bool disabled,
  required ValueChanged<String> onChanged,
  required VoidCallback onSend,
  required FlareComposerCopy i18n,
  Future<void> Function()? onEmojiSticker,
  void Function(ComposerPickMediaKind kind)? onPickMedia,
  void Function(String insert)? onInsertAtCursor,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    backgroundColor: Colors.transparent,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    builder: (ctx) {
      final keyboardBottom = MediaQuery.viewInsetsOf(ctx).bottom;
      final hintText = placeholder.trim().isNotEmpty
          ? placeholder.trim()
          : i18n.sendMessage;
      final bottomBreathing = keyboardBottom > 0 ? 0.0 : 18.0;
      final localeTag = Localizations.maybeLocaleOf(ctx)?.toLanguageTag();
      final screenH = MediaQuery.sizeOf(ctx).height;
      final panelH = (screenH * 0.58).clamp(280.0, screenH * 0.92);

      Future<void> emoji() async {
        if (onEmojiSticker != null) {
          await onEmojiSticker();
        } else if (ctx.mounted) {
          ScaffoldMessenger.of(
            ctx,
          ).showSnackBar(SnackBar(content: Text(i18n.emojiNotWired)));
        }
      }

      void pick(ComposerPickMediaKind k) {
        if (onPickMedia != null) {
          onPickMedia(k);
        } else if (ctx.mounted) {
          ScaffoldMessenger.of(
            ctx,
          ).showSnackBar(SnackBar(content: Text(i18n.attachNotWired)));
        }
      }

      void insert(String s) {
        if (onInsertAtCursor != null) {
          onInsertAtCursor(s);
        } else if (ctx.mounted) {
          ScaffoldMessenger.of(
            ctx,
          ).showSnackBar(SnackBar(content: Text(i18n.insertNotWired)));
        }
      }

      void comingSoon(String name) {
        if (ctx.mounted) {
          ScaffoldMessenger.of(
            ctx,
          ).showSnackBar(SnackBar(content: Text(i18n.inDev(name))));
        }
      }

      Widget tbIcon(IconData icon, String tip, VoidCallback? onTap) {
        final c = disabled
            ? kit_theme.FlareColors.of(
                context,
              ).textSecondary.withValues(alpha: 0.38)
            : kit_theme.FlareColors.of(context).textSecondary;
        return IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          onPressed: disabled || onTap == null ? null : onTap,
          icon: Icon(icon, size: 22, color: c),
        );
      }

      return Padding(
        padding: EdgeInsets.only(bottom: keyboardBottom + bottomBreathing),
        child: Column(
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  final nav = Navigator.of(ctx, rootNavigator: true);
                  if (nav.canPop()) nav.pop();
                },
                child: const SizedBox.expand(),
              ),
            ),
            SizedBox(
              height: panelH,
              child: Material(
                color: kit_theme.FlareColors.of(context).bgSecondary,
                child: StatefulBuilder(
                  builder: (modalCtx, setModalState) {
                    void finishSendLive() {
                      if (controller.text.trim().isEmpty || disabled) return;
                      onSend();
                      if (ctx.mounted) {
                        final nav = Navigator.of(ctx, rootNavigator: true);
                        if (nav.canPop()) nav.pop();
                      }
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: ComposerInlineTextField(
                              expands: true,
                              controller: controller,
                              focusNode: focusNode,
                              hintText: hintText,
                              enabled: !disabled,
                              maxLength: maxLength,
                              style: TextStyle(
                                fontSize: kit_sizes.FlareSizes.fontSize2xl,
                                height: 1.45,
                                color: kit_theme.FlareColors.of(
                                  context,
                                ).textPrimary,
                              ),
                              hintFontSize: 16,
                              specialTextSpanBuilder:
                                  PlainTextMarkdownDetect.isMarkdown(
                                    controller.text,
                                  )
                                  ? null
                                  : ComposerEmojiSpanBuilder(
                                      inlineSize: 16 * 1.72,
                                      localeTag: localeTag,
                                    ),
                              textInputAction: TextInputAction.send,
                              contentPadding: const EdgeInsets.all(14),
                              borderRadius: 6,
                              onChanged: (s) {
                                onChanged(s);
                                setModalState(() {});
                              },
                              onSubmitted: (_) => finishSendLive(),
                            ),
                          ),
                        ),
                        ListenableBuilder(
                          listenable: controller,
                          builder: (context, _) {
                            final canSubmitNow =
                                controller.text.trim().isNotEmpty && !disabled;
                            return Container(
                              width: double.infinity,
                              padding: EdgeInsets.fromLTRB(
                                4,
                                2,
                                6,
                                keyboardBottom > 0 ? 4 : 10,
                              ),
                              decoration: BoxDecoration(
                                color: kit_theme.FlareColors.of(
                                  context,
                                ).bgSecondary,
                                border: Border(
                                  top: BorderSide(
                                    color: kit_theme.FlareColors.of(
                                      context,
                                    ).borderSecondary.withValues(alpha: 0.95),
                                    width: 0.5,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceEvenly,
                                      children: [
                                        tbIcon(
                                          Icons.emoji_emotions_outlined,
                                          i18n.emojiSticker,
                                          () => emoji(),
                                        ),
                                        tbIcon(
                                          Icons.alternate_email,
                                          i18n.mention,
                                          () => insert('@'),
                                        ),
                                        tbIcon(
                                          Icons.image_outlined,
                                          i18n.image,
                                          () =>
                                              pick(ComposerPickMediaKind.image),
                                        ),
                                        tbIcon(
                                          Icons.text_fields_rounded,
                                          i18n.richText,
                                          () => comingSoon(i18n.richText),
                                        ),
                                        tbIcon(
                                          Icons.format_indent_increase,
                                          i18n.increaseIndent,
                                          () => comingSoon(i18n.indent),
                                        ),
                                        tbIcon(
                                          Icons.format_indent_decrease,
                                          i18n.decreaseIndent,
                                          () => comingSoon(i18n.indent),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: i18n.send,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.all(8),
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    onPressed: canSubmitNow
                                        ? finishSendLive
                                        : null,
                                    icon: Icon(
                                      Icons.send_rounded,
                                      size: 22,
                                      color: canSubmitNow
                                          ? kit_theme.FlareColors.of(
                                              context,
                                            ).primary
                                          : kit_theme.FlareColors.of(
                                              context,
                                            ).textDisabled,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
