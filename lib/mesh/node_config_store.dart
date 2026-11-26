// node_config_store.dart - Lumflux Swift 1.1.0 (V0.6.0): what this phone has configured on each node.
//
// One NodeConfigRecord per node UUID (design 4.4, D6):
//   - binds and publications keyed by element index + model id (not by address);
//   - a model is bound only after a status 0x00, and once bound it is never demoted by a later
//     status (review P15: a late answer can arrive as an unbind); a missing answer leaves no trace;
//   - the last MAP read (raw pages, so page 0 + the map CRC tell whether the rest is still valid);
//   - user labels per device ('<type>:<number>'), which survive a re-add of the same board;
//   - everything except the labels is cleared when the node is provisioned again or its unicast
//     address changes.
//
// The storage is injected (NodeConfigBackend): the Hive box 'kipl_node_cfg_v1' in the app, a plain
// Map in the tests. Only primitives, lists and maps are stored, so no Hive adapter is needed.
//
// 1.4.0 (V080_design.md C-80.5, C-80.7): the room link of the node - per model of element 0 the room groups the node
// confirmed and the last refusal ([RoomLinkRecord], key 'roomLink'; a 1.3.0 record has none). Cleared with the
// configuration: a node provisioned again has no subscription. The record format stays 1 (a new optional key).
// 1.4.0 review fixes (review_apps_080 L-2, L-3): the models whose whole list the node confirmed (an Overwrite or a
// Delete All answered 0x00: 'exact') and the groups sent without an answer ('unsure': they may be on the node).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3): a publication's Publish Retransmit count as the node
// confirmed it ([PublicationRecord.retransmit], key 'retransmit' - absent in the records of earlier builds, which all
// wrote count 1, and absent while it is not known); the record format stays 1.

import 'package:hive/hive.dart';

import 'kipl_contract.dart';
import 'kipl_device_map.dart';

/// Hive box of the node records (design 4.9). device_meta_v1 is no longer written.
const String kNodeConfigBoxName = 'kipl_node_cfg_v1';

/// Format version of a stored record.
const int kNodeConfigRecordFormat = 1;

// =============================================================================================
// Storage backends
// =============================================================================================

/// Where the records live. Keys are normalised node UUIDs; values are the maps of
/// [NodeConfigRecord.toMap].
abstract class NodeConfigBackend {
  Iterable<String> get keys;
  Map<dynamic, dynamic>? read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> remove(String key);
}

/// A backend over a plain Map (tests, or a store that is not persisted).
class MapNodeConfigBackend implements NodeConfigBackend {
  MapNodeConfigBackend([Map<String, Map<dynamic, dynamic>>? data]) : data = data ?? {};

  final Map<String, Map<dynamic, dynamic>> data;

  @override
  Iterable<String> get keys => data.keys;

  @override
  Map<dynamic, dynamic>? read(String key) => data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

/// A backend over an open Hive box (the app: box [kNodeConfigBoxName]).
class HiveNodeConfigBackend implements NodeConfigBackend {
  HiveNodeConfigBackend(this.box);

  final Box<Map> box;

  @override
  Iterable<String> get keys => box.keys.whereType<String>();

  @override
  Map<dynamic, dynamic>? read(String key) => box.get(key);

  @override
  Future<void> write(String key, Map<String, dynamic> value) => box.put(key, value);

  @override
  Future<void> remove(String key) => box.delete(key);
}

// =============================================================================================
// Record parts
// =============================================================================================

/// One model of one element of a node.
class KiplModelRef {
  const KiplModelRef(this.elementIndex, this.modelId);

  /// 0 = element 0 (the panel), 1..N the device elements.
  final int elementIndex;

  /// SIG model id (16-bit) or vendor model id as the Nordic library numbers it (0x02E50001).
  final int modelId;

  /// The key inside a record: `<element>/<model id hex>`, e.g. `0/02e50001`, `3/1000`.
  String get key => NodeConfigRecord.modelKey(elementIndex, modelId);

  @override
  bool operator ==(Object other) =>
      other is KiplModelRef && other.elementIndex == elementIndex && other.modelId == modelId;

  @override
  int get hashCode => Object.hash(elementIndex, modelId);

