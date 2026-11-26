// mesh_link.dart - Lumflux Swift 1.1.0 (V0.6.0): the app's one proxy link (design 4.7, decisions D4
// and D8, contract C-10.4).
//
//   MeshLink         owns the BLE link to one mesh proxy: proxy scan and choice, connect, the serial
//                    PDU send queue, the watchdog and the reconnect schedule. release() hands the
//                    radio to the plugin's provisioning (D4).
//   MeshLinkSession  what happens over the link: one message to every node right after a connect
//                    (it opens the proxy filter, C-10.4), the configurator for every node that needs
//                    it, MAP page 0 of the others (C-8.4), and reachability.
//   MeshLinkBackend  the plugin edge (PluginLinkBackend: nordic_nrf_mesh + flutter_reactive_ble), so
//                    the state machines above run in `flutter test` against a fake.
//
// Proxy choice (C-10.4): only an advertisement whose service data passes the Network ID check (net
// key 0) or the Node Identity of a known node; no other fallback. After the first accepted
// candidate the scan runs 4 s more (16 s at most); the preferred device wins, else the highest
// RSSI. Connect 10 s x 3, the GATT cache cleared before each retry.
// Watchdog: a disconnect or a BLE error while connected = link lost; 3 requests in a row without an
// answer = the link is probed (the proxy's own node and the nodes heard last are asked once more),
// and rebuilt only when none of them answers (fix_lumflux R2: a powered-off panel alone must not
// rebuild the link). A PDU write that hangs also counts as link lost (R4). Reconnect after 1 s, then
// every 6 s, every 30 s after 5 failures; never after a user disconnect or while the plugin
// provisions. No Proxy Configuration message is ever sent (review P1).
// 1.2.0: a TRF-02 Input Node gets INFO_GET as the first PDU after a connect (Input_Node_Design 2.7: the
// proxy forwards its EVENT_NOTIFY to this phone only after that), is polled with STATE_GET of channel 0,
// and its Sensor Status (like any Scene / Sensor status) counts as heard.
// Lumflux Swift 1.2.1 (Keetronics' app test, 18-Oct-2026, and review_lumflux.md):
//   - holdScans / endScanHold: the scan for new boards owns the one native scanner (A1);
//   - a connect that found only the provisioning service (0x1827) is a stale GATT table, not a proxy link (B1);
//   - the GATT cache is cleared BEFORE the disconnect of a failed attempt - Android clears it only on a live
//     connection - and the log says when it could not be cleared (B2);
//   - after kNoProxyScansBeforeLeftCheck proxy scans in a row without a proxy, a short 0x1827 scan marks the
//     nodes that advertise as new boards (reset / reflashed) as left the mesh; when every node has left, the
//     reconnect loop stops (B4, A1 item 4).
// Lumflux Swift 1.8.0 review fix (L180-1): MeshLinkSession.onInputNodeReady - after the configuration of every connect,
// each input node that was complete already (the AD IO Module's room link runs from there).
// Lumflux Swift 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3, L-4):
//   - the proxy the last link worked through ([MeshLink.rememberedProxyId], kept by the app across restarts) is
//     connected the moment it is seen at [kRememberedProxyRssi] or better; otherwise the choice window is 1 s (was 4 s);
//     an explicitly preferred device (just provisioned) still wins over it;
//   - after every connect the backend asks Android for a high-priority connection ([MeshLinkBackend.requestHighPriority],
//     errors ignored): writes and notifications no longer wait for the balanced 30-50 ms connection events;
//   - [MeshLinkSession.askStatesOf]: the STATES GET of a page that opens - at most one per board within
//     [kPageStatesMinGap] (the connect's own ask counts); every STATES GET the session sends is told to
//     [MeshLinkSession.onStatesAsked] (the command engine keeps newer statuses over the snapshot).
// 1.9.0 review fixes (30-Oct-2026, review lumflux_190):
//   - L190-7: a remembered proxy whose connect attempts all failed is forgotten ([MeshLink.onProxyFailed]) - it ended
//     every scan the moment it was seen (Android status 133, a stale GATT cache, a board in a bad BLE state) and was
//     tried again and again while a stronger board of the room waited; the next scan picks the strongest again;
//   - L190-4: [MeshLinkSession.noteStatesAsked] - a STATES GET the app sent itself (the out-of-step check) counts for
//     [MeshLinkSession.askStatesOf]'s gap.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'input_node_contract.dart';
import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';
import 'node_configurator.dart';

// =================================================================================================
// Small pure parts
// =================================================================================================

/// One 0x1828 (Mesh Proxy) advertisement.
class ProxyAdvert {
  const ProxyAdvert({required this.id, this.name = '', this.rssi = -127, this.serviceData = const [], this.device});

  /// Android: the BT MAC "AA:BB:CC:DD:EE:FF"; iOS: a generated UUID.
  final String id;
  final String name;
  final int rssi;

  /// The 0x1828 service data (Network ID or Node Identity).
  final List<int> serviceData;

  /// The scanned device of the backend (flutter_reactive_ble DiscoveredDevice for the plugin).
  final Object? device;

  ProxyAdvert withRssi(int value) => ProxyAdvert(id: id, name: name, rssi: value, serviceData: serviceData, device: device);

  /// The name if there is one, else the id.
  String get label => name.isEmpty ? id : '$name ($id)';

  @override
  String toString() => 'proxy $label RSSI $rssi';
}

/// Collects proxy candidates during one scan and picks one (C-10.4 "Choice").
class ProxyCandidateSelector {
  ProxyCandidateSelector({String? preferId, String? rememberedId, this.rememberedRssi = kRememberedProxyRssi})
      : preferId = preferId?.toUpperCase(),
        rememberedId = rememberedId?.toUpperCase();

  /// The device to prefer (just provisioned), upper case.
  final String? preferId;

  /// 1.9.0 (L-4): the proxy the last link worked through, upper case - taken at once when its advert is strong enough.
  final String? rememberedId;

  /// 1.9.0 (L-4): "strong enough" for [rememberedId] (dBm).
  final int rememberedRssi;

  final Map<String, ProxyAdvert> _accepted = {};
  final Set<String> _rejected = {};

  /// True once [id] was offered (accepted or rejected).
  bool known(String id) => _accepted.containsKey(id.toUpperCase()) || _rejected.contains(id.toUpperCase());

  void offer(ProxyAdvert advert, bool accepted) {
    final key = advert.id.toUpperCase();
    if (accepted) {
      _accepted[key] = advert;
    } else {
      _rejected.add(key);
    }
  }

  /// A new advertisement of a known candidate: keep its latest RSSI.
  void updateRssi(ProxyAdvert advert) {
    final key = advert.id.toUpperCase();
    final known = _accepted[key];
    if (known != null) _accepted[key] = known.withRssi(advert.rssi);
  }

  List<ProxyAdvert> get accepted => List.unmodifiable(_accepted.values);

  bool get preferredFound => preferId != null && _accepted.containsKey(preferId);

  /// 1.9.0 (L-4): the remembered proxy is a candidate with an RSSI of [rememberedRssi] or better.
  bool get rememberedStrong {
    final id = rememberedId;
    final a = id == null ? null : _accepted[id];
    return a != null && a.rssi >= rememberedRssi;
  }

  /// The preferred device when accepted, else (1.9.0) the remembered proxy when strong enough, else the accepted
  /// candidate with the highest RSSI.
  ProxyAdvert? get best {
    if (preferredFound) return _accepted[preferId];
    if (rememberedStrong) return _accepted[rememberedId];
    ProxyAdvert? best;
    for (final a in _accepted.values) {
      if (best == null || a.rssi > best.rssi) best = a;
    }
    return best;
  }
}

/// Reconnect delays (design 4.7): 1 s, then every 6 s, every 30 s after 5 failures.
class ReconnectPolicy {
  const ReconnectPolicy({
    this.first = kReconnectFirst,
    this.every = kReconnectEvery,
    this.backoff = kReconnectBackoff,
    this.failuresBeforeBackoff = kReconnectFailuresBeforeBackoff,
  });

