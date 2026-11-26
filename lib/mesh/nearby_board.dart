// nearby_board.dart - Lumflux Swift 1.2.1 (18-Oct-2026): what a Bluetooth advertisement says about a board.
//
// Keetronics' app test of 18-Oct-2026: the "Add board" radar kept searching and never listed the panel, and
// nothing told the tester why. 1.2.1 scans ALL advertisements (no service filter) and sorts them here:
//
//   unprovisioned   0x1827 (Mesh Provisioning Service) in the service list or the service data - a board
//                   waiting to be added; any vendor's node counts, as before
//   inMesh          a KIPL board advertising 0x1828 (Mesh Proxy) - it belongs to a mesh network already
//                   (this phone's or another one's, e.g. nRF Mesh from earlier tests)
//   configWindow    a KIPL board advertising the Touchmatik Glide service 12345678-...-90ab - its SW2+SW3
//                   configuration window is open (firmware V0.6.0 and later)
//   other           a KIPL board advertising neither - powered, but not in BLE Mesh mode
//
// Everything else (phones, watches, other vendors' proxies) is not shown. A board is recognised by its
// name: TPF01-ESP-PANEL advertises "KIPL-2M-XXYYZZ" (the input node "KIPL-..." too).
//
// 1.4.0 (V080_design.md C-80.7): an inMesh board whose 0x1828 service data carries THIS phone's network (its Network
// ID = k3(NetKey), or the Node Identity of one of its nodes - mesh_identity.dart) is ownNetwork: "In your network:
// <board name>", with no reset advice. 1.2.1 told the user to hold SW3 + SW4 on his own working boards; only a
// board of an unknown network keeps that text.
//
// 1.5.0 (V090_design.md C-90.4, L-90.1): a KTH key tag holder advertises KIPL-KTH-XXYYZZ - a KIPL name like every
// other (the rule [isKiplName] already takes it: it is listed, added and named like a 2M); its reset advice names its
// own keys, SW1 + SW3 (it has 3 keys: no SW4).
//
// 1.6.0 (ADIO_V020_design.md C-IO.1, C-IO.5): the AD IO Module advertises KIPL-IO-XXYYZZ (listed and added like every
// KIPL name); it has no keys - its reset advice is the power-cycle reset (power it off and on 4 times, < 6 s each).

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

import 'input_node_contract.dart' show isAdioName, kAdioPowerCycleResetText;
import 'kipl_contract.dart' show isKiplKthName, leaveMeshKeys;
import 'mesh_identity.dart';

enum BoardAdvertState { unprovisioned, inMesh, configWindow, other, ownNetwork }

final Uuid kMeshProvisioningService = Uuid.parse('1827');
final Uuid kMeshProxyService = Uuid.parse('1828');
final Uuid kGlideConfigService = Uuid.parse('12345678-1234-1234-1234-1234567890ab');

bool _has(DiscoveredDevice d, Uuid service) {
  final wanted = service.expanded;
  return d.serviceUuids.any((u) => u.expanded == wanted) || d.serviceData.keys.any((u) => u.expanded == wanted);
}

/// The service data of [service] in [d]'s advertisement, or null.
List<int>? serviceDataOf(DiscoveredDevice d, Uuid service) {
  final wanted = service.expanded;
  for (final entry in d.serviceData.entries) {
    if (entry.key.expanded == wanted) return entry.value;
  }
  return null;
}

/// A name of one of our boards: KIPL-2M-XXYYZZ, 1.5.0 KIPL-KTH-XXYYZZ (L-90.1), the input node's KIPL-...
bool isKiplName(String name) => name.toUpperCase().startsWith('KIPL');

/// The state [device] advertises, or null when it is not a board this app cares about. (Without the phone's
/// network a board in a mesh is [BoardAdvertState.inMesh]; [classifyBoardAdvert] tells this network's apart.)
BoardAdvertState? classifyAdvert(DiscoveredDevice device) {
  if (_has(device, kMeshProvisioningService)) return BoardAdvertState.unprovisioned;
  final ours = isKiplName(device.name);
  if (!ours) return null;
  if (_has(device, kMeshProxyService)) return BoardAdvertState.inMesh;
  if (_has(device, kGlideConfigService)) return BoardAdvertState.configWindow;
  return BoardAdvertState.other;
}