  @override
  String toString() => 'element $elementIndex model 0x${modelId.toRadixString(16)}';
}

/// The bind state of one model.
class BindRecord {
  BindRecord({this.bound = false, this.status});

  /// True once a status 0x00 arrived. Never set back to false by a later status (P15).
  bool bound;

  /// The last status code received for this model (kept for the diagnostics page).
  int? status;

  Map<String, dynamic> toMap() => {'bound': bound, 'status': status};

  static BindRecord fromMap(Map<dynamic, dynamic> m) =>
      BindRecord(bound: m['bound'] == true, status: _intOrNull(m['status']));
}

/// What a model publishes to, from this phone's point of view.
enum KiplPublicationState {
  /// Nothing known about this model's publication.
  unknown,

  /// The model publishes nowhere.
  none,

  /// The model publishes to this phone.
  ours,

  /// The model publishes to another address (another phone): left alone (C-10.1, D7).
  foreign,

  /// The last Publication Set was answered with an error status.
  failed,
}

/// The publication of one model.
class PublicationRecord {
  PublicationRecord({this.publishAddress = 0, this.status, this.confirmed = false, this.retransmit});

  /// The publish address the node confirmed, or the one the composition shows (0 = none).
  int publishAddress;

  /// The last Publication Status code received, null when the address only comes from the
  /// composition.
  int? status;

  /// True once a Publication Status 0x00 confirmed [publishAddress]. A later error status does not
  /// undo it (as for binds).
  bool confirmed;

  /// 1.9.0 (L-3): the Publish Retransmit count the node confirmed for this phone's Publication Set; null = not known -
  /// a publication made by Lumflux before 1.9.0 (count 1, [kPublishRetransmitCountBefore190]), or one the phone only
  /// saw in the composition.
  int? retransmit;

  /// The state relative to this phone's provisioner unicast [ownAddress].
  KiplPublicationState stateFor(int ownAddress) {
    if (publishAddress != 0 && publishAddress == ownAddress) return KiplPublicationState.ours;
    if (publishAddress != 0) return KiplPublicationState.foreign;
    final s = status;
    if (s != null && s != kStatusSuccess && !confirmed) return KiplPublicationState.failed;
    return KiplPublicationState.none;
  }

  Map<String, dynamic> toMap() => {
        'address': publishAddress,
        'status': status,
        'confirmed': confirmed,
        if (retransmit != null) 'retransmit': retransmit,
      };

  static PublicationRecord fromMap(Map<dynamic, dynamic> m) => PublicationRecord(
        publishAddress: _intOrNull(m['address']) ?? 0,
        status: _intOrNull(m['status']),
        confirmed: m['confirmed'] == true,
        retransmit: _intOrNull(m['retransmit']),
      );
}

/// 1.4.0: a Subscription Add / Delete of the room link the node refused (a status that is not 0x00).
class RoomLinkRefusal {
  const RoomLinkRefusal({required this.group, required this.status, required this.add});

  final int group;

  /// The Subscription Status code (0x05 = no free subscription slot ...).
  final int status;

  /// True for an Add (the room group), false for a Delete (an old room's group).
  final bool add;

  Map<String, dynamic> toMap() => {'group': group, 'status': status, 'add': add};

  static RoomLinkRefusal? fromMap(Map<dynamic, dynamic> m) {
    final group = _intOrNull(m['group']);
    final status = _intOrNull(m['status']);
    if (group == null || status == null) return null;
    return RoomLinkRefusal(group: group, status: status, add: m['add'] != false);
  }

  @override
  String toString() => '${add ? 'add' : 'delete'} 0x${group.toRadixString(16)} refused 0x${status.toRadixString(16)}';
}

/// 1.4.0 (C-80.5, C-80.7): the room link of one node as this phone made it - per model of element 0 (the vendor DP
/// model 0x02E50001, the Scene Server 0x1203) the room groups the node confirmed with a Subscription Status 0x00, and
/// the last refusal. A missing answer leaves no trace (as for binds, review P15) - except that a group sent without
/// an answer may be on the node, so it is kept as [unsure] until the node says yes or no.
class RoomLinkRecord {
  RoomLinkRecord({
    Map<int, Set<int>>? added,
    Map<int, RoomLinkRefusal>? refused,
    Set<int>? exact,
    Map<int, Set<int>>? unsure,
  })  : added = added ?? {},
        refused = refused ?? {},
        exact = exact ?? {},
        unsure = unsure ?? {};

