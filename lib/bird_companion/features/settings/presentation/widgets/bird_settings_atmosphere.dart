import 'package:flutter/material.dart';

class BirdSettingsAtmosphere extends StatelessWidget {
  const BirdSettingsAtmosphere({super.key, this.home = false});

  final bool home;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: Key(home ? 'v1-device-background' : 'v1-settings-background'),
    color: Colors.white,
  );
}
