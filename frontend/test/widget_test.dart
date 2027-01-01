import 'package:cansays/app.dart';
import 'package:cansays/core/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Cansays app renders the discover shell', (tester) async {
    SharedPreferences.setMockInitialValues({'cansays_locale': 'en'});
    final state = AppState();
    await state.init();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(value: state, child: const CansaysApp()),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cansays'), findsWidgets);
    expect(find.text('Discover'), findsWidgets);
  });
}