  /// Model id -> the room groups it is subscribed to (confirmed).
  final Map<int, Set<int>> added;

  /// Model id -> the last Add / Delete (Overwrite: an Add; Delete All: a Delete of 0x0000) it refused (cleared by its
  /// next success).
  final Map<int, RoomLinkRefusal> refused;

  /// Review L-2: the models whose WHOLE subscription list the node confirmed - an Overwrite or a Delete All answered
  /// 0x00 - so the list is exactly [groupsOf]. Any other model may hold more than this phone knows (an Add whose
  /// status was lost, a group of an earlier installation). Taken away before the next such message goes out.
  final Set<int> exact;

  /// Review L-2 / L-3: model id -> the groups an Add, an Overwrite or a Delete was sent for without an answer yet: the
  /// node may hold them, so they leave with the confirmed ones when the board leaves the room, and a deleted room's
  /// group stays in the network while a board may hold it. Cleared by the node's answer.
  final Map<int, Set<int>> unsure;

  bool get isEmpty =>
      added.values.every((g) => g.isEmpty) && refused.isEmpty && exact.isEmpty && unsure.values.every((g) => g.isEmpty);

  /// The room groups [modelId] confirmed.
  Set<int> groupsOf(int modelId) => added[modelId] ?? const {};

  /// The groups an unanswered Add, Overwrite or Delete of [modelId] may have left on the node.
  Set<int> unsureOf(int modelId) => unsure[modelId] ?? const {};

  /// The whole list of [modelId] when the node confirmed it (Overwrite / Delete All), else null: not known.
  Set<int>? exactListOf(int modelId) => exact.contains(modelId) ? groupsOf(modelId) : null;

  /// Every room group any model confirmed.
  Set<int> get allGroups => {for (final g in added.values) ...g};

  /// Every room group the node may hold: confirmed, or sent without an answer (review L-2).
  Set<int> get allMaybeGroups => {...allGroups, for (final g in unsure.values) ...g};

  void _settled(int modelId, int group) {
    final maybe = unsure[modelId];
    maybe?.remove(group);
    if (maybe != null && maybe.isEmpty) unsure.remove(modelId);
  }

  void noteAdded(int modelId, int group) {
    added.putIfAbsent(modelId, () => <int>{}).add(group);
    _settled(modelId, group);
    refused.remove(modelId);
  }

  void noteDeleted(int modelId, int group) {
    final groups = added[modelId];
    groups?.remove(group);
    if (groups != null && groups.isEmpty) added.remove(modelId);
    _settled(modelId, group);
    final last = refused[modelId];
    if (last != null && !last.add && last.group == group) refused.remove(modelId);
  }

  /// Review L-2: the node confirmed an Overwrite with [group] (its list is [group] now) or a Delete All ([group] null:
  /// its list is empty).
  void noteListSet(int modelId, int? group) {
    if (group == null) {
      added.remove(modelId);
    } else {
      added[modelId] = {group};
    }
    exact.add(modelId);
    unsure.remove(modelId);
    refused.remove(modelId);
  }

  /// Before a message that changes [modelId]'s list goes out: [wholeList] (an Overwrite / a Delete All) - the list is
  /// not known for sure until the answer; [group] (an Add's, an Overwrite's, a Delete's) - it may be on the node from
  /// now on, until the node's answer settles it.
  void noteSending(int modelId, {int? group, bool wholeList = false}) {
    if (wholeList) exact.remove(modelId);
    if (group != null) unsure.putIfAbsent(modelId, () => <int>{}).add(group);
  }

  /// [noteSending] taken back: the message never left the phone (its first attempt found no proxy link - MeshRequests
  /// hands nothing to the library then). [wasExact] / [wasUnsure]: what the record said before.
  void noteNotSent(int modelId, {int? group, required bool wasExact, required bool wasUnsure}) {
    if (wasExact) exact.add(modelId);
    if (group != null && !wasUnsure) _settled(modelId, group);
  }

