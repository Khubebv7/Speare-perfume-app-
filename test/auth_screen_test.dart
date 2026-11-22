import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speare/auth_screen.dart';
import 'package:speare/main.dart';

void main() {
  testWidgets('auth screen toggles between sign in and sign up', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: speareTheme(), home: const AuthScreen()));

    expect(find.byType(Wordmark), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);

    await tester.tap(find.text('New here? Create an account'));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
  });

  testWidgets('password can be shown and hidden', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: speareTheme(), home: const AuthScreen()));
    bool obscured() => tester.widget<EditableText>(find.byType(EditableText).last).obscureText;

    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(obscured(), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(obscured(), isTrue);
  });
}
