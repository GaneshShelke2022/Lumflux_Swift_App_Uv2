// lamp_tiles.dart - Lumflux Swift 1.1.0 (V0.6.0): the tiles and the per-node health the views show
// (design 4.4 "Tile model", "Controls per device type", 4.8 banners).
//
// One tile = one device element of a node. Element 0 of a KIPL node (the panel itself) is never a
// tile; a generic node (not KIPL layout 1) gets one OnOff tile per Generic OnOff Server (D9).
// Statuses are the truth (D5): a tile shows the state the node last reported, plus the target of a
// command while it runs; the CommandEngine is the only code that changes those four fields.
//
// Pure Dart (no Flutter, no plugin calls): test/lamp_tiles_test.dart builds tiles from fake
// compositions and checks the health and banner rules.
//
// 1.4.0 (V080_design.md C-80.4): a tile carries the module of its device (the MAP entry's b4..b6: which board of a
// 4M / 6M / 8M chain holds its relay, or none - a key-only device); room_tiles.dart groups and counts with it.
// 1.4.0 review fix (review_apps_080 L-6): [LampElement.sceneOrService] (was roomWideNoRelay - a scene is not
// room-wide, C-80.5) and [LampElement.isLoad] (L-4: what All ON / OFF and Room ON / OFF may switch).
// 1.5.0 (V090_design.md C-90.4): the banner of a KTH that left the mesh names its keys, SW1+SW3 ([nodeBanner] kth).
// 1.8.0 (GWE_V093_design.md L-93.6): a DND / MMR / laundry tap the board did not carry out says why - the boards refuse
// them from the network while no key card is in the room (C-91.2) - "refused - no key card in the room".
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-6, L-9, S-5): only DND is refused without the card now -
// MMR and laundry work with or without it, and a tap of theirs the board did not carry out gets the loads' text; a tile
// keeps what its own board reported ([LampElement.reportedOnOff] / [LampElement.reportedLevel]) next to the truth it
// shows, and a key-only tile whose board stays out of step with its owner is marked ([LampElement.outOfStep],
// [keyOnlyDiffers], [kOutOfStepText]); [LampElement.nodeKey] is the normalised board UUID, made once per tile.

import '../mesh/command_engine.dart';
import '../mesh/kipl_contract.dart';
import '../mesh/kipl_device_map.dart';
import '../mesh/kipl_level_map.dart';
import '../mesh/mesh_link.dart' show NodeReach;
import '../mesh/node_config_store.dart';
import '../mesh/node_configurator.dart';

/// binding: the node is still being configured; ready: every model of the element is bound (status
/// 0x00); failed: a configuration run ended without binding it.
enum LampBindState { binding, ready, failed }

/// The proxy link as the views show it.
enum ProxyConnectionState { disconnected, connecting, connected, failed }

/// One tile = one device element of a node (design 4.4; the class keeps its 1.0.0 name).
class LampElement implements CommandTile {
  LampElement({
    required this.nodeUuid,
    required this.nodeUnicastAddress,
    required this.elementIndex,
    required this.elementAddress,
    this.location = 0,
    this.deviceType = -1,
    this.deviceNumber = 0,
    required this.label,
    this.userLabel = false,
    this.hasOnOff = true,
    this.hasLevel = false,
    this.onOffOnOk = true,
    this.levelSetOk = false,
    this.levelDp = 0,
    this.levelMin = 0,
    this.levelMax = 1,
    this.onOff,
    this.level,
    this.bindState = LampBindState.binding,
    this.module,
  });

  final String nodeUuid;

  /// 1.9.0 (L-8): [nodeUuid] normalised (no dashes, lower case) - made once, compared everywhere.
  late final String nodeKey = normalizeNodeUuid(nodeUuid);

  @override
  final int nodeUnicastAddress;

  /// 1..N on a KIPL node (element 0, the panel, is never a tile); the element's position on a
  /// generic node.
  final int elementIndex;

  /// nodeUnicastAddress + elementIndex.
  @override
  final int elementAddress;

  /// GATT Location ordinal of the element (C-6.3); whatever the node reports on a generic node.
  final int location;

  /// deviceOfLocation(location) (or the MAP entry); -1 on a generic node or an unknown Location.
  @override
  final int deviceType;

  /// 1-based device number; on a generic node the tile's position among its OnOff servers.
  @override
  final int deviceNumber;

  /// The user's label (store) or the default label of design 4.4.
  String label;

  /// True when [label] is the user's own.
  bool userLabel;