  void noteRefused(int modelId, int group, int status, {required bool add}) {
    refused[modelId] = RoomLinkRefusal(group: group, status: status, add: add);
    // a refused Add left nothing on the node
    if (add) _settled(modelId, group);
  }

  void clear() {
    added.clear();
    refused.clear();
    exact.clear();
    unsure.clear();
  }

  Map<String, dynamic> toMap() => {
        'added': {
          for (final e in added.entries)
            if (e.value.isNotEmpty) _modelHex(e.key): (e.value.toList()..sort()),
        },
        'refused': {for (final e in refused.entries) _modelHex(e.key): e.value.toMap()},
        if (exact.isNotEmpty) 'exact': [for (final m in exact.toList()..sort()) _modelHex(m)],
        if (unsure.values.any((g) => g.isNotEmpty))
          'unsure': {
            for (final e in unsure.entries)
              if (e.value.isNotEmpty) _modelHex(e.key): (e.value.toList()..sort()),
          },
      };

  static String _modelHex(int modelId) => modelId.toRadixString(16).padLeft(isVendorModelId(modelId) ? 8 : 4, '0');

  static RoomLinkRecord fromMap(Object? raw) {
    final record = RoomLinkRecord();
    if (raw is! Map) return record;
    final added = raw['added'];
    if (added is Map) {
      added.forEach((k, v) {
        final model = k is String ? int.tryParse(k, radix: 16) : null;
        if (model == null || v is! List) return;
        final groups = {for (final g in v) if (g is num) g.toInt()};
        if (groups.isNotEmpty) record.added[model] = groups;
      });
    }
    final refused = raw['refused'];
    if (refused is Map) {
      refused.forEach((k, v) {
        final model = k is String ? int.tryParse(k, radix: 16) : null;
        final refusal = v is Map ? RoomLinkRefusal.fromMap(v) : null;
        if (model != null && refusal != null) record.refused[model] = refusal;
      });
    }
    // review fixes: a record of the first 1.4.0 build has neither - its lists are then not known (sent again)
    final exact = raw['exact'];
    if (exact is List) {
      for (final k in exact) {
        final model = k is String ? int.tryParse(k, radix: 16) : null;
        if (model != null) record.exact.add(model);
      }
    }
    final unsure = raw['unsure'];
    if (unsure is Map) {
      unsure.forEach((k, v) {
        final model = k is String ? int.tryParse(k, radix: 16) : null;
        if (model == null || v is! List) return;
        final groups = {for (final g in v) if (g is num) g.toInt()};
        if (groups.isNotEmpty) record.unsure[model] = groups;
      });
    }
    return record;
  }

  @override
  String toString() => 'RoomLinkRecord(added ${{
        for (final e in added.entries) _modelHex(e.key): [for (final g in e.value) g.toRadixString(16)]
      }}, exact ${[for (final m in exact) _modelHex(m)]}, unsure ${{
        for (final e in unsure.entries) _modelHex(e.key): [for (final g in e.value) g.toRadixString(16)]
      }}, refused $refused)';
}

// =============================================================================================
// The record of one node
// =============================================================================================

/// Everything this phone knows it configured on one node.
class NodeConfigRecord {
  NodeConfigRecord({
    required String uuid,
    required this.unicast,
    this.generation = 1,
    Map<String, BindRecord>? binds,
    Map<String, PublicationRecord>? publications,
    List<List<int>>? mapPages,
    this.configComplete = false,
    Map<String, String>? labels,
    Map<String, Object?>? notes,
    RoomLinkRecord? roomLink,
  })  : uuid = normalizeNodeUuid(uuid),
        binds = binds ?? {},
        publications = publications ?? {},
        mapPages = mapPages ?? [],
        labels = labels ?? {},
        notes = notes ?? {},
        roomLink = roomLink ?? RoomLinkRecord();

  /// Node UUID, normalised (no dashes, lower case).
  final String uuid;

  /// The node's primary unicast address when this configuration was made (0 = not yet known).
  int unicast;

  /// Counts the provisionings of this board seen by this phone (+1 at every reset).
  int generation;

  /// Bind state per model, keyed by [modelKey].
  final Map<String, BindRecord> binds;