  final Duration first;
  final Duration every;
  final Duration backoff;
  final int failuresBeforeBackoff;

  /// The wait before the next attempt after [failures] failed attempts in a row.
  Duration delayAfter(int failures) =>
      failures <= 0 ? first : (failures < failuresBeforeBackoff ? every : backoff);
}

/// The serial PDU send queue (design 4.7): every PDU the library creates is written after the
/// previous one, never overlapping; a failed write is logged and the queue goes on. After [reset]
/// (link down) the PDUs still queued are dropped.
///
/// A write that has not finished after [writeTimeout] counts as failed and calls [onStuck] (the link
/// treats it as lost): the plugin retries a refused write for up to about 25 s, and one hung write
/// would otherwise hold back every PDU behind it (fix_lumflux R4).
class PduSendQueue {
  PduSendQueue(this._send, {this.log = meshLogNothing, this.writeTimeout = kPduWriteTimeout, this.onStuck});

  final Future<void> Function(List<int> pdu) _send;
  final MeshLogger log;
  final Duration writeTimeout;

  /// Called when a write of the current generation hung for [writeTimeout].
  void Function()? onStuck;

  Future<void> _tail = Future<void>.value();
  int _generation = 0;

  /// PDUs written / failed since the queue was made.
  int sent = 0;
  int failed = 0;

  /// PDUs queued and not yet written.
  int pending = 0;

  Future<void> add(List<int> pdu) {
    final generation = _generation;
    pending++;
    final next = _tail.then((_) async {
      if (generation != _generation) return; // the link went down meanwhile
      try {
        await _send(pdu).timeout(writeTimeout);
        sent++;
      } on TimeoutException {
        failed++;
        log('LINK', 'PDU of ${pdu.length} B: the write did not finish within ${writeTimeout.inSeconds} s');
        if (generation == _generation) onStuck?.call();
      } catch (e) {
        failed++;
        log('LINK', 'PDU of ${pdu.length} B not written: $e');
      }
    }).whenComplete(() => pending--);
    _tail = next;
    return next;
  }

  /// Drops the PDUs still waiting. The next PDU does not wait for a write that is still running
  /// (fix_lumflux R4: the old chain kept its tail, so a hung write blocked the next link's PDUs).
  void reset() {
    _generation++;
    _tail = Future<void>.value();
  }
}

/// The node a proxy device belongs to (display only, design 4.7): Android's device id is the BT MAC,
/// which is bytes 10..15 of a KIPL node's UUID (C-6.1). Null when no node matches.
String? nodeUuidOfProxy(String deviceId, Iterable<String> nodeUuids) {
  final mac = deviceId.replaceAll(':', '').replaceAll('-', '').toLowerCase();
  if (mac.length != 12 || int.tryParse(mac, radix: 16) == null) return null;
  for (final uuid in nodeUuids) {
    final n = normalizeNodeUuid(uuid);
    if (n.length == 32 && n.substring(20) == mac) return uuid;
  }
  return null;
}

/// A device UUID from 16 bytes (0x1827 service data), normalised: 32 lower-case hex digits.
String uuidFromBytes(List<int> bytes) => bytes.map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0')).join();

// =================================================================================================
// The plugin edge
// =================================================================================================

/// 1.2.1 (review_lumflux B1): connected, but the GATT table holds only the Mesh Provisioning service - no Mesh
/// Proxy service (0x1828). A "service not found" for [isServiceNotFound], so MeshLink clears the cache and
/// retries.
const BleManagerException kProxyServiceMissing = BleManagerException(BleManagerFailureCode.serviceNotFound,
    'connected, but only the provisioning service (0x1827) was found: stale GATT cache');

/// Why a connected link went away.
class LinkDrop {
  const LinkDrop(this.reason, {this.error});
  final String reason;
  final Object? error;
}

/// What MeshLink needs from the BLE plugin.
abstract class MeshLinkBackend {
  /// 0x1828 advertisements until the subscription is cancelled.
  Stream<ProxyAdvert> scanProxies();

  /// Device UUIDs (normalised) of unprovisioned nodes (0x1827) until the subscription is cancelled.
  Stream<String> scanUnprovisionedUuids();

  /// The service data carries this network's Network ID (net key 0).
  Future<bool> networkIdMatches(List<int> serviceData);

  /// The service data carries the Node Identity of a node of this network.
  Future<bool> nodeIdentityMatches(List<int> serviceData);

  /// Sets this link's callbacks on the BLE manager and connects; throws on failure or timeout.
  Future<void> connect(ProxyAdvert proxy, Duration timeout);

  /// Clears the Android GATT cache of the device; true when it was cleared (1.2.1, review_lumflux B2: Android
  /// can do that only while the device is connected; false then, and on other platforms).
  Future<bool> refreshDeviceCache();

  /// Disconnects (the plugin sends no disconnect event for it).
  Future<void> disconnect();

  /// Disconnects and disposes this link's callbacks; the BLE manager is left without callbacks.
  Future<void> release();

  /// A disconnect or a BLE error of the link.
  Stream<LinkDrop> get drops;

  /// Every PDU the mesh library created (to be written to the proxy).
  Stream<List<int>> get pdusCreated;

  /// Writes one PDU to the proxy's Data In characteristic.
  Future<void> sendPdu(List<int> pdu);

  /// 1.9.0 (L-4): asks for a high-priority (short interval) connection to [proxy] - Android only; nothing elsewhere.
  /// May throw (the caller ignores it).
  Future<void> requestHighPriority(ProxyAdvert proxy);
}

/// [MeshLinkBackend] on nordic_nrf_mesh 0.13.0+kipl1 and flutter_reactive_ble.
class PluginLinkBackend implements MeshLinkBackend {
  PluginLinkBackend(this.mesh, {BleMeshManager? ble, this.log = meshLogNothing}) : ble = ble ?? BleMeshManager();

  final NordicNrfMesh mesh;
  final BleMeshManager ble;
  final MeshLogger log;

  MeshManagerApi get api => mesh.meshManagerApi;

  MeshLinkCallbacks? _callbacks;
  final StreamController<LinkDrop> _drops = StreamController<LinkDrop>.broadcast();

  static final Uuid _proxyService = Uuid.parse('1828');
  static final Uuid _provisioningService = Uuid.parse('1827');

  /// The service data of [service] in an advertisement, or null.
  static List<int>? serviceDataOf(DiscoveredDevice device, Uuid service) {
    final wanted = service.expanded;
    for (final entry in device.serviceData.entries) {
      if (entry.key.expanded == wanted) return entry.value;
    }
    return null;
  }

  @override
  Stream<ProxyAdvert> scanProxies() => mesh.scanForProxy().map((d) => ProxyAdvert(
      id: d.id, name: d.name, rssi: d.rssi, serviceData: serviceDataOf(d, _proxyService) ?? const [], device: d));

  @override
  Stream<String> scanUnprovisionedUuids() => mesh
      .scanForUnprovisionedNodes()
      .map((d) => serviceDataOf(d, _provisioningService))
      .where((sd) => sd != null && sd.length >= 16)
      .map((sd) => uuidFromBytes(sd!.sublist(0, 16)));

  // The native side reads the service data as a ByteArray: a plain List<int> would arrive as an
  // ArrayList and fail the cast, so it always goes as a Uint8List.
  @override
  Future<bool> networkIdMatches(List<int> serviceData) => api.networkIdMatches(Uint8List.fromList(serviceData));

  @override
  Future<bool> nodeIdentityMatches(List<int> serviceData) => api.nodeIdentityMatches(Uint8List.fromList(serviceData));