  /// Composition (0x1000 / 0x1002), MAP b0 / b1.
  @override
  bool hasOnOff;
  @override
  bool hasLevel;

  /// MAP b2 / b3 (true / hasLevel when there is no MAP).
  @override
  bool onOffOnOk;
  @override
  bool levelSetOk;

  /// MAP dp_word / min / max, else the C-7 defaults of the device type.
  @override
  int levelDp;
  @override
  int levelMin;
  @override
  int levelMax;

  /// TRUTH: the last OnOff status (null = unknown).
  @override
  bool? onOff;

  /// TRUTH: the last Level status, int16 (null = unknown).
  @override
  int? level;

  /// The OnOff target while a command runs.
  @override
  bool? pendingOnOff;

  /// The raw value target (slider units; curtain 0 stop, 1 open, 2 close) while a Level command runs.
  @override
  int? pendingValue;

  /// 1.9.0 (L-6): what this tile's OWN board last reported (its OnOff Status, STATES, DP STATUS) - for a key-only tile
  /// that is its board's mirror, while [onOff] / [level] show the owner's truth. Null = nothing reported yet.
  bool? reportedOnOff;
  int? reportedLevel;

  /// 1.9.0 (L-6): a key-only tile whose board has reported another state than its owner's for 1.5 s (confirmed by one
  /// STATES GET): the board's key LED is wrong - "This panel is out of step".
  bool outOfStep = false;

  LampBindState bindState;

  /// 1.4.0 (C-80.4): the module of the device's relay - 0 = the master board (the one with the ESP32), 1 = the
  /// second board of the chain ...; [kMapModuleNoRelay] = no relay on this node (a key-only device, served by the
  /// room link); null = not known (firmware 0.7.0 and older, no MAP, a generic node).
  int? module;

  /// 1.4.0: a key-only device of this node - a load whose relay is on another master of the room (C-80.4, C-80.5).
  /// Not a scene or a service: those have no relay on any master (their module is 7 too, [sceneOrService]).
  bool get keyOnly => module == kMapModuleNoRelay && !isNoRelayDeviceType(deviceType);

  /// 1.4.0: a scene or a service device (occupancy, DND, MMR, laundry) of a V0.8.0 board - no relay anywhere. The
  /// services are room-wide (C-80.5: one state for the room, kept by every master); a scene is the board's own.
  /// Review fix L-6: the first 1.4.0 build called this roomWideNoRelay.
  bool get sceneOrService => module == kMapModuleNoRelay && isNoRelayDeviceType(deviceType);

  /// 1.4.0 review fix (L-4): a load - not a scene and not a service (occupancy, DND, MMR, laundry), whatever the
  /// firmware says about modules. All ON / OFF and Room ON / OFF switch loads only: switching every DND, MMR and
  /// laundry on together and recalling every scene of every board in turn is nothing anyone wants.
  bool get isLoad => !isNoRelayDeviceType(deviceType);

  /// The label key of this tile's device in the node's store record.
  KiplDeviceId get labelDevice => KiplDeviceId(deviceType, deviceNumber);

  /// What the switch shows: the pending target, else the truth, else off.
  bool get displayOn => pendingOnOff ?? onOff ?? false;

  bool get isReady => bindState == LampBindState.ready;

  /// A curtain with a Level: Open / Stop / Close buttons instead of a switch (design 4.4).
  bool get hasCurtainButtons => deviceType == kDevCurtain && hasLevel;

  /// Fan 0..4, dimmer 0..10, thermostat 16..32 (MAP range): a slider.
  bool get hasSlider =>
      hasLevel && (deviceType == kDevFan || deviceType == kDevDimmer || deviceType == kDevThermostat);

  /// A switch (not on a curtain with buttons; not on a lone-value device without an off value, R10).
  bool get hasSwitch => tileCanSwitch(this) && !hasCurtainButtons;

  /// A lone-value device: the node accepts only OFF on the switch ("use the slider").
  bool get offOnly => hasOnOff && !onOffOnOk;

  /// The slider position: the pending target, else the truth in raw units, else null (unknown).
  /// A fan or dimmer that is off shows 0 ("Off"): the firmware keeps its speed / level while it is off
  /// and reports that in its Level (TW-B finding 1), and slider 0 is how the app switches it off.
  int? get displayValue {
    final pending = pendingValue;
    if (pending != null) return pending;
    if (_offAtZero && (pendingOnOff ?? onOff) == false) return levelMin;
    final l = level;
    return l == null ? null : valueForDevice(deviceType, levelMin, levelMax, l);
  }

