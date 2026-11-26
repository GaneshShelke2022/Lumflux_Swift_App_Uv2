// main.dart - Lumflux Swift 1.2.0: start-up (1.2.0: Input Node cache + mesh-scene boxes, their providers).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-4): the link box (the last proxy that worked) - a box that
// does not open costs only the quick first connect.
//
// Every debugPrint (the app's own lines, the mesh modules', the plugin's) also goes into the app log
// (lib/services/app_log.dart), which Settings -> "Share debug log" sends (design D12). The node
// configuration store (Hive box kipl_node_cfg_v1) is opened before the controller is built.

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';

import 'app_version.dart';
import 'controllers/mesh_controller.dart';
import 'mesh/input_node_service.dart';
import 'mesh/node_config_store.dart';
import 'models/mesh_scene_model.dart';
import 'services/app_log.dart';
import 'theme/app_theme.dart';
import 'views/root_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // debugPrint -> app log + console (appLog itself never prints, so this cannot loop)
  final consolePrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) appLog(message);
    consolePrint(message, wrapWidth: wrapWidth);
  };
  final flutterOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    appLog('[FLUTTER] ${details.exceptionAsString()}');
    flutterOnError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    appLog('[ERROR] uncaught: $error');
    return false; // the default handling still reports it
  };

  debugPrint('[APP] $kAppAbout');

  await Hive.initFlutter();
  final store = await NodeConfigStore.openHive();
  // 1.9.0 (L-4): the last proxy that worked
  Box<Map>? linkBox;
  try {
    linkBox = await Hive.openBox<Map>(kLinkBoxName);
  } catch (e) {
    debugPrint('[LINK] box $kLinkBoxName did not open: $e');
  }
  // 1.2.0: the Input Node cache and the mesh-scene database
  final meshController = MeshController(
    store: store,
    inputBackend: await HiveInputNodeBackend.open(),
    meshSceneBackend: await HiveMeshSceneBackend.open(),
    linkBox: linkBox,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: meshController),
        ChangeNotifierProvider.value(value: meshController.sceneRepository),
        ChangeNotifierProvider.value(value: meshController.inputNodes),
        ChangeNotifierProvider.value(value: meshController.meshScenes),
      ],
      child: const BleMeshApp(),
    ),
  );
}

class BleMeshApp extends StatelessWidget {
  const BleMeshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: const RootShell(),
    );
  }
}
