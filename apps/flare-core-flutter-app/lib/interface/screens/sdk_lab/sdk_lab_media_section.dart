part of 'sdk_lab_screen.dart';

class _MediaSection extends HookConsumerWidget {
  const _MediaSection({required this.state, required this.notifier});

  final SdkLabSnapshot state;
  final SdkLabNotifier notifier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = ref.watch(flareMessagesProvider).sdkLab;
    final mediaIdController = useTextEditingController();
    final fileIdController = useTextEditingController();
    final downloadKeyController = useTextEditingController(
      text: 'sdk-lab-download',
    );
    final displayFileNameController = useTextEditingController(
      text: 'flare-sdk-lab.bin',
    );
    final sourceUrlController = useTextEditingController();
    final sourcePathController = useTextEditingController();

    return _SectionList(
      children: [
        _ActionGrid(
          disabled: state.busy,
          actions: [
            _LabAction(
              icon: Icons.cleaning_services_outlined,
              label: lab.clearCache,
              onPressed: notifier.clearMediaCache,
            ),
            _LabAction(
              icon: Icons.sd_storage_outlined,
              label: lab.setCacheLimit,
              onPressed: notifier.setMediaCacheMaxBytes,
            ),
            _LabAction(
              icon: Icons.folder_outlined,
              label: lab.downloadDir,
              onPressed: notifier.getUserDownloadSubfolder,
            ),
            _LabAction(
              icon: Icons.create_new_folder_outlined,
              label: lab.setLabDir,
              onPressed: notifier.setUserDownloadSubfolder,
            ),
          ],
        ),
        _MediaDiagnosticsPanel(state: state),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Upload Probes',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              _ActionGrid(
                disabled: state.busy,
                actions: [
                  _LabAction(
                    icon: Icons.upload_file_outlined,
                    label: lab.uploadFile,
                    onPressed: () => _pickAndUpload(notifier, kind: 'file'),
                  ),
                  _LabAction(
                    icon: Icons.image_outlined,
                    label: lab.uploadImage,
                    onPressed: () => _pickAndUpload(notifier, kind: 'image'),
                  ),
                  _LabAction(
                    icon: Icons.video_file_outlined,
                    label: lab.uploadVideo,
                    onPressed: () => _pickAndUpload(notifier, kind: 'video'),
                  ),
                  _LabAction(
                    icon: Icons.data_object_outlined,
                    label: lab.uploadBytes,
                    onPressed: notifier.uploadBytesSample,
                  ),
                ],
              ),
            ],
          ),
        ),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Access / Cache',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: mediaIdController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'media_id',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: fileIdController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'file_id',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              _ActionGrid(
                disabled: state.busy,
                actions: [
                  _LabAction(
                    icon: Icons.link_outlined,
                    label: 'Media URL',
                    onPressed: () =>
                        notifier.getMediaUrl(mediaIdController.text),
                  ),
                  _LabAction(
                    icon: Icons.download_outlined,
                    label: 'Temp URL',
                    onPressed: () =>
                        notifier.getTempDownloadUrl(fileIdController.text),
                  ),
                  _LabAction(
                    icon: Icons.verified_outlined,
                    label: 'Resolve',
                    onPressed: () =>
                        notifier.resolveMediaAccess(fileIdController.text),
                  ),
                  _LabAction(
                    icon: Icons.cached_outlined,
                    label: 'Cache Remote',
                    onPressed: () =>
                        notifier.cacheRemoteMedia(fileIdController.text),
                  ),
                ],
              ),
            ],
          ),
        ),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'User Downloads',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: downloadKeyController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'download_key',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: displayFileNameController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'display_file_name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sourcePathController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'source_path',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sourceUrlController,
                enabled: !state.busy,
                decoration: const InputDecoration(
                  labelText: 'source_url',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              _ActionGrid(
                disabled: state.busy,
                actions: [
                  _LabAction(
                    icon: Icons.folder_open_outlined,
                    label: lab.pickSourceFile,
                    onPressed: () async {
                      final path = await _pickPath();
                      if (path != null) sourcePathController.text = path;
                    },
                  ),
                  _LabAction(
                    icon: Icons.download_for_offline_outlined,
                    label: lab.downloadSave,
                    onPressed: () => notifier.downloadFileToDownloads(
                      downloadKey: downloadKeyController.text,
                      displayFileName: displayFileNameController.text,
                      sourcePath: sourcePathController.text,
                      sourceUrl: sourceUrlController.text,
                      remoteFileId: fileIdController.text,
                    ),
                  ),
                  _LabAction(
                    icon: Icons.manage_search_outlined,
                    label: lab.querySavePath,
                    onPressed: () => notifier.getUserDownloadSavedPath(
                      downloadKeyController.text,
                    ),
                  ),
                  _LabAction(
                    icon: Icons.cancel_outlined,
                    label: lab.cancelDownload,
                    onPressed: () => notifier.cancelUserFileDownload(
                      downloadKeyController.text,
                    ),
                  ),
                  _LabAction(
                    icon: Icons.delete_outline,
                    label: lab.deleteRecord,
                    onPressed: () => notifier.deleteUserDownloadRecord(
                      downloadKeyController.text,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        _JsonBlock(title: 'Media Cache', data: state.mediaCache),
      ],
    );
  }

  Future<void> _pickAndUpload(
    SdkLabNotifier notifier, {
    required String kind,
  }) async {
    final path = await _pickPath(kind: kind);
    if (path == null) return;
    await notifier.uploadMediaPath(path, kind: kind);
  }

  Future<String?> _pickPath({String kind = 'file'}) async {
    final type = switch (kind) {
      'image' => FileType.image,
      'video' => FileType.video,
      _ => FileType.any,
    };
    final result = await FilePicker.platform.pickFiles(type: type);
    return result?.files.single.path;
  }
}

class _MediaDiagnosticsPanel extends ConsumerWidget {
  const _MediaDiagnosticsPanel({required this.state});

  final SdkLabSnapshot state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = ref.watch(flareMessagesProvider).sdkLab;
    final mediaEvents = state.events
        .where((event) => event.domain == 'media')
        .take(5)
        .toList(growable: false);
    final mediaFailures = state.failures
        .where((failure) => failure.operation.startsWith('media.'))
        .take(5)
        .toList(growable: false);
    final cacheSummary = state.mediaCache.isEmpty
        ? 'cache stats unavailable'
        : _pretty(state.mediaCache);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Media Runtime Diagnostics',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 10),
          _DiagnosticLine(
            icon: Icons.storage_outlined,
            label: 'Cache',
            value: cacheSummary,
          ),
          _DiagnosticLine(
            icon: Icons.event_note_outlined,
            label: 'Recent Media Events',
            value: mediaEvents.isEmpty
                ? 'none'
                : mediaEvents
                      .map((event) => '${event.name} @ ${event.timestamp}')
                      .join('\n'),
          ),
          _DiagnosticLine(
            icon: Icons.error_outline,
            label: 'Recent Media Failures',
            value: mediaFailures.isEmpty
                ? 'none'
                : mediaFailures
                      .map(
                        (failure) =>
                            '${failure.operation}: ${failure.code} · ${failure.message}',
                      )
                      .join('\n'),
          ),
          const SizedBox(height: 8),
          _EmptyHint(text: lab.uploadHint),
        ],
      ),
    );
  }
}
