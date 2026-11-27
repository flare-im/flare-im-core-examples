import 'package:flare_core_flutter_app/application/providers/app_theme_mode_provider.dart';
import 'package:flare_core_flutter_app/application/providers/locale_provider.dart';
import 'package:flare_core_flutter_app/infrastructure/platform/app_platform_adapter.dart';
import 'package:flare_core_flutter_app/interface/router/app_router.dart';
import 'package:flare_core_flutter_app/interface/sdk_event_scope.dart';
import 'package:flare_core_flutter_app/interface/theme/flare_im_design.dart';
import 'package:flare_core_flutter_app/interface/widgets/message_alert_host.dart';
import 'package:flare_core_flutter_app/interface/widgets/push_notification_host.dart';
import 'package:flare_core_flutter_app/interface/widgets/update_host.dart';
import 'package:flare_im_ui/flare_im_ui.dart'
    show FlarePlatformScope, FlareStringsScope;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Flare IM 应用主组件
class FlareImCoreApp extends ConsumerWidget {
  const FlareImCoreApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final flareLocale = ref.watch(flareLocaleProvider);
    final themeMode = ref.watch(appThemeModeProvider);

    // The host's platform contract (pickers through image_picker / file_picker)
    // for every kit component below.
    return SdkEventScope(
      child: FlarePlatformScope(
        adapter: const AppPlatformAdapter(),
        child: MaterialApp.router(
          title: 'Flare IM',
          themeMode: themeMode,
          locale: materialLocaleFor(flareLocale),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: FlareImDesign.lightTheme(),
          darkTheme: FlareImDesign.darkTheme(),
          routerConfig: router,
          // The Kit reads its copy here, on the same choice as the app's own.
          // The in-app message banner sits above every route.
          builder: (context, child) => FlareStringsScope(
            strings: kitStringsFor(flareLocale),
            child: PushNotificationHost(
              child: MessageAlertHost(
                child: UpdateHost(child: child!),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