  @override
  Future<void> connect(ProxyAdvert proxy, Duration timeout) async {
    final device = proxy.device;
    if (device is! DiscoveredDevice) throw ArgumentError('$proxy was not found by a scan');
    await _disposeCallbacks();
    final callbacks = MeshLinkCallbacks(api, log: log, onDrop: (drop) {
      if (!_drops.isClosed) _drops.add(drop);
    });
    _callbacks = callbacks;
    ble.callbacks = callbacks;
    await ble.connect(device, connectionTimeout: timeout);
    // 1.2.1 (review_lumflux B1): BleMeshManager also "connects" when it finds only the provisioning service
    // (0x1827): isProvisioningCompleted false, PDUs to 0x2ADB, and every request times out. The board keeps
    // its BD_ADDR across provisioning and switches services on the live link, so this is an Android GATT
    // cache from the provisioning time. The link is left UP: MeshLink clears the cache while it still is,
    // then disconnects and retries (a fresh service discovery).
    if (!ble.isProvisioningCompleted) {
      log('LINK', '${proxy.label}: connected, but its GATT table has no Mesh Proxy service (0x1828)');
      throw kProxyServiceMissing;
    }
  }

  @override
  Future<bool> refreshDeviceCache() => ble.refreshDeviceCache();

  @override
  Future<void> disconnect() => ble.disconnect();

  @override
  Future<void> release() async {
    try {
      await ble.disconnect();
    } catch (e) {
      log('LINK', 'disconnect: $e');
    }
    await _disposeCallbacks();
  }

  Future<void> _disposeCallbacks() async {
    final callbacks = _callbacks;
    _callbacks = null;
    if (callbacks == null) return;
    if (identical(ble.callbacks, callbacks)) ble.callbacks = null;
    await callbacks.dispose();
  }

  @override
  Stream<LinkDrop> get drops => _drops.stream;

  @override
  Stream<List<int>> get pdusCreated => api.onMeshPduCreated;

  // sendPduOrThrow (plugin 0.13.0+kipl1): a failed write throws, so the PDU queue sees it (R4)
  @override
  Future<void> sendPdu(List<int> pdu) => ble.sendPduOrThrow(pdu);

  // 1.9.0 (L-4): the plugin asks only for the MTU; Android keeps the balanced interval (30-50 ms) otherwise
  @override
  Future<void> requestHighPriority(ProxyAdvert proxy) async {
    if (!Platform.isAndroid) return;
    await ble.bleInstance.requestConnectionPriority(deviceId: proxy.id, priority: ConnectionPriority.highPerformance);
  }
}

/// The link's callbacks on the plugin's BleMeshManager: data in -> library, data out confirmed ->
/// library, MTU -> library, disconnect / error -> [onDrop].
///
/// Every stream of the callbacks is listened to, even the ones only logged: the plugin's
/// controllers are single-subscription, and closing one that never had a listener returns a Future
/// that never completes, so [dispose] (and with it MeshLink.release before a provisioning) would
/// hang. A listener that was cancelled lets close() complete at once.
class MeshLinkCallbacks extends BleMeshManagerCallbacks {
  MeshLinkCallbacks(this.api, {required this.onDrop, this.log = meshLogNothing}) {
    _subs = [
      onDeviceConnecting.listen((e) => log('LINK', 'connecting to ${e.deviceId}')),
      onDeviceConnected.listen((e) => log('LINK', 'BLE connected to ${e.deviceId}')),
      onDeviceDisconnecting.listen((e) => log('LINK', 'disconnecting from ${e.deviceId}')),
      onServicesDiscovered.listen((e) => log('LINK', 'mesh service found on ${e.device.id}')),
      onDeviceReady.listen((d) => log('LINK', '${d.id} ready (GATT set up)')),
      onDeviceDisconnected.listen((e) => onDrop(LinkDrop('disconnected', error: e.failure))),
      // a power cut on the node arrives as an error, not as a disconnect (ble_manager.dart)
      onError.listen((e) => onDrop(LinkDrop('BLE error: ${e.message}', error: e.error))),
      onDataReceived.listen((e) => api.handleNotifications(e.mtu, e.pdu).catchError((Object err) {
            log('LINK', 'received PDU not handled: $err');
          })),
      onDataSent.listen((e) => api.handleWriteCallbacks(e.mtu, e.pdu).catchError((Object err) {
            log('LINK', 'sent PDU not confirmed: $err');
          })),
    ];
  }

  final MeshManagerApi api;
  final void Function(LinkDrop drop) onDrop;
  final MeshLogger log;
  late final List<StreamSubscription<Object?>> _subs;
  bool _disposed = false;

  @override
  Future<void> sendMtuToMeshManagerApi(int mtu) => api.setMtu(mtu);

  /// Stops every listener, then closes the controllers. Safe to call twice.
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final s in _subs) {
      await s.cancel();
    }
    // every controller had a listener that is now cancelled, so this completes at once; the guard
    // only protects the caller against a plugin that adds controllers in a later version
    // (the base class returns a Future<List<void>> typed as Future<void>: then<void> makes it a real
    // Future<void>, so the onTimeout callback fits)
    await super.dispose().then<void>((_) {}).timeout(const Duration(seconds: 2), onTimeout: () {});
  }
}

// =================================================================================================
// MeshLink
// =================================================================================================

enum MeshLinkState { idle, scanning, connecting, connected }

enum MeshLinkEventType {
  /// The link is up.
  connected,

  /// No proxy of this network found, or every connect attempt failed.
  connectFailed,

  /// The link went down unexpectedly (show it).
  lost,

  /// The link went down as announced with [MeshLink.expectDrop] (no error dialog).
  expectedDrop,

  /// 3 requests in a row without an answer: the link is being rebuilt.
  watchdog,
}

class MeshLinkEvent {
  const MeshLinkEvent(this.type, this.message);
  final MeshLinkEventType type;
  final String message;

  @override
  String toString() => '${type.name}: $message';
}

/// The app's one proxy link (D4). See the file header.
class MeshLink {
  MeshLink({
    required this.backend,
    this.session,
    this.log = meshLogNothing,
    DateTime Function()? now,
    this.connectTimeout = kProxyConnectTimeout,
    this.connectTries = kProxyConnectTries,
    this.choiceWindow = kProxyChoiceWindow,
    this.maxScan = kProxyScanMax,
    this.reconnect = const ReconnectPolicy(),
    this.watchdogTimeouts = kWatchdogTimeoutsInARow,
    Duration writeTimeout = kPduWriteTimeout,
    this.noProxyScansBeforeLeftCheck = kNoProxyScansBeforeLeftCheck,
    this.leftCheckScan = kUnreachableScanTime,
  }) : _now = now ?? DateTime.now {
    _queue = PduSendQueue(backend.sendPdu, log: log, writeTimeout: writeTimeout, onStuck: _onWriteStuck);
  }

  final MeshLinkBackend backend;

  /// What runs over the link after each connect (may be set after construction).
  MeshLinkSession? session;

  final MeshLogger log;
  final DateTime Function() _now;
  final Duration connectTimeout;
  final int connectTries;
  final Duration choiceWindow;
  final Duration maxScan;
  final ReconnectPolicy reconnect;
  final int watchdogTimeouts;

  /// 1.2.1 (review_lumflux B4): after this many proxy scans in a row without a proxy of this network, one
  /// [leftCheckScan] long 0x1827 scan looks for the network's nodes among the new boards.
  final int noProxyScansBeforeLeftCheck;
  final Duration leftCheckScan;

  /// False stops automatic reconnects (debug switch).
  bool autoReconnect = true;

  /// 1.9.0 (L-4): the device id of the proxy the last link worked through (set by every connect; the app keeps it
  /// across restarts and sets it before the first connect). A scan takes it at once when it is seen strong enough.
  String? rememberedProxyId;

  /// 1.9.0 (L-4): told the proxy of every link that came up (the app stores its id).
  void Function(ProxyAdvert proxy)? onProxyWorked;

  /// 1.9.0 review fix (L190-7): told the remembered proxy when every connect attempt to it failed - [rememberedProxyId]
  /// is cleared (the app forgets the stored one too); a later link through it remembers it again.
  void Function(ProxyAdvert proxy)? onProxyFailed;

  /// Called on every state change.
  void Function()? onChanged;

  /// Called for the events of [MeshLinkEventType].
  void Function(MeshLinkEvent event)? onEvent;

