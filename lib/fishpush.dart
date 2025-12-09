// -----------------------------------------------------------------------------
// Luck-flavored refactor (BIGBASS): все классы/методы/переменные в BIGBASS-стиле
// -----------------------------------------------------------------------------

import 'dart:convert';
import 'dart:io';

import 'package:appsflyer_sdk/appsflyer_sdk.dart' show AppsFlyerOptions, AppsflyerSdk;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel, SystemUiOverlayStyle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// Предполагаемые новые имена экранов в main.dart (оставлены как есть в импорте)
import 'main.dart' show SpiritMafiaHarbor, SpiritCaptainHarbor, CaptainHarbor, CaptainDeck, captain_harbor, ShadowHarbor, BIGBASSHarborMain;

// ============================================================================
// Паттерны/инфраструктура (Luck edition, BIGBASS)
// ============================================================================

class LuckBlackBox {
  const LuckBlackBox();

  void luckLog(Object msg) => debugPrint('[LuckBlackBox] $msg');

  void luckWarn(Object msg) => debugPrint('[LuckBlackBox/WARN] $msg');

  void luckErr(Object msg) => debugPrint('[LuckBlackBox/ERR] $msg');
}

class LuckRumChest {
  static final LuckRumChest _luckSingle = LuckRumChest._luck();

  LuckRumChest._luck();

  factory LuckRumChest() => _luckSingle;

  final LuckBlackBox luckBox = const LuckBlackBox();
}

/// Утилиты маршрутов/почты (Luck Sextant)
class LuckSextantKit {
  // Похоже ли на голый e-mail (без схемы)
  static bool looksLikeBareMail(Uri luckUri) {
    final scheme = luckUri.scheme;
    if (scheme.isNotEmpty) return false;
    final raw = luckUri.toString();
    return raw.contains('@') && !raw.contains(' ');
  }

  // Превращает "bare" или обычный URL в mailto:
  static Uri toMailto(Uri luckUri) {
    final full = luckUri.toString();
    final bits = full.split('?');
    final who = bits.first;
    final queryParams = bits.length > 1 ? Uri.splitQueryString(bits[1]) : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: who,
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );
  }

  // Делает Gmail compose-ссылку
  static Uri gmailize(Uri luckMailto) {
    final qp = luckMailto.queryParameters;
    final params = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (luckMailto.path.isNotEmpty) 'to': luckMailto.path,
      if ((qp['subject'] ?? '').isNotEmpty) 'su': qp['subject']!,
      if ((qp['body'] ?? '').isNotEmpty) 'body': qp['body']!,
      if ((qp['cc'] ?? '').isNotEmpty) 'cc': qp['cc']!,
      if ((qp['bcc'] ?? '').isNotEmpty) 'bcc': qp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', params);
  }

  static String justDigits(String source) =>
      source.replaceAll(RegExp(r'[^0-9+]'), '');
}

