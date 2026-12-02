part of 'chat_screen.dart';

mixin _ChatMediaActions on ConsumerState<ChatScreen> {
  String get _cid;
  FlareChatCopy get _c;

  /// The first picked path, or null when the picker was dismissed; other
  /// contract errors surface as a snackbar.
  String? _pickedPath(ui.FlarePlatformResult<List<ui.FlarePickedFile>> result) {
    if (result.isOk) {
      final path = result.valueOrNull?.firstOrNull?.path?.trim() ?? '';
      return path.isEmpty ? null : path;
    }
    final error = result.errorOrNull!;
    if (error.code == ui.FlarePlatformErrorCode.cancelled) return null;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_c.sendFailed(error.message ?? error.code.name)),
        ),
      );
    }
    return null;
  }

  Future<void> _pickAndSendImage() async {
    final path = _pickedPath(await ui.FlarePlatform.of(context).pickImages());
    if (path == null) return;
    await ref.read(messageProvider(_cid).notifier).sendImageByPath(path);
  }

  Future<void> _pickAndSendVideo() async {
    final path = _pickedPath(
      await ui.FlarePlatform.of(
        context,
      ).pickFiles(const ui.FlarePickFilesOptions(accept: ['video/*'])),
    );
    if (path == null) return;
    await ref.read(messageProvider(_cid).notifier).sendVideoByPath(path);
  }

  Future<void> _pickAndSendFile({List<String> accept = const []}) async {
    final path = _pickedPath(
      await ui.FlarePlatform.of(
        context,
      ).pickFiles(ui.FlarePickFilesOptions(accept: accept)),
    );
    if (path == null) return;
    await ref.read(messageProvider(_cid).notifier).sendFileByPath(path);
  }

  Future<void> _pickAndSendAudio() async {
    final platform = ui.FlarePlatform.of(context);
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.mic),
              title: Text(_c.holdToRecord),
              subtitle: Text(_c.releaseToSendSlideCancel),
              onTap: () => Navigator.of(ctx).pop('record_hold'),
            ),
            ListTile(
              leading: const Icon(Icons.library_music),
              title: Text(_c.pickAudioFile),
              onTap: () => Navigator.of(ctx).pop('pick'),
            ),
          ],
        ),
      ),
    );
    if (mode == null) return;
    if (mode == 'record_hold') {
      await _recordAndSendAudio();
      return;
    }
    final path = _pickedPath(
      await platform.pickFiles(
        const ui.FlarePickFilesOptions(accept: ['audio/*']),
      ),
    );
    if (path == null) return;
    await ref.read(messageProvider(_cid).notifier).sendAudioByPath(path);
  }

  Future<void> _recordAndSendAudio() async {
    final recorder = AudioRecorder();
    String? recordedPath;
    bool isRecording = false;
    bool cancelOnRelease = false;
    double startGlobalY = 0;
    try {
      final hasPermission = await recorder.hasPermission();
      if (!hasPermission) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_c.noMicPermission)));
        return;
      }

      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}/flare_rec');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final path =
          '${dir.path}/audio_${DateTime.now().millisecondsSinceEpoch}.m4a';

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> startRecord(LongPressStartDetails details) async {
              if (isRecording) return;
              startGlobalY = details.globalPosition.dy;
              cancelOnRelease = false;
              await recorder.start(
                const RecordConfig(
                  encoder: AudioEncoder.aacLc,
                  bitRate: 64000,
                  sampleRate: 44100,
                ),
                path: path,
              );
              setDialogState(() {
                isRecording = true;
              });
            }

            Future<void> finishRecord() async {
              if (!isRecording) return;
              final out = await recorder.stop();
              setDialogState(() {
                isRecording = false;
              });
              if (cancelOnRelease) {
                final p = (out ?? '').trim();
                if (p.isNotEmpty) {
                  final f = File(p);
                  if (f.existsSync()) {
                    f.deleteSync();
                  }
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
                return;
              }
              recordedPath = (out ?? '').trim();
              if (ctx.mounted) Navigator.of(ctx).pop();
            }

            return AlertDialog(
              title: Text(_c.holdToRecord),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onLongPressStart: startRecord,
                    onLongPressMoveUpdate: (d) {
                      if (!isRecording) return;
                      final shouldCancel =
                          (startGlobalY - d.globalPosition.dy) > 70;
                      if (shouldCancel != cancelOnRelease) {
                        setDialogState(() {
                          cancelOnRelease = shouldCancel;
                        });
                      }
                    },
                    onLongPressEnd: (_) async {
                      await finishRecord();
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 160,
                      height: 160,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cancelOnRelease
                            ? Colors.red.withValues(alpha: 0.2)
                            : Theme.of(
                                ctx,
                              ).colorScheme.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(80),
                        border: Border.all(
                          color: cancelOnRelease
                              ? Colors.red
                              : Theme.of(ctx).colorScheme.primary,
                          width: 2,
                        ),
                      ),
                      child: Text(
                        isRecording
                            ? (cancelOnRelease
                                  ? _c.releaseToCancel
                                  : _c.releaseToSend)
                            : _c.holdToRecord,
                        style: TextStyle(
                          color: cancelOnRelease
                              ? Colors.red
                              : Theme.of(ctx).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isRecording ? _c.slideUpToCancel : _c.holdButtonToRecord,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    if (isRecording) {
                      cancelOnRelease = true;
                      await finishRecord();
                    } else if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                  },
                  child: Text(_c.close),
                ),
              ],
            );
          },
        ),
      );
      final trimmed = (recordedPath ?? '').trim();
      if (trimmed.isNotEmpty && mounted) {
        await ref.read(messageProvider(_cid).notifier).sendAudioByPath(trimmed);
      }
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.recordPluginNotLoaded)));
    } on PlatformException catch (e) {
      if (!mounted) return;
      final msg = (e.message ?? '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            msg.isEmpty ? _c.recordFailedRetry : _c.recordFailed(msg),
          ),
        ),
      );
    } finally {
      await recorder.dispose();
    }
  }

  Future<void> _handlePickMedia(ComposerPickMediaKind kind) async {
    try {
      switch (kind) {
        case ComposerPickMediaKind.image:
          await _pickAndSendImage();
          break;
        case ComposerPickMediaKind.video:
          await _pickAndSendVideo();
          break;
        case ComposerPickMediaKind.imageOrVideo:
          final path = _pickedPath(
            await ui.FlarePlatform.of(context).pickFiles(
              const ui.FlarePickFilesOptions(accept: ['image/*', 'video/*']),
            ),
          );
          if (path == null) return;
          final ext = path.contains('.')
              ? path.split('.').last.toLowerCase()
              : '';
          final isVideo = const {
            'mp4',
            'mov',
            'm4v',
            'avi',
            'webm',
            'mkv',
          }.contains(ext);
          if (isVideo) {
            await ref
                .read(messageProvider(_cid).notifier)
                .sendVideoByPath(path);
          } else {
            await ref
                .read(messageProvider(_cid).notifier)
                .sendImageByPath(path);
          }
          break;
        case ComposerPickMediaKind.audio:
          await _pickAndSendAudio();
          break;
        case ComposerPickMediaKind.file:
        case ComposerPickMediaKind.folder:
          await _pickAndSendFile();
          break;
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.sendFailed(e))));
    }
  }
}
