import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skuledu_app/main.dart';
import 'package:skuledu_app/screens/login_screen.dart';

void main() {
  testWidgets('SkulEduApp renders LoginScreen when logged out', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const SkulEduApp(
        isLoggedIn: false,
        appTitle: 'SkulEdu',
      ),
    );
    await tester.pump();

    expect(find.byType(SkulEduApp), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}