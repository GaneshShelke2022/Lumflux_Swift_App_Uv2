// network_status_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): the proxy link and every board of this
// network at a glance (connect / disconnect, health, reachability, command statistics); a board opens
// its diagnostics page.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/settings_styles.dart';
import '../boards/node_diagnostics_screen.dart';

class NetworkStatusScreen extends StatelessWidget {
  const NetworkStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final proxy = c.meshLink.proxy;
    final stats = c.commandStatsOf();
    final connected = c.proxyState == ProxyConnectionState.connected;
    final mediaQuery = MediaQuery.of(context);

    return Theme(
      data: SettingsTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: SettingsTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: SettingsTypography.textColor),
              onPressed: () => Navigator.pop(context),
            ),
            title: const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Mesh Network Status',
                style: SettingsTypography.titleStyle,
              ),
            ),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                Card(
                  color: AppColors.pureWhite,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(AppTheme.spaceLG),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Proxy link',
                          style: SettingsTypography.subtitleStyle,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'State: ${c.meshLink.state.name}',
                          style: SettingsTypography.secondaryStyle,
                        ),
                        Text(
                          proxy == null
                              ? 'Proxy: none'
                              : 'Proxy: ${c.getConnectedProxyDisplayName()} (${proxy.id}), RSSI ${proxy.rssi}',
                          style: SettingsTypography.secondaryStyle,
                        ),
                        if (c.linkMessage != null)
                          Text(
                            c.linkMessage!,
                            style: SettingsTypography.secondaryStyle.copyWith(
                              color: AppColors.dangerRed,
                            ),
                          ),
                        Text(
                          'Commands: ${stats.ok} confirmed, ${stats.notApplied} not applied, ${stats.noAnswer} no answer; '
                          'median ${stats.medianMs ?? '-'} ms, max ${stats.maxMs ?? '-'} ms',
                          style: SettingsTypography.captionStyle.copyWith(
                            color: SettingsTypography.secondaryColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            // 1.7.0: a disabled button looks disabled (V2: white "Connect" on the grey disabled fill,
                            // "Disconnect" grey in both states)
                            ElevatedButton(
                              onPressed:
                                  connected || c.isAutoConnectingProxy ? null : () => c.autoConnectProxy(userAction: true),
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.actionOrange),
                              child: Text(
                                'Connect',
                                style: SettingsTypography.labelStyle.copyWith(
                                  color: connected || c.isAutoConnectingProxy ? AppColors.mediumGray : AppColors.pureWhite,
                                ),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: connected || c.isAutoConnectingProxy ? c.disconnectProxy : null,
                              child: Text(
                                'Disconnect',
                                style: SettingsTypography.labelStyle.copyWith(
                                  color: connected || c.isAutoConnectingProxy
                                      ? SettingsTypography.secondaryColor
                                      : SettingsTypography.secondaryColor.withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spaceMD),
                const Text(
                  'Boards',
                  style: SettingsTypography.subtitleStyle,
                ),
                const SizedBox(height: 8),
                if (c.provisionedNodes.isEmpty)
                  Text(
                    'No board in this network yet.',
                    style: SettingsTypography.secondaryStyle.copyWith(
                      color: SettingsTypography.secondaryColor,
                    ),
                  ),
                for (final node in c.provisionedNodes)
                  Card(
                    color: AppColors.pureWhite,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    child: ListTile(
                      title: Text(
                        c.getNodeDisplayName(node.uuid),
                        style: SettingsTypography.bodyStyle,
                      ),
                      subtitle: Text(
                        '${c.knownUnicastOf(node.uuid) == null ? '' : '0x${c.knownUnicastOf(node.uuid)!.toRadixString(16)} - '}'
                        '${c.nodeStatusOf(node.uuid)} - ${c.lampsOfNode(node.uuid).length} tiles - '
                        'health ${c.healthOf(node.uuid).name}, ${c.session.reachOf(node.uuid).name}',
                        style: SettingsTypography.captionStyle.copyWith(
                          color: SettingsTypography.secondaryColor,
                        ),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: SettingsTypography.secondaryColor,
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => NodeDiagnosticsScreen(nodeUuid: node.uuid)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
