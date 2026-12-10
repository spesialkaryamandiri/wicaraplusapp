import 'package:flutter_test/flutter_test.dart';
import 'package:wicaraplusapp/connectivity_service.dart';

void main() {
  test('ConnectivityService transitions between online and offline', () async {
    var reachable = false;
    final service = ConnectivityService(
      customProbe: () async => reachable,
      initialOnline: true,
    );

    expect(service.isOnline, isTrue);

    final firstCheck = await service.checkNow();
    expect(firstCheck, isFalse);
    expect(service.isOnline, isFalse);
    expect(service.hasCheckedOnce, isTrue);

    reachable = true;
    final secondCheck = await service.checkNow();
    expect(secondCheck, isTrue);
    expect(service.isOnline, isTrue);

    service.reportOffline();
    expect(service.isOnline, isFalse);

    service.reportOnline();
    expect(service.isOnline, isTrue);

    service.dispose();
  });
}
