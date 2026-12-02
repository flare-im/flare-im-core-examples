part of 'flare_core_sdk_wrapper.dart';

mixin _SdkMediaOperations {
  core.FlareImClient get _client;

  Future<Map<String, dynamic>> mediaCacheStats() async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.getMediaCacheStats(),
    );
  }

  Future<Map<String, dynamic>> uploadFile(
    String path, {
    Map<String, Object?>? options,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.uploadFile({'path': path, 'options': ?options}),
    );
  }

  Future<Map<String, dynamic>> uploadImage(
    String path, {
    Map<String, Object?>? options,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.uploadImage({'path': path, 'options': ?options}),
    );
  }

  Future<Map<String, dynamic>> uploadVideo(
    String path, {
    Map<String, Object?>? options,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.uploadVideo({'path': path, 'options': ?options}),
    );
  }

  Future<Map<String, dynamic>> uploadBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    Map<String, Object?>? options,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.uploadBytes({
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': mimeType,
        'options': ?options,
      }),
    );
  }

  Future<Map<String, dynamic>> deleteMediaFile(
    String fileId, {
    bool hardDelete = false,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.deleteFile({
        'fileId': fileId,
        'hardDelete': hardDelete,
      }),
    );
  }

  Future<Map<String, dynamic>> getMediaUrl(
    String mediaId, {
    int expiresIn = 3600,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.getMediaUrl({
        'mediaId': mediaId,
        'expiresIn': expiresIn,
      }),
    );
  }

  Future<Map<String, dynamic>> getTempDownloadUrl(
    String fileId, {
    int expiresIn = 3600,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.getTempDownloadUrl({
        'fileId': fileId,
        'expiresIn': expiresIn,
      }),
    );
  }

  /// 本地缓存有就给本机路径（`source: local`, `localPath`），否则给短时地址
  /// （`remote.url`）；[autoCache] 时核心再在后台把没缓存的文件存进本地缓存。
  Future<Map<String, dynamic>> resolveMediaAccess(
    String fileId, {
    int expiresIn = 3600,
    bool autoCache = false,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.resolveMediaAccess({
        'fileId': fileId,
        'expiresIn': expiresIn,
        if (autoCache) 'autoCache': true,
      }),
    );
  }

  Future<Map<String, dynamic>> cacheRemoteMedia(
    String fileId, {
    int expiresIn = 3600,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.cacheRemoteMedia({
        'fileId': fileId,
        'expiresIn': expiresIn,
      }),
    );
  }

  Future<void> setMediaCacheMaxBytes(int maxBytes) {
    return _client.media.setMediaCacheMaxBytes({'maxBytes': maxBytes});
  }

  Future<void> setMediaCacheRoot(String? absolutePath) {
    return _client.media.setMediaCacheRoot({'absolutePath': absolutePath});
  }

  Future<void> clearMediaCache() => _client.media.clearMediaCache();

  Future<String> getUserDownloadSubfolder() async {
    final result = await _client.media.getUserDownloadSubfolder();
    return result.subfolder;
  }

  Future<void> setUserDownloadSubfolder(String name) {
    return _client.media.setUserDownloadSubfolder({'name': name});
  }

  Future<String> getUserDownloadSavedPath(String downloadKey) async {
    final result = await _client.media.getUserDownloadSavedPath({
      'downloadKey': downloadKey,
    });
    return result.path ?? '';
  }

  Future<void> deleteUserDownloadRecord(String downloadKey) {
    return _client.media.deleteUserDownloadRecord({'downloadKey': downloadKey});
  }

  Future<bool> cancelUserFileDownload(String downloadKey) {
    return _client.media.cancelUserFileDownload({'downloadKey': downloadKey});
  }

  /// 「下载位置」：`{directory, defaultDirectory, customDirectory?, isCustom, subfolder}`。
  Future<Map<String, dynamic>> getUserDownloadDirectory() async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.getUserDownloadDirectory(),
    );
  }

  /// 改「下载位置」；[directory] 为 null 回到平台默认。文件夹不能写时核心报错。
  Future<Map<String, dynamic>> setUserDownloadDirectory(
    String? directory,
  ) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.setUserDownloadDirectory({'directory': directory}),
    );
  }

  /// 保存到「下载位置」。来源优先级（核心）：[sourcePath] → 本地媒体缓存（按 [fileId]）
  /// → [sourceUrl] → [fileId]（经网关取附件直链）。[fileName] 没有扩展名时核心按类型补。
  /// 返回 `{path, directory, fileName, sizeBytes, fromCache, downloadKey}`。
  Future<Map<String, dynamic>> downloadToUserDirectory({
    required String fileName,
    String? fileId,
    String? sourceUrl,
    String? sourcePath,
    String? downloadKey,
    int expiresIn = 3600,
  }) async {
    return SdkModelMapper.mediaLabJson(
      await _client.media.downloadToUserDirectory({
        'fileName': fileName,
        'fileId': ?fileId,
        'sourceUrl': ?sourceUrl,
        'sourcePath': ?sourcePath,
        'downloadKey': ?downloadKey,
        'expiresIn': expiresIn,
      }),
    );
  }

  Future<String> downloadFileToDownloads({
    required String downloadKey,
    required String displayFileName,
    String? sourcePath,
    String? sourceUrl,
    String? remoteFileId,
    int expiresIn = 3600,
  }) async {
    final result = await _client.media.downloadFileToDownloads({
      'downloadKey': downloadKey,
      'displayFileName': displayFileName,
      'sourcePath': sourcePath,
      'sourceUrl': sourceUrl,
      'remoteFileId': remoteFileId,
      'expiresIn': expiresIn,
    });
    return result.path ?? '';
  }
}
