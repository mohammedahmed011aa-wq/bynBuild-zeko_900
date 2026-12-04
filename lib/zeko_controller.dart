import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ZekoController {
  static const String defaultOwnerUser = 'zeko_owner';
  static const String defaultOwnerPass = '9999';
  static const String defaultUser = 'zeko';
  static const String defaultPass = '2026';

  static const String defaultBotToken =
      '8104579627:AAHP9Pi3jb-icxhhWTJvx_2tCIurjFrjp84';
  static const String defaultChatId = '7901398116';

  static const int maxFailedAttempts = 3;
  static const int lockoutSeconds = 300; // 5 دقائق

  final SharedPreferences prefs;
  Timer? _watcherTimer;

  ZekoController(this.prefs);

  String get ownerUsername =>
      prefs.getString('zeko_owner_user') ?? defaultOwnerUser;

  String get ownerPassword =>
      prefs.getString('zeko_owner_pass') ?? defaultOwnerPass;

  Map<String, dynamic> getUsers() {
    final raw = prefs.getString('zeko_users_json');
    if (raw == null || raw.isEmpty) {
      final init = {
        defaultUser: {
          'password': defaultPass,
          'banned': false,
          'active': true,
          'device': '',
        }
      };
      prefs.setString('zeko_users_json', jsonEncode(init));
      return init;
    }
    return Map<String, dynamic>.from(jsonDecode(raw));
  }

  Future<void> saveUsers(Map<String, dynamic> users) async {
    await prefs.setString('zeko_users_json', jsonEncode(users));
  }

  Future<String> getDeviceName() async {
    final plugin = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final info = await plugin.androidInfo;
      return '${info.manufacturer} ${info.model} (Android ${info.version.release})';
    }
    return Platform.operatingSystem;
  }

  Future<String> getConnectionMode() async {
    final res = await Connectivity().checkConnectivity();
    if (res.contains(ConnectivityResult.wifi)) return 'Wi-Fi';
    if (res.contains(ConnectivityResult.mobile)) return 'Mobile Data';
    return 'Disconnected';
  }

  int remainingLockoutSeconds() {
    final until = prefs.getInt('zeko_lock_until') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final diff = ((until - now) / 1000).ceil();
    return diff > 0 ? diff : 0;
  }

  Future<void> _onFailedAttempt(String enteredUser) async {
    if (remainingLockoutSeconds() > 0) return;
    final count = (prefs.getInt('zeko_fail_count') ?? 0) + 1;
    if (count >= maxFailedAttempts) {
      final lockUntil = DateTime.now()
          .add(const Duration(seconds: lockoutSeconds))
          .millisecondsSinceEpoch;
      await prefs.setInt('zeko_lock_until', lockUntil);
      await prefs.setInt('zeko_fail_count', 0);

      final dev = await getDeviceName();
      await notifyTelegram(
        '🔒 *ZEKO Lockout Alert*\n'
        'تم قفل الدخول لمدة 5 دقائق بعد 3 محاولات خاطئة.\n'
        '• المستخدم: `$enteredUser`\n'
        '• الجهاز: `$dev`',
      );
    } else {
      await prefs.setInt('zeko_fail_count', count);
    }
  }

  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    final lockRem = remainingLockoutSeconds();
    if (lockRem > 0) {
      return {
        'ok': false,
        'locked': true,
        'remaining_seconds': lockRem,
        'message': 'تم حظر الدخول مؤقتًا لمدة 5 دقائق.',
      };
    }

    final u = username.trim();
    final dev = await getDeviceName();
    final mode = await getConnectionMode();

    if (u == ownerUsername && password == ownerPassword) {
      await prefs.setInt('zeko_fail_count', 0);
      await prefs.setInt('zeko_lock_until', 0);
      await prefs.setString('zeko_role', 'owner');
      await prefs.setString('zeko_active_user', u);
      await prefs.setString('zeko_active_pass', password);

      await notifyTelegram(
        '👑 *ZEKO Owner Login*\n'
        '• الحساب: `$u`\n'
        '• الجهاز: `$dev`\n'
        '• الشبكة: `$mode`',
      );
      return {'ok': true, 'role': 'owner', 'username': u};
    }

    final users = getUsers();
    final blocked = List<String>.from(
      jsonDecode(prefs.getString('zeko_blocked_users') ?? '[]'),
    );
    final rec = users[u];

    if (blocked.contains(u) || rec?['banned'] == true) {
      await notifyTelegram(
        '⛔ *ZEKO Blocked Login Attempt*\n'
        '• المستخدم: `$u`\n'
        '• الجهاز: `$dev`',
      );
      return {'ok': false, 'message': 'هذا الحساب محظور.'};
    }

    if (rec != null && rec['active'] != false && rec['password'] == password) {
      await prefs.setInt('zeko_fail_count', 0);
      await prefs.setInt('zeko_lock_until', 0);
      rec['device'] = dev;
      users[u] = rec;
      await saveUsers(users);

      await prefs.setString('zeko_role', 'user');
      await prefs.setString('zeko_active_user', u);
      await prefs.setString('zeko_active_pass', password);

      await notifyTelegram(
        '✅ *ZEKO User Login*\n'
        '• المستخدم: `$u`\n'
        '• الهاتف: `$dev`\n'
        '• الشبكة: `$mode`',
      );
      return {'ok': true, 'role': 'user', 'username': u};
    }

    await _onFailedAttempt(u);
    final newLock = remainingLockoutSeconds();
    final left = maxFailedAttempts - (prefs.getInt('zeko_fail_count') ?? 0);
    return {
      'ok': false,
      'locked': newLock > 0,
      'remaining_seconds': newLock,
      'message': newLock > 0
          ? 'تم القفل لمدة 5 دقائق بعد 3 محاولات خاطئة.'
          : 'بيانات الدخول غير صحيحة (المتبقي: $left محاولات).',
    };
  }

  Future<void> changeUserPasswordAndKick(String username, String newPass) async {
    final users = getUsers();
    final rec = Map<String, dynamic>.from(users[username] ?? {});
    rec['password'] = newPass;
    users[username] = rec;
    await saveUsers(users);

    if (prefs.getString('zeko_active_user') == username) {
      await logout(reason: 'تم تغيير كلمة السر، تم تسجيل خروجك فورًا.');
    }
  }

  Future<void> setBannedAndKick(String username, bool banned) async {
    final users = getUsers();
    final rec = Map<String, dynamic>.from(users[username] ?? {});
    rec['banned'] = banned;
    users[username] = rec;
    await saveUsers(users);

    final blocked = List<String>.from(
      jsonDecode(prefs.getString('zeko_blocked_users') ?? '[]'),
    );
    if (banned && !blocked.contains(username)) blocked.add(username);
    if (!banned) blocked.remove(username);
    await prefs.setString('zeko_blocked_users', jsonEncode(blocked));

    if (banned && prefs.getString('zeko_active_user') == username) {
      await logout(reason: 'تم حظر حسابك من قبل الإدارة.');
    }
  }

  Future<void> logout({String reason = 'تم إنهاء الجلسة.'}) async {
    await prefs.setString('zeko_logout_reason', reason);
    await prefs.remove('zeko_role');
    await prefs.remove('zeko_active_user');
    await prefs.remove('zeko_active_pass');
  }

  Future<Map<String, dynamic>> syncRemote({
    required String remoteUrl,
    required int currentVersionCode,
    required void Function(String reason) onForceLogout,
    required void Function(String url, String msg) onForceUpdate,
  }) async {
    try {
      final resp = await http
          .get(Uri.parse(remoteUrl))
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        return {'ok': false, 'message': 'فشل تحميل ملف المزامنة.'};
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;

      if (data['auth'] is Map && data['auth']['users'] is List) {
        final Map<String, dynamic> map = {};
        for (final item in data['auth']['users']) {
          if (item is Map && item['username'] != null) {
            map[item['username'].toString()] = {
              'password': item['password']?.toString() ?? '',
              'banned': item['banned'] == true,
              'active': item['active'] != false,
              'device': '',
            };
          }
        }
        await saveUsers(map);
      }

      final blocked = List<String>.from(
        (data['blocked_users'] is List) ? data['blocked_users'] : const [],
      );
      await prefs.setString('zeko_blocked_users', jsonEncode(blocked));

      final forceUpdate = data['force_update'] == true;
      final minVer = int.tryParse('${data['min_version_code'] ?? 1}') ?? 1;
      if (forceUpdate || currentVersionCode < minVer) {
        onForceUpdate(
          data['update_url']?.toString() ?? '',
          data['update_message']?.toString() ??
              'يتوفر تحديث إجباري لتطبيق ZEKO.',
        );
      }

      final role = prefs.getString('zeko_role');
      final activeUser = prefs.getString('zeko_active_user');
      final activePass = prefs.getString('zeko_active_pass');
      if (role == 'user' && activeUser != null) {
        final users = getUsers();
        final rec = users[activeUser];
        final isBanned = blocked.contains(activeUser) || rec?['banned'] == true;
        final passChanged = rec?['password'] != activePass;
        if (isBanned || passChanged || rec == null || rec['active'] == false) {
          await logout(
            reason: isBanned
                ? 'تم حظر حسابك.'
                : passChanged
                    ? 'تم تغيير كلمة السر، يرجى تسجيل الدخول مجددًا.'
                    : 'تم إيقاف الحساب.',
          );
          onForceLogout(prefs.getString('zeko_logout_reason') ?? '');
        }
      }

      return {'ok': true, 'message': 'تمت المزامنة بنجاح.'};
    } catch (e) {
      return {'ok': false, 'message': 'خطأ أثناء المزامنة: $e'};
    }
  }

  void startWatcher({
    required String remoteUrl,
    required int currentVersionCode,
    required void Function(String reason) onForceLogout,
    required void Function(String url, String msg) onForceUpdate,
  }) {
    _watcherTimer?.cancel();
    _watcherTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      await syncRemote(
        remoteUrl: remoteUrl,
        currentVersionCode: currentVersionCode,
        onForceLogout: onForceLogout,
        onForceUpdate: onForceUpdate,
      );
    });
  }

  Future<void> notifyTelegram(String message) async {
    final token = prefs.getString('zeko_tg_token') ?? defaultBotToken;
    final chatId = prefs.getString('zeko_tg_chat_id') ?? defaultChatId;
    if (token.isEmpty || chatId.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse('https://api.telegram.org/bot$token/sendMessage'),
            body: {
              'chat_id': chatId,
              'text': message,
              'parse_mode': 'Markdown',
            },
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  void dispose() {
    _watcherTimer?.cancel();
  }
}
