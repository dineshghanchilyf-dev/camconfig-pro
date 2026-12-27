import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/cctv_controller.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = CctvController();
  await controller.init();
  runApp(CamConfigApp(controller: controller));
}

class CamConfigApp extends StatelessWidget {
  const CamConfigApp({super.key, required this.controller});

  final CctvController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CamConfig Pro',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomeScreen(controller: controller),
    );
  }
}
