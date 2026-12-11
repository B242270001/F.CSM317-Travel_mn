import 'package:flutter/material.dart';

import 'config.dart';
import 'db/app_db.dart';
import 'router.dart';
import 'services/api_client.dart';
import 'state/store.dart';
import 'state/sync.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.init(); // локал өгөгдлийн сан
  loadState(); // дуртай, үнэлгээ, аялал, нэмсэн газруудыг сэргээнэ
  api.baseUrl = apiBaseUrl; // сервер (MongoDB) — нэвтэрсний дараа синхрончилно
  initSync();
  runApp(const TravelApp());
}

class TravelApp extends StatelessWidget {
  const TravelApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = appSeed;
    return MaterialApp.router(
      title: 'Travel MN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        fontFamily: 'RobotoSlab',
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        fontFamily: 'RobotoSlab',
      ),
      themeMode: ThemeMode.system, // утасны тохиргоог дагана
      routerConfig: router,
    );
  }
}
