// lib/state/sync.dart
import 'package:flutter/foundation.dart';

import '../db/app_db.dart';
import '../services/api_client.dart';
import 'store.dart';

/// Локал сан (Hive) ба сервер (MongoDB)-ийн хоорондох синхрончлол.
///
/// • Хадгалах бүрт: локалд шууд бичээд, сервер рүү ар талд илгээнэ — апп
///   сүлжээ удаан байсан ч гацахгүй.
/// • Нэвтрэхэд: тухайн хэрэглэгчийн өгөгдлийг серверээс татаж локалд бичнэ.
/// • Гарахад: өмнөх хэрэглэгчийн өгөгдлийг төхөөрөмжөөс арилгана.
void initSync() {
  AppDb.onWrite = (key, value) {
    if (!api.signedIn) return;
    api.put('/api/data/$key', {'value': value}).catchError((Object e) {
      debugPrint('sync $key: $e');
    });
  };
}

/// Нэвтэрсэн хэрэглэгчийн өгөгдлийг серверээс татаж төлөвийг сэргээнэ.
Future<void> pullUserData() async {
  final data = (await api.get('/api/data') as Map).cast<String, dynamic>();
  await clearUserData();
  for (final e in data.entries) {
    if (AppDb.syncedKeys.contains(e.key)) {
      await AppDb.write(e.key, e.value, sync: false);
    }
  }
  loadState();
}

/// Төхөөрөмж дээрх хэрэглэгчийн өгөгдлийг арилгана (гарах үед).
Future<void> clearUserData() async {
  for (final key in AppDb.syncedKeys) {
    await AppDb.delete(key);
  }
  loadState();
}