/// Сервис открытия внешних ссылок/протоколов (Luck Messenger)
class LuckParrotSignal {
  static Future<bool> open(Uri luckUri) async {
    try {
      if (await launchUrl(luckUri, mode: LaunchMode.inAppBrowserView)) {
        return true;
      }
      return await launchUrl(luckUri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('LuckParrotSignal error: $e; url=$luckUri');
      try {
        return await launchUrl(luckUri, mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }
}

// ============================================================================
// FCM Background Handler — luck-попугай
// ============================================================================
@pragma('vm:entry-point')
Future<void> luckBgParrot(RemoteMessage luckBottle) async {
  debugPrint("Luck Bottle ID: ${luckBottle.messageId}");
  debugPrint("Luck Bottle Data: ${luckBottle.data}");
}

// ============================================================================
// Виджет-каюта с webview — LuckCaptainDeckload
// ============================================================================
class LuckCaptainDeckload extends StatefulWidget with WidgetsBindingObserver {
  String luckSeaRoute;

  LuckCaptainDeckload(this.luckSeaRoute, {super.key});

  @override
  State<LuckCaptainDeckload> createState() =>
      _LuckCaptainDeckloadState(luckSeaRoute);
}

class _LuckCaptainDeckloadState extends State<LuckCaptainDeckload>
    with WidgetsBindingObserver {
  _LuckCaptainDeckloadState(this.luckCurrentRoute);

  final LuckRumChest luckRum = LuckRumChest();

  late InAppWebViewController luckHelm; // штурвал
  String? luckParrotToken; // FCM token
  String? luckShipId; // device id
  String? luckShipBuild; // os build
  String? luckShipKind; // android/ios
  String? luckShipOs; // locale/lang
  String? luckAppSextant; // timezone
  bool luckCannonArmed = true; // push enabled
  bool luckCrewBusy = false;
  bool luckGateOpen = true;
  String luckCurrentRoute;
  DateTime? luckLastDockTime;

  // Внешние гавани (tg/wa/bnl)
  final Set<String> luckHarborHosts = {
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'bnl.com',
    'www.bnl.com',
  };
  final Set<String> luckHarborSchemes = {'tg', 'telegram', 'whatsapp', 'bnl'};

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onBackgroundMessage(luckBgParrot);

    luckRigParrotFcm();
    luckScanShipGizmo();
    luckWireForedeckFcm();
    luckBindBell();

    Future.delayed(const Duration(seconds: 2), () {});
    Future.delayed(const Duration(seconds: 6), () {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState luckTide) {
    if (luckTide == AppLifecycleState.paused) {
      luckLastDockTime = DateTime.now();
    }
    if (luckTide == AppLifecycleState.resumed) {
      if (Platform.isIOS && luckLastDockTime != null) {
        final now = DateTime.now();
        final drift = now.difference(luckLastDockTime!);
        if (drift > const Duration(minutes: 25)) {
          luckHardReloadToHarbor();
        }
      }
      luckLastDockTime = null;
    }
  }

  void luckHardReloadToHarbor() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => BIGBASSHarborMain(bigbassSignal: '',

          ),
        ),
            (route) => false,
      );
    });
  }

  // --------------------------------------------------------------------------
  // Каналы связи
  // --------------------------------------------------------------------------
  void luckWireForedeckFcm() {
    FirebaseMessaging.onMessage.listen((RemoteMessage luckBottle) {
      if (luckBottle.data['uri'] != null) {
        luckSailTo(luckBottle.data['uri'].toString());
      } else {
        luckReturnToCourse();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage luckBottle) {
      if (luckBottle.data['uri'] != null) {
        luckSailTo(luckBottle.data['uri'].toString());
      } else {
        luckReturnToCourse();
      }
    });
  }

  Future<void> luckSailTo(String luckNewLane) async {
    await luckHelm.loadUrl(
      urlRequest: URLRequest(url: WebUri(luckNewLane)),
    );
  }

  void luckReturnToCourse() {
    Future.delayed(const Duration(seconds: 3), () {
      luckHelm.loadUrl(
        urlRequest: URLRequest(url: WebUri(luckCurrentRoute)),
      );
    });
  }

  Future<void> luckRigParrotFcm() async {
    FirebaseMessaging luckDeck = FirebaseMessaging.instance;
    await luckDeck.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    luckParrotToken = await luckDeck.getToken();
  }

  // --------------------------------------------------------------------------
  // Досье корабля
  // --------------------------------------------------------------------------
  Future<void> luckScanShipGizmo() async {
    try {
      final luckSpy = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final androidInfo = await luckSpy.androidInfo;
        luckShipId = androidInfo.id;
        luckShipKind = "android";
        luckShipBuild = androidInfo.version.release;
      } else if (Platform.isIOS) {
        final iosInfo = await luckSpy.iosInfo;
        luckShipId = iosInfo.identifierForVendor;
        luckShipKind = "ios";
        luckShipBuild = iosInfo.systemVersion;
      }
      final packageInfo = await PackageInfo.fromPlatform();
      // packageInfo можно использовать при необходимости
      final localeName = Platform.localeName;
      luckShipOs = localeName.split('_')[0];
      luckAppSextant = timezone.local.name;
    } catch (e) {
      debugPrint("Luck Ship Gizmo Error: $e");
    }
  }

