import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

// ==========================================
// 1. EMBEDDED SQLITE DATABASE HELPER
// ==========================================
class DBHelper {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  static Future<Database> _initDB() async {
    String dbPath = await getDatabasesPath();
    String path = p.join(dbPath, 'emergency_mesh_v2.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE emergency_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            msg_id TEXT UNIQUE,
            sender TEXT,
            target TEXT,
            category TEXT,
            gps TEXT,
            message TEXT,
            hop_count INTEGER,
            timestamp TEXT
          )
        ''');
      },
    );
  }

  static Future<int> insertMessage(Map<String, dynamic> row) async {
    final db = await database;
    return await db.insert(
      'emergency_logs',
      row,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  static Future<List<Map<String, dynamic>>> getAllMessages() async {
    final db = await database;
    return await db.query('emergency_logs', orderBy: 'id DESC');
  }

  static Future<int> deleteExpiredMessages() async {
    final db = await database;
    final sevenDaysAgo =
        DateTime.now().subtract(const Duration(days: 7)).toIso8601String();
    return await db.delete(
      'emergency_logs',
      where: 'timestamp < ?',
      whereArgs: [sevenDaysAgo],
    );
  }

  static Future<int> deleteSingleMessage(String msgId) async {
    final db = await database;
    return await db.delete(
      'emergency_logs',
      where: 'msg_id = ?',
      whereArgs: [msgId],
    );
  }

  static Future<void> clearAll() async {
    final db = await database;
    await db.delete('emergency_logs');
  }
}

// ==========================================
// 2. MAIN APP ENTRY POINT
// ==========================================
void main() => runApp(const MaterialApp(
      home: MeshSplashScreen(),
      debugShowCheckedModeBanner: false,
    ));

// ==========================================
// 3. ANIMATED RADAR SPLASH SCREEN
// ==========================================
class MeshSplashScreen extends StatefulWidget {
  const MeshSplashScreen({super.key});

  @override
  State<MeshSplashScreen> createState() => _MeshSplashScreenState();
}

class _MeshSplashScreenState extends State<MeshSplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            transitionDuration: const Duration(milliseconds: 700),
            pageBuilder: (_, __, ___) => const EmergencyMeshApp(),
            transitionsBuilder: (_, animation, __, child) {
              return FadeTransition(opacity: animation, child: child);
            },
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF161622),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _scaleAnimation,
              builder: (context, child) {
                return Container(
                  width: 130 * _scaleAnimation.value,
                  height: 130 * _scaleAnimation.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.redAccent.withOpacity(0.12),
                    border: Border.all(
                      color: Colors.redAccent.withOpacity(0.5),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.redAccent.withOpacity(0.25),
                        blurRadius: 30,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 75,
                      height: 75,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.redAccent,
                      ),
                      child: const Icon(
                        Icons.wifi_tethering,
                        size: 42,
                        color: Colors.white,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 35),
            const Text(
              "MESH CHART",
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: 3.5,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              "Decentralized Offline Emergency Network",
              style: TextStyle(
                color: Colors.white54,
                fontSize: 12,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 40),
            const SizedBox(
              width: 140,
              child: LinearProgressIndicator(
                backgroundColor: Color(0xFF252538),
                valueColor: AlwaysStoppedAnimation<Color>(Colors.redAccent),
                minHeight: 3,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              "Initializing Radio Mesh & GPS...",
              style: TextStyle(color: Colors.grey, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// 4. EMERGENCY MESH APP
// ==========================================
class EmergencyMeshApp extends StatefulWidget {
  const EmergencyMeshApp({super.key});

  @override
  State<EmergencyMeshApp> createState() => _EmergencyMeshAppState();
}

class _EmergencyMeshAppState extends State<EmergencyMeshApp>
    with SingleTickerProviderStateMixin {
  final Strategy strategy = Strategy.P2P_CLUSTER;
  String deviceId =
      "NODE_${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}";
  String userName = "Citizen";
  String bloodGroup = "Unknown";

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  final TextEditingController _msgController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  String _feedFilter = "ALL";

  final Map<String, String> _connectedPeers = {};
  List<Map<String, dynamic>> _messages = [];
  final Set<String> _seenMessageIds = {};

  late TabController _tabController;
  String _selectedTarget = "BROADCAST";

  // Fast GPS Variable
  String _currentGps = "Searching GPS...";

  // Embedded Offline Web Server
  HttpServer? _webServer;
  String _serverUrl = "http://192.168.43.1:8080";
  Timer? _ipCheckTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadProfileAndDB();
    _initAutoEmergencyMesh();
    _initNotifications();
    _startAutoGpsTracking();
    _startOfflineWebServer();
    _startAutoIpDetection();
  }

  @override
  void dispose() {
    _webServer?.close();
    _ipCheckTimer?.cancel();
    _tabController.dispose();
    _msgController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // --- 1. EMBEDDED RESCUE WEB SERVER ---
  Future<void> _startOfflineWebServer() async {
    try {
      _webServer = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
      _webServer!.listen((HttpRequest request) async {
        final logs = await DBHelper.getAllMessages();
        String tableRows = "";
        for (var row in logs) {
          final isSos = row['category'] != "CHAT" &&
              row['category'] != "DIRECT" &&
              row['category'] != "GENERAL";
          tableRows += '''
            <tr style="background-color: ${isSos ? '#3d1212' : '#222'}; color: white;">
              <td style="padding: 10px; border: 1px solid #444;">${row['msg_id']}</td>
              <td style="padding: 10px; border: 1px solid #444;"><b>${row['sender']}</b></td>
              <td style="padding: 10px; border: 1px solid #444; color: ${isSos ? '#ff4d4d' : '#4df'}">${row['category']}</td>
              <td style="padding: 10px; border: 1px solid #444;">${row['message']}</td>
              <td style="padding: 10px; border: 1px solid #444; color: #ffeb3b;"><b>${row['gps']}</b></td>
              <td style="padding: 10px; border: 1px solid #444;">${row['hop_count']}</td>
              <td style="padding: 10px; border: 1px solid #444;">${row['timestamp']}</td>
            </tr>
          ''';
        }

        final html = '''
          <!DOCTYPE html>
          <html>
          <head>
            <title>Offline Emergency Rescue Portal</title>
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta http-equiv="refresh" content="4">
            <style>
              body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #111; color: #eee; margin: 16px; }
              h2 { color: #ff4444; border-bottom: 2px solid #ff4444; padding-bottom: 6px; }
              table { width: 100%; border-collapse: collapse; margin-top: 15px; font-size: 13px; }
              th { background: #2a2a2a; color: #fff; padding: 10px; border: 1px solid #555; text-align: left; }
              .badge { background: #28a745; color: white; padding: 4px 8px; border-radius: 4px; font-size: 12px; font-weight: bold; }
              .note { color: #bbb; font-size: 13px; margin-left: 8px; }
            </style>
          </head>
          <body>
            <h2>🚨 Offline Emergency Mesh Rescue Station</h2>
            <p><span class="badge">ACTIVE PORTAL</span><span class="note">Direct SQLite Mirror (Zero Internet / Auto-Refreshes)</span></p>
            <table>
              <tr>
                <th>Packet ID</th>
                <th>Sender</th>
                <th>Category</th>
                <th>Distress Message</th>
                <th>GPS Coordinates</th>
                <th>Hops</th>
                <th>Recorded At</th>
              </tr>
              $tableRows
            </table>
          </body>
          </html>
        ''';

        request.response
          ..headers.contentType = ContentType.html
          ..write(html)
          ..close();
      });
    } catch (_) {}
  }

  void _startAutoIpDetection() {
    _ipCheckTimer = Timer.periodic(const Duration(seconds: 4), (timer) async {
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
        );
        for (var iface in interfaces) {
          for (var addr in iface.addresses) {
            if (!addr.isLoopback) {
              final newUrl = "http://${addr.address}:8080";
              if (mounted && _serverUrl != newUrl) {
                setState(() => _serverUrl = newUrl);
              }
              return;
            }
          }
        }
      } catch (_) {}
    });
  }

  // --- 2. FAST LIGHTWEIGHT GPS TRACKING ---
  void _startAutoGpsTracking() async {
    try {
      Position? lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null && mounted) {
        setState(() {
          _currentGps =
              "${lastPos.latitude.toStringAsFixed(4)}, ${lastPos.longitude.toStringAsFixed(4)}";
        });
      }

      Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.low)
          .then((pos) {
        if (mounted) {
          setState(() {
            _currentGps =
                "${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}";
          });
        }
      }).catchError((_) {});
    } catch (_) {}
  }

  // A. Notification Setup
  Future<void> _initNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    await _notificationsPlugin.initialize(
      const InitializationSettings(android: androidSettings),
    );
    await _notificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> _showSosNotification(String title, String body) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'emergency_alerts',
      'Emergency Alerts',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    );
    await _notificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      const NotificationDetails(android: androidDetails),
    );
  }

  List<Map<String, dynamic>> get _filteredMessages {
    return _messages.where((msg) {
      final cat = (msg['category'] ?? '').toString().toUpperCase();
      final isSos = cat.contains("SOS") ||
          cat.contains("FIRE") ||
          cat.contains("MEDICAL") ||
          cat.contains("DISASTER") ||
          cat.contains("SECURITY");

      if (_feedFilter == "SOS" && !isSos) return false;
      if (_feedFilter == "CHAT" && isSos) return false;

      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      final sender = (msg['sender'] ?? '').toString().toLowerCase();
      final text = (msg['message'] ?? '').toString().toLowerCase();
      final gps = (msg['gps'] ?? '').toString().toLowerCase();

      return sender.contains(q) ||
          text.contains(q) ||
          cat.toLowerCase().contains(q) ||
          gps.contains(q);
    }).toList();
  }

  Future<void> _loadProfileAndDB() async {
    final prefs = await SharedPreferences.getInstance();
    userName = prefs.getString('user_name') ?? "Citizen";
    bloodGroup = prefs.getString('blood_group') ?? "Unknown";

    await DBHelper.deleteExpiredMessages();

    final dbData = await DBHelper.getAllMessages();
    setState(() {
      _messages = List.from(dbData);
      for (var row in dbData) {
        _seenMessageIds.add(row['msg_id'] as String);
      }
    });
  }

  Future<void> _initAutoEmergencyMesh() async {
    await [
      Permission.location,
      Permission.bluetoothScan,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.nearbyWifiDevices,
    ].request();

    _startAutoAdvertise();
    _startAutoDiscovery();
  }

  void _startAutoAdvertise() async {
    try {
      await Nearby().startAdvertising(
        "$userName|$deviceId",
        strategy,
        onConnectionInitiated: _onConnectionInit,
        onConnectionResult: (id, status) {
          if (status == Status.CONNECTED) {
            setState(() => _connectedPeers[id] = id);
          }
        },
        onDisconnected: (id) {
          setState(() => _connectedPeers.remove(id));
        },
        serviceId: "com.emergency.mesh",
      );
    } catch (e) {
      debugPrint("Advertise Error: $e");
    }
  }

  void _startAutoDiscovery() async {
    try {
      await Nearby().startDiscovery(
        "$userName|$deviceId",
        strategy,
        onEndpointFound: (id, name, serviceId) {
          Nearby().requestConnection(
            "$userName|$deviceId",
            id,
            onConnectionInitiated: _onConnectionInit,
            onConnectionResult: (id, status) {
              if (status == Status.CONNECTED) {
                setState(() => _connectedPeers[id] = name);
              }
            },
            onDisconnected: (id) {
              setState(() => _connectedPeers.remove(id));
            },
          );
        },
        onEndpointLost: (id) {},
        serviceId: "com.emergency.mesh",
      );
    } catch (e) {
      debugPrint("Discovery Error: $e");
    }
  }

  void _onConnectionInit(String id, ConnectionInfo info) {
    setState(() => _connectedPeers[id] = info.endpointName);
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: (endpointId, payload) {
        if (payload.type == PayloadType.BYTES) {
          String rawData = utf8.decode(payload.bytes!);
          _handleIncomingPacket(rawData, endpointId);
        }
      },
    );
  }

  Future<void> _handleIncomingPacket(
      String packet, String sourceEndpoint) async {
    List<String> parts = packet.split('||');
    if (parts.length < 7) return;

    String msgId = parts[0];
    String sender = parts[1];
    String target = parts[2];
    String category = parts[3];
    String gps = parts[4];
    String content = parts[5];
    int ttl = int.tryParse(parts[6]) ?? 0;

    if (_seenMessageIds.contains(msgId)) return;
    _seenMessageIds.add(msgId);

    bool isForMe =
        target == "BROADCAST" || target == "ALL" || target == deviceId;

    if (isForMe) {
      Map<String, dynamic> record = {
        'msg_id': msgId,
        'sender': sender,
        'target': target,
        'category': category,
        'gps': gps,
        'message': content,
        'hop_count': 5 - ttl,
        'timestamp': DateTime.now().toIso8601String(),
      };

      await DBHelper.insertMessage(record);
      setState(() => _messages.insert(0, record));

      if (category != "CHAT" && category != "DIRECT" && category != "GENERAL") {
        _showSosNotification("🚨 SOS: $category", "$sender: $content");
      }
    }

    if (ttl > 1) {
      int nextTtl = ttl - 1;
      String relayedPacket =
          "$msgId||$sender||$target||$category||$gps||$content||$nextTtl";

      for (String peerId in _connectedPeers.keys) {
        if (peerId != sourceEndpoint) {
          Nearby().sendBytesPayload(
            peerId,
            Uint8List.fromList(utf8.encode(relayedPacket)),
          );
        }
      }
    }
  }

  // --- SEND ALERT & CHAT PACKET ---
  Future<void> _sendAlert({
    required String category,
    required String message,
    String target = "BROADCAST",
  }) async {
    if (message.trim().isEmpty) return;

    final bool isSos =
        category != "CHAT" && category != "DIRECT" && category != "GENERAL";

    // Normal chat mein sirf name jayega, SOS alerts mein Citizen Details (Blood Group) attach hongi
    final String senderDisplay = isSos ? "$userName ($bloodGroup)" : userName;

    // Normal chat mein exact GPS attach karne ki zaroorat nahi hai (Privacy)
    final String gpsCoords = isSos ? _currentGps : "N/A";

    final String msgId = "${userName}_${DateTime.now().millisecondsSinceEpoch}";
    const int initialTtl = 5;

    final String packet =
        "$msgId||$senderDisplay||$target||$category||$gpsCoords||$message||$initialTtl";

    _seenMessageIds.add(msgId);

    Map<String, dynamic> record = {
      'msg_id': msgId,
      'sender': "Me ($senderDisplay)",
      'target': target,
      'category': category,
      'gps': gpsCoords,
      'message': message,
      'hop_count': 0,
      'timestamp': DateTime.now().toIso8601String(),
    };

    await DBHelper.insertMessage(record);
    setState(() {
      _messages.insert(0, record);
      _msgController.clear();
    });

    for (String peerId in _connectedPeers.keys) {
      Nearby().sendBytesPayload(
        peerId,
        Uint8List.fromList(utf8.encode(packet)),
      );
    }
  }

  void _showDatabaseLogs() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E2C),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.storage, color: Colors.amberAccent),
                SizedBox(width: 8),
                Text(
                  "SQLite DB: emergency_logs",
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const Divider(color: Colors.white24),
            Expanded(
              child: ListView.builder(
                itemCount: _messages.length,
                itemBuilder: (c, idx) {
                  final row = _messages[idx];
                  return Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B2B3E),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      "ID: ${row['msg_id']}\nFROM: ${row['sender']} -> TARGET: ${row['target']}\nTYPE: ${row['category']} | HOPS: ${row['hop_count']}\nGPS: ${row['gps']}\nMSG: ${row['message']}",
                      style: const TextStyle(
                          color: Colors.greenAccent,
                          fontFamily: 'monospace',
                          fontSize: 11),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showProfileDialog() {
    TextEditingController nameCtrl = TextEditingController(text: userName);
    TextEditingController bloodCtrl = TextEditingController(text: bloodGroup);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2B2B3E),
        title: const Text("Emergency Profile",
            style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                  labelText: "Your Name",
                  labelStyle: TextStyle(color: Colors.white70)),
            ),
            TextField(
              controller: bloodCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                  labelText: "Blood Group (e.g. O+, B+)",
                  labelStyle: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () async {
              String newName =
                  nameCtrl.text.isEmpty ? "Citizen" : nameCtrl.text;
              String newBlood =
                  bloodCtrl.text.isEmpty ? "Unknown" : bloodCtrl.text;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('user_name', newName);
              await prefs.setString('blood_group', newBlood);
              setState(() {
                userName = newName;
                bloodGroup = newBlood;
              });
              Navigator.pop(ctx);
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
  }

  void _showRescuePortalDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2B2B3E),
        title: const Row(
          children: [
            Icon(Icons.wifi_tethering, color: Colors.greenAccent),
            SizedBox(width: 8),
            Text("Rescue Portal", style: TextStyle(color: Colors.white)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Access SQLite emergency logs from any Laptop/PC without app:",
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white24),
              ),
              child: SelectableText(
                _serverUrl,
                style: const TextStyle(
                  color: Colors.greenAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              "1. Enable Hotspot or USB Tethering.\n2. Open the URL above in Chrome.",
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("CLOSE", style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String filterKey, String label) {
    bool isSelected = _feedFilter == filterKey;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: filterKey == "SOS"
          ? Colors.redAccent.shade700
          : const Color(0xFF3F51B5),
      backgroundColor: const Color(0xFF252538),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.white60,
        fontSize: 11,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: (val) {
        if (val) setState(() => _feedFilter = filterKey);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    int nodeCount = _connectedPeers.length;

    return Scaffold(
      backgroundColor: const Color(0xFF1E1E2C),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161622),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Emergency Mesh Net",
                style: TextStyle(fontSize: 18, color: Colors.white)),
            Text(
              "User: $userName ($bloodGroup) | ID: $deviceId",
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.redAccent,
          tabs: [
            Tab(
                icon: const Icon(Icons.warning),
                text: "Feed (${_filteredMessages.length})"),
            Tab(icon: const Icon(Icons.people), text: "Nodes ($nodeCount)"),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.language, color: Colors.greenAccent),
            tooltip: "Offline Web Portal",
            onPressed: _showRescuePortalDialog,
          ),
          IconButton(
            icon: const Icon(Icons.storage, color: Colors.amberAccent),
            tooltip: "View SQLite DB",
            onPressed: _showDatabaseLogs,
          ),
          IconButton(
            icon: const Icon(Icons.person, color: Colors.white),
            onPressed: _showProfileDialog,
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildBroadcastTab(nodeCount),
          _buildNodesTab(),
        ],
      ),
    );
  }

  Widget _buildBroadcastTab(int nodeCount) {
    return Column(
      children: [
        // Purana Original Scanning Status Bar (Zero Link, Clean Red/Green UI)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 16),
          color: nodeCount == 0 ? Colors.red[900] : const Color(0xFF1B5E20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                nodeCount == 0 ? Icons.radar : Icons.check_circle,
                size: 18,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Text(
                nodeCount == 0
                    ? "Scanning for emergency nodes..."
                    : "Emergency Mesh Active ($nodeCount Node Online)",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),

        // Search Bar Widget
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            onChanged: (val) {
              setState(() {
                _searchQuery = val;
              });
            },
            decoration: InputDecoration(
              hintText: "Search logs (SOS, Name, Blood, Loc)...",
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              prefixIcon:
                  const Icon(Icons.search, color: Colors.amberAccent, size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.white54, size: 16),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = "");
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFF252538),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),

        // Feed Filter Chips
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Row(
            children: [
              _buildFilterChip("ALL", "All Logs"),
              const SizedBox(width: 6),
              _buildFilterChip("SOS", "🚨 SOS Only"),
              const SizedBox(width: 6),
              _buildFilterChip("CHAT", "💬 Chat Only"),
            ],
          ),
        ),

        // Message Feed List with Swipe-to-Delete
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _filteredMessages.length,
            itemBuilder: (ctx, i) {
              final msg = _filteredMessages[i];
              bool isMe = (msg["sender"] as String).startsWith("Me");
              bool isPrivate =
                  msg["target"] != "BROADCAST" && msg["target"] != "ALL";
              String cat = (msg["category"] ?? "").toString().toUpperCase();
              bool isEmergency = cat.contains("SOS") ||
                  cat.contains("FIRE") ||
                  cat.contains("MEDICAL") ||
                  cat.contains("DISASTER") ||
                  cat.contains("SECURITY");

              Widget cardContent;

              if (!isEmergency) {
                cardContent = Align(
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.78,
                    ),
                    decoration: BoxDecoration(
                      color: isMe
                          ? const Color(0xFF1E3A8A)
                          : const Color(0xFF2D3748),
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(12),
                        topRight: const Radius.circular(12),
                        bottomLeft: Radius.circular(isMe ? 12 : 2),
                        bottomRight: Radius.circular(isMe ? 2 : 12),
                      ),
                      border: isPrivate
                          ? Border.all(color: Colors.purpleAccent, width: 1.2)
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isMe ? "You" : "${msg["sender"]}",
                              style: TextStyle(
                                color: isPrivate
                                    ? Colors.purpleAccent
                                    : Colors.white54,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (isPrivate)
                              const Text(" [Private]",
                                  style: TextStyle(
                                      color: Colors.purpleAccent, fontSize: 9)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          msg["message"] ?? "",
                          style: const TextStyle(
                              color: Colors.white, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                );
              } else {
                cardContent = Card(
                  color: const Color(0xFF381A22),
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Colors.redAccent, width: 1.8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.redAccent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                "${msg["category"]}",
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            Text("Hops: ${msg["hop_count"]}",
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 11)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text("From: ${msg["sender"]}",
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11)),
                        const SizedBox(height: 6),
                        Text(msg["message"] ?? "",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            )),
                        const Divider(color: Colors.white24),
                        if (isEmergency) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("📍 GPS: ${msg['gps']}",
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.yellowAccent)),
                              Text(
                                  "Hop TTL: ${5 - (msg['hop_count'] as int? ?? 0)}",
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.white54)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }

              return Dismissible(
                key: Key(msg["msg_id"] ?? UniqueKey().toString()),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.red.shade900,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text("Delete",
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                      SizedBox(width: 6),
                      Icon(Icons.delete_forever, color: Colors.white, size: 22),
                    ],
                  ),
                ),
                onDismissed: (direction) async {
                  String mId = msg["msg_id"];
                  await DBHelper.deleteSingleMessage(mId);
                  setState(() {
                    _messages.removeWhere((item) => item["msg_id"] == mId);
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Log deleted locally from device"),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                child: cardContent,
              );
            },
          ),
        ),

        // SOS Buttons Grid
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 2,
            childAspectRatio: 3.4,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _sosButton("🚑 MEDICAL SOS", Colors.red.shade700,
                  "Medical Emergency! Need Doctor / Ambulance!"),
              _sosButton("🔥 FIRE SOS", Colors.deepOrange.shade800,
                  "Trapped in Fire / Heavy Smoke!"),
              _sosButton("🌊 DISASTER SOS", Colors.blueGrey.shade800,
                  "Trapped in Flood / Earthquake collapse!"),
              _sosButton("🛡️ SECURITY SOS", Colors.purple.shade800,
                  "Physical Threat / Attack! Need Help!"),
            ],
          ),
        ),
        const SizedBox(height: 6),
        _buildChatInputBar(),
      ],
    );
  }

  Widget _buildNodesTab() {
    if (_connectedPeers.isEmpty) {
      return const Center(
        child: Text(
          "No mesh nodes found nearby.\nMake sure other devices have Bluetooth ON.",
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          "Select a Node to send a Private Message:",
          style: TextStyle(
              color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        ..._connectedPeers.entries.map((entry) {
          bool isSelected = _selectedTarget == entry.key;
          return Card(
            color: isSelected
                ? Colors.indigo.shade800
                : const Color(0xFF2B2B3E),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Colors.blueAccent,
                child: Icon(Icons.phone_android, color: Colors.white),
              ),
              title: Text(entry.value,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text("Endpoint ID: ${entry.key}",
                  style: const TextStyle(color: Colors.white54, fontSize: 11)),
              trailing: isSelected
                  ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                  : const Icon(Icons.arrow_forward_ios,
                      color: Colors.white30, size: 16),
              onTap: () {
                setState(() {
                  _selectedTarget = entry.key;
                });
                _tabController.animateTo(0);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content: Text(
                          "Target set to ${entry.value} for Private Chat")),
                );
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildChatInputBar() {
    bool isPrivate = _selectedTarget != "BROADCAST";

    return Container(
      padding: const EdgeInsets.all(8.0),
      color: const Color(0xFF161622),
      child: Row(
        children: [
          if (isPrivate)
            IconButton(
              icon: const Icon(Icons.cancel, color: Colors.redAccent),
              tooltip: "Reset to Broadcast",
              onPressed: () => setState(() => _selectedTarget = "BROADCAST"),
            ),
          Expanded(
            child: TextField(
              controller: _msgController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: isPrivate
                    ? "Type private message..."
                    : "Type broadcast message...",
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: const Color(0xFF2B2B3E),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(25),
                    borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor:
                isPrivate ? Colors.purpleAccent : Colors.blueAccent,
            child: IconButton(
              icon: const Icon(Icons.send, color: Colors.white),
              onPressed: () => _sendAlert(
                category: isPrivate ? "DIRECT" : "GENERAL",
                message: _msgController.text,
                target: _selectedTarget,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sosButton(String label, Color color, String message) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      onPressed: () => _sendAlert(
        category: label,
        message: message,
        target: "BROADCAST",
      ),
      child: Text(label,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.white)),
    );
  }
}