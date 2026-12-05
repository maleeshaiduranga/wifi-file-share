import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:network_info_plus/network_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';

const int kPort = 53317;

void main() => runApp(const WiFiShareApp());

String fmtSize(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  if (n < 1024 * 1024 * 1024) return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(n / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

String baseName(String path) {
  final parts = path.split(RegExp(r'[/\\]')).where((e) => e.isNotEmpty).toList();
  return parts.isEmpty ? path : parts.last;
}

class WiFiShareApp extends StatelessWidget {
  const WiFiShareApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WiFi Share',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF06B6D4),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // ---- Send state ----
  List<File> sendFiles = [];
  HttpServer? server;
  bool sharing = false;
  String myIp = '';
  String myPin = '';
  int downloadCount = 0;
  String sendStatus = 'Pick files, then tap Start Sharing.';

  // ---- Receive state ----
  final ipController = TextEditingController();
  final pinController = TextEditingController();
  List<Map<String, dynamic>> remoteFiles = [];
  Map<String, double> progress = {};
  Map<String, bool> done = {};
  bool connecting = false;
  String recvStatus = 'Enter the sender IP and PIN.';

  @override
  void dispose() {
    server?.close(force: true);
    ipController.dispose();
    pinController.dispose();
    super.dispose();
  }

  void snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ================= SEND =================

  Future<void> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    setState(() {
      for (final f in result.files) {
        if (f.path != null) sendFiles.add(File(f.path!));
      }
    });
  }

  Future<String> localIp() async {
    try {
      final wifiIp = await NetworkInfo().getWifiIP();
      if (wifiIp != null && wifiIp.isNotEmpty && wifiIp != '0.0.0.0') {
        return wifiIp;
      }
    } catch (_) {}
    // Fallback: first non-loopback IPv4 interface
    try {
      final ifs = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      for (final i in ifs) {
        for (final a in i.addresses) {
          if (!a.isLoopback && a.address.startsWith('192.168.')) {
            return a.address;
          }
        }
      }
      for (final i in ifs) {
        for (final a in i.addresses) {
          if (!a.isLoopback) return a.address;
        }
      }
    } catch (_) {}
    return '192.168.1.1';
  }

  String makePin() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final r = Random();
    var s = '';
    for (var i = 0; i < 6; i++) s += chars[r.nextInt(chars.length)];
    return '${s.substring(0, 3)}-${s.substring(3)}';
  }

  Future<void> startSharing() async {
    if (sendFiles.isEmpty) {
      snack('Pick at least one file first');
      return;
    }
    if (sharing) return;
    try {
      myIp = await localIp();
      myPin = makePin();
      server = await HttpServer.bind(InternetAddress.anyIPv4, kPort);
      server!.listen(_handleRequest);
      setState(() {
        sharing = true;
        sendStatus = 'Sharing on $myIp:$kPort — keep this app open.';
      });
    } catch (e) {
      setState(() => sendStatus = 'Could not start server: $e');
      snack('Could not start server: $e');
    }
  }

  Future<void> stopSharing() async {
    await server?.close(force: true);
    server = null;
    setState(() {
      sharing = false;
      sendStatus = 'Sharing stopped.';
    });
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      final pin = req.uri.queryParameters['pin'] ?? '';
      final cleanPin = myPin.replaceAll('-', '');

      if (path == '/' || path == '/index.html') {
        final links = sendFiles
            .map((f) {
              final name = baseName(f.path);
              final uri = Uri.encodeComponent(name);
              return '<li><a href="/download?name=$uri&pin=$cleanPin">$name</a> '
                  '(${fmtSize(f.lengthSync())})</li>';
            })
            .join('\n');
        req.response.headers.contentType = ContentType.html;
        req.response.write(
            '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>WiFi Share</title></head>'
            '<body style="font-family:sans-serif;max-width:600px;margin:40px auto;padding:0 16px">'
            '<h1>📡 WiFi Share</h1><p>Files shared from this device:</p><ul>$links</ul>'
            '<p>Or use the WiFi Share app and enter PIN <b>$myPin</b>.</p></body></html>');
        await req.response.close();
        return;
      }

      if (path == '/files') {
        if (pin.toUpperCase() != cleanPin) {
          req.response.statusCode = 403;
          req.response.write('Wrong PIN');
          await req.response.close();
          return;
        }
        final list = sendFiles
            .map((f) => {
                  'name': baseName(f.path),
                  'size': f.lengthSync(),
                })
            .toList();
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(list));
        await req.response.close();
        return;
      }

      if (path == '/download') {
        if (pin.toUpperCase() != cleanPin) {
          req.response.statusCode = 403;
          req.response.write('Wrong PIN');
          await req.response.close();
          return;
        }
        final name = req.uri.queryParameters['name'] ?? '';
        File? file;
        for (final f in sendFiles) {
          if (baseName(f.path) == name) file = f;
        }
        if (file == null) {
          req.response.statusCode = 404;
          req.response.write('File not found');
          await req.response.close();
          return;
        }
        final size = file.lengthSync();
        req.response.headers.contentLength = size;
        req.response.headers.contentType = ContentType.binary;
        req.response.headers.add(
            'Content-Disposition', 'attachment; filename="$name"');
        await req.response.addStream(file.openRead());
        await req.response.close();
        setState(() => downloadCount++);
        return;
      }

      req.response.statusCode = 404;
      req.response.write('Not found');
      await req.response.close();
    } catch (e) {
      try {
        req.response.statusCode = 500;
        req.response.write('Error: $e');
        await req.response.close();
      } catch (_) {}
    }
  }

  // ================= RECEIVE =================

  Future<void> connectAndList() async {
    final ip = ipController.text.trim();
    final pin = pinController.text.trim().toUpperCase().replaceAll('-', '');
    if (ip.isEmpty || pin.length != 6) {
      snack('Enter sender IP (e.g. 192.168.1.5) and the 6-character PIN');
      return;
    }
    setState(() {
      connecting = true;
      recvStatus = 'Connecting to $ip…';
      remoteFiles = [];
    });
    try {
      final res = await http
          .get(Uri.parse('http://$ip:$kPort/files?pin=$pin'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 403) {
        setState(() => recvStatus = 'Wrong PIN — check the PIN on the sender.');
        snack('Wrong PIN');
        return;
      }
      if (res.statusCode != 200) {
        setState(() => recvStatus =
            'Sender replied ${res.statusCode}. Is the sender still sharing?');
        return;
      }
      final list = (jsonDecode(res.body) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        remoteFiles = list;
        recvStatus =
            'Found ${list.length} file(s) — tap Download on each one.';
      });
    } catch (e) {
      setState(() => recvStatus =
          'Could not reach $ip. Check: same Wi-Fi, sender still sharing, IP typed correctly, no VPN. Error: $e');
    } finally {
      if (mounted) setState(() => connecting = false);
    }
  }

  Future<Directory> saveDir() async {
    if (Platform.isAndroid) {
      try {
        await Permission.storage.request();
      } catch (_) {}
      final dl = Directory('/storage/emulated/0/Download/WiFiShare');
      try {
        await dl.create(recursive: true);
        return dl;
      } catch (_) {}
    }
    try {
      final d = await getDownloadsDirectory();
      if (d != null) {
        final dir = Directory('${d.path}/WiFiShare');
        await dir.create(recursive: true);
        return dir;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/WiFiShare');
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> downloadFile(Map<String, dynamic> f) async {
    final ip = ipController.text.trim();
    final pin = pinController.text.trim().toUpperCase().replaceAll('-', '');
    final name = f['name'] as String;
    final size = (f['size'] as num).toInt();
    setState(() {
      progress[name] = 0;
      done[name] = false;
    });
    try {
      final dir = await saveDir();
      final file = File('${dir.path}/$name');
      final client = http.Client();
      final req = http.Request(
          'GET',
          Uri.parse(
              'http://$ip:$kPort/download?name=${Uri.encodeComponent(name)}&pin=$pin'));
      final streamed = await client.send(req).timeout(const Duration(seconds: 15));
      if (streamed.statusCode != 200) {
        client.close();
        setState(() => recvStatus = 'Download failed: HTTP ${streamed.statusCode}');
        snack('Download failed: HTTP ${streamed.statusCode}');
        return;
      }
      final sink = file.openWrite();
      var received = 0;
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted && size > 0) {
          setState(() => progress[name] = received / size);
        }
      }
      await sink.close();
      client.close();
      setState(() {
        progress[name] = 1;
        done[name] = true;
        recvStatus = 'Saved: ${file.path}';
      });
      snack('Saved to ${file.path}');
    } catch (e) {
      setState(() => recvStatus = 'Download failed: $e');
      snack('Download failed: $e');
    }
  }

  Future<void> downloadAll() async {
    for (final f in remoteFiles) {
      await downloadFile(f);
    }
  }

  // ================= UI =================

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('📡 WiFi Share'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.upload), text: 'Send'),
            Tab(icon: Icon(Icons.download), text: 'Receive'),
          ]),
        ),
        body: TabBarView(children: [_sendTab(), _receiveTab()]),
      ),
    );
  }

  Widget _sendTab() {
    final shareUrl = sharing
        ? 'http://$myIp:$kPort/?pin=${myPin.replaceAll('-', '')}'
        : '';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Send files — other devices on the same Wi-Fi can download them. No internet needed.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: sharing ? null : pickFiles,
            icon: const Icon(Icons.folder_open),
            label: const Text('Pick files'),
          ),
          const SizedBox(height: 10),
          ...sendFiles.map((f) {
            final name = baseName(f.path);
            return Card(
              child: ListTile(
                leading: const Icon(Icons.insert_drive_file),
                title: Text(name, overflow: TextOverflow.ellipsis),
                subtitle: Text(fmtSize(f.lengthSync())),
                trailing: sharing
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            setState(() => sendFiles.remove(f)),
                      ),
              ),
            );
          }),
          if (sendFiles.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${sendFiles.length} file(s) • ${fmtSize(sendFiles.fold<int>(0, (a, f) => a + f.lengthSync()))}',
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          const SizedBox(height: 8),
          if (!sharing)
            FilledButton.icon(
              onPressed: startSharing,
              icon: const Icon(Icons.share),
              label: const Text('Start Sharing'),
            )
          else
            FilledButton.icon(
              onPressed: stopSharing,
              icon: const Icon(Icons.stop),
              label: const Text('Stop Sharing'),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
            ),
          const SizedBox(height: 14),
          Text(sendStatus),
          if (sharing) ...[
            const SizedBox(height: 16),
            Center(
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(10),
                child: QrImageView(
                  data: shareUrl,
                  version: QrVersions.auto,
                  size: 200,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                myPin,
                style: const TextStyle(
                    fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: 6),
              ),
            ),
            Center(child: SelectableText('$myIp:$kPort')),
            const SizedBox(height: 6),
            const Center(
              child: Text(
                'On the other device: open WiFi Share → Receive,\nenter this IP and PIN. Or scan the QR code.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ),
            const SizedBox(height: 8),
            Text('Downloads so far: $downloadCount'),
          ],
        ],
      ),
    );
  }

  Widget _receiveTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Receive files — enter the IP and PIN shown on the sender device. Both devices must be on the same Wi-Fi.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: ipController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Sender IP',
              hintText: '192.168.1.5',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.wifi),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: pinController,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'PIN',
              hintText: 'ABC-123',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.pin),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: connecting ? null : connectAndList,
            icon: const Icon(Icons.link),
            label: Text(connecting ? 'Connecting…' : 'Connect'),
          ),
          const SizedBox(height: 12),
          Text(recvStatus),
          const SizedBox(height: 10),
          ...remoteFiles.map((f) {
            final name = f['name'] as String;
            final size = (f['size'] as num).toInt();
            final p = progress[name] ?? 0;
            final isDone = done[name] == true;
            return Card(
              child: ListTile(
                leading: const Icon(Icons.insert_drive_file),
                title: Text(name, overflow: TextOverflow.ellipsis),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fmtSize(size)),
                    if (p > 0)
                      LinearProgressIndicator(value: p),
                  ],
                ),
                trailing: isDone
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : IconButton(
                        icon: const Icon(Icons.download),
                        onPressed: () => downloadFile(f),
                      ),
              ),
            );
          }),
          if (remoteFiles.isNotEmpty) ...[
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: downloadAll,
              icon: const Icon(Icons.download),
              label: const Text('Download all'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Files are saved to Download / WiFiShare on Android, and Downloads / WiFiShare on Windows.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