  /// Publication per model, keyed by [modelKey].
  final Map<String, PublicationRecord> publications;

  /// The last MAP read, as raw page parameters (page 0 first); empty = none.
  List<List<int>> mapPages;

  /// Every model bound and every publication ours-or-foreign (set by the configurator).
  bool configComplete;

  /// User labels per device, keyed by [KiplDeviceId.labelKey] (`<type>:<number>`). Kept on re-add.
  final Map<String, String> labels;

  /// Free-form values other parts of the app keep with the node's configuration (for example the
  /// last health or the "n of m" progress). Primitives, lists and maps only. Cleared with the
  /// configuration.
  final Map<String, Object?> notes;

  /// 1.4.0: the room link this phone set up on the node (C-80.5). Cleared with the configuration.
  final RoomLinkRecord roomLink;

  /// The key of a model inside [binds] and [publications]: `<element>/<model id in hex>`, 4 digits for
  /// a SIG model, 8 for a vendor model ('0/02e50001', '3/1000').
  static String modelKey(int elementIndex, int modelId) =>
      '$elementIndex/${modelId.toRadixString(16).padLeft(isVendorModelId(modelId) ? 8 : 4, '0')}';

  // ---- binds

  BindRecord? bind(int elementIndex, int modelId) => binds[modelKey(elementIndex, modelId)];

  bool isBound(int elementIndex, int modelId) => bind(elementIndex, modelId)?.bound ?? false;

  /// Records a Config Model App Status. [status] null (no answer) leaves no trace; 0x00 binds;
  /// any other status is kept as an error unless the model is already bound (never demoted).
  void noteBind(int elementIndex, int modelId, int? status) {
    if (status == null) return;
    final key = modelKey(elementIndex, modelId);
    final entry = binds.putIfAbsent(key, () => BindRecord());
    entry.status = status;
    if (status == kStatusSuccess) entry.bound = true;
  }

  // ---- publications

  PublicationRecord? publication(int elementIndex, int modelId) => publications[modelKey(elementIndex, modelId)];

  KiplPublicationState publicationState(int elementIndex, int modelId, int ownAddress) =>
      publication(elementIndex, modelId)?.stateFor(ownAddress) ?? KiplPublicationState.unknown;

  /// Records a Config Model Publication Status. [status] null (no answer) leaves no trace.
  /// 0x00 confirms the echoed [publishAddress]; an error status is kept, but does not undo an
  /// earlier confirmation. 1.9.0 (L-3): [retransmit] - the Publish Retransmit count it confirmed (null: not known).
  void notePublicationStatus(int elementIndex, int modelId, int? status, {int publishAddress = 0, int? retransmit}) {
    if (status == null) return;
    final entry = publications.putIfAbsent(modelKey(elementIndex, modelId), () => PublicationRecord());
    entry.status = status;
    if (status == kStatusSuccess) {
      entry.publishAddress = publishAddress;
      entry.confirmed = true;
      entry.retransmit = retransmit;
    }
  }

  /// 1.9.0 (L-3): the Publish Retransmit count model [modelId] of element [elementIndex] publishes to this phone with -
  /// its record's, else [kPublishRetransmitCountBefore190] (every publication of an earlier build). Null when it does
  /// not publish to [ownAddress].
  int? retransmitOf(int elementIndex, int modelId, int ownAddress) {
    final p = publication(elementIndex, modelId);
    if (p == null || p.stateFor(ownAddress) != KiplPublicationState.ours) return null;
    return p.retransmit ?? kPublishRetransmitCountBefore190;
  }

  /// Records the publish address the composition (the plugin's element list) shows for a model.
  /// A non-zero address always counts (another phone may have taken the model over); 0 does not
  /// erase an address the node confirmed to this phone.
  void notePublicationSeen(int elementIndex, int modelId, int publishAddress) {
    final key = modelKey(elementIndex, modelId);
    final entry = publications[key];
    if (entry == null) {
      publications[key] = PublicationRecord(publishAddress: publishAddress);
      return;
    }
    if (publishAddress == 0 && entry.confirmed) return;
    if (publishAddress != entry.publishAddress) {
      entry.confirmed = false;
      entry.retransmit = null; // 1.9.0: another publication than the one confirmed - its count is not known
    }
    entry.publishAddress = publishAddress;
  }

