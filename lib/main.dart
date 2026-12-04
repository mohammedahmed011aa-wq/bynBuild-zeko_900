import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'zeko_controller.dart';

const Color kNavyBg = Color(0xFF071124);
const Color kNavyCard = Color(0xFF0E1D38);
const Color kGoldAccent = Color(0xFFF5B700);
const Color kGoldSoft = Color(0xFFFFD447);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(ZekoApp(prefs: prefs));
}

class ZekoApp extends StatelessWidget {
  final SharedPreferences prefs;
  const ZekoApp({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZEKO',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kNavyBg,
        primaryColor: kGoldAccent,
        colorScheme: const ColorScheme.dark(
          primary: kGoldAccent,
          secondary: kGoldSoft,
          surface: kNavyCard,
        ),
      ),
      home: ZekoHomeScreen(prefs: prefs),
    );
  }
}

class ZekoHomeScreen extends StatefulWidget {
  final SharedPreferences prefs;
  const ZekoHomeScreen({super.key, required this.prefs});

  @override
  State<ZekoHomeScreen> createState() => _ZekoHomeScreenState();
}

class _ZekoHomeScreenState extends State<ZekoHomeScreen> {
  late final ZekoController controller;
  List<dynamic> servers = [];
  List<dynamic> networks = [];
  int selectedServerIdx = 0;
  int selectedNetworkIdx = 0;
  bool isConnected = false;
  int elapsedSeconds = 0;
  Timer? _sessionTimer;
  Timer? _speedTimer;
  final List<FlSpot> speedSpots = [const FlSpot(0, 0)];
  double _tick = 0;

  @override
  void initState() {
    super.initState();
    controller = ZekoController(widget.prefs);
    _loadBundledConfig();
  }

  Future<void> _loadBundledConfig() async {
    try {
      final raw = await rootBundle.loadString('zeko_servers_networks.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        servers = List<dynamic>.from(decoded['Servers'] ?? const []);
        networks = List<dynamic>.from(decoded['Networks'] ?? const []);
      });
    } catch (_) {}
  }

  void _toggleConnection() {
    if (isConnected) {
      _sessionTimer?.cancel();
      _speedTimer?.cancel();
      setState(() {
        isConnected = false;
        elapsedSeconds = 0;
        speedSpots.clear();
        speedSpots.add(const FlSpot(0, 0));
        _tick = 0;
      });
      return;
    }

    setState(() {
      isConnected = true;
      elapsedSeconds = 0;
    });

    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => elapsedSeconds++);
    });

    final rng = Random();
    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tick += 1;
      final val = (12 + rng.nextDouble() * 48).toDouble();
      setState(() {
        speedSpots.add(FlSpot(_tick, val));
        if (speedSpots.length > 25) {
          speedSpots.removeAt(0);
        }
      });
    });
  }

  String _formatDuration(int totalSec) {
    final h = (totalSec ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    _speedTimer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentServerName = servers.isNotEmpty
        ? (servers[selectedServerIdx]['Name']?.toString() ?? 'ZEKO Server')
        : 'ZEKO Server';
    final currentNetworkName = networks.isNotEmpty
        ? (networks[selectedNetworkIdx]['Name']?.toString() ?? 'ZEKO Network')
        : 'ZEKO Network';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: kNavyBg,
          elevation: 0,
          title: const Text(
            'ZEKO',
            style: TextStyle(
              color: kGoldAccent,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          centerTitle: true,
        ),
        drawer: Drawer(
          backgroundColor: kNavyBg,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              const DrawerHeader(
                decoration: BoxDecoration(color: kNavyCard),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'ZEKO',
                      style: TextStyle(
                        color: kGoldAccent,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Multi-Network • Wi-Fi & Mobile Data',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const ListTile(
                leading: Icon(Icons.palette, color: kGoldAccent),
                title: Text('UI Settings'),
              ),
              const ListTile(
                leading: Icon(Icons.sync, color: kGoldAccent),
                title: Text('Config Update'),
              ),
              const ListTile(
                leading: Icon(Icons.notifications_active, color: kGoldAccent),
                title: Text('Timer Notification'),
              ),
              const ListTile(
                leading: Icon(Icons.settings_ethernet, color: kGoldAccent),
                title: Text('V2RAY Settings'),
              ),
              const ListTile(
                leading: Icon(Icons.build_circle, color: kGoldAccent),
                title: Text('Tools'),
              ),
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: kNavyCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kGoldAccent.withOpacity(0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'السيرفر: $currentServerName',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'الشبكة / التعديلات: $currentNetworkName',
                      style: const TextStyle(color: Colors.white70),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isConnected ? 'متصل • مستقر' : 'غير متصل',
                          style: TextStyle(
                            color: isConnected ? Colors.greenAccent : kGoldSoft,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          _formatDuration(elapsedSeconds),
                          style: const TextStyle(
                            color: kGoldAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              GestureDetector(
                onTap: _toggleConnection,
                child: Container(
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kNavyCard,
                    border: Border.all(
                      color: isConnected ? Colors.greenAccent : kGoldAccent,
                      width: 4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (isConnected ? Colors.greenAccent : kGoldAccent)
                            .withOpacity(0.28),
                        blurRadius: 22,
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.power_settings_new,
                        size: 52,
                        color: isConnected ? Colors.greenAccent : kGoldAccent,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isConnected ? 'إيقاف ZEKO' : 'تشغيل ZEKO',
                        style: const TextStyle(
                          color: kGoldSoft,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                height: 170,
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kNavyCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kGoldAccent.withOpacity(0.25)),
                ),
                child: LineChart(
                  LineChartData(
                    minY: 0,
                    maxY: 65,
                    gridData: const FlGridData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    borderData: FlBorderData(show: false),
                    lineBarsData: [
                      LineChartBarData(
                        spots: speedSpots,
                        isCurved: true,
                        color: kGoldAccent,
                        barWidth: 3,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          color: kGoldAccent.withOpacity(0.18),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
