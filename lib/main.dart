import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show
    Platform,
    HttpHeaders,
    HttpClient,
    ContentType,
    HttpRequest,
    HttpServer,
    InternetAddress,
    HttpStatus;

import 'package:appsflyer_sdk/appsflyer_sdk.dart' as bigbass_af;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
    MethodChannel,
    SystemChrome,
    SystemUiOverlayStyle,
    rootBundle,
    ByteData;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as bigbass_tz_data;
import 'package:timezone/timezone.dart' as bigbass_tz_zone;

import 'fishpush.dart';

// ============================================================================
// Константы (BIGBASS)
// ============================================================================
const String bigbassConstLoadedOncePrefKey = "loaded_event_sent_once";
const String bigbassConstStatEndpoint = "https://api.fishinghelper.store/stat";
const String bigbassConstCachedFcmKey = "cached_fcm_token";

// ============================================================================
// BIGBASSTank — контейнер сервисов
// ============================================================================
class BIGBASSTank {
  static final BIGBASSTank bigbassInstance = BIGBASSTank._bigbassInternal();
  BIGBASSTank._bigbassInternal();

  factory BIGBASSTank() => bigbassInstance;

  final FlutterSecureStorage bigbassSecureStorage =
  const FlutterSecureStorage();
  final Connectivity bigbassConnectivity = Connectivity();
}

// ============================================================================
// BIGBASSNetwork — сеть
// ============================================================================
class BIGBASSNetwork {
  final BIGBASSTank bigbassTank = BIGBASSTank();

  Future<bool> bigbassIsOnline() async {
    final bigbassConnectivityResult =
    await bigbassTank.bigbassConnectivity.checkConnectivity();
    return bigbassConnectivityResult != ConnectivityResult.none;
  }

  Future<void> bigbassPostJson(String bigbassUrl, Map<String, dynamic> bigbassBody) async {
    try {
      await http.post(
        Uri.parse(bigbassUrl),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(bigbassBody),
      );
    } catch (_) {
      // swallow
    }
  }
}

// ============================================================================
// BIGBASSDeviceInfo — сведения об устройстве
// ============================================================================
class BIGBASSDeviceInfo {
  String? bigbassDeviceId;
  String? bigbassSessionId = "mafia-one-off";
  String? bigbassPlatformName;
  String? bigbassOsVersion;
  String? bigbassAppVersion;
  String? bigbassLanguage;
  String? bigbassTimezone;
  bool bigbassPushEnabled = true;

  Future<void> bigbassCollect() async {
    final bigbassPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final bigbassAndroid = await bigbassPlugin.androidInfo;
      bigbassDeviceId = bigbassAndroid.id;
      bigbassPlatformName = "android";
      bigbassOsVersion = bigbassAndroid.version.release;
    } else if (Platform.isIOS) {
      final bigbassIos = await bigbassPlugin.iosInfo;
      bigbassDeviceId = bigbassIos.identifierForVendor;
      bigbassPlatformName = "ios";
      bigbassOsVersion = bigbassIos.systemVersion;
    }

    final bigbassPkg = await PackageInfo.fromPlatform();
    bigbassAppVersion = bigbassPkg.version;
    bigbassLanguage = Platform.localeName.split('_')[0];
    bigbassTimezone = bigbass_tz_zone.local.name;
    bigbassSessionId =
    "voyage-${DateTime.now().millisecondsSinceEpoch}";
  }

  Map<String, dynamic> bigbassToMap({String? bigbassFcmToken}) => {
    "fcm_token": bigbassFcmToken ?? 'missing_token',
    "device_id": bigbassDeviceId ?? 'missing_id',
    "app_name": "fishhelper",
    "instance_id": bigbassSessionId ?? 'missing_session',
    "platform": bigbassPlatformName ?? 'missing_system',
    "os_version": bigbassOsVersion ?? 'missing_build',
    "app_version": bigbassAppVersion ?? 'missing_app',
    "language": bigbassLanguage ?? 'en',
    "timezone": bigbassTimezone ?? 'UTC',
    "push_enabled": bigbassPushEnabled,
  };
}

// ============================================================================
// BIGBASSAppsFlyer — интеграция с AppsFlyer
// ============================================================================
class BIGBASSAppsFlyer with ChangeNotifier {
  bigbass_af.AppsFlyerOptions? bigbassOptions;
  bigbass_af.AppsflyerSdk? bigbassSdk;

  String bigbassAfUid = "";
  String bigbassAfPayload = "";

  void bigbassInitAppsFlyer(VoidCallback bigbassOnUpdate) {
    final bigbassConfig = bigbass_af.AppsFlyerOptions(
      afDevKey: "qsBLmy7dAXDQhowM8V3ca4",
      appId: "6756299316",
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    bigbassOptions = bigbassConfig;
    bigbassSdk = bigbass_af.AppsflyerSdk(bigbassConfig);

    bigbassSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    bigbassSdk?.startSDK(
      onSuccess: () {},
      onError: (_, __) {},
    );

    bigbassSdk?.onInstallConversionData((bigbassData) {
      bigbassAfPayload = bigbassData.toString();
      bigbassOnUpdate();
      notifyListeners();
    });

    bigbassSdk?.getAppsFlyerUID().then((bigbassValue) {
      bigbassAfUid = bigbassValue.toString();
      bigbassOnUpdate();
      notifyListeners();
    });
  }
}

// ============================================================================
// Фоновые сообщения FCM — BIGBASS
// ============================================================================
@pragma('vm:entry-point')
Future<void> bigbassOnBackgroundMessage(RemoteMessage bigbassMessage) async {
  // можно логировать, сейчас без логгера
}

// ============================================================================
// BIGBASSFcmBridge — мост получения токена из нативного канала
// ============================================================================
class BIGBASSFcmBridge extends ChangeNotifier {
  final BIGBASSTank bigbassTank = BIGBASSTank();
  String? bigbassCachedToken;
  final List<void Function(String)> bigbassAwaiters = [];

  String? get bigbassToken => bigbassCachedToken;

  BIGBASSFcmBridge() {
    const MethodChannel('com.example.fcm/token')
        .setMethodCallHandler((bigbassCall) async {
      if (bigbassCall.method == 'setToken') {
        final String bigbassValue = bigbassCall.arguments as String;
        if (bigbassValue.isNotEmpty) {
          bigbassSetToken(bigbassValue);
        }
      }
    });
    bigbassRestoreCachedToken();
  }

  Future<void> bigbassRestoreCachedToken() async {
    try {
      final bigbassPrefs = await SharedPreferences.getInstance();
      final bigbassLocal =
      bigbassPrefs.getString(bigbassConstCachedFcmKey);
      if (bigbassLocal != null && bigbassLocal.isNotEmpty) {
        bigbassSetToken(bigbassLocal, bigbassNotifyNative: false);
      } else {
        final bigbassSecure = await bigbassTank.bigbassSecureStorage
            .read(key: bigbassConstCachedFcmKey);
        if (bigbassSecure != null && bigbassSecure.isNotEmpty) {
          bigbassSetToken(bigbassSecure, bigbassNotifyNative: false);
        }
      }
    } catch (_) {}
  }

  void bigbassSetToken(String bigbassNewToken,
      {bool bigbassNotifyNative = true}) async {
    bigbassCachedToken = bigbassNewToken;
    try {
      final bigbassPrefs = await SharedPreferences.getInstance();
      await bigbassPrefs.setString(
          bigbassConstCachedFcmKey, bigbassNewToken);
      await bigbassTank.bigbassSecureStorage.write(
        key: bigbassConstCachedFcmKey,
        value: bigbassNewToken,
      );
    } catch (_) {}

    for (final bigbassCb in List.of(bigbassAwaiters)) {
      try {
        bigbassCb(bigbassNewToken);
      } catch (_) {}
    }
    bigbassAwaiters.clear();
    notifyListeners();
  }

