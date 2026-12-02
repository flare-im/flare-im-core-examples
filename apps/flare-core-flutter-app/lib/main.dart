import 'dart:async' show unawaited;

import 'package:flare_core_flutter_app/app.dart';
import 'package:flare_core_flutter_app/infrastructure/media/composer_pack_assets.dart';
import 'package:flare_core_flutter_app/infrastructure/media/emoji_pack_i18n.dart';
import 'package:flare_core_flutter_app/infrastructure/platform/download_location_host.dart';
import 'package:flare_core_flutter_push/flare_core_flutter_push.dart'
    show FlarePush;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 系统推送（Android、iOS）：装上原生模块，不弹权限框；宿主在登录或恢复会话后接上。
  unawaited(FlarePush.instance.start());
  // macOS 沙盒：上次自选的下载文件夹，凭书签拿回写权限（保存时核心直接写进去）。
  unawaited(DownloadLocationHost.restoreAccess());
  await Future.wait([
    EmojiPackI18n.ensureLoaded(),
    ComposerPackAssets.ensureLoaded(),
  ]);
  runApp(const ProviderScope(child: FlareImCoreApp()));
}