  // ---- whole-node checks

  /// True when every model of [models] is bound.
  bool allBound(Iterable<KiplModelRef> models) => models.every((m) => isBound(m.elementIndex, m.modelId));

  /// True when every model of [models] publishes to this phone or to another phone.
  bool allPublishedOursOrForeign(Iterable<KiplModelRef> models, int ownAddress) => models.every((m) {
        final state = publicationState(m.elementIndex, m.modelId, ownAddress);
        return state == KiplPublicationState.ours || state == KiplPublicationState.foreign;
      });

  /// True when at least one model of [models] publishes to another phone (health foreignPublication).
  bool anyForeignPublication(Iterable<KiplModelRef> models, int ownAddress) => models
      .any((m) => publicationState(m.elementIndex, m.modelId, ownAddress) == KiplPublicationState.foreign);

  // ---- MAP cache

  /// The cached MAP, decoded and CRC-checked, or null.
  KiplDeviceMap? get map => mapPages.isEmpty ? null : KiplDeviceMap.fromPages(mapPages);

  /// The map CRC of the cached MAP, or null (C-10.1 step 4: page 0 is always read; the other pages
  /// only when its map CRC differs from this one).
  int? get mapCrc => map?.header.mapCrc;

  // ---- labels

  /// The user label of [device], or null when the user never named it.
  String? labelOf(KiplDeviceId device) => labels[device.labelKey];

  /// Sets ([label] non-empty) or clears ([label] null or blank) the user label of [device].
  void setLabel(KiplDeviceId device, String? label) {
    final text = label?.trim() ?? '';
    if (text.isEmpty) {
      labels.remove(device.labelKey);
    } else {
      labels[device.labelKey] = text;
    }
  }

  // ---- reset

  /// Forgets the configuration (binds, publications, MAP, complete flag, notes, 1.4.0: the room link), keeps the
  /// labels.
  void clearConfiguration() {
    binds.clear();
    publications.clear();
    mapPages = [];
    configComplete = false;
    notes.clear();
    roomLink.clear();
  }

  // ---- persistence

  Map<String, dynamic> toMap() => {
        'v': kNodeConfigRecordFormat,
        'uuid': uuid,
        'unicast': unicast,
        'generation': generation,
        'binds': {for (final e in binds.entries) e.key: e.value.toMap()},
        'publications': {for (final e in publications.entries) e.key: e.value.toMap()},
        'map': [for (final page in mapPages) List<int>.of(page)],
        'complete': configComplete,
        'labels': Map<String, String>.of(labels),
        'notes': Map<String, Object?>.of(notes),
        if (!roomLink.isEmpty) 'roomLink': roomLink.toMap(),
      };

  /// Rebuilds a record from [toMap] output (also as Hive returns it: `Map<dynamic, dynamic>`,
  /// `List<dynamic>`). Null for a map that is not a record of a known format.
  static NodeConfigRecord? fromMap(Map<dynamic, dynamic> m) {
    final uuid = m['uuid'];
    if (uuid is! String || uuid.isEmpty) return null;
    final format = _intOrNull(m['v']) ?? kNodeConfigRecordFormat;
    if (format != kNodeConfigRecordFormat) return null;
    final binds = <String, BindRecord>{};
    final rawBinds = m['binds'];
    if (rawBinds is Map) {
      rawBinds.forEach((k, v) {
        if (k is String && v is Map) binds[k] = BindRecord.fromMap(v);
      });
    }
    final publications = <String, PublicationRecord>{};
    final rawPubs = m['publications'];
    if (rawPubs is Map) {
      rawPubs.forEach((k, v) {
        if (k is String && v is Map) publications[k] = PublicationRecord.fromMap(v);
      });
    }
    final pages = <List<int>>[];
    final rawMap = m['map'];
    if (rawMap is List) {
      for (final page in rawMap) {
        if (page is List) pages.add([for (final b in page) (b as num).toInt() & 0xFF]);
      }
    }
    final labels = <String, String>{};
    final rawLabels = m['labels'];
    if (rawLabels is Map) {
      rawLabels.forEach((k, v) {
        if (k is String && v is String) labels[k] = v;
      });
    }
    final notes = <String, Object?>{};
    final rawNotes = m['notes'];
    if (rawNotes is Map) {
      rawNotes.forEach((k, v) {
        if (k is String) notes[k] = v;
      });
    }
    return NodeConfigRecord(
      uuid: uuid,
      unicast: _intOrNull(m['unicast']) ?? 0,
      generation: _intOrNull(m['generation']) ?? 1,
      binds: binds,
      publications: publications,
      mapPages: pages,
      configComplete: m['complete'] == true,
      labels: labels,
      notes: notes,
      roomLink: RoomLinkRecord.fromMap(m['roomLink']),
    );
  }
}

