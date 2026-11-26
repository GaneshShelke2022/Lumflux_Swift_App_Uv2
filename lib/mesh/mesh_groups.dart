// mesh_groups.dart - Lumflux Swift 1.4.0 (19-Oct-2026): the groups of the phone's mesh network, as the room link
// needs them (V080_design.md C-80.7: "every room with a KIPL board gets a group address", allocated from the
// provisioner's group range by the mesh library).
//
// PluginGroupBackend is the plugin's MeshNetwork (addGroupWithName: the Nordic library picks the next free address
// of the selected provisioner's group range; removeGroup; groups). MapGroupBackend plays it in the tests. Both only
// touch the phone's database - no radio.

import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

/// The lowest dynamic group address and the first fixed one (0xFF00..0xFFFF are the fixed groups).
const int kFirstGroupAddress = 0xC000;
const int kFixedGroupsStart = 0xFF00;

/// True for a dynamic group address (0xC000..0xFEFF).
bool isGroupAddress(int address) => address >= kFirstGroupAddress && address < kFixedGroupsStart;

/// The groups of the phone's mesh network.
abstract class MeshGroupBackend {
  /// Address -> name of every group of the network.
  Future<Map<int, String>> groups();

  /// Adds a group named [name] at the next free address of this phone's group range; its address, or null when the
  /// network has none free (or no network is loaded).
  Future<int?> addGroup(String name);

  /// Removes the group [address] from the network's database; false when it is not there.
  Future<bool> removeGroup(int address);
}

/// [MeshGroupBackend] on the plugin's MeshNetwork (null while no network is loaded).
class PluginGroupBackend implements MeshGroupBackend {
  PluginGroupBackend(this.network);

  final IMeshNetwork? Function() network;

  @override
  Future<Map<int, String>> groups() async {
    final n = network();
    if (n == null) return const {};
    return {for (final g in await n.groups) g.address: g.name};
  }

  @override
  Future<int?> addGroup(String name) async {
    final n = network();
    if (n == null) return null;
    final group = await n.addGroupWithName(name);
    return group?.address;
  }

  @override
  Future<bool> removeGroup(int address) async {
    final n = network();
    if (n == null) return false;
    return n.removeGroup(address);
  }
}

/// [MeshGroupBackend] over a map (tests): addresses from 0xC000 up, the lowest free first, as the Nordic library
/// allocates them (MeshNetwork.nextAvailableGroupAddress).
class MapGroupBackend implements MeshGroupBackend {
  MapGroupBackend([Map<int, String>? groups]) : data = groups ?? {};

  final Map<int, String> data;

  /// False: [addGroup] fails (no free address).
  bool canAdd = true;

  int adds = 0;

  @override
  Future<Map<int, String>> groups() async => Map.of(data);

  @override
  Future<int?> addGroup(String name) async {
    if (!canAdd) return null;
    for (var a = kFirstGroupAddress; a < kFixedGroupsStart; a++) {
      if (!data.containsKey(a)) {
        data[a] = name;
        adds++;
        return a;
      }
    }
    return null;
  }

  @override
  Future<bool> removeGroup(int address) async => data.remove(address) != null;
}
