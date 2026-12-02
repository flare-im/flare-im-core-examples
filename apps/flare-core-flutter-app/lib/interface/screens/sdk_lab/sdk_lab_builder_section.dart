part of 'sdk_lab_screen.dart';

class _BuilderSection extends HookConsumerWidget {
  const _BuilderSection({required this.state, required this.notifier});

  final SdkLabSnapshot state;
  final SdkLabNotifier notifier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = ref.watch(flareMessagesProvider).sdkLab;
    final entries = state.builderOperations;
    final selectedOp = useState<String?>(null);
    final selectedEntry = entries.isEmpty
        ? null
        : entries.firstWhere(
            (entry) => entry['op'] == selectedOp.value,
            orElse: () => entries.first,
          );
    final payloadController = useTextEditingController(
      text: selectedEntry == null
          ? '{}'
          : sdkLabDefaultBuilderPayloadJson(selectedEntry),
    );

    return _SectionList(
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Message Builder Catalog',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              if (entries.isEmpty)
                _EmptyHint(text: lab.builderEmpty)
              else ...[
                DropdownButtonFormField<String>(
                  initialValue:
                      '${selectedEntry?['op'] ?? entries.first['op']}',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Build Operation',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in entries)
                      DropdownMenuItem(
                        value: '${entry['op']}',
                        child: Text(
                          '${entry['method']} · ${entry['contentType']}',
                        ),
                      ),
                  ],
                  onChanged: state.busy
                      ? null
                      : (value) {
                          if (value == null) return;
                          final next = entries.firstWhere(
                            (entry) => entry['op'] == value,
                          );
                          selectedOp.value = value;
                          payloadController.text =
                              sdkLabDefaultBuilderPayloadJson(next);
                        },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: payloadController,
                  enabled: !state.busy,
                  minLines: 7,
                  maxLines: 12,
                  keyboardType: TextInputType.multiline,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    height: 1.28,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Build Payload JSON',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: state.busy
                        ? null
                        : () => unawaited(
                            notifier.runBuilderOperation(
                              '${selectedEntry?['op'] ?? entries.first['op']}',
                              payloadController.text,
                            ),
                          ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Build Raw'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (entries.isEmpty)
          const SizedBox.shrink()
        else
          for (final entry in entries) _CatalogTile(entry: entry),
      ],
    );
  }
}

class _CatalogTile extends StatelessWidget {
  const _CatalogTile({required this.entry});

  final Map<String, Object?> entry;

  @override
  Widget build(BuildContext context) {
    final method = '${entry['method'] ?? ''}';
    final op = '${entry['op'] ?? ''}';
    final stability = '${entry['stability'] ?? ''}';
    return _Panel(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(method.isEmpty ? op : method),
        subtitle: Text(
          '${entry['contentType']} · ${entry['requestType']} · ${entry['summary']}',
        ),
        trailing: Chip(
          label: Text(stability.isEmpty ? 'unknown' : stability),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}
