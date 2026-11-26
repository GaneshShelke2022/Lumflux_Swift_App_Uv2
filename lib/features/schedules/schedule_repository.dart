// schedule_repository.dart - Single entry point and repository for Schedule Management.
// Communicates with the ESP32-C3 Master Node via BLE Mesh Vendor Model (0x02E50001).
// Manages master node discovery, lazy AppKey binding, FIFO operation queue, retries,
// upload sequence, time status polling, and state broadcasting.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/mesh_requests.dart';
import '../../mesh/node_configurator.dart';
import 'schedule_protocol.dart';

class ScheduleOperationException implements Exception {
  const ScheduleOperationException(this.message, {this.code});
  final String message;
  final ScheduleStatusCode? code;

  @override
  String toString() => message;
}

class ScheduleRepository extends ChangeNotifier {
  ScheduleRepository({
    required this.controller,
  }) {
    _init();
  }

  final MeshController controller;

  MeshRequests get _requests => controller.requests;
  bool get _isConnected => controller.meshLink.isConnected;

  // ---- State Properties -----------------------------------------------------

  List<Schedule> _schedules = [];
  List<Schedule> get schedules => List.unmodifiable(_schedules);

  /// Returns the lowest unused schedule ID in the range 1..kScheduleMaxCount, or 0 if all slots are occupied.
  int get nextAvailableId {
    final usedIds = schedules.map((s) => s.id).toSet();
    for (var id = 1; id <= kScheduleMaxCount; id++) {
      if (!usedIds.contains(id)) return id;
    }
    return 0; // all slots full
  }

  ScheduleTimeStatus? _timeStatus;
  ScheduleTimeStatus? get timeStatus => _timeStatus;

  ProvisionedMeshNode? _masterNode;
  ProvisionedMeshNode? get masterNode => _masterNode;

  int? _masterUnicast;
  int? get masterUnicast => _masterUnicast;

  bool _isMasterBindingChecked = false;
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _progressMessage;
  String? get progressMessage => _progressMessage;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool _hasMaster = false;
  bool get hasMaster => _hasMaster;

  bool _multipleMastersFound = false;
  bool get multipleMastersFound => _multipleMastersFound;

  int _nextTid = 1;
  int _getNextTid() {
    final tid = _nextTid;
    _nextTid = (_nextTid + 1) & 0xFF;
    if (_nextTid == 0) _nextTid = 1;
    return tid;
  }

  // FIFO queue to serialize operations
  final List<Completer<void>> _queue = [];