  /// Raw 0 of the Level range is "off" (fan 0..4, dimmer 0..10; not a curtain or a thermostat).
  bool get _offAtZero => hasOnOff && hasLevel && deviceType != kDevCurtain && levelMin == 0;

  /// Curtain: the command the last Level stands for (0 stop, 1 open, 2 close), pending first.
  int? get curtainState {
    final pending = pendingValue;
    if (pending != null) return pending;
    final l = level;
    return l == null ? null : curtainCommand(l);
  }

  /// A short description for the tile's second line.
  String get statusLine {
    switch (bindState) {
      case LampBindState.binding:
        return 'Setting up...';
      case LampBindState.failed:
        return 'Not set up yet';
      case LampBindState.ready:
        break;
    }
    if (hasCurtainButtons) {
      switch (curtainState) {
        case kCurtainOpen:
          return 'Opening';
        case kCurtainClose:
          return 'Closing';
        case kCurtainStop:
          final last = onOff;
          return last == null ? 'Stopped' : 'Stopped (last: ${last ? 'open' : 'close'})';
        default:
          return 'State unknown';
      }
    }
    if (hasSlider) {
      final v = displayValue;
      final on = pendingOnOff ?? onOff;
      final value = v == null ? '?' : (deviceType == kDevThermostat ? '$v °C' : '$v');
      if (on == false) return 'Off';
      return deviceType == kDevFan ? 'Speed $value' : (deviceType == kDevDimmer ? 'Level $value' : 'Set $value');
    }
    final on = pendingOnOff ?? onOff;
    if (on == null) return 'State unknown';
    return on ? 'On' : 'Off';
  }

  @override
  String toString() => 'LampElement($label @0x${elementAddress.toRadixString(16)})';
}

/// The bind state of a tile: ready when every model of the element is bound in the store; binding
/// while the node is being configured or before its first configuration run; failed after a run
/// that did not bind it.
LampBindState tileBindState({
  required int elementIndex,
  required bool hasOnOff,
  required bool hasLevel,
  NodeConfigRecord? record,
  bool configuring = false,
  bool runFinished = false,
}) {
  final models = [
    if (hasOnOff) kSigGenericOnOffServer,
    if (hasLevel) kSigGenericLevelServer,
  ];
  if (record != null && models.isNotEmpty && models.every((m) => record.isBound(elementIndex, m))) {
    return LampBindState.ready;
  }
  if (configuring || !runFinished) return LampBindState.binding;
  return LampBindState.failed;
}

/// Builds the tiles of one node from its composition, its MAP (KIPL) and its store record.
///
/// A tile of [previous] for the same element, Location and device is updated in place and returned
/// again, so its truth, its pending target and every command the engine holds for it stay valid.
/// No composition yet (the configurator fetches it) -> no tiles.
List<LampElement> buildNodeTiles({
  required String nodeUuid,
  required int unicast,
  required KiplComposition? composition,
  KiplDeviceMap? map,
  NodeConfigRecord? record,
  bool configuring = false,
  bool runFinished = false,
  Iterable<LampElement> previous = const [],
}) {
  if (composition == null || composition.elements.isEmpty || unicast <= 0) return const [];
  final kipl = composition.isKiplLayout1;
  // fix_lumflux R8: a MAP whose running hash is not this composition's layout (MISMATCH) describes
  // another device list; its flags and Level ranges must not drive these tiles (C-7 defaults then)
  final usableMap = (kipl && map != null && composition.matchesMap(map)) ? map : null;
  final infos = describeElements(composition, map: usableMap);
  final old = {for (final t in previous) t.elementAddress: t};
  final tiles = <LampElement>[];
  var genericNumber = 0;
  for (final info in infos) {
    final address = info.elementAddress != 0 ? info.elementAddress : unicast + info.elementIndex;
    final int type;
    final int number;
    final String defaultText;
    if (kipl) {
      type = info.device?.type ?? -1;
      number = info.device?.number ?? info.elementIndex;
      defaultText = info.defaultTileLabel;
    } else {
      type = -1;
      number = ++genericNumber;
      defaultText = 'Lamp $number';
    }
    final user = record?.labelOf(KiplDeviceId(type, number));
    final bind = tileBindState(
      elementIndex: info.elementIndex,
      hasOnOff: info.hasOnOff,
      hasLevel: info.hasLevel,
      record: record,
      configuring: configuring,
      runFinished: runFinished,
    );
    final existing = old[address];
    final tile = (existing != null &&
            existing.nodeUnicastAddress == unicast &&
            existing.location == info.location &&
            existing.deviceType == type &&
            existing.deviceNumber == number &&
            existing.elementIndex == info.elementIndex)
        ? existing
        : LampElement(
            nodeUuid: nodeUuid,
            nodeUnicastAddress: unicast,
            elementIndex: info.elementIndex,
            elementAddress: address,
            location: info.location,
            deviceType: type,
            deviceNumber: number,
            label: defaultText,
          );
    tile
      ..label = user ?? defaultText
      ..userLabel = user != null
      ..hasOnOff = info.hasOnOff
      ..hasLevel = info.hasLevel
      ..onOffOnOk = info.onOffOnOk
      ..levelSetOk = info.levelSetOk
      ..levelDp = info.levelDp
      ..levelMin = info.levelMin
      ..levelMax = info.levelMax
      ..bindState = bind
      ..module = info.module;
    tiles.add(tile);
  }
  return tiles;
}

