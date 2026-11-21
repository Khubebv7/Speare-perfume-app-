import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speare/auth_screen.dart';
import 'package:speare/main.dart';

void main() {
  testWidgets('auth screen toggles between sign in and sign up', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: speareTheme(), home: const AuthScreen()));

    expect(find.text('SPEARE'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);

    await tester.tap(find.text('New here? Create an account'));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
  });
}
