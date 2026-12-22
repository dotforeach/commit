import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Versión de la app para el pie de las pantallas ("Commit v1.1.0 (2)").
class VersionFooter extends StatelessWidget {
  const VersionFooter({super.key});
  static final _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
        future: _info,
        builder: (context, snap) {
          final i = snap.data;
          final text = i == null ? '' : 'Commit v${i.version} (${i.buildNumber})';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor))),
          );
        },
      );
}