/// The health stored by the last configuration run (NodeConfigRecord.notes['health']), or null.
NodeHealth? healthFromName(Object? name) {
  if (name is! String) return null;
  for (final h in NodeHealth.values) {
    if (h.name == name) return h;
  }
  return null;
}

/// The health a node's banner and status chip show (design 4.4 / 4.8): what the configurator found,
/// combined with what the link session knows. The most urgent state wins.
NodeHealth mergeNodeHealth({
  NodeHealth? configured,
  bool configuring = false,
  NodeReach reach = NodeReach.unknown,
  bool complete = false,
}) {
  if (reach == NodeReach.leftMesh) return NodeHealth.leftMesh;
  if (configuring) return NodeHealth.configuring;
  if (configured == NodeHealth.mismatch || configured == NodeHealth.stale) return configured!;
  if (reach == NodeReach.unreachable) return NodeHealth.unreachable;
  return configured ?? (complete ? NodeHealth.ok : NodeHealth.incomplete);
}

/// What a banner's button does.
enum NodeBannerAction { none, reAdd, finishSetup }

/// One banner of design 4.8.
class NodeBanner {
  const NodeBanner(this.text, this.action, {this.warning = true});

  final String text;
  final NodeBannerAction action;

  /// False for an information banner.
  final bool warning;

  @override
  String toString() => 'NodeBanner($text, ${action.name})';
}

/// The banner of a node in [health] (design 4.8), or null when none is shown. [stepsDone] /
/// [stepsTotal] are the configuration progress ("Setup not finished (n of m)."). 1.5.0: [kth] - the board is a KTH,
/// which leaves the mesh with SW1+SW3 (C-90.4), not SW3+SW4.
NodeBanner? nodeBanner(NodeHealth health, {int stepsDone = 0, int stepsTotal = 0, bool kth = false}) {
  final progress = stepsTotal > 0 ? ' ($stepsDone of $stepsTotal)' : '';
  switch (health) {
    case NodeHealth.stale:
      return const NodeBanner(
          "This panel's program changed its device list. Re-add it to update the switches.", NodeBannerAction.reAdd);
    case NodeHealth.mismatch:
      return const NodeBanner("This panel's devices differ from what this phone knows.", NodeBannerAction.reAdd);
    case NodeHealth.leftMesh:
      return NodeBanner(
          'This panel has left the mesh (${leaveMeshKeys(kth: kth)} or a firmware update).', NodeBannerAction.reAdd);
    case NodeHealth.incomplete:
      return NodeBanner('Setup not finished$progress.', NodeBannerAction.finishSetup);
    case NodeHealth.dropped:
      return const NodeBanner('More than 24 devices: some are not shown in this app.', NodeBannerAction.none,
          warning: false);
    case NodeHealth.foreignPublication:
      return const NodeBanner(
          'Key presses are reported to another phone; this phone refreshes every 30 s.', NodeBannerAction.none,
          warning: false);
    case NodeHealth.configuring:
      return NodeBanner('Setting up this panel$progress...', NodeBannerAction.none, warning: false);
    case NodeHealth.unreachable:
      return const NodeBanner('This panel does not answer. Check that it has power.', NodeBannerAction.none);
    case NodeHealth.ok:
      return null;
  }
}