  late final PduSendQueue _queue;
  MeshLinkState _state = MeshLinkState.idle;
  ProxyAdvert? _proxy;
  Future<bool>? _connecting;
  Completer<void>? _scanStop;
  StreamSubscription<List<int>>? _pduSub;
  StreamSubscription<LinkDrop>? _dropSub;
  Timer? _reconnectTimer;
  DateTime? _expectDropUntil;
  bool _userDisconnected = false;
  bool _released = false;
  bool _disposed = false;
  int _failures = 0;
  int _timeouts = 0;

  /// Proxy scans in a row that found no proxy of this network (B4).
  int _noProxyScans = 0;

  /// The watchdog's probe is running ([noteRequestOutcome]).
  bool _probing = false;

  /// Counts the links that came up; a probe of an earlier link is ignored.
  int _linkGeneration = 0;

  MeshLinkState get state => _state;
  bool get isConnected => _state == MeshLinkState.connected;

  /// The proxy the link is connected to (null when not connected).
  ProxyAdvert? get proxy => isConnected ? _proxy : null;

  /// Failed connect attempts in a row (reconnect schedule).
  int get failures => _failures;

  /// True while a reconnect is scheduled.
  bool get reconnectPending => _reconnectTimer != null;

  /// The PDU queue (statistics for the diagnostics page).
  PduSendQueue get pduQueue => _queue;

  /// Scans and connects to the best proxy of this network (C-10.4). [preferDeviceId] (the node
  /// just provisioned) wins when it is found. Returns true when the link is up. A call while a
  /// connect runs joins it; a call while connected returns true at once.
  Future<bool> connectTo({String? preferDeviceId, Duration? maxScan}) {
    if (_disposed) return Future.value(false);
    if (isConnected) return Future.value(true);
    final running = _connecting;
    if (running != null) return running;
    if (_scanHold) {
      // 1.2.1: the scanner belongs to the scan for new boards; the connect comes after it
      _reconnectWanted = true;
      log('LINK', 'connect waits: the app scans for new boards');
      return Future.value(false);
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _userDisconnected = false;
    _released = false;
    final attempt = _connect(preferDeviceId, maxScan ?? this.maxScan).catchError((Object e) {
      log('LINK', 'connect: $e');
      _setState(MeshLinkState.idle);
      return false;
    }).then((ok) {
      _connecting = null;
      if (!ok && !_userDisconnected && !_released) {
        _failures++;
        _scheduleReconnect();
      }
      return ok;
    });
    _connecting = attempt;
    return attempt;
  }

  /// The user disconnects: no automatic reconnect until the next [connectTo].
  Future<void> disconnect() async {
    _userDisconnected = true;
    await _stopAll('disconnected by the user');
  }

  /// Hands the radio to the plugin's provisioning (design 4.5 step 2): cancels the app's
  /// subscriptions, disconnects, disposes the app's callbacks and leaves the BLE manager without
  /// callbacks. No automatic reconnect until [resume] or [connectTo].
  Future<void> release() async {
    _released = true;
    await _stopAll('released for provisioning');
  }

  /// After a provisioning that did not connect again: automatic reconnects resume.
  void resume() {
    _released = false;
    if (!isConnected && _connecting == null) {
      _failures = 0;
      _scheduleReconnect();
    }
  }

  // ---- 1.2.1 (Keetronics' app test, 18-Oct-2026): the scan for new boards owns the scanner ---------------
  // flutter_reactive_ble runs ONE native scan: a proxy scan (0x1828) started by a reconnect while the app
  // scans for new boards replaced the scanner's filter, and the "Add board" radar then got nothing. While
  // held, a running proxy scan ends (a proxy already found is still connected), no new one starts, and the
  // reconnect waits for [endScanHold]. A link that is up stays up.

  // review_lumflux A1 follow-up: a count, not a flag - the scan for new boards and a re-add scan may overlap,
  // and the first one to end must not release the scanner for the other.
  int _scanHolds = 0;
  bool get _scanHold => _scanHolds > 0;
  bool _reconnectWanted = false;

  /// True while the app scans for new boards.
  bool get scanHeld => _scanHold;

  /// The app starts a scan of its own (new boards, re-add); every call is ended by one [endScanHold].
  void holdScans() {
    _scanHolds++;
    if (_reconnectTimer != null) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectWanted = true;
    }
    final stop = _scanStop;
    if (stop != null && !stop.isCompleted) {
      log('LINK', 'proxy scan ended: the app scans for new boards');
      stop.complete();
    }
  }

  /// The app's own scan is over: a reconnect that was due runs now. [reconnect] false: the caller takes
  /// the radio next (provisioning releases the link right after) - nothing is scheduled.
  void endScanHold({bool reconnect = true}) {
    if (!_scanHold) return;
    if (--_scanHolds > 0) return; // another scan of the app still runs
    final wanted = _reconnectWanted;
    _reconnectWanted = false;
    if (reconnect && wanted && !isConnected && _connecting == null) _scheduleReconnect();
  }

  /// The next drop within [within] is expected (Config Node Reset of the proxy node, design 4.7):
  /// it is reported as [MeshLinkEventType.expectedDrop], not as lost.
  void expectDrop([Duration within = const Duration(seconds: 10)]) => _expectDropUntil = _now().add(within);

  /// The watchdog (design 4.7): told after every request whether it was answered.
  ///
  /// [watchdogTimeouts] unanswered requests in a row make the link suspect. Before it is rebuilt,
  /// the session probes it ([MeshLinkSession.probeLink]): the proxy's own node and the nodes heard
  /// most recently are asked once more. Only when none of them answers is the link rebuilt
  /// (fix_lumflux R2: one powered-off panel made every request to it time out, so the link was
  /// rebuilt every 15-20 s for ever and the reachability check never ran).
  void noteRequestOutcome(bool answered) {
    if (answered) {
      _timeouts = 0;
      return;
    }
    if (!isConnected) return;
    _timeouts++;
    if (_timeouts < watchdogTimeouts || _probing) return;
    final s = session;
    if (s == null) {
      _watchdogFires();
      return;
    }
    _probing = true;
    final generation = _linkGeneration;
    log('LINK', 'watchdog: $_timeouts requests in a row without an answer - probing the link');
    unawaited(s.probeLink(proxyId: _proxy?.id).catchError((Object e) {
      log('LINK', 'watchdog probe: $e');
      return false;
    }).then((alive) {
      if (generation != _linkGeneration) return; // the link went down and came up meanwhile
      _probing = false;
      if (!isConnected) return;
      if (alive) {
        log('LINK', 'watchdog: the link works - only the silent nodes do not answer');
        _timeouts = 0;
        return;
      }
      if (_timeouts < watchdogTimeouts) return; // an answer arrived during the probe
      _watchdogFires();
    }));
  }

  void _watchdogFires() {
    _timeouts = 0;
    log('LINK', 'watchdog: $watchdogTimeouts requests in a row without an answer - reconnecting');
    _event(MeshLinkEventType.watchdog, 'no answers - reconnecting');
    unawaited(_rebuild());
  }

  /// UUIDs (normalised) of unprovisioned nodes seen during [time] (left-the-mesh check, C-10.5).
  Future<Set<String>> scanUnprovisioned(Duration time) async {
    final seen = <String>{};
    StreamSubscription<String>? sub;
    try {
      sub = backend.scanUnprovisionedUuids().listen((uuid) => seen.add(normalizeNodeUuid(uuid)),
          onError: (Object e) => log('LINK', 'unprovisioned scan: $e'));
      await Future<void>.delayed(time);
    } finally {
      unawaited(sub?.cancel()); // the scan stops at once; see _scan
    }
    return seen;
  }

  Future<void> dispose() async {
    _disposed = true;
    await _stopAll('app closed');
  }

  // ---- internals ------------------------------------------------------------------------------------

  void _setState(MeshLinkState state) {
    if (_state == state) return;
    _state = state;
    onChanged?.call();
  }

  void _event(MeshLinkEventType type, String message) => onEvent?.call(MeshLinkEvent(type, message));

