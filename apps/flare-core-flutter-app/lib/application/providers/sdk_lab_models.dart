part of 'sdk_lab_provider.dart';

final class SdkLabSnapshot {
  const SdkLabSnapshot({
    this.loading = false,
    this.runningOperation,
    this.diagnostics = const <String, Object?>{},
    this.capabilities = const <String, Object?>{},
    this.mediaCache = const <String, Object?>{},
    this.presence = const <String, Object?>{},
    this.builderOperations = const <Map<String, Object?>>[],
    this.events = const <SdkLabEventEntry>[],
    this.failures = const <SdkLabFailureEntry>[],
    this.lastResult,
    this.error,
  });

  final bool loading;
  final String? runningOperation;
  final Map<String, Object?> diagnostics;
  final Map<String, Object?> capabilities;
  final Map<String, Object?> mediaCache;
  final Map<String, Object?> presence;
  final List<Map<String, Object?>> builderOperations;
  final List<SdkLabEventEntry> events;
  final List<SdkLabFailureEntry> failures;
  final SdkLabOperationResult? lastResult;
  final String? error;

  bool get busy => loading || runningOperation != null;

  SdkLabSnapshot copyWith({
    bool? loading,
    String? runningOperation,
    bool clearRunningOperation = false,
    Map<String, Object?>? diagnostics,
    Map<String, Object?>? capabilities,
    Map<String, Object?>? mediaCache,
    Map<String, Object?>? presence,
    List<Map<String, Object?>>? builderOperations,
    List<SdkLabEventEntry>? events,
    List<SdkLabFailureEntry>? failures,
    SdkLabOperationResult? lastResult,
    String? error,
    bool clearError = false,
  }) {
    return SdkLabSnapshot(
      loading: loading ?? this.loading,
      runningOperation: clearRunningOperation
          ? null
          : runningOperation ?? this.runningOperation,
      diagnostics: diagnostics ?? this.diagnostics,
      capabilities: capabilities ?? this.capabilities,
      mediaCache: mediaCache ?? this.mediaCache,
      presence: presence ?? this.presence,
      builderOperations: builderOperations ?? this.builderOperations,
      events: events ?? this.events,
      failures: failures ?? this.failures,
      lastResult: lastResult ?? this.lastResult,
      error: clearError ? null : error ?? this.error,
    );
  }
}

final class SdkLabOperationResult {
  const SdkLabOperationResult({
    required this.operation,
    required this.timestamp,
    required this.value,
  });

  final String operation;
  final DateTime timestamp;
  final Object? value;

  Map<String, Object?> toJson() => {
    'operation': operation,
    'timestamp': timestamp.toIso8601String(),
    'value': _jsonSafe(value),
  };
}

final class SdkLabEventEntry {
  const SdkLabEventEntry({
    required this.domain,
    required this.name,
    required this.timestamp,
    required this.payload,
  });

  final String domain;
  final String name;
  final DateTime timestamp;
  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => {
    'domain': domain,
    'name': name,
    'timestamp': timestamp.toIso8601String(),
    'payload': payload,
  };
}

final class SdkLabFailureEntry {
  const SdkLabFailureEntry({
    required this.operation,
    required this.code,
    required this.message,
    required this.timestamp,
    this.retryable,
    this.details = const <String, Object?>{},
    this.cause,
  });

  final String operation;
  final String code;
  final String message;
  final bool? retryable;
  final Map<String, Object?> details;
  final String? cause;
  final DateTime timestamp;

  Map<String, Object?> toJson() => {
    'operation': operation,
    'code': code,
    'message': message,
    'retryable': retryable,
    'details': details,
    'cause': cause,
    'timestamp': timestamp.toIso8601String(),
  };
}
