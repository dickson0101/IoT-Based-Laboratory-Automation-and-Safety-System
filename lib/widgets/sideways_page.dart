import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Turns the phone sideways while a page is open, and back when it closes.
mixin SidewaysPage<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }
}