int? _intOrNull(Object? v) => v is num ? v.toInt() : null;

// =============================================================================================
// The store
// =============================================================================================

/// All node records, kept in memory and written through to the backend on every change.
///
/// Every method takes the node UUID in any spelling (dashes, case); records are keyed by the
/// normalised UUID. Changes are visible at once in memory; the returned Future completes when the
/// backend has written them.
class NodeConfigStore {
  NodeConfigStore(this.backend) {
    for (final key in backend.keys.toList()) {
      final raw = backend.read(key);
      if (raw == null) continue;
      final record = NodeConfigRecord.fromMap(raw);
      if (record != null) _records[record.uuid] = record;
    }
  }

  /// Opens the Hive box [kNodeConfigBoxName] (Hive must be initialised, as main.dart does).
  static Future<NodeConfigStore> openHive({String boxName = kNodeConfigBoxName}) async =>
      NodeConfigStore(HiveNodeConfigBackend(await Hive.openBox<Map>(boxName)));

  final NodeConfigBackend backend;
  final Map<String, NodeConfigRecord> _records = {};

  /// Every record.
  Iterable<NodeConfigRecord> get records => _records.values;

  /// The record of [uuid], or null.
  NodeConfigRecord? record(String uuid) => _records[normalizeNodeUuid(uuid)];

  /// Writes [record] to the backend (after changing it directly).
  Future<void> save(NodeConfigRecord record) {
    _records[record.uuid] = record;
    return backend.write(record.uuid, record.toMap());
  }

  /// The record of a node about to be configured. Creates it when absent; when the node's unicast
  /// changed (it was provisioned again), forgets its configuration first ([resetForProvisioning]).
  Future<NodeConfigRecord> ensureGeneration(String uuid, int unicast) async {
    final current = record(uuid);
    if (current == null) {
      final created = NodeConfigRecord(uuid: uuid, unicast: unicast);
      await save(created);
      return created;
    }
    if (current.unicast != unicast) return resetForProvisioning(uuid, unicast);
    return current;
  }

  /// Right after provisioning (design 4.5 step 7): binds, publications, MAP and notes are forgotten,
  /// labels are kept, the generation goes up.
  Future<NodeConfigRecord> resetForProvisioning(String uuid, int unicast) async {
    final current = record(uuid);
    if (current == null) {
      final created = NodeConfigRecord(uuid: uuid, unicast: unicast);
      await save(created);
      return created;
    }
    current.clearConfiguration();
    current.unicast = unicast;
    current.generation += 1;
    await save(current);
    return current;
  }

  /// Records a bind status (see [NodeConfigRecord.noteBind]). Returns false when nothing was
  /// recorded (no answer, or no record for [uuid]).
  Future<bool> noteBind(String uuid, int elementIndex, int modelId, int? status) async {
    final rec = record(uuid);
    if (rec == null || status == null) return false;
    rec.noteBind(elementIndex, modelId, status);
    await save(rec);
    return true;
  }

  /// Records a Publication Status (see [NodeConfigRecord.notePublicationStatus]).
  Future<bool> notePublicationStatus(String uuid, int elementIndex, int modelId, int? status,
      {int publishAddress = 0, int? retransmit}) async {
    final rec = record(uuid);
    if (rec == null || status == null) return false;
    rec.notePublicationStatus(elementIndex, modelId, status, publishAddress: publishAddress, retransmit: retransmit);
    await save(rec);
    return true;
  }

