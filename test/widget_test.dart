import 'package:cctv_config_app/main.dart';
import 'package:cctv_config_app/services/cctv_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('CamConfig Pro renders and toggles Demo Mode with CCTV & NVR devices',
      (tester) async {
    final controller = CctvController();
    await tester.runAsync(() => controller.init());

    await tester.pumpWidget(CamConfigApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('CamConfig Pro'), findsOneWidget);
    expect(find.text('Scan Same Wi-Fi'), findsOneWidget);

    // Enable Demo Mode
    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();

    expect(find.text('Demo / Practice Mode ON'), findsOneWidget);
    expect(find.text('CP Plus 8CH NVR (Main Office)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Hikvision Bullet Cam (Main Gate)'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Hikvision Bullet Cam (Main Gate)'), findsOneWidget);

    // Switch to Quick NVR tab
    await tester.tap(find.text('Quick NVR'));
    await tester.pumpAndSettle();
    expect(find.text('Direct NVR Opener'), findsOneWidget);

    // Switch to Tools tab
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('RTSP URL Generator'), findsOneWidget);
    expect(find.text('Free Static IP Finder'), findsOneWidget);
  });
}