  Future<void> _stopAll(String why) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final stop = _scanStop;
    if (stop != null && !stop.isCompleted) stop.complete();
    // A connect attempt in progress ends first (the scan stops at once; a running BLE connect ends
    // within connectTimeout). The plugin's BleManager.connect keeps a timeout timer that, once its
    // listener is cancelled by a disconnect, would later cancel the NEXT connection - the
    // provisioning's - so the radio is handed over only after the attempt is over.
    final running = _connecting;
    if (running != null) await running;
    if (isConnected) {
      log('LINK', 'link closed: $why');
      _linkDown();
    }
    await backend.release();
    _setState(MeshLinkState.idle);
  }

  Future<bool> _connect(String? preferDeviceId, Duration maxScan) async {
    _setState(MeshLinkState.scanning);
    final proxy = await _scan(preferDeviceId, maxScan);
    if (_released || _userDisconnected || _disposed) {
      _setState(MeshLinkState.idle);
      return false;
    }
    if (proxy == null && _scanHold) {
      // 1.2.1: the scan for new boards took the scanner - no failure to show; the connect comes after it
      log('LINK', 'proxy scan given up to the scan for new boards');
      _reconnectWanted = true;
      _setState(MeshLinkState.idle);
      return false;
    }
    if (proxy == null) {
      log('LINK', 'no proxy of this network found');
      // 1.2.1 (review_lumflux B4): a node that was reset or reflashed never sends 0x1828 again
      if (++_noProxyScans >= noProxyScansBeforeLeftCheck) {
        _noProxyScans = 0;
        await _leftMeshCheck();
      }
      _setState(MeshLinkState.idle);
      if (!(_released || _userDisconnected || _disposed)) {
        _event(MeshLinkEventType.connectFailed, 'no panel of this network in range');
      }
      return false;
    }
    _noProxyScans = 0;
    log('LINK', 'chosen: $proxy${preferDeviceId == null ? '' : ' (preferred $preferDeviceId)'}');
    for (var attempt = 1; attempt <= connectTries; attempt++) {
      _setState(MeshLinkState.connecting);
      try {
        await backend.connect(proxy, connectTimeout).timeout(connectTimeout + const Duration(seconds: 5));
        if (_released || _userDisconnected || _disposed) {
          await backend.release();
          _setState(MeshLinkState.idle);
          return false;
        }
        _linkUp(proxy);
        return true;
      } catch (e) {
        final why = isServiceNotFound(e) ? 'no mesh proxy service (stale GATT cache?) - $e' : '$e';
        log('LINK', 'connect to ${proxy.label} failed (attempt $attempt of $connectTries): $why');
        // 1.2.1 (review_lumflux B1, B2): the GATT cache is cleared BEFORE the disconnect, on every failed
        // attempt. Android clears it only on a live connection; 1.1.0 disconnected first, so the refresh never
        // happened (the plugin only logged "not connected") and a stale table - "service not found", or only
        // the provisioning service - was never repaired. A failed service discovery leaves the link up; a
        // time-out does not, and the log says so.
        if (!(_released || _userDisconnected || _disposed)) await _clearGattCache(proxy);
        try {
          await backend.disconnect();
        } catch (_) {}
        if (_released || _userDisconnected || _disposed) break;
      }
    }
    _setState(MeshLinkState.idle);
    // a release (provisioning), a user disconnect or app shutdown ended the attempt: not a failure
    if (!(_released || _userDisconnected || _disposed)) {
      // 1.9.0 review fix (L190-7): a remembered proxy that cannot be connected no longer ends the next scans at once
      final remembered = rememberedProxyId;
      if (remembered != null && remembered.toUpperCase() == proxy.id.toUpperCase()) {
        rememberedProxyId = null;
        log('LINK', '${proxy.label} forgotten as the remembered proxy: $connectTries connect attempts failed');
        onProxyFailed?.call(proxy);
      }
      _event(MeshLinkEventType.connectFailed, 'could not connect to ${proxy.label}');
    }
    return false;
  }

  /// B2: clears [proxy]'s GATT cache while the failed link may still be up; logs whether it worked.
  Future<void> _clearGattCache(ProxyAdvert proxy) async {
    try {
      final cleared = await backend.refreshDeviceCache();
      log('LINK', cleared
          ? 'GATT cache of ${proxy.label} cleared'
          : 'GATT cache of ${proxy.label} NOT cleared: the link was already down');
    } catch (err) {
      log('LINK', 'GATT cache of ${proxy.label} not cleared: $err');
    }
  }

  /// 1.2.1 (review_lumflux B4): no proxy of this network was found [noProxyScansBeforeLeftCheck] times in a row.
  /// A node that was reset (SW3+SW4) or reflashed advertises 0x1827 with its old UUID and never 0x1828; the
  /// left-the-mesh scan of the session runs only while connected, so a phone whose only node did that kept
  /// scanning for a proxy for ever (and in the radar's way, A1). One short 0x1827 scan marks such nodes; the
  /// scan for new boards ([holdScans]) and [release] end it like a proxy scan.
  Future<void> _leftMeshCheck() async {
    final s = session;
    if (s == null || _scanHold || _released || _userDisconnected || _disposed) return;
    final seen = <String>{};
    final stop = Completer<void>();
    _scanStop = stop;
    void finish() {
      if (!stop.isCompleted) stop.complete();
    }

    final limit = Timer(leftCheckScan, finish);
    final sub = backend.scanUnprovisionedUuids().listen((uuid) => seen.add(normalizeNodeUuid(uuid)),
        onError: (Object e) {
      log('LINK', 'left-the-mesh check: $e');
      finish();
    });
    await stop.future;
    limit.cancel();
    unawaited(sub.cancel()); // as in _scan: the scan stops at once
    if (identical(_scanStop, stop)) _scanStop = null;
    final marked = s.markLeftMesh(seen);
    log('LINK', 'left-the-mesh check after $noProxyScansBeforeLeftCheck proxy scans without a proxy: '
        '${marked.isEmpty ? 'no node of this network advertises as a new board' : '${marked.length} node(s) left the mesh'}'
        '${s.allNodesLeftMesh ? ' - every node of this network has left it' : ''}');
  }

  Future<ProxyAdvert?> _scan(String? preferDeviceId, Duration maxScan) async {
    final selector = ProxyCandidateSelector(preferId: preferDeviceId, rememberedId: rememberedProxyId);
    final stop = Completer<void>();
    _scanStop = stop;
    void finish() {
      if (!stop.isCompleted) stop.complete();
    }

    Timer? window;
    final limit = Timer(maxScan, finish);
    final checking = <String>{};
    final sub = backend.scanProxies().listen((advert) async {
      if (stop.isCompleted) return;
      if (selector.known(advert.id)) {
        selector.updateRssi(advert);
        // 1.9.0 (L-4): the remembered proxy, weak at first, now strong enough - no need to wait for the window
        if (selector.rememberedStrong) finish();
        return;
      }
      if (!checking.add(advert.id.toUpperCase())) return;
      final accepted = await _accepts(advert);
      checking.remove(advert.id.toUpperCase());
      if (stop.isCompleted) return;
      selector.offer(advert, accepted);
      if (!accepted) {
        log('LINK', '${advert.label} rejected: network ID mismatch');
        return;
      }
      log('LINK', 'candidate ${advert.label}, RSSI ${advert.rssi}');
      if (selector.preferredFound || selector.rememberedStrong) {
        finish();
      } else {
        window ??= Timer(choiceWindow, finish);
      }
    }, onError: (Object e) {
      log('LINK', 'proxy scan: $e');
      finish();
    });
    await stop.future;
    limit.cancel();
    window?.cancel();
    // the scan stops the moment cancel() is called; its Future only reports the clean-up, and it is
    // a root-zone Future that would resume this method outside a test's fake time
    unawaited(sub.cancel());
    if (identical(_scanStop, stop)) _scanStop = null;
    return selector.best;
  }

  Future<bool> _accepts(ProxyAdvert advert) async {
    if (advert.serviceData.isEmpty) return false;
    try {
      if (await backend.networkIdMatches(advert.serviceData)) return true;
      if (await backend.nodeIdentityMatches(advert.serviceData)) return true;
    } catch (e) {
      log('LINK', 'identity check of ${advert.label}: $e');
    }
    return false;
  }

  void _linkUp(ProxyAdvert proxy) {
    _proxy = proxy;
    _failures = 0;
    _timeouts = 0;
    _probing = false;
    _linkGeneration++;
    _queue.reset();
    _pduSub = backend.pdusCreated.listen((pdu) {
      unawaited(_queue.add(pdu));
    });
    _dropSub = backend.drops.listen(_onDrop);
    _setState(MeshLinkState.connected);
    log('LINK', 'connected to ${proxy.label}, RSSI ${proxy.rssi}');
    // 1.9.0 (L-4): the next connect takes this proxy at once; a short connection interval for this link
    rememberedProxyId = proxy.id;
    onProxyWorked?.call(proxy);
    unawaited(_highPriority(proxy));
    _event(MeshLinkEventType.connected, proxy.label);
    final s = session;
    if (s != null) {
      unawaited(s.onConnected().catchError((Object e) => log('LINK', 'after connect: $e')));
    }
  }

  /// 1.9.0 (L-4): a refusal (an older Android, iOS, a link already gone) only costs the faster interval.
  Future<void> _highPriority(ProxyAdvert proxy) async {
    try {
      await backend.requestHighPriority(proxy);
    } catch (e) {
      log('LINK', 'high connection priority not set: $e');
    }
  }

  void _linkDown() {
    unawaited(_pduSub?.cancel());
    unawaited(_dropSub?.cancel());
    _pduSub = null;
    _dropSub = null;
    _queue.reset();
    _proxy = null;
    _setState(MeshLinkState.idle);
    session?.onDisconnected();
  }

  void _onDrop(LinkDrop drop) {
    if (!isConnected) return;
    final until = _expectDropUntil;
    final expected = until != null && _now().isBefore(until);
    _expectDropUntil = null;
    log('LINK', expected ? 'link closed as expected (${drop.reason})' : 'link lost: ${drop.reason}');
    _linkDown();
    _event(expected ? MeshLinkEventType.expectedDrop : MeshLinkEventType.lost, drop.reason);
    unawaited(backend.release().catchError((Object e) => log('LINK', 'release: $e')));
    _scheduleReconnect();
  }

  /// A PDU write hung (R4): the GATT link no longer takes data, so it counts as lost.
  void _onWriteStuck() {
    if (!isConnected) return;
    _onDrop(const LinkDrop('a PDU write did not finish'));
  }

  Future<void> _rebuild() async {
    if (isConnected) _linkDown();
    try {
      await backend.release();
    } catch (e) {
      log('LINK', 'release: $e');
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!autoReconnect || _released || _userDisconnected || _disposed || isConnected) return;
    if (_scanHold) {
      _reconnectWanted = true;             // 1.2.1: after the scan for new boards
      return;
    }
    // 1.2.1 (review_lumflux A1 item 4, B4): every node of this network advertises as a new board - no proxy can
    // come. The loop of proxy scans stops (it also took the scanner from the radar); a user connect, a resume,
    // an import or a provisioning tries again (connectTo).
    final s = session;
    if (s != null && s.allNodesLeftMesh) {
      log('LINK', 'every node of this network has left the mesh - no automatic reconnect');
      return;
    }
    _reconnectTimer?.cancel();
    final delay = reconnect.delayAfter(_failures);
    log('LINK', 'reconnect in ${delay.inSeconds} s (failures $_failures)');
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      unawaited(connectTo());
    });
  }
}