  /// Records the publish address the composition shows (see [NodeConfigRecord.notePublicationSeen]).
  Future<bool> notePublicationSeen(String uuid, int elementIndex, int modelId, int publishAddress) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.notePublicationSeen(elementIndex, modelId, publishAddress);
    await save(rec);
    return true;
  }

  /// Caches a MAP that was read and checked.
  Future<bool> noteMap(String uuid, KiplDeviceMap map) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.mapPages = [for (final page in map.rawPages) List<int>.of(page)];
    await save(rec);
    return true;
  }

  /// Sets the "configuration complete" flag.
  Future<bool> setConfigComplete(String uuid, bool complete) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.configComplete = complete;
    await save(rec);
    return true;
  }

  /// The user label of a device of node [uuid], or null.
  String? labelOf(String uuid, KiplDeviceId device) => record(uuid)?.labelOf(device);

  /// Sets or clears a user label. A node without a record gets one (unicast 0), so a label can be
  /// given before the node is configured; [ensureGeneration] keeps it.
  Future<void> setLabel(String uuid, KiplDeviceId device, String? label) async {
    final rec = record(uuid) ?? NodeConfigRecord(uuid: uuid, unicast: 0, generation: 0);
    rec.setLabel(device, label);
    await save(rec);
  }

  /// Sets ([value] non-null) or removes a free-form note of node [uuid].
  Future<bool> setNote(String uuid, String key, Object? value) async {
    final rec = record(uuid);
    if (rec == null) return false;
    if (value == null) {
      rec.notes.remove(key);
    } else {
      rec.notes[key] = value;
    }
    await save(rec);
    return true;
  }

  /// 1.4.0: the node confirmed (Subscription Status 0x00) that [modelId] of element 0 is subscribed to the room group
  /// [group] ([added] true) or no longer is ([added] false). False when the node has no record.
  Future<bool> noteRoomLink(String uuid, int modelId, int group, {required bool added}) async {
    final rec = record(uuid);
    if (rec == null) return false;
    if (added) {
      rec.roomLink.noteAdded(modelId, group);
    } else {
      rec.roomLink.noteDeleted(modelId, group);
    }
    await save(rec);
    return true;
  }

  /// 1.4.0: the node refused a Subscription Add ([add] true) or Delete of [group] on [modelId] with [status].
  Future<bool> noteRoomLinkRefused(String uuid, int modelId, int group, int status, {required bool add}) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.roomLink.noteRefused(modelId, group, status, add: add);
    await save(rec);
    return true;
  }

  /// 1.4.0 review fix (L-2): the node confirmed an Overwrite of [modelId]'s list with [group], or a Delete All
  /// ([group] null) - its list is exactly that now.
  Future<bool> noteRoomLinkSet(String uuid, int modelId, int? group) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.roomLink.noteListSet(modelId, group);
    await save(rec);
    return true;
  }

  /// 1.4.0 review fix (L-2, L-3): written BEFORE a room-link message goes out (RoomLinkRecord.noteSending): a lost
  /// answer then leaves the record saying "not known" instead of what was true before the message.
  Future<bool> noteRoomLinkSending(String uuid, int modelId, {int? group, bool wholeList = false}) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.roomLink.noteSending(modelId, group: group, wholeList: wholeList);
    await save(rec);
    return true;
  }

  /// A room-link message [noteRoomLinkSending] noted did not go out at all (no proxy link at its first attempt): the
  /// record says again what it said before (RoomLinkRecord.noteNotSent) - nothing sent, nothing in the record.
  Future<bool> noteRoomLinkNotSent(String uuid, int modelId,
      {int? group, required bool wasExact, required bool wasUnsure}) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.roomLink.noteNotSent(modelId, group: group, wasExact: wasExact, wasUnsure: wasUnsure);
    await save(rec);
    return true;
  }

  /// Forgets the configuration of a node but keeps its labels (a re-add will follow).
  Future<bool> clearConfiguration(String uuid) async {
    final rec = record(uuid);
    if (rec == null) return false;
    rec.clearConfiguration();
    await save(rec);
    return true;
  }

  /// Deletes the whole record of a node, labels included (the node was removed for good).
  Future<void> forget(String uuid) async {
    final key = normalizeNodeUuid(uuid);
    _records.remove(key);
    await backend.remove(key);
  }
}