  void _init() {
    controller.addListener(_onControllerUpdate);
    unawaited(discoverMasterNode());
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerUpdate);
    super.dispose();
  }

  void _onControllerUpdate() {
    // If provisioned nodes changed or master is not yet set, re-discover
    if (_masterNode == null || !controller.provisionedNodes.any((n) => n.uuid == _masterNode?.uuid)) {
      unawaited(discoverMasterNode());
    }
  }

  // ---------------------------------------------------------------------------
  // Master Discovery & Lazy Binding
  // ---------------------------------------------------------------------------

  /// Inspects provisioned nodes to find the node hosting the Schedule Vendor Model (0x02E50001).
  Future<ProvisionedMeshNode?> discoverMasterNode() async {
    final nodes = controller.provisionedNodes;
    if (nodes.isEmpty) {
      _masterNode = null;
      _masterUnicast = null;
      _hasMaster = false;
      _multipleMastersFound = false;
      notifyListeners();
      return null;
    }

    final matched = <(ProvisionedMeshNode, int)>[];

    for (final node in nodes) {
      final comp = await loadNodeComposition(_requests, node.uuid);
      if (comp != null && comp.elements.isNotEmpty) {
        // Element 0 hosts the vendor server model
        final el0 = comp.elements.first;
        if (el0.vendorModels.contains(kScheduleVendorModelId)) {
          final unicast = await _requests.nodeUnicast(node.uuid) ?? el0.address;
          matched.add((node, unicast));
        }
      }
    }

    if (matched.isEmpty) {
      _masterNode = null;
      _masterUnicast = null;
      _hasMaster = false;
      _multipleMastersFound = false;
      notifyListeners();
      return null;
    }

    _multipleMastersFound = matched.length > 1;
    final (firstNode, firstUnicast) = matched.first;
    _masterNode = firstNode;
    _masterUnicast = firstUnicast;
    _hasMaster = true;
    notifyListeners();
    return _masterNode;
  }

  /// Ensures AppKey 0 is bound to Model 0x02E50001 on the master's primary element.
  Future<void> ensureMasterAppKeyBound() async {
    if (_isMasterBindingChecked) return;
    final unicast = _masterUnicast;
    if (unicast == null) return;

    if (!_isConnected) {
      throw const ScheduleOperationException('Mesh network not connected. Please connect to proxy first.');
    }

    try {
      final status = await _requests.modelAppBind(
        unicast,
        unicast, // Element 0
        kScheduleVendorModelId,
        const Duration(seconds: 4),
      );
      // Status 0x00 = success, 0x02 = already bound
      if (status == 0x00 || status == 0x02) {
        _isMasterBindingChecked = true;
      }
    } catch (e) {
      // Continue optimistically; if already bound, vendorRequest will succeed
      debugPrint('[SCHED] Model app bind check returned: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Serialized FIFO Queue & Request Execution
  // ---------------------------------------------------------------------------

  Future<T> _enqueue<T>(Future<T> Function() action) async {
    final completer = Completer<void>();
    _queue.add(completer);

    if (_queue.length > 1) {
      await _queue[_queue.length - 2].future;
    }

    try {
      return await action();
    } finally {
      completer.complete();
      _queue.remove(completer);
    }
  }

  /// Sends a vendor request with up to 2 retries (idempotent with identical TID).
  Future<List<int>> _sendVendorRequestWithRetry({
    required int opcode,
    required List<int> params,
    required int answerOpcode,
    Duration timeout = const Duration(seconds: 4),
    int maxRetries = 2,
    bool Function(List<int> params)? match,
  }) async {
    final unicast = _masterUnicast;
    if (unicast == null) {
      throw const ScheduleOperationException('No master node found. Provision the master node first.');
    }
    if (!_isConnected) {
      throw const ScheduleOperationException('Mesh network not connected. Please connect to proxy first.');
    }

    await ensureMasterAppKeyBound();

    List<int>? response;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        response = await _requests.vendorRequest(
          unicast,
          opcode,
          params,
          answerOpcode: answerOpcode,
          match: match,
          timeout: timeout,
          modelId: kScheduleVendorModelId,
        );
        if (response != null) {
          return response;
        }
      } catch (e) {
        if (e is MeshLinkDownException) {
          throw const ScheduleOperationException('Mesh connection dropped during transmission.');
        }
        if (attempt == maxRetries) {
          throw ScheduleOperationException('Master node did not respond: $e');
        }
      }
      // Brief pause between retries
      if (attempt < maxRetries) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    throw const ScheduleOperationException('Master node timed out. Please check that the master is in range.');
  }

  // ---------------------------------------------------------------------------
  // Public Schedule Management Operations
  // ---------------------------------------------------------------------------

  /// Fetches system time status and all active schedules from the master node.
  Future<void> refresh() => _enqueue(() async {
        _isLoading = true;
        _errorMessage = null;
        notifyListeners();

        try {
          if (_masterNode == null) {
            await discoverMasterNode();
          }
          if (_masterUnicast == null) {
            _isLoading = false;
            notifyListeners();
            return;
          }
          if (!_isConnected) {
            _isLoading = false;
            _errorMessage = 'Mesh network not connected';
            notifyListeners();
            return;
          }

          // 1. TIME_GET
          final tid = _getNextTid();
          final timeParams = await _sendVendorRequestWithRetry(
            opcode: ScheduleOpcodes.opTimeGet,
            params: ScheduleCodec.encodeTidOnly(tid),
            answerOpcode: ScheduleOpcodes.opTimeStatus,
            match: (p) => p.isNotEmpty && p[0] == tid,
          );

          final timeResult = ScheduleCodec.decodeTimeStatus(timeParams);
          if (timeResult != null) {
            _timeStatus = timeResult.$2;
          }

          // 2. SCHED_LIST
          final listTid = _getNextTid();
          final listParams = await _sendVendorRequestWithRetry(
            opcode: ScheduleOpcodes.opList,
            params: ScheduleCodec.encodeTidOnly(listTid),
            answerOpcode: ScheduleOpcodes.opListStatus,
            match: (p) => p.isNotEmpty && p[0] == listTid,
          );

          final listResult = ScheduleCodec.decodeListStatus(listParams);
          if (listResult == null) {
            throw const ScheduleOperationException('Failed to decode schedule list from master.');
          }

          final (_, count, activeMask) = listResult;
          final loadedSchedules = <Schedule>[];

          // 3. SCHED_GET for each active bit
          for (var id = 1; id <= kScheduleMaxCount; id++) {
            if ((activeMask & (1 << (id - 1))) != 0) {
              final getTid = _getNextTid();
              final getParams = await _sendVendorRequestWithRetry(
                opcode: ScheduleOpcodes.opGet,
                params: ScheduleCodec.encodeIdOnly(tid: getTid, id: id),
                answerOpcode: ScheduleOpcodes.opBegin,
                match: (p) => p.isNotEmpty && p[0] == getTid,
              );

              final beginResult = ScheduleCodec.decodeBegin(getParams);
              if (beginResult != null) {
                var s = beginResult.$2;

                // If actions exist, master answers with SCHED_ACTIONS chunk
                if (getParams.length >= 29 && getParams[28] > 0) {
                  // Await actions chunk
                  try {
                    final actParams = await _sendVendorRequestWithRetry(
                      opcode: ScheduleOpcodes.opGet,
                      params: ScheduleCodec.encodeIdOnly(tid: getTid, id: id),
                      answerOpcode: ScheduleOpcodes.opActions,
                      match: (p) => p.isNotEmpty && p[0] == getTid,
                      maxRetries: 0,
                    );
                    final actResult = ScheduleCodec.decodeActions(actParams);
                    if (actResult != null) {
                      s = s.copyWith(actions: actResult.$3);
                    }
                  } catch (_) {
                    // Staged schedule has no extra actions chunk
                  }
                }
                loadedSchedules.add(s);
              }
            }
          }

          // Sort by time of day, then ID
          loadedSchedules.sort((a, b) {
            final tA = a.hour * 60 + a.minute;
            final tB = b.hour * 60 + b.minute;
            final cmp = tA.compareTo(tB);
            return cmp != 0 ? cmp : a.id.compareTo(b.id);
          });

          _schedules = loadedSchedules;
          _isLoading = false;
          _errorMessage = null;
          notifyListeners();
        } catch (e) {
          _isLoading = false;
          _errorMessage = e.toString();
          notifyListeners();
        }
      });

  /// Uploads and commits a schedule atomically (BEGIN -> ACTIONS -> COMMIT with CRC32).
  Future<void> saveSchedule(Schedule schedule) => _enqueue(() async {
        _isLoading = true;
        _errorMessage = null;
        _progressMessage = 'Connecting to master...';
        notifyListeners();

        try {
          var targetSchedule = schedule;
          if (targetSchedule.id < 1 || targetSchedule.id > kScheduleMaxCount) {
            final allocatedId = nextAvailableId;
            if (allocatedId == 0) {
              throw const ScheduleOperationException(
                'Maximum schedules reached ($kScheduleMaxCount). Please delete an existing schedule first.',
                code: ScheduleStatusCode.errStorageFull,
              );
            }
            targetSchedule = targetSchedule.copyWith(id: allocatedId);
          }

          final tid = _getNextTid();
          final crc32 = ScheduleCodec.calculateScheduleCrc(targetSchedule);

          // Step 1: BEGIN
          _progressMessage = 'Sending schedule header... (1 of 3)';
          notifyListeners();

          final beginPayload = ScheduleCodec.encodeBegin(tid: tid, schedule: targetSchedule);
          final beginReply = await _sendVendorRequestWithRetry(
            opcode: ScheduleOpcodes.opBegin,
            params: beginPayload,
            answerOpcode: ScheduleOpcodes.opStatus,
            match: (p) => p.length >= 2 && p[1] == tid,
          );

          final beginStatus = ScheduleCodec.decodeStatus(beginReply);
          if (beginStatus == null || !beginStatus.$1.isSuccess) {
            final msg = beginStatus?.$1.message ?? 'Unknown error';
            throw ScheduleOperationException('Failed to start schedule: $msg', code: beginStatus?.$1);
          }

          // Step 2: ACTIONS chunks (up to 3 actions per chunk)
          _progressMessage = 'Sending actions... (2 of 3)';
          notifyListeners();

          const chunkSize = 3;
          final totalActions = targetSchedule.actions.length;
          var seq = 0;
          for (var i = 0; i < totalActions; i += chunkSize) {
            final end = (i + chunkSize < totalActions) ? i + chunkSize : totalActions;
            final chunk = targetSchedule.actions.sublist(i, end);

            final actPayload = ScheduleCodec.encodeActions(tid: tid, seq: seq++, actions: chunk);
            final actReply = await _sendVendorRequestWithRetry(
              opcode: ScheduleOpcodes.opActions,
              params: actPayload,
              answerOpcode: ScheduleOpcodes.opStatus,
              match: (p) => p.length >= 2 && p[1] == tid,
            );

            final actStatus = ScheduleCodec.decodeStatus(actReply);
            if (actStatus == null || !actStatus.$1.isSuccess) {
              final msg = actStatus?.$1.message ?? 'Unknown error';
              throw ScheduleOperationException('Failed to upload actions: $msg', code: actStatus?.$1);
            }
          }

          // Step 3: COMMIT with CRC32
          _progressMessage = 'Verifying and saving... (3 of 3)';
          notifyListeners();

          final commitPayload = ScheduleCodec.encodeCommit(tid: tid, crc32: crc32);
          final commitReply = await _sendVendorRequestWithRetry(
            opcode: ScheduleOpcodes.opCommit,
            params: commitPayload,
            answerOpcode: ScheduleOpcodes.opStatus,
            match: (p) => p.length >= 2 && p[1] == tid,
          );

          final commitStatus = ScheduleCodec.decodeStatus(commitReply);
          if (commitStatus == null || !commitStatus.$1.isSuccess) {
            final msg = commitStatus?.$1.message ?? 'Unknown error';
            throw ScheduleOperationException('Schedule verification failed: $msg', code: commitStatus?.$1);
          }

          // Step 4: Read-back confirmation
          _progressMessage = 'Confirming save...';
          notifyListeners();

          // Refresh list to update cache directly from master
          unawaited(refresh());
        } finally {
          _isLoading = false;
          _progressMessage = null;
          notifyListeners();
        }
      });

  /// Enables or disables a schedule on the master node.
  Future<void> setScheduleEnabled(int id, bool enabled) => _enqueue(() async {
        final tid = _getNextTid();
        final payload = ScheduleCodec.encodeEnable(tid: tid, id: id, enabled: enabled);

        final reply = await _sendVendorRequestWithRetry(
          opcode: ScheduleOpcodes.opEnable,
          params: payload,
          answerOpcode: ScheduleOpcodes.opStatus,
          match: (p) => p.length >= 2 && p[1] == tid,
        );

        final status = ScheduleCodec.decodeStatus(reply);
        if (status == null || !status.$1.isSuccess) {
          throw ScheduleOperationException(status?.$1.message ?? 'Failed to update schedule status', code: status?.$1);
        }

        // Optimistically update local cache
        final idx = _schedules.indexWhere((s) => s.id == id);
        if (idx >= 0) {
          _schedules[idx] = _schedules[idx].copyWith(enabled: enabled);
          notifyListeners();
        }
      });

  /// Deletes a schedule from the master node.
  Future<void> deleteSchedule(int id) => _enqueue(() async {
        final tid = _getNextTid();
        final payload = ScheduleCodec.encodeIdOnly(tid: tid, id: id);

        final reply = await _sendVendorRequestWithRetry(
          opcode: ScheduleOpcodes.opDelete,
          params: payload,
          answerOpcode: ScheduleOpcodes.opStatus,
          match: (p) => p.length >= 2 && p[1] == tid,
        );

        final status = ScheduleCodec.decodeStatus(reply);
        if (status == null || !status.$1.isSuccess) {
          throw ScheduleOperationException(status?.$1.message ?? 'Failed to delete schedule', code: status?.$1);
        }

        _schedules.removeWhere((s) => s.id == id);
        notifyListeners();
      });

  /// Immediately runs a schedule on the master node for testing.
  Future<void> runScheduleNow(int id) => _enqueue(() async {
        final tid = _getNextTid();
        final payload = ScheduleCodec.encodeIdOnly(tid: tid, id: id);

        final reply = await _sendVendorRequestWithRetry(
          opcode: ScheduleOpcodes.opRunNow,
          params: payload,
          answerOpcode: ScheduleOpcodes.opStatus,
          match: (p) => p.length >= 2 && p[1] == tid,
        );

        final status = ScheduleCodec.decodeStatus(reply);
        if (status == null || !status.$1.isSuccess) {
          throw ScheduleOperationException(status?.$1.message ?? 'Failed to trigger schedule test', code: status?.$1);
        }
      });

  /// Finds the lowest unused Schedule ID (1..16).
  int findNextAvailableId() {
    final usedIds = _schedules.map((s) => s.id).toSet();
    for (var i = 1; i <= kScheduleMaxCount; i++) {
      if (!usedIds.contains(i)) return i;
    }
    return -1; // Memory full
  }
}