// =================================================================================================
// MeshLinkSession
// =================================================================================================

/// Reachability of a node (design 4.7).
enum NodeReach {
  /// Not heard since the link came up.
  unknown,

  /// Heard within 75 s.
  active,

  /// Not heard for 75 s; being polled.
  silent,

  /// 2 polls in a row without an answer.
  unreachable,

  /// Unreachable, and its UUID was seen unprovisioned (0x1827): SW3+SW4 or a firmware update.
  leftMesh,
}

/// What the session knows about a node.
class MeshNodeInfo {
  const MeshNodeInfo({
    required this.uuid,
    required this.unicast,
    required this.elementCount,
    required this.isKipl,
    this.onOffAddresses = const [],
    this.isInput = false,
  });

  final String uuid;
  final int unicast;

  /// Elements of the node (0 while the phone has no composition).
  final int elementCount;

  final bool isKipl;

  /// 1.2.0: a TRF-02 Input Node (asked with INFO_GET after a connect, polled with STATE_GET).
  final bool isInput;

  /// Generic OnOff servers (generic nodes are polled with OnOff Get).
  final List<int> onOffAddresses;

  /// True when [address] is one of the node's element addresses.
  bool owns(int address) => address >= unicast && address < unicast + math.max(1, elementCount);
}

class _NodeWatch {
  _NodeWatch(this.info);
  MeshNodeInfo info;
  DateTime? lastHeard;
  DateTime? lastPoll;
  DateTime? unreachableSince;
  int misses = 0;
  NodeReach reach = NodeReach.unknown;

  /// 1.9.0 (L-3): when this phone last sent the node a STATES GET (after a connect, a resume, a page).
  DateTime? statesAskedAt;
}

/// What runs over the link (design 4.7 "After connect", "Reachability", "Foreground resume").
class MeshLinkSession {
  MeshLinkSession({
    required this.requests,
    required this.configurator,
    required this.nodeUuids,
    this.scanUnprovisioned,
    this.scanBusy,
    this.log = meshLogNothing,
    DateTime Function()? now,
    this.checkEvery = kReachabilityCheckEvery,
    this.activeWithin = kReachableWithin,
    this.silentAfter = kSilentAfter,
    this.pollEvery = kSilentPollEvery,
    this.missesForUnreachable = kSilentPollMisses,
    this.scanAfter = kUnreachableScanAfter,
    this.scanTime = kUnreachableScanTime,
    this.pollTimeout = const Duration(seconds: 3),
    this.probeNodes = kWatchdogProbeNodes,
  }) : _now = now ?? DateTime.now {
    _subs = [
      requests.elementStatuses.listen((s) => _heardFrom(s.source)),
      requests.vendorMessages.listen((m) => _heardFrom(m.source)),
      // 1.2.0: Scene and Sensor statuses count too (an Input Node's Sensor Servers, Scene Servers)
      requests.sigStatuses.listen((s) => _heardFrom(s.source)),
    ];
  }

  final MeshRequests requests;
  final NodeConfigurator configurator;

  /// The UUIDs of the provisioned nodes (the app's node list).
  final Future<List<String>> Function() nodeUuids;

  /// A short 0x1827 scan: UUIDs seen (normalised). The app passes MeshLink.scanUnprovisioned.
  final Future<Set<String>> Function(Duration time)? scanUnprovisioned;

  /// True while the app runs its own scan (no left-the-mesh scan then).
  final bool Function()? scanBusy;

  final MeshLogger log;
  final DateTime Function() _now;
  final Duration checkEvery;
  final Duration activeWithin;
  final Duration silentAfter;
  final Duration pollEvery;
  final int missesForUnreachable;
  final Duration scanAfter;
  final Duration scanTime;
  final Duration pollTimeout;

  /// The watchdog's probe asks at most this many recently heard nodes ([probeLink]).
  final int probeNodes;

  /// Called when a node's reachability changed.
  void Function(String uuid, NodeReach reach)? onReachChanged;

  /// Called after every configuration run the session started.
  void Function(String uuid, NodeConfigResult result)? onConfigured;

  /// 1.8.0 review fix (L180-1): called after the configuration of every connect for each input node that was complete
  /// already (no configuration run reports it) - the owner runs the AD IO Module's room link from here, also for a
  /// module configured by an earlier app version.
  void Function(String uuid)? onInputNodeReady;

  /// 1.9.0: told the unicast of every node the session sends a STATES GET (CommandEngine.noteStatesAsked).
  void Function(int unicast)? onStatesAsked;

  late final List<StreamSubscription<Object?>> _subs;
  final Map<String, _NodeWatch> _watches = {};
  Timer? _timer;
  bool _connected = false;
  bool _foreground = true;
  bool _ticking = false;
  int _generation = 0;
  DateTime _connectedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastScan;

  /// The nodes the session watches.
  List<MeshNodeInfo> get nodes => [for (final w in _watches.values) w.info];