  void luckBindBell() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall call) async {
      if (call.method == "onNotificationTap") {
        final Map<String, dynamic> payload =
        Map<String, dynamic>.from(call.arguments);
        if (payload["uri"] != null && !payload["uri"].contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  LuckCaptainDeckload(payload["uri"].toString()),
            ),
                (route) => false,
          );
        }
      }
    });
  }

  // --------------------------------------------------------------------------
  // Построение UI
  // --------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    luckBindBell(); // повторная привязка

    final bool luckIsNight =
        MediaQuery.of(context).platformBrightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: luckIsNight
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            InAppWebView(
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                disableDefaultErrorPage: true,
                mediaPlaybackRequiresUserGesture: false,
                allowsInlineMediaPlayback: true,
                allowsPictureInPictureMediaPlayback: true,
                useOnDownloadStart: true,
                javaScriptCanOpenWindowsAutomatically: true,
                useShouldOverrideUrlLoading: true,
                supportMultipleWindows: true,
              ),
              initialUrlRequest:
              URLRequest(url: WebUri(luckCurrentRoute)),
              onWebViewCreated: (InAppWebViewController luckController) {
                luckHelm = luckController;

                luckHelm.addJavaScriptHandler(
                  handlerName: 'onServerResponse',
                  callback: (List<dynamic> luckArgs) {
                    luckRum.luckBox.luckLog("JS Args: $luckArgs");
                    try {
                      return luckArgs.reduce((value, element) => value + element);
                    } catch (_) {
                      return luckArgs.toString();
                    }
                  },
                );
              },
              onLoadStart:
                  (InAppWebViewController luckController, WebUri? luckUri) async {
                if (luckUri != null) {
                  if (LuckSextantKit.looksLikeBareMail(luckUri)) {
                    try {
                      await luckController.stopLoading();
                    } catch (_) {}
                    final mailto = LuckSextantKit.toMailto(luckUri);
                    await LuckParrotSignal.open(
                      LuckSextantKit.gmailize(mailto),
                    );
                    return;
                  }
                  final scheme = luckUri.scheme.toLowerCase();
                  if (scheme != 'http' && scheme != 'https') {
                    try {
                      await luckController.stopLoading();
                    } catch (_) {}
                  }
                }
              },
              onLoadStop: (InAppWebViewController luckController, WebUri? luckUri) async {
                await luckController.evaluateJavascript(
                  source: "console.log('Ahoy from JS!');",
                );
              },
              shouldOverrideUrlLoading:
                  (InAppWebViewController luckController,
                  NavigationAction luckNav) async {
                final luckUri = luckNav.request.url;
                if (luckUri == null) {
                  return NavigationActionPolicy.ALLOW;
                }

                if (LuckSextantKit.looksLikeBareMail(luckUri)) {
                  final mailto = LuckSextantKit.toMailto(luckUri);
                  await LuckParrotSignal.open(
                    LuckSextantKit.gmailize(mailto),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                final scheme = luckUri.scheme.toLowerCase();
                if (scheme == 'mailto') {
                  await LuckParrotSignal.open(
                    LuckSextantKit.gmailize(luckUri),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                if (luckIsOuterHarbor(luckUri)) {
                  await LuckParrotSignal.open(
                    luckMapOuterToHttp(luckUri),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                if (scheme != 'http' && scheme != 'https') {
                  return NavigationActionPolicy.CANCEL;
                }

                return NavigationActionPolicy.ALLOW;
              },
              onCreateWindow: (InAppWebViewController luckController,
                  CreateWindowAction luckReq) async {
                final uri = luckReq.request.url;
                if (uri == null) return false;

                if (LuckSextantKit.looksLikeBareMail(uri)) {
                  final mail = LuckSextantKit.toMailto(uri);
                  await LuckParrotSignal.open(
                    LuckSextantKit.gmailize(mail),
                  );
                  return false;
                }

                final scheme = uri.scheme.toLowerCase();
                if (scheme == 'mailto') {
                  await LuckParrotSignal.open(
                    LuckSextantKit.gmailize(uri),
                  );
                  return false;
                }

                if (luckIsOuterHarbor(uri)) {
                  await LuckParrotSignal.open(
                    luckMapOuterToHttp(uri),
                  );
                  return false;
                }

                if (scheme == 'http' || scheme == 'https') {
                  luckController.loadUrl(
                    urlRequest: URLRequest(url: uri),
                  );
                }
                return false;
              },
            ),

            if (luckCrewBusy)
              Positioned.fill(
                child: Container(
                  color: Colors.black87,
                  child: const Center(
                    child: WaterDropLoader(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ========================================================================
  // Luck-утилиты маршрутов (протоколы/внешние гавани)
  // ========================================================================
  bool luckIsOuterHarbor(Uri luckUri) {
    final scheme = luckUri.scheme.toLowerCase();
    if (luckHarborSchemes.contains(scheme)) return true;

    if (scheme == 'http' || scheme == 'https') {
      final host = luckUri.host.toLowerCase();
      if (luckHarborHosts.contains(host)) return true;
    }
    return false;
  }

  Uri luckMapOuterToHttp(Uri luckUri) {
    final scheme = luckUri.scheme.toLowerCase();

    if (scheme == 'tg' || scheme == 'telegram') {
      final qp = luckUri.queryParameters;
      final domain = qp['domain'];
      if (domain != null && domain.isNotEmpty) {
        return Uri.https('t.me', '/$domain', {
          if (qp['start'] != null) 'start': qp['start']!,
        });
      }
      final path = luckUri.path.isNotEmpty ? luckUri.path : '';
      return Uri.https('t.me', '/$path', qp.isEmpty ? null : qp);
    }

    if (scheme == 'whatsapp') {
      final qp = luckUri.queryParameters;
      final phone = qp['phone'];
      final text = qp['text'];
      if (phone != null && phone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${LuckSextantKit.justDigits(phone)}',
          {
            if (text != null && text.isNotEmpty) 'text': text,
          },
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        {if (text != null && text.isNotEmpty) 'text': text},
      );
    }

    if (scheme == 'bnl') {
      final newPath =
      luckUri.path.isNotEmpty ? luckUri.path : '';
      return Uri.https(
        'bnl.com',
        '/$newPath',
        luckUri.queryParameters.isEmpty ? null : luckUri.queryParameters,
      );
    }

    return luckUri;
  }
}

// ============================================================================
// Кастомный loader: капля воды, переливающаяся с синего на белый
// ============================================================================
class WaterDropLoader extends StatefulWidget {
  const WaterDropLoader({Key? key}) : super(key: key);

  @override
  State<WaterDropLoader> createState() => _WaterDropLoaderState();
}

class _WaterDropLoaderState extends State<WaterDropLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController animationController;
  late Animation<double> scaleAnimation;
  late Animation<Color?> colorAnimation;

  @override
  void initState() {
    super.initState();
    animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.2,
    ).animate(
      CurvedAnimation(
        parent: animationController,
        curve: Curves.easeInOut,
      ),
    );

    colorAnimation = ColorTween(
      begin: Colors.blueAccent,
      end: Colors.white,
    ).animate(
      CurvedAnimation(
        parent: animationController,
        curve: Curves.easeInOut,
      ),
    );
  }

  @override
  void dispose() {
    animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animationController,
      builder: (context, child) {
        final color = colorAnimation.value ?? Colors.blueAccent;
        return Transform.scale(
          scale: scaleAnimation.value,
          child: CustomPaint(
            size: const Size(48, 48),
            painter: _WaterDropPainter(color),
          ),
        );
      },
    );
  }
}

class _WaterDropPainter extends CustomPainter {
  final Color color;

  _WaterDropPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final width = size.width;
    final height = size.height;
    final centerX = width / 2;
    final centerY = height / 2;

    final path = Path();

    // Примерная форма капли
    path.moveTo(centerX, centerY - height * 0.45);
    path.quadraticBezierTo(
      centerX + width * 0.35,
      centerY - height * 0.05,
      centerX,
      centerY + height * 0.45,
    );
    path.quadraticBezierTo(
      centerX - width * 0.35,
      centerY - height * 0.05,
      centerX,
      centerY - height * 0.45,
    );
    path.close();

    canvas.drawShadow(path, Colors.black.withOpacity(0.5), 4, true);
    canvas.drawPath(path, paint);

    // Блик
    final highlightPaint = Paint()
      ..color = Colors.white.withOpacity(0.7)
      ..style = PaintingStyle.fill;
    final highlightPath = Path();
    highlightPath.moveTo(centerX - width * 0.1, centerY - height * 0.25);
    highlightPath.quadraticBezierTo(
      centerX - width * 0.15,
      centerY - height * 0.4,
      centerX - width * 0.02,
      centerY - height * 0.35,
    );
    highlightPath.close();
    canvas.drawPath(highlightPath, highlightPaint);
  }

  @override
  bool shouldRepaint(covariant _WaterDropPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}