/// The short status of a node on its card (home grid, room list, detail header).
String nodeStatusText(NodeHealth health, {required bool active}) {
  switch (health) {
    case NodeHealth.leftMesh:
      return 'Left the mesh';
    case NodeHealth.configuring:
      return 'Setting up';
    case NodeHealth.mismatch:
    case NodeHealth.stale:
      return 'Needs re-add';
    case NodeHealth.unreachable:
      return 'Not answering';
    case NodeHealth.incomplete:
      return 'Setup not finished';
    case NodeHealth.ok:
    case NodeHealth.dropped:
    case NodeHealth.foreignPublication:
      return active ? 'Online' : 'Offline';
  }
}

/// 1.8.0 (L-93.3): the attention line of a key-only device that no board of its room has the relay of.
String keyOnlyOrphanText(String label) => '$label: no board in this room has its relay - its key switches nothing.';

/// 1.8.0 (L-93.6): why a board did not switch a service (C-91.2: refused from the network while the room is vacant).
/// 1.9.0 (S-5.2): DND only - MMR and laundry work with or without the card.
const String kServiceRefusedText = 'refused - no key card in the room';

/// 1.8.0: DND, MMR, laundry - the services a guest switches (occupancy has no tile).
bool isServiceDeviceType(int type) => type == kDevDoNotDisturb || type == kDevMakeMyRoom || type == kDevLaundry;

/// 1.9.0 (L-6): the mark of a key-only tile whose board stays out of step with the board that has the relay.
const String kOutOfStepText = 'This panel is out of step';

/// 1.9.0 (L-6): "(relay on 2 boards)" - a room device two boards of the room have a relay of (two lamps, one number).
String relayOnBoardsText(int boards) => '(relay on $boards boards)';

/// 1.9.0 (L-6): key-only tile [keyOnly]'s own board reports another state than [owner]'s truth - on / off, or (a fan, a
/// dimmer, both on) another speed / level. False while either is not known.
bool keyOnlyDiffers(LampElement keyOnly, LampElement owner) {
  final mine = keyOnly.reportedOnOff;
  final theirs = owner.onOff;
  if (mine != null && theirs != null && mine != theirs) return true;
  if (!keyOnly.hasSlider || mine != true || theirs != true) return false;
  final a = keyOnly.reportedLevel;
  final b = owner.level;
  if (a == null || b == null) return false;
  return valueOfLevel(keyOnly.levelMin, keyOnly.levelMax, a) != valueOfLevel(owner.levelMin, owner.levelMax, b);
}

/// 1.9.0 (L-9): the KTH page's line under the service rows (S-5: DND needs the card and goes off when it leaves).
const String kServicesCardNoteText = 'Do not disturb needs the key card and goes off the moment the card leaves. '
    'Make my room and Laundry work with or without the card.';

/// The message for a single command that did not end well, or null (ok, superseded).
String? commandProblemText(CommandResult result, String label) {
  switch (result.outcome) {
    case CommandOutcome.ok:
    case CommandOutcome.superseded:
      return null;
    case CommandOutcome.noAnswer:
      return '$label did not answer.';
    case CommandOutcome.notApplied:
      // 1.9.0 (S-5): only DND is refused without the card (MMR / laundry get the loads' text)
      if (result.tile.deviceType == kDevDoNotDisturb) return '$label: $kServiceRefusedText.';
      return '$label did not switch (the panel refused or the load did not change).';
    case CommandOutcome.refused:
      return '$label cannot be switched on here: use the slider.';
    case CommandOutcome.noLink:
      return 'Not connected to a panel yet.';
    case CommandOutcome.failed:
      return 'Could not send the command to $label.';
  }
}

/// The toast after All ON / All OFF or a scene: only the noAnswer and notApplied tiles are named
/// (design 4.7). Null when there is nothing to report.
String? bulkProblemText(BulkResult result, String Function(CommandTile tile) labelOf) {
  final noAnswer = [
    for (final r in result.results)
      if (r.outcome == CommandOutcome.noAnswer) labelOf(r.tile),
  ];
  final notApplied = [
    for (final r in result.results)
      if (r.outcome == CommandOutcome.notApplied) labelOf(r.tile),
  ];
  final noLink = result.results.any((r) => r.outcome == CommandOutcome.noLink);
  final parts = <String>[
    if (noAnswer.isNotEmpty) 'No answer: ${noAnswer.join(', ')}',
    if (notApplied.isNotEmpty) 'Not switched: ${notApplied.join(', ')}',
    if (noLink && noAnswer.isEmpty && notApplied.isEmpty) 'Not connected to a panel yet',
  ];
  return parts.isEmpty ? null : '${parts.join('. ')}.';
}