  /// Reachability of node [uuid].
  NodeReach reachOf(String uuid) => _watches[normalizeNodeUuid(uuid)]?.reach ?? NodeReach.unknown;

  /// "Active" (design 4.7): the link is up and the node was heard within 75 s.
  bool isActive(String uuid) => _connected && reachOf(uuid) == NodeReach.active;

  /// 1.2.1 (review_lumflux B4): MeshLink found no proxy of this network for a while, and a 0x1827 scan saw
  /// these UUIDs (normalised) advertising as new boards: those nodes were reset or reflashed. They are marked
  /// left the mesh (the board shows "Re-add"). Returns the nodes marked now.
  List<String> markLeftMesh(Set<String> seenUnprovisioned) {
    final marked = <String>[];
    for (final w in _watches.values) {
      if (w.reach == NodeReach.leftMesh || !seenUnprovisioned.contains(normalizeNodeUuid(w.info.uuid))) continue;
      log('LINK', 'node ${w.info.uuid} advertises unprovisioned while no proxy is found: it has left the mesh');
      _setReach(w, NodeReach.leftMesh);
      marked.add(w.info.uuid);
    }
    return marked;
  }

  /// 1.2.1 (B4): the session watches nodes, and every one of them has left the mesh.
  bool get allNodesLeftMesh => _watches.isNotEmpty && _watches.values.every((w) => w.reach == NodeReach.leftMesh);

  /// 1.2.1 (B4): node [uuid] was provisioned again (re-add, same UUID): its reachability starts afresh.
  void resetReach(String uuid) {
    final w = _watches[normalizeNodeUuid(uuid)];
    if (w == null) return;
    w.lastHeard = null;
    w.lastPoll = null;
    w.unreachableSince = null;
    w.misses = 0;
    _setReach(w, NodeReach.unknown);
  }

  /// The app went to the background (false) or came back (true); polls of nodes whose key presses
  /// go to another phone run only in the foreground.
  void setForeground(bool foreground) => _foreground = foreground;

  /// Right after every connect (MeshLink calls it): one message to every node, then the
  /// reachability timer, then the configurator node by node.
  ///
  /// fix_lumflux R2: the reachability timer starts BEFORE the configuration (design 4.7 has it
  /// last), so a node that never answers is still found unreachable (and left the mesh) while the
  /// configuration of the others runs. Nodes that are not complete are configured first, then the
  /// complete KIPL nodes get their MAP page 0 re-check (C-8.4).
  Future<void> onConnected() async {
    final generation = ++_generation;
    _connected = true;
    _connectedAt = _now();
    await refreshNodes();
    if (generation != _generation) return;
    // 1 the first PDU from this phone puts it on the proxy's accept list (C-10.4); its answer gives
    //   the true states (bench D6)
    if (!await _askStates(generation)) return;
    // 2 reachability
    _timer?.cancel();
    _timer = Timer.periodic(checkEvery, (_) => unawaited(_tick()));
    // 3 configuration: every node that is not complete; then MAP page 0 of the complete KIPL nodes.
    //   A complete generic node needs nothing - unless the phone holds no composition for it (R1).
    final incomplete = <_NodeWatch>[];
    final recheck = <_NodeWatch>[];
    final inputs = <_NodeWatch>[];
    for (final watch in _watches.values) {
      final complete = configurator.store.record(watch.info.uuid)?.configComplete ?? false;
      if (!complete || watch.info.elementCount == 0) {
        incomplete.add(watch);
      } else if (watch.info.isKipl) {
        recheck.add(watch);
      } else if (watch.info.isInput) {
        inputs.add(watch);
      }
    }
    for (final watch in [...incomplete, ...recheck]) {
      if (generation != _generation) return;
      final uuid = watch.info.uuid;
      final complete = configurator.store.record(uuid)?.configComplete ?? false;
      final result = await configurator.configure(uuid, readStates: !complete);
      onConfigured?.call(uuid, result);
      if (result.stop == ConfigStop.noLink) return;
      if (result.composition != null) watch.info = _infoOf(uuid, result.unicast, result.composition!);
    }
    // 4 1.8.0 review fix (L180-1): the complete input nodes - no configuration run reports them, so the AD IO
    //   Module's room link would never run after a connect. Last, so their INFO answers (step 1) are normally in.
    for (final watch in inputs) {
      if (generation != _generation) return;
      onInputNodeReady?.call(watch.info.uuid);
    }
  }

  /// The link went down: timers stop, a running after-connect sequence ends at its next step.
  void onDisconnected() {
    _generation++;
    _connected = false;
    _timer?.cancel();
    _timer = null;
    configurator.cancel();
  }

  /// The app came back to the foreground: STATES for every node (design 4.7).
  Future<void> onResume() async {
    _foreground = true;
    if (!_connected) return;
    await _askStates(_generation);
  }

  /// 1.9.0 (L-3): a page that shows boards [uuids] opened - ONE STATES GET to each KIPL board among them whose states
  /// were not asked within [minGap] (by the connect, a resume or another page): a publication lost on the way to the
  /// phone (Publish Retransmit count 0) is healed when the user looks. Nothing while not connected. Returns how many
  /// were sent. Never throws.
  Future<int> askStatesOf(Iterable<String> uuids, {Duration minGap = kPageStatesMinGap}) async {
    if (!_connected) return 0;
    final generation = _generation;
    var sent = 0;
    for (final uuid in uuids) {
      final watch = _watches[normalizeNodeUuid(uuid)];
      if (watch == null || !watch.info.isKipl) continue;
      final last = watch.statesAskedAt;
      final now = _now();
      if (last != null && now.difference(last) < minGap) continue;
      if (generation != _generation || !_connected) break;
      try {
        watch.statesAskedAt = now;
        onStatesAsked?.call(watch.info.unicast);
        await requests.sendStatesGet(watch.info.unicast, 0);
        sent++;
      } on MeshLinkDownException {
        break;
      } catch (e) {
        log('LINK', 'states of ${watch.info.uuid}: $e');
      }
    }
    if (sent > 0) log('LINK', 'page opened: STATES GET to $sent board(s)');
    return sent;
  }

  /// 1.9.0 review fix (L190-4): the app sent node [uuid] a STATES GET itself (the out-of-step check) - it counts for the
  /// gap of [askStatesOf] (a page that opens right after it does not ask again). [onStatesAsked] is not called: the app
  /// told its engine itself.
  void noteStatesAsked(String uuid) => _watches[normalizeNodeUuid(uuid)]?.statesAskedAt = _now();

  /// Reloads the node list (after provisioning, removal, import).
  Future<void> refreshNodes() async {
    final uuids = await nodeUuids();
    final keep = <String>{};
    for (final uuid in uuids) {
      final unicast = await requests.nodeUnicast(uuid);
      if (unicast == null) continue;
      final elements = await requests.rawElements(uuid);
      final header = await requests.compositionHeader(uuid);
      // the library's placeholder elements of a node just provisioned are no composition (R1)
      final composition = elements.isEmpty ? null : KiplComposition.fromPlugin(header: header, elements: elements);
      final info = (composition == null || !composition.isKnown)
          ? MeshNodeInfo(
              uuid: uuid,
              unicast: unicast,
              elementCount: 0,
              isKipl: isKiplLayout1(header['cid'], header['pid'], header['vid']),
              isInput: isInputNodeHeader(header['cid'], header['pid']))
          : _infoOf(uuid, unicast, composition);
      final key = normalizeNodeUuid(uuid);
      keep.add(key);
      final watch = _watches[key];
      if (watch == null) {
        _watches[key] = _NodeWatch(info);
      } else {
        watch.info = info;
      }
    }
    _watches.removeWhere((key, _) => !keep.contains(key));
  }

  Future<void> dispose() async {
    onDisconnected();
    for (final s in _subs) {
      await s.cancel();
    }
  }

  // ---- internals ------------------------------------------------------------------------------------