/// 1.4.0: [classifyAdvert], and an inMesh board whose 0x1828 service data names [identity]'s network (Network ID or
/// Node Identity) is [BoardAdvertState.ownNetwork]. With no identity (the network not read yet) as before.
(BoardAdvertState?, ProxyIdentity) classifyBoardAdvert(DiscoveredDevice device, MeshNetworkIdentity? identity) {
  final state = classifyAdvert(device);
  if (state != BoardAdvertState.inMesh || identity == null) return (state, ProxyIdentity.unknown);
  final id = identity.classify(serviceDataOf(device, kMeshProxyService));
  return (id.isOurs ? BoardAdvertState.ownNetwork : state, id);
}

/// A board seen during the scan that cannot be added now, and what the user can do about it.
class NearbyBoard {
  const NearbyBoard({
    required this.id,
    required this.name,
    required this.rssi,
    required this.state,
    this.nodeUuid,
    this.boardName,
    this.roomName,
  });

  factory NearbyBoard.of(DiscoveredDevice d, BoardAdvertState state,
          {String? nodeUuid, String? boardName, String? roomName}) =>
      NearbyBoard(
          id: d.id,
          name: d.name.isEmpty ? d.id : d.name,
          rssi: d.rssi,
          state: state,
          nodeUuid: nodeUuid,
          boardName: boardName,
          roomName: roomName);

  final String id;

  /// The advertised name (KIPL-2M-XXYYZZ) or the device id.
  final String name;
  final int rssi;
  final BoardAdvertState state;

  /// 1.4.0, ownNetwork: the node of this phone's list the board is (Node Identity: by its address; Network ID: by
  /// the MAC in a KIPL UUID), null when the radar cannot tell which node it is.
  final String? nodeUuid;

  /// 1.4.0, ownNetwork: the board's name in this app, and its room.
  final String? boardName;
  final String? roomName;

  /// 1.5.0 (L-90.1): the board advertises a KTH's name (KIPL-KTH-XXYYZZ).
  bool get isKth => isKiplKthName(name);

  /// The card's title: `In your network: <board name>` for this phone's boards, else the name and RSSI.
  String get title => state == BoardAdvertState.ownNetwork
      ? 'In your network: ${boardName ?? name}'
      : '$name ($rssi dBm)';

  /// 1.6.0 (C-IO.1): the board advertises the AD IO Module's name (KIPL-IO-XXYYZZ).
  bool get isAdio => isAdioName(name);

  /// One sentence for the scan screen. 1.5.0: the keys of the reset advice are a KTH's own on a KTH (SW1 + SW3).
  /// 1.6.0: an AD IO Module (no keys) is told the power-cycle reset (C-IO.5).
  String get hint {
    final leave = leaveMeshKeys(kth: isKth, spaced: true);
    switch (state) {
      case BoardAdvertState.inMesh:
        if (isAdio) {
          return 'already belongs to a mesh network. If it is not on your Home screen, reset it: '
              '$kAdioPowerCycleResetText Then scan again.';
        }
        return 'already belongs to a mesh network. If it is not on your Home screen, hold $leave for '
            '8 s on the panel (it leaves that network, LED blinks fast), then scan again.';
      case BoardAdvertState.configWindow:
        return 'is in its configuration window (Touchmatik Glide, LED double flash). Finish the upload or tap '
            '"Exit configuration mode" in Glide, then scan again.';
      case BoardAdvertState.other:
        return 'is powered but not in BLE Mesh mode. Upload a BLE Mesh file with Touchmatik Glide 1.2.0 '
            '(Connectivity: BLE Mesh) or update its firmware to V0.6.2 or later.';
      case BoardAdvertState.unprovisioned:
        return 'is waiting to be added - tap it.';
      case BoardAdvertState.ownNetwork:
        if (nodeUuid != null) {
          return 'is already in this phone\'s network${roomName == null ? '' : ' (room $roomName)'} - nothing to do.';
        }
        if (isAdio) {
          return 'uses this phone\'s network. If it is not on your Home screen, it was removed from this phone '
              'only. To reset it: $kAdioPowerCycleResetText Then add it again.';
        }
        return 'uses this phone\'s network. If it is not on your Home screen, it was removed from this phone '
            'only: hold $leave for 8 s on the panel to reset it, then add it again.';
    }
  }
}
