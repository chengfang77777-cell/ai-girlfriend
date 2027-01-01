import 'package:ai_girlfriend/presentation/widgets/glass.dart';
import 'package:ai_girlfriend/presentation/widgets/page_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('打开页面时带着自己的底色一起淡入，不会最后突然跳出来', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator, home: const Scaffold(body: Text('主页'))));
    navigator.currentState!.push(softRoute<void>(
        const Scaffold(backgroundColor: Colors.transparent, body: Text('设置'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final backdrop = find.ancestor(
        of: find.text('设置'), matching: find.byType(GlassBackdrop));
    expect(backdrop, findsOneWidget);
    // 底色跟着一起变淡，而且铺满，不跟着内容往右滑
    expect(find.ancestor(of: backdrop, matching: find.byType(FadeTransition)),
        findsWidgets);
    expect(tester.getRect(backdrop), Offset.zero & const Size(800, 600));
    expect(tester.getTopLeft(find.text('设置')).dx, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('设置')).dx, 0);
  });
}