  static MeshNodeInfo _infoOf(String uuid, int unicast, KiplComposition comp) => MeshNodeInfo(
        uuid: uuid,
        unicast: unicast,
        elementCount: comp.elements.length,
        isKipl: comp.isKiplLayout1,
        isInput: isInputNodeComposition(comp),
        onOffAddresses: [
          for (final e in comp.elements)
            if (e.hasOnOff && !(comp.isKiplLayout1 && e.index == 0)) e.address != 0 ? e.address : unicast + e.index,
        ],
      );

  /// STATES GET to every KIPL node, OnOff Get to the servers of generic nodes. False when the link
  /// is gone.
  Future<bool> _askStates(int generation) async {
    for (final watch in List.of(_watches.values)) {
      if (generation != _generation) return false;
      final info = watch.info;
      try {
        if (info.isKipl) {
          // 1.9.0: a page that opens right after this does not ask again ([askStatesOf])
          watch.statesAskedAt = _now();
          onStatesAsked?.call(info.unicast);
          await requests.sendStatesGet(info.unicast, 0);
        } else if (info.isInput) {
          // 1.2.0 (Input_Node_Design 2.7): the proxy forwards the node's EVENT_NOTIFY to this phone only
          // after the phone's first PDU on the link - INFO_GET is that PDU (its answer marks the node heard)
          await requests.sendVendor(info.unicast, kOpInInfoGet, const [], modelId: kInputVendorModelId);
        } else {
          for (final address in info.onOffAddresses) {
            await requests.sendOnOffGet(address);
          }
        }
      } on MeshLinkDownException {
        return false;
      } catch (e) {
        log('LINK', 'states of ${info.uuid}: $e');
      }
    }
    return true;
  }

  void _heardFrom(int address) {
    for (final watch in _watches.values) {
      if (watch.info.owns(address)) {
        watch.lastHeard = _now();
        watch.misses = 0;
        watch.unreachableSince = null;
        _setReach(watch, NodeReach.active);
        return;
      }
    }
  }

  void _setReach(_NodeWatch watch, NodeReach reach) {
    if (watch.reach == reach) return;
    watch.reach = reach;
    log('LINK', 'node ${watch.info.uuid}: ${reach.name}');
    onReachChanged?.call(watch.info.uuid, reach);
  }

  bool _foreign(String uuid) => configurator.lastResult(uuid)?.foreignPublications.isNotEmpty ?? false;

  Future<void> _tick() async {
    if (_ticking || !_connected) return;
    _ticking = true;
    final generation = _generation;
    try {
      for (final watch in List.of(_watches.values)) {
        if (generation != _generation) return;
        final now = _now();
        final heard = watch.lastHeard;
        if (watch.reach == NodeReach.active && (heard == null || now.difference(heard) >= activeWithin)) {
          _setReach(watch, NodeReach.silent);
        }
        if (configurator.isConfiguring(watch.info.uuid)) continue;
        final silentFor = now.difference(heard ?? _connectedAt);
        final pollDue = watch.lastPoll == null || now.difference(watch.lastPoll!) >= pollEvery;
        final silent = silentFor >= silentAfter;
        final foreign = _foreground && _foreign(watch.info.uuid);
        if (pollDue && (silent || foreign)) await _poll(watch, countMiss: silent);
      }
      if (generation == _generation) await _leftMeshScan();
    } finally {
      _ticking = false;
    }
  }

  /// True when [info]'s node can be polled with an application message (STATES GET on a KIPL node,
  /// OnOff Get on a generic node with an OnOff server).
  static bool _askable(MeshNodeInfo info) => info.isKipl || info.isInput || info.onOffAddresses.isNotEmpty;

  /// One STATES GET (KIPL), STATE_GET of channel 0 (Input Node, 1.2.0: the shortest answer, one
  /// segment) or OnOff Get (generic) to [info]'s node; true when it answered.
  Future<bool> _ask(MeshNodeInfo info) async {
    if (info.isKipl) {
      _watches[normalizeNodeUuid(info.uuid)]?.statesAskedAt = _now();
      onStatesAsked?.call(info.unicast);
      return await requests.statesGet(info.unicast, 0, pollTimeout) != null;
    }
    if (info.isInput) {
      return await requests.vendorRequest(info.unicast, kOpInStateGet, inStateGetParams(0, 1),
              answerOpcode: kOpInStateStatus, timeout: pollTimeout, modelId: kInputVendorModelId) !=
          null;
    }
    if (info.onOffAddresses.isNotEmpty) return await requests.onOffGet(info.onOffAddresses.first, pollTimeout) != null;
    return false;
  }

  /// The watchdog's check before MeshLink rebuilds the link (fix_lumflux R2): true when a node still
  /// answers over this link, so the requests that timed out only went to nodes that are off.
  ///
  /// Asked, one request each, until one answers:
  ///   1 the proxy's own node ([proxyId] = the Android device id, bytes 10..15 of a KIPL UUID): it is
  ///     in range by definition. Once heard it gets the usual poll, else a Config Composition Data
  ///     Get, which a provisioned node answers with its device key (no AppKey needed);
  ///   2 up to [probeNodes] other nodes, the ones heard most recently first.
  /// False when none answers, or no node was ever heard and the proxy's node is unknown.
  Future<bool> probeLink({String? proxyId}) async {
    if (!_connected) return false;
    final asked = <String>{};
    try {
      final proxyUuid = proxyId == null ? null : nodeUuidOfProxy(proxyId, [for (final w in _watches.values) w.info.uuid]);
      final proxyWatch = proxyUuid == null ? null : _watches[normalizeNodeUuid(proxyUuid)];
      if (proxyWatch != null) {
        asked.add(normalizeNodeUuid(proxyWatch.info.uuid));
        final info = proxyWatch.info;
        final answered = (proxyWatch.lastHeard != null && _askable(info))
            ? await _ask(info)
            : await requests.compositionDataGet(info.unicast, kPolicyCompositionGet.timeout) != null;
        if (answered) {
          log('LINK', 'probe: the proxy node ${info.uuid} answers');
          return true;
        }
      }
      final heard = [
        for (final w in _watches.values)
          if (w.lastHeard != null && _askable(w.info) && !asked.contains(normalizeNodeUuid(w.info.uuid))) w,
      ]..sort((a, b) => b.lastHeard!.compareTo(a.lastHeard!));
      for (final watch in heard.take(probeNodes)) {
        if (await _ask(watch.info)) {
          log('LINK', 'probe: node ${watch.info.uuid} answers');
          return true;
        }
      }
    } on MeshLinkDownException {
      return false;
    }
    log('LINK', 'probe: no node answers');
    return false;
  }

  Future<void> _poll(_NodeWatch watch, {required bool countMiss}) async {
    final info = watch.info;
    if (!_askable(info)) return;
    watch.lastPoll = _now();
    bool answered;
    try {
      answered = await _ask(info);
    } on MeshLinkDownException {
      return;
    }
    if (answered || !countMiss) return; // an answer marks the node heard through the streams
    watch.misses++;
    if (watch.misses >= missesForUnreachable &&
        watch.reach != NodeReach.unreachable &&
        watch.reach != NodeReach.leftMesh) {
      watch.unreachableSince = _now();
      _setReach(watch, NodeReach.unreachable);
    }
  }

  /// One short 0x1827 scan when a node has been unreachable for 60 s (design 4.7, C-10.5).
  Future<void> _leftMeshScan() async {
    final scan = scanUnprovisioned;
    if (scan == null || (scanBusy?.call() ?? false)) return;
    final now = _now();
    final waiting = [
      for (final w in _watches.values)
        if (w.reach == NodeReach.unreachable &&
            w.unreachableSince != null &&
            now.difference(w.unreachableSince!) >= scanAfter)
          w,
    ];
    if (waiting.isEmpty) return;
    final last = _lastScan;
    if (last != null && now.difference(last) < scanAfter) return;
    _lastScan = now;
    final seen = await scan(scanTime);
    for (final w in waiting) {
      if (seen.contains(normalizeNodeUuid(w.info.uuid))) {
        log('LINK', 'node ${w.info.uuid} advertises unprovisioned: it has left the mesh');
        _setReach(w, NodeReach.leftMesh);
      }
    }
  }
}
