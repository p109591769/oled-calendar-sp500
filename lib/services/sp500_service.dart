import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/stock_models.dart';
import 'storage_service.dart';

class Sp500Service {
  Sp500Service._();
  static final Sp500Service instance = Sp500Service._();

  Future<Sp500Snapshot> loadInitialSnapshot() async {
    final cached = await StorageService.instance.loadSp500CacheRaw();
    if (cached != null && cached.isNotEmpty) {
      try {
        return Sp500Snapshot.fromJson(
          jsonDecode(cached) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    final bundled = await rootBundle.loadString('data/sp500.json');
    return Sp500Snapshot.fromJson(
      jsonDecode(bundled) as Map<String, dynamic>,
    );
  }

  Future<Sp500Snapshot> fetchRemoteSnapshot(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed.contains('<YOUR_GITHUB_USER>')) {
      throw Exception('請先設定有效的遠端 sp500.json 網址（例如 GitHub Raw URL）');
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw Exception('網址格式不正確：$trimmed');
    }

    // Cache-busting query param to bypass GitHub Raw CDN / HTTP client stale cache
    final bustUri = uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        '_ts': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    );

    final response = await http
        .get(
          bustUri,
          headers: const {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache, no-store',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}：無法下載遠端 JSON');
    }

    final body = utf8.decode(response.bodyBytes);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> || decoded['stocks'] is! List) {
      throw Exception('遠端 JSON 格式不符，缺少 stocks 陣列');
    }

    final snapshot = Sp500Snapshot.fromJson(decoded);
    await StorageService.instance.saveSp500CacheRaw(body);
    return snapshot;
  }
}
