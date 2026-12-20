// Temporary capture-only entrypoint. Not included in any distributed build.
// Displays the actual 2.3.0 widgets with clearly fictional sample profiles.
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'l10n/app_localizations.dart';
import 'theme/app_theme.dart';
import 'settings/app_settings.dart';
import 'services/db_init_native.dart';
import 'pages/profiles_screen.dart';
import 'pages/download_profile_page.dart';
import 'pages/settings_page.dart';
import 'adapter/composite_adapter.dart';
import 'adapter/ble/nble_sim_adapter.dart';
import 'adapter/euicc_adapter.dart';
import 'logic/profile_manager.dart';

final captureKey = GlobalKey();
final scene = ValueNotifier<String>('profiles');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initDb();
  await AppSettings().init();
  await AppSettings().setEnableUpdateCheck(false);
  await AppSettings().setAutoLoadRemoteDevices(false);
  await AppSettings().setEnableBrowser(false);
  await AppSettings().setThemeMode(ThemeMode.light);
  await AppSettings().setLocale('en');
  await AppSettings().setForceDeviceDropdown(true);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  developer.registerExtension('ext.store.capture', (method, parameters) async {
    scene.value = parameters['scene'] ?? 'profiles';
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    FocusManager.instance.primaryFocus?.unfocus();
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await GoogleFonts.pendingFonts();
    await WidgetsBinding.instance.endOfFrame;
    final boundary = captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: View.of(captureKey.currentContext!).devicePixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return developer.ServiceExtensionResponse.result(jsonEncode({'scene':scene.value,'png':base64Encode(bytes!.buffer.asUint8List())}));
  });
  runApp(RepaintBoundary(key: captureKey, child: const CaptureApp()));
}
class CaptureApp extends StatelessWidget {
  const CaptureApp({super.key});
  @override Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: scene,
    builder: (context, current, _) {
      final reader = Reader(id:'nine_esim:store-demo', name:'9eSIMABCDEF', source:NBLESimAdapter());
      Widget page = const ProfilesScreen();
      if (current=='download') {
        page = DownloadProfilePage(profileManager:ProfileManager(CompositeAdapter()), adapter:CompositeAdapter(), reader:reader, initialCode:r'LPA:1$smdp.example$SAMPLE-PROFILE', autoStart:false);
      } else if (current=='settings') { page=const SettingsPage(); }
      final dark=current=='dark';
      return MaterialApp(
        debugShowCheckedModeBanner:false,
        locale:const Locale('en'),
        supportedLocales:AppLocalizations.supportedLocales,
        localizationsDelegates:const [AppLocalizations.delegate,GlobalMaterialLocalizations.delegate,GlobalWidgetsLocalizations.delegate,GlobalCupertinoLocalizations.delegate],
        theme:AppTheme.theme(dark),
        home:page,
      );
    },
  );
}
