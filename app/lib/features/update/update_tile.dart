import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme.dart';
import 'update_service.dart';

/// Profile row: "Check for updates" with the installed version.
class UpdateCheckTile extends StatefulWidget {
  const UpdateCheckTile({super.key});
  @override
  State<UpdateCheckTile> createState() => _UpdateCheckTileState();
}

class _UpdateCheckTileState extends State<UpdateCheckTile> {
  String? _version;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    if (!UpdateService.supported) return;
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = p.version);
    }, onError: (_) {});
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    await UpdateService.checkNow(context);
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!UpdateService.supported) return const SizedBox.shrink();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 56,
      leading: const Icon(Icons.system_update_rounded, color: Palette.ink),
      title: const Text('Check for updates', style: TextStyle(fontSize: 16)),
      subtitle: _version == null ? null : Text('You have $_version'),
      trailing: _checking
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.ink))
          : null,
      onTap: _checking ? null : _check,
    );
  }
}