  Future<void> bigbassWaitForToken(
      Function(String bigbassTokenValue) bigbassOnTokenAvailable) async {
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (bigbassCachedToken != null &&
          bigbassCachedToken!.isNotEmpty) {
        bigbassOnTokenAvailable(bigbassCachedToken!);
        return;
      }
      bigbassAwaiters.add(bigbassOnTokenAvailable);
    } catch (_) {}
  }
}

// ============================================================================
// BIGBASSDropletLoader — анимация капельки воды
// ============================================================================
class BIGBASSDropletLoader extends StatefulWidget {
  const BIGBASSDropletLoader({super.key});

  @override
  State<BIGBASSDropletLoader> createState() =>
      _BIGBASSDropletLoaderState();
}

class _BIGBASSDropletLoaderState extends State<BIGBASSDropletLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController bigbassController;
  late Animation<double> bigbassPulse;

  @override
  void initState() {
    super.initState();
    bigbassController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    bigbassPulse =
        CurvedAnimation(parent: bigbassController, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    bigbassController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext bigbassContext) {
    return AnimatedBuilder(
      animation: bigbassPulse,
      builder: (bigbassContext, bigbassChild) {
        final bigbassT = bigbassPulse.value;
        final bigbassScale = 0.85 + 0.25 * bigbassT;
        final bigbassColor = Color.lerp(
          Colors.blueAccent,
          Colors.white,
          bigbassT,
        )!;

        return Container(
          color: Colors.black,
          width: double.infinity,
          height: double.infinity,
          child: Center(
            child: Transform.scale(
              scale: bigbassScale,
              child: CustomPaint(
                painter: BIGBASSDropletPainter(bigbassColor: bigbassColor),
                child: const SizedBox(
                  width: 90,
                  height: 120,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class BIGBASSDropletPainter extends CustomPainter {
  BIGBASSDropletPainter({required this.bigbassColor});

  final Color bigbassColor;

  @override
  void paint(Canvas bigbassCanvas, Size bigbassSize) {
    final bigbassPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = bigbassColor
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    final bigbassPath = Path();

    final double bigbassW = bigbassSize.width;
    final double bigbassH = bigbassSize.height;
    final double bigbassCx = bigbassW / 2;
    final double bigbassTop = bigbassH * 0.05;
    final double bigbassBottom = bigbassH * 0.9;

    bigbassPath.moveTo(bigbassCx, bigbassTop);
    bigbassPath.cubicTo(
      bigbassW * 0.9,
      bigbassH * 0.25,
      bigbassW * 0.9,
      bigbassH * 0.55,
      bigbassCx,
      bigbassBottom,
    );
    bigbassPath.cubicTo(
      bigbassW * 0.1,
      bigbassH * 0.55,
      bigbassW * 0.1,
      bigbassH * 0.25,
      bigbassCx,
      bigbassTop,
    );

    bigbassCanvas.drawPath(bigbassPath, bigbassPaint);

    final bigbassHighlightPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = RadialGradient(
        colors: [
          Colors.white.withOpacity(0.95),
          Colors.white.withOpacity(0.0),
        ],
        radius: 0.6,
        center: const Alignment(-0.2, -0.3),
      ).createShader(
        Rect.fromCircle(
          center: Offset(bigbassCx - bigbassW * 0.15, bigbassH * 0.24),
          radius: bigbassW * 0.4,
        ),
      );

    bigbassCanvas.drawCircle(
      Offset(bigbassCx - bigbassW * 0.12, bigbassH * 0.28),
      bigbassW * 0.35,
      bigbassHighlightPaint,
    );
  }

  @override
  bool shouldRepaint(covariant BIGBASSDropletPainter bigbassOld) =>
      bigbassOld.bigbassColor != bigbassColor;
}

// ============================================================================
// BIGBASSSplash — стартовый экран с каплей
// ============================================================================
class BIGBASSSplash extends StatefulWidget {
  const BIGBASSSplash({Key? bigbassKey}) : super(key: bigbassKey);

  @override
  State<BIGBASSSplash> createState() => _BIGBASSSplashState();
}

class _BIGBASSSplashState extends State<BIGBASSSplash> {
  final BIGBASSFcmBridge bigbassFcmBridge = BIGBASSFcmBridge();
  bool bigbassAlreadyNavigated = false;
  Timer? bigbassFallbackTimer;
  bool bigbassCoverMuted = false;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    bigbassFcmBridge
        .bigbassWaitForToken((bigbassToken) => bigbassGoNext(bigbassToken));
    bigbassFallbackTimer =
        Timer(const Duration(seconds: 8), () => bigbassGoNext(''));

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => bigbassCoverMuted = true);
    });
  }

  void bigbassGoNext(String bigbassSignal) {
    if (bigbassAlreadyNavigated) return;
    bigbassAlreadyNavigated = true;
    bigbassFallbackTimer?.cancel();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (bigbassContext) =>
            BIGBASSHarborMain(bigbassSignal: bigbassSignal),
      ),
    );
  }

  @override
  void dispose() {
    bigbassFallbackTimer?.cancel();
    bigbassFcmBridge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext bigbassContext) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: const Stack(
        children: [
          Center(child: BIGBASSDropletLoader()),
        ],
      ),
    );
  }
}

// ============================================================================
// BIGBASSBosunViewModel + BIGBASSCourier — данные для WebView
// ============================================================================
class BIGBASSBosunViewModel {
  final BIGBASSDeviceInfo bigbassDeviceInfo;
  final BIGBASSAppsFlyer bigbassAppsFlyer;

  BIGBASSBosunViewModel({
    required this.bigbassDeviceInfo,
    required this.bigbassAppsFlyer,
  });

  Map<String, dynamic> bigbassDevicePayload(String? bigbassToken) =>
      bigbassDeviceInfo.bigbassToMap(bigbassFcmToken: bigbassToken);

  Map<String, dynamic> bigbassAppsFlyerPayload(String? bigbassToken) => {
    "content": {
      "af_data": bigbassAppsFlyer.bigbassAfPayload,
      "af_id": bigbassAppsFlyer.bigbassAfUid,
      "fb_app_name": "fishhelper",
      "app_name": "fishhelper",
      "deep": null,
      "bundle_identifier": "com.efishgw.bigbfisher",
      "app_version": "1.0.0",
      "apple_id": "6756299316",
      "fcm_token": bigbassToken ?? "no_token",
      "device_id":
      bigbassDeviceInfo.bigbassDeviceId ?? "no_device",
      "instance_id":
      bigbassDeviceInfo.bigbassSessionId ?? "no_instance",
      "platform":
      bigbassDeviceInfo.bigbassPlatformName ?? "no_type",
      "os_version":
      bigbassDeviceInfo.bigbassOsVersion ?? "no_os",
      "app_version":
      bigbassDeviceInfo.bigbassAppVersion ?? "no_app",
      "language":
      bigbassDeviceInfo.bigbassLanguage ?? "en",
      "timezone":
      bigbassDeviceInfo.bigbassTimezone ?? "UTC",
      "push_enabled":
      bigbassDeviceInfo.bigbassPushEnabled,
      "useruid": bigbassAppsFlyer.bigbassAfUid,
    },
  };
}

class BIGBASSCourier {
  final BIGBASSBosunViewModel bigbassViewModel;
  final InAppWebViewController Function() bigbassGetWebView;

  BIGBASSCourier({
    required this.bigbassViewModel,
    required this.bigbassGetWebView,
  });

  Future<void> bigbassSaveDeviceToLocalStorage(
      String? bigbassToken) async {
    final bigbassMap =
    bigbassViewModel.bigbassDevicePayload(bigbassToken);
    await bigbassGetWebView().evaluateJavascript(source: '''
localStorage.setItem('app_data', JSON.stringify(${jsonEncode(bigbassMap)}));
''');
  }

  Future<void> bigbassSendRawToWeb(String? bigbassToken) async {
    final bigbassPayload =
    bigbassViewModel.bigbassAppsFlyerPayload(bigbassToken);
    final bigbassJsonStr = jsonEncode(bigbassPayload);

    print("load RawData "+ bigbassJsonStr.toString());
    await bigbassGetWebView().evaluateJavascript(
        source: "sendRawData(${jsonEncode(bigbassJsonStr)});");
  }
}

// ============================================================================
// Переходы/статистика — BIGBASS
// ============================================================================
Future<String> bigbassResolveFinalUrl(String bigbassStartUrl,
    {int bigbassMaxHops = 10}) async {
  final bigbassClient = HttpClient();

  try {
    var bigbassCurrent = Uri.parse(bigbassStartUrl);
    for (int bigbassI = 0; bigbassI < bigbassMaxHops; bigbassI++) {
      final bigbassReq = await bigbassClient.getUrl(bigbassCurrent);
      bigbassReq.followRedirects = false;
      final bigbassRes = await bigbassReq.close();
      if (bigbassRes.isRedirect) {
        final bigbassLocation =
        bigbassRes.headers.value(HttpHeaders.locationHeader);
        if (bigbassLocation == null || bigbassLocation.isEmpty) break;
        final bigbassNext = Uri.parse(bigbassLocation);
        bigbassCurrent = bigbassNext.hasScheme
            ? bigbassNext
            : bigbassCurrent.resolveUri(bigbassNext);
        continue;
      }
      return bigbassCurrent.toString();
    }
    return bigbassCurrent.toString();
  } catch (_) {
    return bigbassStartUrl;
  } finally {
    bigbassClient.close(force: true);
  }
}

Future<void> bigbassPostStat({
  required String bigbassEvent,
  required int bigbassTimeStart,
  required String bigbassUrl,
  required int bigbassTimeFinish,
  required String bigbassAppSid,
  int? bigbassFirstPageTimestamp,
}) async {
  try {
    final bigbassFinalUrl =
    await bigbassResolveFinalUrl(bigbassUrl);
    final bigbassPayload = {
      "event": bigbassEvent,
      "timestart": bigbassTimeStart,
      "timefinsh": bigbassTimeFinish,
      "url": bigbassFinalUrl,
      "appleID": "6756299316",
      "open_count": "$bigbassAppSid/$bigbassTimeStart",
    };

    final bigbassRes = await http.post(
      Uri.parse("$bigbassConstStatEndpoint/$bigbassAppSid"),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode(bigbassPayload),
    );
    debugPrint(
        "_bigbassPostStat status=${bigbassRes.statusCode} body=${bigbassRes.body}");
  } catch (bigbassE) {
    debugPrint("_bigbassPostStat error: $bigbassE");
  }
}

// ============================================================================
// BIGBASSHarborMain — главный WebView
// ============================================================================
class BIGBASSHarborMain extends StatefulWidget {
  final String? bigbassSignal;
  const BIGBASSHarborMain({super.key, required this.bigbassSignal});

  @override
  State<BIGBASSHarborMain> createState() =>
      _BIGBASSHarborMainState();
}

class _BIGBASSHarborMainState extends State<BIGBASSHarborMain>
    with WidgetsBindingObserver {
  late InAppWebViewController bigbassWebController;
  bool bigbassIsBusy = false;
  final String bigbassHomeUrl = "https://api.fishinghelper.store/";
  final BIGBASSDeviceInfo bigbassDeviceInfo = BIGBASSDeviceInfo();
  final BIGBASSAppsFlyer bigbassAppsFlyer = BIGBASSAppsFlyer();

  int bigbassNavigationKey = 0;
  DateTime? bigbassPausedAt;
  bool bigbassVeilHidden = false;
  double bigbassWarmProgress = 0.0;
  late Timer bigbassWarmProgressTimer;
  final int bigbassWarmSeconds = 6;
  bool bigbassShowCover = true;

  bool bigbassLoadedOnceSent = false;
  int? bigbassFirstPageTs;

  BIGBASSCourier? bigbassCourier;
  BIGBASSBosunViewModel? bigbassBosunModel;

  String bigbassCurrentUrl = "";
  var bigbassStartLoadTimestamp = 0;

  final Set<String> bigbassPlatformSchemes = {
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
    'fb',
    'instagram',
    'twitter',
    'x',
  };

  final Set<String> bigbassExternalHosts = {
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com',
    'www.bnl.com',
    'x.com',
    'www.x.com',
    'twitter.com',
    'www.twitter.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bigbassFirstPageTs =
        DateTime.now().millisecondsSinceEpoch;

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => bigbassShowCover = false);
    });

    Future.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() => bigbassVeilHidden = true);
    });

    bigbassBootHarbor();
  }

  Future<void> bigbassLoadLoadedFlag() async {
    final bigbassPrefs = await SharedPreferences.getInstance();
    bigbassLoadedOnceSent =
        bigbassPrefs.getBool(bigbassConstLoadedOncePrefKey) ??
            false;
  }

  Future<void> bigbassSaveLoadedFlag() async {
    final bigbassPrefs = await SharedPreferences.getInstance();
    await bigbassPrefs.setBool(
        bigbassConstLoadedOncePrefKey, true);
    bigbassLoadedOnceSent = true;
  }

  Future<void> bigbassSendLoadedOnce({
    required String bigbassUrl,
    required int bigbassStartTime,
  }) async {
    if (bigbassLoadedOnceSent) {
      return;
    }
    final bigbassNow = DateTime.now().millisecondsSinceEpoch;
    await bigbassPostStat(
      bigbassEvent: "Loaded",
      bigbassTimeStart: bigbassStartTime,
      bigbassTimeFinish: bigbassNow,
      bigbassUrl: bigbassUrl,
      bigbassAppSid: bigbassAppsFlyer.bigbassAfUid,
      bigbassFirstPageTimestamp: bigbassFirstPageTs,
    );
    await bigbassSaveLoadedFlag();
  }

  void bigbassBootHarbor() {
    bigbassStartWarmProgress();
    bigbassBindFcmForeground();
    bigbassAppsFlyer
        .bigbassInitAppsFlyer(() => setState(() {}));
    bigbassBindNotificationChannel();
    bigbassPrepareDeviceInfo();

    Future.delayed(const Duration(seconds: 6), () async {
      await bigbassPushDeviceToWeb();
      await bigbassPushAppsFlyerToWeb();
    });
  }

  void bigbassBindFcmForeground() {
    FirebaseMessaging.onMessage.listen((bigbassMsg) {
      final bigbassLink = bigbassMsg.data['uri'];
      if (bigbassLink != null) {
        bigbassNavigateToUrl(bigbassLink.toString());
      } else {
        bigbassResetToHome();
      }
    });
    FirebaseMessaging.onMessageOpenedApp
        .listen((bigbassMsg) {
      final bigbassLink = bigbassMsg.data['uri'];
      if (bigbassLink != null) {
        bigbassNavigateToUrl(bigbassLink.toString());
      } else {
        bigbassResetToHome();
      }
    });
  }

  void bigbassBindNotificationChannel() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((bigbassCall) async {
      if (bigbassCall.method == "onNotificationTap") {
        final Map<String, dynamic> bigbassPayload =
        Map<String, dynamic>.from(bigbassCall.arguments);
        if (bigbassPayload["uri"] != null &&
            !bigbassPayload["uri"].contains("Нет URI")) {

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) =>LuckCaptainDeckload (bigbassPayload["uri"].toString())),
                (route) => false,
          );

        }
      }
    });
  }

  Future<void> bigbassPrepareDeviceInfo() async {
    try {
      await bigbassDeviceInfo.bigbassCollect();
      await bigbassRequestPushPermissions();
      bigbassBosunModel = BIGBASSBosunViewModel(
        bigbassDeviceInfo: bigbassDeviceInfo,
        bigbassAppsFlyer: bigbassAppsFlyer,
      );
      bigbassCourier = BIGBASSCourier(
        bigbassViewModel: bigbassBosunModel!,
        bigbassGetWebView: () => bigbassWebController,
      );
      await bigbassLoadLoadedFlag();
    } catch (bigbassE) {}
  }

  Future<void> bigbassRequestPushPermissions() async {
    FirebaseMessaging bigbassFm = FirebaseMessaging.instance;
    await bigbassFm.requestPermission(
        alert: true, badge: true, sound: true);
  }

  void bigbassNavigateToUrl(String bigbassLink) async {
    if (mounted) {
      await bigbassWebController.loadUrl(
        urlRequest: URLRequest(url: WebUri(bigbassLink)),
      );
    }
  }

  void bigbassResetToHome() async {
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        bigbassWebController.loadUrl(
          urlRequest: URLRequest(url: WebUri(bigbassHomeUrl)),
        );
      }
    });
  }

  Future<void> bigbassPushDeviceToWeb() async {
    if (!mounted) return;
    setState(() => bigbassIsBusy = true);
    try {
      await bigbassCourier
          ?.bigbassSaveDeviceToLocalStorage(widget.bigbassSignal);
    } finally {
      if (mounted) setState(() => bigbassIsBusy = false);
    }
  }

  Future<void> bigbassPushAppsFlyerToWeb() async {
    await bigbassCourier
        ?.bigbassSendRawToWeb(widget.bigbassSignal);
  }

  void bigbassStartWarmProgress() {
    int bigbassTick = 0;
    bigbassWarmProgress = 0.0;
    bigbassWarmProgressTimer =
        Timer.periodic(const Duration(milliseconds: 100),
                (bigbassTimer) {
              if (!mounted) return;
              setState(() {
                bigbassTick++;
                bigbassWarmProgress =
                    bigbassTick / (bigbassWarmSeconds * 10);
                if (bigbassWarmProgress >= 1.0) {
                  bigbassWarmProgress = 1.0;
                  bigbassWarmProgressTimer.cancel();
                }
              });
            });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState bigbassState) {
    if (bigbassState == AppLifecycleState.paused) {
      bigbassPausedAt = DateTime.now();
    }
    if (bigbassState == AppLifecycleState.resumed) {
      if (Platform.isIOS && bigbassPausedAt != null) {
        final bigbassNow = DateTime.now();
        final bigbassDrift =
        bigbassNow.difference(bigbassPausedAt!);
        if (bigbassDrift >
            const Duration(minutes: 25)) {
          bigbassReboardHarbor();
        }
      }
      bigbassPausedAt = null;
    }
  }

  void bigbassReboardHarbor() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (bigbassContext) =>
              BIGBASSHarborMain(bigbassSignal: widget.bigbassSignal),
        ),
            (bigbassRoute) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bigbassWarmProgressTimer.cancel();
    super.dispose();
  }

  bool bigbassLooksLikeBareEmail(Uri bigbassUri) {
    final bigbassScheme = bigbassUri.scheme;
    if (bigbassScheme.isNotEmpty) return false;
    final bigbassRaw = bigbassUri.toString();
    return bigbassRaw.contains('@') &&
        !bigbassRaw.contains(' ');
  }

  Uri bigbassMakeMailto(Uri bigbassUri) {
    final bigbassFull = bigbassUri.toString();
    final bigbassParts = bigbassFull.split('?');
    final bigbassEmail = bigbassParts.first;
    final bigbassQuery = bigbassParts.length > 1
        ? Uri.splitQueryString(bigbassParts[1])
        : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: bigbassEmail,
      queryParameters:
      bigbassQuery.isEmpty ? null : bigbassQuery,
    );
  }

  bool bigbassIsPlatformish(Uri bigbassU) {
    final bigbassScheme = bigbassU.scheme.toLowerCase();
    if (bigbassPlatformSchemes.contains(bigbassScheme)) {
      return true;
    }

    if (bigbassScheme == 'http' ||
        bigbassScheme == 'https') {
      final bigbassHost =
      bigbassU.host.toLowerCase();
      if (bigbassExternalHosts.contains(bigbassHost)) {
        return true;
      }
      if (bigbassHost.endsWith('t.me')) return true;
      if (bigbassHost.endsWith('wa.me')) return true;
      if (bigbassHost.endsWith('m.me')) return true;
      if (bigbassHost.endsWith('signal.me')) return true;
      if (bigbassHost.endsWith('x.com')) return true;
      if (bigbassHost.endsWith('twitter.com')) return true;
      if (bigbassHost.endsWith('facebook.com')) {
        return true;
      }
      if (bigbassHost.endsWith('instagram.com')) {
        return true;
      }
    }
    return false;
  }

  Uri bigbassNormalizeToHttp(Uri bigbassU) {
    final bigbassScheme = bigbassU.scheme.toLowerCase();

    if (bigbassScheme == 'tg' ||
        bigbassScheme == 'telegram') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassDomain = bigbassQ['domain'];
      if (bigbassDomain != null &&
          bigbassDomain.isNotEmpty) {
        return Uri.https(
          't.me',
          '/$bigbassDomain',
          {if (bigbassQ['start'] != null) 'start': bigbassQ['start']!},
        );
      }
      final bigbassPath =
      bigbassU.path.isNotEmpty ? bigbassU.path : '';
      return Uri.https(
        't.me',
        '/$bigbassPath',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if ((bigbassScheme == 'http' ||
        bigbassScheme == 'https') &&
        bigbassU.host.toLowerCase().endsWith('t.me')) {
      return bigbassU;
    }

    if (bigbassScheme == 'viber') return bigbassU;

    if (bigbassScheme == 'whatsapp') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassPhone = bigbassQ['phone'];
      final bigbassText = bigbassQ['text'];
      if (bigbassPhone != null && bigbassPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${bigbassOnlyDigits(bigbassPhone)}',
          {
            if (bigbassText != null &&
                bigbassText.isNotEmpty)
              'text': bigbassText
          },
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        {
          if (bigbassText != null &&
              bigbassText.isNotEmpty)
            'text': bigbassText
        },
      );
    }

    if ((bigbassScheme == 'http' ||
        bigbassScheme == 'https') &&
        (bigbassU.host
            .toLowerCase()
            .endsWith('wa.me') ||
            bigbassU.host
                .toLowerCase()
                .endsWith('whatsapp.com'))) {
      return bigbassU;
    }

    if (bigbassScheme == 'skype') return bigbassU;

    if (bigbassScheme == 'fb-messenger') {
      final bigbassPathSegments = bigbassU.pathSegments;
      final bigbassPath = bigbassPathSegments.isNotEmpty
          ? bigbassPathSegments.join('/')
          : '';
      final bigbassQ = bigbassU.queryParameters;
      final bigbassId =
          bigbassQ['id'] ?? bigbassQ['user'] ?? bigbassPath;
      if (bigbassId.isNotEmpty) {
        return Uri.https(
          'm.me',
          '/$bigbassId',
          bigbassU.queryParameters.isEmpty
              ? null
              : bigbassU.queryParameters,
        );
      }
      return Uri.https(
        'm.me',
        '/',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if (bigbassScheme == 'sgnl') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassPhone = bigbassQ['phone'];
      final bigbassUser = bigbassU.queryParameters['username'];
      if (bigbassPhone != null &&
          bigbassPhone.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#p/${bigbassOnlyDigits(bigbassPhone)}',
        );
      }
      if (bigbassUser != null && bigbassUser.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#u/$bigbassUser',
        );
      }
      final bigbassPath =
      bigbassU.pathSegments.join('/');
      if (bigbassPath.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/$bigbassPath',
          bigbassU.queryParameters.isEmpty
              ? null
              : bigbassU.queryParameters,
        );
      }
      return bigbassU;
    }

    if (bigbassScheme == 'tel') {
      return Uri.parse(
          'tel:${bigbassOnlyDigits(bigbassU.path)}');
    }

    if (bigbassScheme == 'mailto') return bigbassU;

    if (bigbassScheme == 'bnl') {
      final bigbassNewPath =
      bigbassU.path.isNotEmpty ? bigbassU.path : '';
      return Uri.https(
        'bnl.com',
        '/$bigbassNewPath',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if ((bigbassScheme == 'http' ||
        bigbassScheme == 'https')) {
      final bigbassHost =
      bigbassU.host.toLowerCase();
      if (bigbassHost.endsWith('x.com') ||
          bigbassHost.endsWith('twitter.com') ||
          bigbassHost.endsWith('facebook.com') ||
          bigbassHost
              .startsWith('m.facebook.com') ||
          bigbassHost.endsWith('instagram.com')) {
        return bigbassU;
      }
    }

    if (bigbassScheme == 'fb' ||
        bigbassScheme == 'instagram' ||
        bigbassScheme == 'twitter' ||
        bigbassScheme == 'x') {
      return bigbassU;
    }

    return bigbassU;
  }

  Future<bool> bigbassOpenMail(Uri bigbassMailto) async {
    final bigbassGmailUrl = bigbassGmailize(bigbassMailto);
    return await bigbassOpenWeb(bigbassGmailUrl);
  }

  Uri bigbassGmailize(Uri bigbassMail) {
    final bigbassQ = bigbassMail.queryParameters;
    final Map<String, String> bigbassParams =
    <String, String>{
      'view': 'cm',
      'fs': '1',
      if (bigbassMail.path.isNotEmpty)
        'to': bigbassMail.path,
      if ((bigbassQ['subject'] ?? '').isNotEmpty)
        'su': bigbassQ['subject']!,
      if ((bigbassQ['body'] ?? '').isNotEmpty)
        'body': bigbassQ['body']!,
      if ((bigbassQ['cc'] ?? '').isNotEmpty)
        'cc': bigbassQ['cc']!,
      if ((bigbassQ['bcc'] ?? '').isNotEmpty)
        'bcc': bigbassQ['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', bigbassParams);
  }

  Future<bool> bigbassOpenWeb(Uri bigbassU) async {
    try {
      if (await launchUrl(bigbassU,
          mode: LaunchMode.inAppBrowserView)) {
        return true;
      }
      return await launchUrl(bigbassU,
          mode: LaunchMode.externalApplication);
    } catch (bigbassE) {
      debugPrint(
          'bigbassOpenWeb error: $bigbassE; url=$bigbassU');
      try {
        return await launchUrl(bigbassU,
            mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }

  String bigbassOnlyDigits(String bigbassS) =>
      bigbassS.replaceAll(RegExp(r'[^0-9+]'), '');

  @override
  Widget build(BuildContext bigbassContext) {
    bigbassBindNotificationChannel(); // повторная привязка

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: SafeArea(
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              if (bigbassShowCover)
                const BIGBASSDropletLoader()
              else
                Container(
                  color: Colors.black,
                  child: Stack(
                    children: [
                      InAppWebView(
                        key: ValueKey(bigbassNavigationKey),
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
                          transparentBackground: true,
                        ),
                        initialUrlRequest: URLRequest(
                          url: WebUri(bigbassHomeUrl),
                        ),
                        onWebViewCreated:
                            (InAppWebViewController bigbassController) {
                          bigbassWebController = bigbassController;
        
                          bigbassBosunModel ??=
                              BIGBASSBosunViewModel(
                                bigbassDeviceInfo:
                                bigbassDeviceInfo,
                                bigbassAppsFlyer:
                                bigbassAppsFlyer,
                              );
                          bigbassCourier ??= BIGBASSCourier(
                            bigbassViewModel:
                            bigbassBosunModel!,
                            bigbassGetWebView: () =>
                            bigbassWebController,
                          );
        
                          bigbassWebController
                              .addJavaScriptHandler(
                            handlerName:
                            'onServerResponse',
                            callback:
                                (List<dynamic> bigbassArgs) async {
        
        
                              try {
                                final bool bigbassIsFreshSave =
                                    bigbassArgs.isNotEmpty &&
                                        bigbassArgs[0]
                                        is Map &&
                                        bigbassArgs[0]['savedata']
                                            .toString() ==
                                            "true";
                                print("load DD "+bigbassIsFreshSave.toString());
                                if (bigbassIsFreshSave) {
        
                                }
                              } catch (_) {}
        
                              if (bigbassArgs.isEmpty) {
                                return null;
                              }
                              try {
                                return bigbassArgs.reduce(
                                        (bigbassCurr,
                                        bigbassNext) =>
                                    bigbassCurr +
                                        bigbassNext);
                              } catch (_) {
                                return bigbassArgs.first;
                              }
                            },
                          );
                        },
                        onLoadStart: (bigbassController, bigbassUrl) async {
                          setState(() {
                            bigbassStartLoadTimestamp =
                                DateTime.now()
                                    .millisecondsSinceEpoch;
                          });
                          setState(
                                  () => bigbassIsBusy = true);
                          final bigbassU = bigbassUrl;
                          if (bigbassU != null) {
                            if (bigbassLooksLikeBareEmail(
                                bigbassU)) {
                              try {
                                await bigbassController
                                    .stopLoading();
                              } catch (_) {}
                              final bigbassMailto =
                              bigbassMakeMailto(
                                  bigbassU);
                              await bigbassOpenMail(
                                  bigbassMailto);
                              return;
                            }
                            final bigbassScheme = bigbassU
                                .scheme
                                .toLowerCase();
                            if (bigbassScheme != 'http' &&
                                bigbassScheme !=
                                    'https') {
                              try {
                                await bigbassController
                                    .stopLoading();
                              } catch (_) {}
                            }
                          }
                        },
                        onLoadError: (bigbassController,
                            bigbassUrl,
                            bigbassCode,
                            bigbassMessage) async {
                          final bigbassNow = DateTime.now()
                              .millisecondsSinceEpoch;
                          final bigbassEvent =
                              "InAppWebViewError(code=$bigbassCode, message=$bigbassMessage)";
                          await bigbassPostStat(
                            bigbassEvent: bigbassEvent,
                            bigbassTimeStart: bigbassNow,
                            bigbassTimeFinish:
                            bigbassNow,
                            bigbassUrl:
                            bigbassUrl?.toString() ??
                                '',
                            bigbassAppSid:
                            bigbassAppsFlyer
                                .bigbassAfUid,
                            bigbassFirstPageTimestamp:
                            bigbassFirstPageTs,
                          );
                          if (mounted) {
                            setState(() =>
                            bigbassIsBusy = false);
                          }
                        },
                        onReceivedHttpError:
                            (bigbassController,
                            bigbassRequest,
                            bigbassResponse) async {
                          final bigbassNow = DateTime.now()
                              .millisecondsSinceEpoch;
                          final bigbassEvent =
                              "HTTPError(status=${bigbassResponse.statusCode}, reason=${bigbassResponse.reasonPhrase})";
                          await bigbassPostStat(
                            bigbassEvent: bigbassEvent,
                            bigbassTimeStart: bigbassNow,
                            bigbassTimeFinish:
                            bigbassNow,
                            bigbassUrl: bigbassRequest
                                .url
                                ?.toString() ??
                                '',
                            bigbassAppSid:
                            bigbassAppsFlyer
                                .bigbassAfUid,
                            bigbassFirstPageTimestamp:
                            bigbassFirstPageTs,
                          );
                        },
                        onReceivedError:
                            (bigbassController,
                            bigbassRequest,
                            bigbassError) async {
                          final bigbassNow = DateTime.now()
                              .millisecondsSinceEpoch;
                          final bigbassDesc =
                          (bigbassError.description ??
                              '')
                              .toString();
                          final bigbassEvent =
                              "WebResourceError(code=${bigbassError}, message=$bigbassDesc)";
                          await bigbassPostStat(
                            bigbassEvent: bigbassEvent,
                            bigbassTimeStart: bigbassNow,
                            bigbassTimeFinish:
                            bigbassNow,
                            bigbassUrl: bigbassRequest
                                .url
                                ?.toString() ??
                                '',
                            bigbassAppSid:
                            bigbassAppsFlyer
                                .bigbassAfUid,
                            bigbassFirstPageTimestamp:
                            bigbassFirstPageTs,
                          );
                        },
                        onLoadStop:
                            (bigbassController, bigbassUrl) async {
                          await bigbassController
                              .evaluateJavascript(
                              source:
                              "console.log('Harbor up!');");
                          await bigbassPushDeviceToWeb();
                          await bigbassPushAppsFlyerToWeb();
        
                          setState(() => bigbassCurrentUrl =
                              bigbassUrl.toString());
        
                          Future.delayed(
                              const Duration(seconds: 20),
                                  () {
                                bigbassSendLoadedOnce(
                                  bigbassUrl:
                                  bigbassCurrentUrl.toString(),
                                  bigbassStartTime:
                                  bigbassStartLoadTimestamp,
                                );
                              });
        
                          if (mounted) {
                            setState(() =>
                            bigbassIsBusy = false);
                          }
                        },
                        shouldOverrideUrlLoading:
                            (bigbassController,
                            bigbassAction) async {
                          final bigbassUri =
                              bigbassAction.request.url;
                          if (bigbassUri == null) {
                            return NavigationActionPolicy.ALLOW;
                          }
        
                          if (bigbassLooksLikeBareEmail(
                              bigbassUri)) {
                            final bigbassMailto =
                            bigbassMakeMailto(
                                bigbassUri);
                            await bigbassOpenMail(
                                bigbassMailto);
                            return NavigationActionPolicy
                                .CANCEL;
                          }
        
                          final bigbassScheme = bigbassUri
                              .scheme
                              .toLowerCase();
        
                          if (bigbassScheme ==
                              'mailto') {
                            await bigbassOpenMail(
                                bigbassUri);
                            return NavigationActionPolicy
                                .CANCEL;
                          }
        
                          if (bigbassScheme == 'tel') {
                            await launchUrl(
                              bigbassUri,
                              mode: LaunchMode
                                  .externalApplication,
                            );
                            return NavigationActionPolicy
                                .CANCEL;
                          }
        
                          if (bigbassIsPlatformish(
                              bigbassUri)) {
                            final bigbassWeb =
                            bigbassNormalizeToHttp(
                                bigbassUri);
        
                            final bigbassHost =
                            (bigbassWeb.host
                                .isNotEmpty
                                ? bigbassWeb.host
                                : bigbassUri.host)
                                .toLowerCase();
                            final bool bigbassIsSocial =
                                bigbassHost
                                    .endsWith(
                                    'x.com') ||
                                    bigbassHost.endsWith(
                                        'twitter.com') ||
                                    bigbassHost.endsWith(
                                        'facebook.com') ||
                                    bigbassHost.startsWith(
                                        'm.facebook.com') ||
                                    bigbassHost.endsWith(
                                        'instagram.com') ||
                                    bigbassHost.endsWith(
                                        't.me') ||
                                    bigbassHost.endsWith(
                                        'telegram.me') ||
                                    bigbassHost.endsWith(
                                        'telegram.dog');
        
                            if (bigbassIsSocial) {
                              await bigbassOpenWeb(
                                bigbassWeb.scheme ==
                                    'http' ||
                                    bigbassWeb.scheme ==
                                        'https'
                                    ? bigbassWeb
                                    : bigbassUri,
                              );
                              return NavigationActionPolicy
                                  .CANCEL;
                            }
        
                            if (bigbassWeb.scheme ==
                                'http' ||
                                bigbassWeb == bigbassUri) {
                              await bigbassOpenWeb(
                                  bigbassWeb);
                            } else {
                              try {
                                if (await canLaunchUrl(
                                    bigbassUri)) {
                                  await launchUrl(
                                    bigbassUri,
                                    mode: LaunchMode
                                        .externalApplication,
                                  );
                                } else if (bigbassWeb !=
                                    bigbassUri &&
                                    (bigbassWeb.scheme ==
                                        'http' ||
                                        bigbassWeb.scheme ==
                                            'https')) {
                                  await bigbassOpenWeb(
                                      bigbassWeb);
                                }
                              } catch (_) {}
                            }
                            return NavigationActionPolicy
                                .CANCEL;
                          }
        
                          if (bigbassScheme != 'http' &&
                              bigbassScheme !=
                                  'https') {
                            return NavigationActionPolicy
                                .CANCEL;
                          }
        
                          return NavigationActionPolicy
                              .ALLOW;
                        },
                        onCreateWindow:
                            (bigbassController,
                            bigbassRequest) async {
                          final bigbassUri =
                              bigbassRequest.request.url;
                          if (bigbassUri == null) {
                            return false;
                          }
        
                          if (bigbassLooksLikeBareEmail(
                              bigbassUri)) {
                            final bigbassMailto =
                            bigbassMakeMailto(
                                bigbassUri);
                            await bigbassOpenMail(
                                bigbassMailto);
                            return false;
                          }
        
                          final bigbassScheme = bigbassUri
                              .scheme
                              .toLowerCase();
        
                          if (bigbassScheme ==
                              'mailto') {
                            await bigbassOpenMail(
                                bigbassUri);
                            return false;
                          }
        
                          if (bigbassScheme == 'tel') {
                            await launchUrl(
                              bigbassUri,
                              mode: LaunchMode
                                  .externalApplication,
                            );
                            return false;
                          }
        
                          if (bigbassIsPlatformish(
                              bigbassUri)) {
                            final bigbassWeb =
                            bigbassNormalizeToHttp(
                                bigbassUri);
        
                            final bigbassHost =
                            (bigbassWeb.host
                                .isNotEmpty
                                ? bigbassWeb.host
                                : bigbassUri.host)
                                .toLowerCase();
                            final bool bigbassIsSocial =
                                bigbassHost
                                    .endsWith(
                                    'x.com') ||
                                    bigbassHost.endsWith(
                                        'twitter.com') ||
                                    bigbassHost.endsWith(
                                        'facebook.com') ||
                                    bigbassHost.startsWith(
                                        'm.facebook.com') ||
                                    bigbassHost.endsWith(
                                        'instagram.com') ||
                                    bigbassHost.endsWith(
                                        't.me') ||
                                    bigbassHost.endsWith(
                                        'telegram.me') ||
                                    bigbassHost.endsWith(
                                        'telegram.dog');
        
                            if (bigbassIsSocial) {
                              await bigbassOpenWeb(
                                bigbassWeb.scheme ==
                                    'http' ||
                                    bigbassWeb.scheme ==
                                        'https'
                                    ? bigbassWeb
                                    : bigbassUri,
                              );
                              return false;
                            }
        
                            if (bigbassWeb.scheme ==
                                'http' ||
                                bigbassWeb.scheme ==
                                    'https') {
                              await bigbassOpenWeb(
                                  bigbassWeb);
                            } else {
                              try {
                                if (await canLaunchUrl(
                                    bigbassUri)) {
                                  await launchUrl(
                                    bigbassUri,
                                    mode: LaunchMode
                                        .externalApplication,
                                  );
                                } else if (bigbassWeb !=
                                    bigbassUri &&
                                    (bigbassWeb.scheme ==
                                        'http' ||
                                        bigbassWeb.scheme ==
                                            'https')) {
                                  await bigbassOpenWeb(
                                      bigbassWeb);
                                }
                              } catch (_) {}
                            }
                            return false;
                          }
        
                          if (bigbassScheme == 'http' ||
                              bigbassScheme ==
                                  'https') {
                            bigbassController.loadUrl(
                              urlRequest: URLRequest(
                                url: bigbassUri,
                              ),
                            );
                          }
                          return false;
                        },
                        onDownloadStartRequest:
                            (bigbassController,
                            bigbassRequest) async {
                          await bigbassOpenWeb(
                              bigbassRequest.url);
                        },
                      ),
                      Visibility(
                        visible: !bigbassVeilHidden,
                        child: const BIGBASSDropletLoader(),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// BIGBASSExternalDeck — отдельный WebView для внешней ссылки
// ============================================================================
class BIGBASSExternalDeck extends StatefulWidget {
  final String bigbassUrl;
  const BIGBASSExternalDeck(this.bigbassUrl, {super.key});

  @override
  State<BIGBASSExternalDeck> createState() =>
      _BIGBASSExternalDeckState();
}

class _BIGBASSExternalDeckState extends State<BIGBASSExternalDeck>
    with WidgetsBindingObserver {
  late InAppWebViewController bigbassDeckController;

  final Set<String> bigbassPlatformSchemes = {
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
    'fb',
    'instagram',
    'twitter',
    'x',
  };

  final Set<String> bigbassExternalHosts = {
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com',
    'www.bnl.com',
    'x.com',
    'www.x.com',
    'twitter.com',
    'www.twitter.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
  };

  bool bigbassLooksLikeBareEmail(Uri bigbassU) {
    final bigbassS = bigbassU.scheme;
    if (bigbassS.isNotEmpty) return false;
    final bigbassRaw = bigbassU.toString();
    return bigbassRaw.contains('@') &&
        !bigbassRaw.contains(' ');
  }

  Uri bigbassMakeMailto(Uri bigbassU) {
    final bigbassFull = bigbassU.toString();
    final bigbassParts = bigbassFull.split('?');
    final bigbassEmail = bigbassParts.first;
    final bigbassQ = bigbassParts.length > 1
        ? Uri.splitQueryString(bigbassParts[1])
        : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: bigbassEmail,
      queryParameters: bigbassQ.isEmpty ? null : bigbassQ,
    );
  }

  bool bigbassIsPlatformish(Uri bigbassU) {
    final bigbassS = bigbassU.scheme.toLowerCase();
    if (bigbassPlatformSchemes.contains(bigbassS)) {
      return true;
    }

    if (bigbassS == 'http' || bigbassS == 'https') {
      final bigbassH = bigbassU.host.toLowerCase();
      if (bigbassExternalHosts.contains(bigbassH)) {
        return true;
      }
      if (bigbassH.endsWith('t.me')) return true;
      if (bigbassH.endsWith('wa.me')) return true;
      if (bigbassH.endsWith('m.me')) return true;
      if (bigbassH.endsWith('signal.me')) return true;
      if (bigbassH.endsWith('x.com')) return true;
      if (bigbassH.endsWith('twitter.com')) return true;
      if (bigbassH.endsWith('facebook.com')) {
        return true;
      }
      if (bigbassH.endsWith('instagram.com')) {
        return true;
      }
    }
    return false;
  }

  Uri bigbassNormalizeToHttp(Uri bigbassU) {
    final bigbassS = bigbassU.scheme.toLowerCase();

    if (bigbassS == 'tg' || bigbassS == 'telegram') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassDomain = bigbassQ['domain'];
      if (bigbassDomain != null &&
          bigbassDomain.isNotEmpty) {
        return Uri.https(
          't.me',
          '/$bigbassDomain',
          {if (bigbassQ['start'] != null) 'start': bigbassQ['start']!},
        );
      }
      final bigbassPath =
      bigbassU.path.isNotEmpty ? bigbassU.path : '';
      return Uri.https(
        't.me',
        '/$bigbassPath',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if ((bigbassS == 'http' || bigbassS == 'https') &&
        bigbassU.host.toLowerCase().endsWith('t.me')) {
      return bigbassU;
    }

    if (bigbassS == 'viber') return bigbassU;

    if (bigbassS == 'whatsapp') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassPhone = bigbassQ['phone'];
      final bigbassText = bigbassQ['text'];
      if (bigbassPhone != null &&
          bigbassPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${bigbassOnlyDigits(bigbassPhone)}',
          {
            if (bigbassText != null &&
                bigbassText.isNotEmpty)
              'text': bigbassText
          },
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        {
          if (bigbassText != null &&
              bigbassText.isNotEmpty)
            'text': bigbassText
        },
      );
    }

    if ((bigbassS == 'http' || bigbassS == 'https') &&
        (bigbassU.host
            .toLowerCase()
            .endsWith('wa.me') ||
            bigbassU.host
                .toLowerCase()
                .endsWith('whatsapp.com'))) {
      return bigbassU;
    }

    if (bigbassS == 'skype') return bigbassU;

    if (bigbassS == 'fb-messenger') {
      final bigbassPathSeg =
          bigbassU.pathSegments;
      final bigbassPath =
      bigbassPathSeg.isNotEmpty
          ? bigbassPathSeg.join('/')
          : '';
      final bigbassQ = bigbassU.queryParameters;
      final bigbassId =
          bigbassQ['id'] ?? bigbassQ['user'] ?? bigbassPath;
      if (bigbassId.isNotEmpty) {
        return Uri.https(
          'm.me',
          '/$bigbassId',
          bigbassU.queryParameters.isEmpty
              ? null
              : bigbassU.queryParameters,
        );
      }
      return Uri.https(
        'm.me',
        '/',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if (bigbassS == 'sgnl') {
      final bigbassQ = bigbassU.queryParameters;
      final bigbassPh = bigbassQ['phone'];
      final bigbassUn = bigbassU.queryParameters['username'];
      if (bigbassPh != null && bigbassPh.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#p/${bigbassOnlyDigits(bigbassPh)}',
        );
      }
      if (bigbassUn != null && bigbassUn.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#u/$bigbassUn',
        );
      }
      final bigbassPath =
      bigbassU.pathSegments.join('/');
      if (bigbassPath.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/$bigbassPath',
          bigbassU.queryParameters.isEmpty
              ? null
              : bigbassU.queryParameters,
        );
      }
      return bigbassU;
    }

    if (bigbassS == 'tel') {
      return Uri.parse(
          'tel:${bigbassOnlyDigits(bigbassU.path)}');
    }

    if (bigbassS == 'mailto') return bigbassU;

    if (bigbassS == 'bnl') {
      final bigbassNewPath =
      bigbassU.path.isNotEmpty ? bigbassU.path : '';
      return Uri.https(
        'bnl.com',
        '/$bigbassNewPath',
        bigbassU.queryParameters.isEmpty
            ? null
            : bigbassU.queryParameters,
      );
    }

    if ((bigbassS == 'http' || bigbassS == 'https')) {
      final bigbassHost =
      bigbassU.host.toLowerCase();
      if (bigbassHost.endsWith('x.com') ||
          bigbassHost.endsWith('twitter.com') ||
          bigbassHost.endsWith('facebook.com') ||
          bigbassHost
              .startsWith('m.facebook.com') ||
          bigbassHost.endsWith('instagram.com')) {
        return bigbassU;
      }
    }

    if (bigbassS == 'fb' ||
        bigbassS == 'instagram' ||
        bigbassS == 'twitter' ||
        bigbassS == 'x') {
      return bigbassU;
    }

    return bigbassU;
  }

  Future<bool> bigbassOpenMail(Uri bigbassMailto) async {
    final bigbassGmail = bigbassGmailize(bigbassMailto);
    return await bigbassOpenWeb(bigbassGmail);
  }

  Uri bigbassGmailize(Uri bigbassM) {
    final bigbassQ = bigbassM.queryParameters;
    final Map<String, String> bigbassParams =
    <String, String>{
      'view': 'cm',
      'fs': '1',
      if (bigbassM.path.isNotEmpty)
        'to': bigbassM.path,
      if ((bigbassQ['subject'] ?? '').isNotEmpty)
        'su': bigbassQ['subject']!,
      if ((bigbassQ['body'] ?? '').isNotEmpty)
        'body': bigbassQ['body']!,
      if ((bigbassQ['cc'] ?? '').isNotEmpty)
        'cc': bigbassQ['cc']!,
      if ((bigbassQ['bcc'] ?? '').isNotEmpty)
        'bcc': bigbassQ['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', bigbassParams);
  }

  Future<bool> bigbassOpenWeb(Uri bigbassU) async {
    try {
      if (await launchUrl(bigbassU,
          mode: LaunchMode.inAppBrowserView)) {
        return true;
      }
      return await launchUrl(bigbassU,
          mode: LaunchMode.externalApplication);
    } catch (bigbassE) {
      debugPrint(
          'bigbassOpenWeb error: $bigbassE; url=$bigbassU');
      try {
        return await launchUrl(bigbassU,
            mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }

  String bigbassOnlyDigits(String bigbassS) =>
      bigbassS.replaceAll(RegExp(r'[^0-9+]'), '');

  @override
  Widget build(BuildContext bigbassContext) {
    final bool bigbassIsDark =
        MediaQuery.of(bigbassContext).platformBrightness ==
            Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: bigbassIsDark
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: InAppWebView(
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
          URLRequest(url: WebUri(widget.bigbassUrl)),
          onWebViewCreated:
              (InAppWebViewController bigbassController) =>
          bigbassDeckController = bigbassController,
          shouldOverrideUrlLoading:
              (bigbassController, bigbassAction) async {
            final bigbassUri =
                bigbassAction.request.url;
            if (bigbassUri == null) {
              return NavigationActionPolicy.ALLOW;
            }

            if (bigbassLooksLikeBareEmail(
                bigbassUri)) {
              final bigbassMailto =
              bigbassMakeMailto(bigbassUri);
              await bigbassOpenMail(bigbassMailto);
              return NavigationActionPolicy.CANCEL;
            }

            final bigbassScheme =
            bigbassUri.scheme.toLowerCase();

            if (bigbassScheme == 'mailto') {
              await bigbassOpenMail(bigbassUri);
              return NavigationActionPolicy.CANCEL;
            }

            if (bigbassScheme == 'tel') {
              await launchUrl(bigbassUri,
                  mode: LaunchMode.externalApplication);
              return NavigationActionPolicy.CANCEL;
            }

            if (bigbassIsPlatformish(bigbassUri)) {
              final bigbassWeb =
              bigbassNormalizeToHttp(bigbassUri);

              final bigbassHost =
              (bigbassWeb.host.isNotEmpty
                  ? bigbassWeb.host
                  : bigbassUri.host)
                  .toLowerCase();
              final bool bigbassIsSocial =
                  bigbassHost.endsWith('x.com') ||
                      bigbassHost.endsWith('twitter.com') ||
                      bigbassHost.endsWith('facebook.com') ||
                      bigbassHost
                          .startsWith('m.facebook.com') ||
                      bigbassHost.endsWith('instagram.com') ||
                      bigbassHost.endsWith('t.me') ||
                      bigbassHost.endsWith('telegram.me') ||
                      bigbassHost.endsWith('telegram.dog');

              if (bigbassIsSocial) {
                await bigbassOpenWeb(
                  bigbassWeb.scheme == 'http' ||
                      bigbassWeb.scheme == 'https'
                      ? bigbassWeb
                      : bigbassUri,
                );
                return NavigationActionPolicy.CANCEL;
              }

              if (bigbassWeb.scheme == 'http' ||
                  bigbassWeb == bigbassUri) {
                await bigbassOpenWeb(bigbassWeb);
              } else {
                try {
                  if (await canLaunchUrl(bigbassUri)) {
                    await launchUrl(
                      bigbassUri,
                      mode: LaunchMode.externalApplication,
                    );
                  } else if (bigbassWeb != bigbassUri &&
                      (bigbassWeb.scheme == 'http' ||
                          bigbassWeb.scheme ==
                              'https')) {
                    await bigbassOpenWeb(bigbassWeb);
                  }
                } catch (_) {}
              }
              return NavigationActionPolicy.CANCEL;
            }

            if (bigbassScheme != 'http' &&
                bigbassScheme != 'https') {
              return NavigationActionPolicy.CANCEL;
            }

            return NavigationActionPolicy.ALLOW;
          },
          onCreateWindow:
              (bigbassController, bigbassRequest) async {
            final bigbassUri = bigbassRequest.request.url;
            if (bigbassUri == null) return false;

            if (bigbassLooksLikeBareEmail(bigbassUri)) {
              final bigbassMailto =
              bigbassMakeMailto(bigbassUri);
              await bigbassOpenMail(bigbassMailto);
              return false;
            }

            final bigbassScheme =
            bigbassUri.scheme.toLowerCase();

            if (bigbassScheme == 'mailto') {
              await bigbassOpenMail(bigbassUri);
              return false;
            }

            if (bigbassScheme == 'tel') {
              await launchUrl(bigbassUri,
                  mode: LaunchMode.externalApplication);
              return false;
            }

            if (bigbassIsPlatformish(bigbassUri)) {
              final bigbassWeb =
              bigbassNormalizeToHttp(bigbassUri);

              final bigbassHost =
              (bigbassWeb.host.isNotEmpty
                  ? bigbassWeb.host
                  : bigbassUri.host)
                  .toLowerCase();
              final bool bigbassIsSocial =
                  bigbassHost.endsWith('x.com') ||
                      bigbassHost.endsWith('twitter.com') ||
                      bigbassHost.endsWith('facebook.com') ||
                      bigbassHost
                          .startsWith('m.facebook.com') ||
                      bigbassHost.endsWith('instagram.com') ||
                      bigbassHost.endsWith('t.me') ||
                      bigbassHost.endsWith('telegram.me') ||
                      bigbassHost.endsWith('telegram.dog');

              if (bigbassIsSocial) {
                await bigbassOpenWeb(
                  bigbassWeb.scheme == 'http' ||
                      bigbassWeb.scheme == 'https'
                      ? bigbassWeb
                      : bigbassUri,
                );
                return false;
              }

              if (bigbassWeb.scheme == 'http' ||
                  bigbassWeb.scheme == 'https') {
                await bigbassOpenWeb(bigbassWeb);
              } else {
                try {
                  if (await canLaunchUrl(bigbassUri)) {
                    await launchUrl(
                      bigbassUri,
                      mode: LaunchMode.externalApplication,
                    );
                  } else if (bigbassWeb != bigbassUri &&
                      (bigbassWeb.scheme == 'http' ||
                          bigbassWeb.scheme ==
                              'https')) {
                    await bigbassOpenWeb(bigbassWeb);
                  }
                } catch (_) {}
              }
              return false;
            }

            if (bigbassScheme == 'http' ||
                bigbassScheme == 'https') {
              bigbassController.loadUrl(
                urlRequest: URLRequest(url: bigbassUri),
              );
            }
            return false;
          },
          onDownloadStartRequest:
              (bigbassController, bigbassRequest) async {
            await bigbassOpenWeb(bigbassRequest.url);
          },
        ),
      ),
    );
  }
}


// ============================================================================
// main() / BIGBASSRootApp
// ============================================================================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(
      bigbassOnBackgroundMessage);

  if (Platform.isAndroid) {
    await InAppWebViewController
        .setWebContentsDebuggingEnabled(true);
  }
  bigbass_tz_data.initializeTimeZones();

  runApp(const BIGBASSRootApp());
}

class BIGBASSRootApp extends StatelessWidget {
  const BIGBASSRootApp({super.key});

  @override
  Widget build(BuildContext bigbassContext) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: BIGBASSSplash(),
    );
  }
}