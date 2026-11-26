// input_node_requests.dart - Lumflux Swift 1.2.0: the typed requests of the TRF-02 Input Node's vendor
// model "Input Config" (Input_Node_Design.md 2.8) on top of MeshRequests.
//
// Every request is acknowledged by its STATUS: MeshRequests.vendorRequest subscribes to the answer
// first, then sends, and requests to one node run one at a time (per-destination chain). An attempt
// waits [kInputRequestTimeout] (SETs: [kInputSetTimeout], they are segmented) for the STATUS opcode from
// that node whose index bytes match the request, then the request is sent once more (2 tries).
//
// Every SET is read back (spec 7.2): the STATUS carries the record the node stored, which is compared
// byte for byte with the record sent ([InputSetResult.matches]).
//
// Pure Dart on MeshRequests: it runs in `flutter test` against FakeMeshRequests.
// 1.6.0 (ADIO_V020_design.md C-IO.4): IDENTIFY 0xE6 {seconds} -> IDENTIFY_STATUS 0xE7 {status, seconds}, matched by
// the seconds asked; firmware 0.1.0 does not answer (null after the 2 x 3 s).

import 'input_node_contract.dart';
import 'mesh_requests.dart';

/// One attempt of a GET waits this long for its STATUS.
const Duration kInputRequestTimeout = Duration(seconds: 3);

/// One attempt of a SET (segmented, 14..52 octets) waits this long.
const Duration kInputSetTimeout = Duration(seconds: 4);

/// Attempts per request: the first send + 1 retry.
const int kInputRequestTries = 2;

/// The outcome of a SET: the node's status, the record it stored (read back from the STATUS), and
/// whether that record equals the one sent.
class InputSetResult<T> {
  const InputSetResult.noAnswer()
      : status = null,
        stored = null,
        matches = false;

  const InputSetResult(this.status, this.stored, {required this.matches});

  /// The STATUS byte; null when no STATUS came after every try.
  final int? status;

  /// The record of the STATUS (what the node holds now), null without an answer.
  final T? stored;

  /// True when [stored] is byte-identical to what was sent.
  final bool matches;

  bool get answered => status != null;

  /// Status OK and the read-back record equals the one sent.
  bool get ok => status == kInStatusOk && matches;

  /// One line for a toast: "saved", "refused: bad parameter", "saved, but the node stored other values",
  /// "no answer".
  String get text {
    if (!answered) return 'no answer from the input node';
    if (status != kInStatusOk) return 'refused: ${inputStatusText(status!)}';
    return matches ? 'saved and read back' : 'saved, but the node stored other values (shown now)';
  }

  @override
  String toString() => 'InputSetResult(${answered ? inputStatusText(status!) : 'no answer'}'
      '${answered && !matches ? ', read-back differs' : ''})';
}

/// The tables of one Input Node: 12 channel configurations, 18 x 4 mappings, 12 x 4 rules. A null entry
/// was not read (no answer, or not asked).
class InputNodeTables {
  InputNodeTables()
      : channels = List<InputChannelConfig?>.filled(kInputChannels, null),
        mappings = List.generate(kInputSources, (_) => List<InputMapping?>.filled(kInputMapsPerSource, null)),
        rules = List.generate(kInputChannels, (_) => List<InputRule?>.filled(kInputRulesPerChannel, null));

  final List<InputChannelConfig?> channels;
  final List<List<InputMapping?>> mappings;
  final List<List<InputRule?>> rules;

  /// Entries that were read / that are missing.
  int get readCount =>
      channels.where((c) => c != null).length +
      mappings.fold<int>(0, (n, s) => n + s.where((m) => m != null).length) +
      rules.fold<int>(0, (n, c) => n + c.where((r) => r != null).length);

  static const int totalCount = kInputChannels + kInputSources * kInputMapsPerSource + kInputChannels * kInputRulesPerChannel;

  bool get complete => readCount == totalCount;

  /// Every scene number a mapping or rule recalls (non-empty, action SCENE_RECALL).
  Set<int> get recalledScenes => {
        for (final source in mappings)
          for (final m in source)
            if (m != null && !m.isEmpty && m.action == kInActionSceneRecall) m.sceneNumber,
        for (final channel in rules)
          for (final r in channel)
            if (r != null && !r.isEmpty && r.action == kInActionSceneRecall) r.sceneNumber,
      };

  /// Where [scene] is used: "Input 5 slot 1 (short press)", "Input 1 rule 2".
  List<String> usesOfScene(int scene) => [
        for (var s = 0; s < mappings.length; s++)
          for (var i = 0; i < mappings[s].length; i++)
            if (mappings[s][i] case final m?
                when !m.isEmpty && m.action == kInActionSceneRecall && m.sceneNumber == scene)
              '${inputSourceName(s)} slot ${i + 1} (${inputEventName(m.event)})',
        for (var c = 0; c < rules.length; c++)
          for (var i = 0; i < rules[c].length; i++)
            if (rules[c][i] case final r? when !r.isEmpty && r.action == kInActionSceneRecall && r.sceneNumber == scene)
              '${inputSourceName(c)} rule ${i + 1}',
      ];

  // ---- persistence / backup: records as hex strings (byte exact) ------------------------------------

  static String _hex(List<int> b) => b.map((x) => (x & 0xFF).toRadixString(16).padLeft(2, '0')).join();

  static List<int>? _unhex(Object? s) {
    if (s is! String || s.length.isOdd) return null;
    final out = <int>[];
    for (var i = 0; i < s.length; i += 2) {
      final v = int.tryParse(s.substring(i, i + 2), radix: 16);
      if (v == null) return null;
      out.add(v);
    }
    return out;
  }

  /// `{channels: [hex|null x12], mappings: [[hex|null x4] x18], rules: [[hex|null x4] x12]}`.
  Map<String, dynamic> toJson() => {
        'channels': [for (final c in channels) c == null ? null : _hex(c.toBytes())],
        'mappings': [
          for (final s in mappings) [for (final m in s) m == null ? null : _hex(m.toBytes())],
        ],
        'rules': [
          for (final c in rules) [for (final r in c) r == null ? null : _hex(r.toBytes())],
        ],
      };

  /// Reads [toJson] output (also as Hive or jsonDecode returns it). Entries that do not decode stay null.
  static InputNodeTables fromJson(Map<dynamic, dynamic> json) {
    final t = InputNodeTables();
    final channels = json['channels'];
    if (channels is List) {
      for (var i = 0; i < channels.length && i < kInputChannels; i++) {
        final b = _unhex(channels[i]);
        if (b != null && b.length == kInputConfigBytes) t.channels[i] = InputChannelConfig.fromBytes(b);
      }
    }
    final mappings = json['mappings'];
    if (mappings is List) {
      for (var s = 0; s < mappings.length && s < kInputSources; s++) {
        final slots = mappings[s];
        if (slots is! List) continue;
        for (var i = 0; i < slots.length && i < kInputMapsPerSource; i++) {
          final b = _unhex(slots[i]);
          if (b != null && b.length == kInputMappingBytes) t.mappings[s][i] = InputMapping.fromBytes(b);
        }
      }
    }
    final rules = json['rules'];
    if (rules is List) {
      for (var c = 0; c < rules.length && c < kInputChannels; c++) {
        final slots = rules[c];
        if (slots is! List) continue;
        for (var i = 0; i < slots.length && i < kInputRulesPerChannel; i++) {
          final b = _unhex(slots[i]);
          if (b != null && b.length == kInputRuleBytes) t.rules[c][i] = InputRule.fromBytes(b);
        }
      }
    }
    return t;
  }
}

/// Progress of a long read / write: [done] of [total].
typedef InputProgress = void Function(int done, int total);

/// The typed requests of the vendor model. See the file header.
class InputNodeRequests {
  InputNodeRequests(
    this.requests, {
    this.timeout = kInputRequestTimeout,
    this.setTimeout = kInputSetTimeout,
    this.tries = kInputRequestTries,
    this.log = meshLogNothing,
  });

  final MeshRequests requests;
  final Duration timeout;
  final Duration setTimeout;
  final int tries;
  final MeshLogger log;

  /// [opcode] with [params] to [node], up to [tries] attempts; the decoded answer or null.
  Future<T?> _ask<T>(int node, int opcode, List<int> params, T? Function(List<int>) decode,
      {bool Function(List<int> p)? match, bool set = false}) async {
    final answerOpcode = inputAnswerOpcode(opcode)!;
    for (var t = 0; t < tries; t++) {
      final p = await requests.vendorRequest(node, opcode, params,
          answerOpcode: answerOpcode, match: match, timeout: set ? setTimeout : timeout, modelId: kInputVendorModelId);
      if (p == null) continue;
      final decoded = decode(p);
      if (decoded != null) return decoded;
      log('INPUT', 'node ${meshHex(node)}: malformed ${meshHex(answerOpcode, 2)} (${p.length} B)');
    }
    return null;
  }

  // ---- channel configuration ---------------------------------------------------------------------

  Future<InputCfgStatus?> cfgGet(int node, int ch) => _ask(node, kOpInCfgGet, inCfgGetParams(ch), InputCfgStatus.decode,
      match: (p) => p.length >= 2 && p[1] == (ch & 0xFF));

  Future<InputSetResult<InputChannelConfig>> cfgSet(int node, int ch, InputChannelConfig cfg) async {
    final sent = cfg.toBytes();
    final s = await _ask(node, kOpInCfgSet, inCfgSetParams(ch, cfg), InputCfgStatus.decode,
        match: (p) => p.length >= 2 && p[1] == (ch & 0xFF), set: true);
    if (s == null) return const InputSetResult.noAnswer();
    return InputSetResult(s.status, s.config, matches: _same(s.config.toBytes(), sent));
  }

  // ---- mappings ----------------------------------------------------------------------------------

  Future<InputMapStatus?> mapGet(int node, int src, int slot) => _ask(
      node, kOpInMapGet, inMapGetParams(src, slot), InputMapStatus.decode,
      match: (p) => p.length >= 3 && p[1] == (src & 0xFF) && p[2] == (slot & 0xFF));

  Future<InputSetResult<InputMapping>> mapSet(int node, int src, int slot, InputMapping map) async {
    final sent = map.toBytes();
    final s = await _ask(node, kOpInMapSet, inMapSetParams(src, slot, map), InputMapStatus.decode,
        match: (p) => p.length >= 3 && p[1] == (src & 0xFF) && p[2] == (slot & 0xFF), set: true);
    if (s == null) return const InputSetResult.noAnswer();
    // a deleted slot (event 0) may come back with its other bytes cleared: an empty slot is an empty slot
    final matches = map.isEmpty ? s.mapping.isEmpty : _same(s.mapping.toBytes(), sent);
    return InputSetResult(s.status, s.mapping, matches: matches);
  }

  // ---- rules -------------------------------------------------------------------------------------

  Future<InputRuleStatus?> ruleGet(int node, int ch, int rule) => _ask(
      node, kOpInRuleGet, inRuleGetParams(ch, rule), InputRuleStatus.decode,
      match: (p) => p.length >= 3 && p[1] == (ch & 0xFF) && p[2] == (rule & 0xFF));

  Future<InputSetResult<InputRule>> ruleSet(int node, int ch, int index, InputRule rule) async {
    final sent = rule.toBytes();
    final s = await _ask(node, kOpInRuleSet, inRuleSetParams(ch, index, rule), InputRuleStatus.decode,
        match: (p) => p.length >= 3 && p[1] == (ch & 0xFF) && p[2] == (index & 0xFF), set: true);
    if (s == null) return const InputSetResult.noAnswer();
    final matches = rule.isEmpty ? s.rule.isEmpty : _same(s.rule.toBytes(), sent);
    return InputSetResult(s.status, s.rule, matches: matches);
  }

  // ---- runtime -----------------------------------------------------------------------------------

  /// STATE_GET: [count] 0 = every channel from [first].
  Future<InputStateStatus?> stateGet(int node, {int first = 0, int count = 0}) =>
      _ask(node, kOpInStateGet, inStateGetParams(first, count), InputStateStatus.decode,
          match: (p) => p.isNotEmpty && p[0] == (first & 0xFF));

  /// One LOG_GET page: [start] 0 = the newest entry, at most 5 entries.
  Future<InputLogStatus?> logGet(int node, int start, [int count = kInputLogPageMax]) =>
      _ask(node, kOpInLogGet, inLogGetParams(start, count), InputLogStatus.decode,
          match: (p) => p.length >= 2 && p[1] == (start & 0xFF));

  /// The whole log, page by page (newest first). Null when the first page did not come; a later page
  /// that does not come ends the list early.
  Future<List<InputLogStatus>?> logAll(int node, {InputProgress? progress}) async {
    final first = await logGet(node, 0);
    if (first == null) return null;
    final pages = [first];
    var next = first.entries.length;
    while (next < first.total && pages.last.entries.isNotEmpty) {
      progress?.call(next, first.total);
      final page = await logGet(node, next);
      if (page == null) break;
      pages.add(page);
      next += page.entries.length;
    }
    progress?.call(next, first.total);
    return pages;
  }

  Future<InputDiagStatus?> diagGet(int node) => _ask(node, kOpInDiagGet, const [], InputDiagStatus.decode);

  Future<InputInfoStatus?> infoGet(int node) => _ask(node, kOpInInfoGet, const [], InputInfoStatus.decode);

  /// CFG_CLEAR (factory defaults); the status byte or null.
  Future<int?> cfgClear(int node) =>
      _ask(node, kOpInCfgClear, inCfgClearParams, decodeInputClearStatus, set: true);

  /// TEST: the node runs the mapping of ([src], [event]) as if the event happened.
  Future<InputTestStatus?> test(int node, int src, int event) => _ask(
      node, kOpInTest, inTestParams(src, event), InputTestStatus.decode,
      match: (p) => p.length >= 3 && p[1] == (src & 0xFF) && p[2] == (event & 0xFF));

  /// 1.6.0 (C-IO.4): IDENTIFY - the status LED blinks at 2 Hz for [seconds] (0 = stop). Null without an answer
  /// (firmware 0.1.0, or the node is off). A time out of 0..255 throws a RangeError before anything is sent.
  Future<InputIdentifyStatus?> identify(int node, int seconds) {
    final params = inIdentifyParams(seconds);
    return _ask(node, kOpInIdentify, params, InputIdentifyStatus.decode,
        match: (p) => p.length >= 2 && p[1] == params[0]);
  }

  /// INFO_GET without waiting: the first PDU on a new link (2.7: the proxy forwards to the phone only
  /// after the phone's first PDU), its answer arrives on the vendor stream.
  Future<void> sendInfoGet(int node) => requests.sendVendor(node, kOpInInfoGet, const [], modelId: kInputVendorModelId);

  /// STATE_GET without waiting (the dashboard's refresh; the answer arrives on the vendor stream).
  Future<void> sendStateGet(int node) =>
      requests.sendVendor(node, kOpInStateGet, inStateGetParams(0, 0), modelId: kInputVendorModelId);

  // ---- whole tables ------------------------------------------------------------------------------

  /// Reads every channel configuration, then every mapping, then the rules of every channel (all 12,
  /// [allRules]) or only of the analog ones. Entries without an answer stay null.
  Future<InputNodeTables> readTables(int node, {InputProgress? progress, bool allRules = true}) async {
    final t = InputNodeTables();
    var done = 0;
    var total = InputNodeTables.totalCount;
    void step() => progress?.call(++done, total);
    for (var ch = 0; ch < kInputChannels; ch++) {
      final s = await cfgGet(node, ch);
      if (s != null && s.ok) t.channels[ch] = s.config;
      step();
    }
    for (var src = 0; src < kInputSources; src++) {
      for (var slot = 0; slot < kInputMapsPerSource; slot++) {
        final s = await mapGet(node, src, slot);
        if (s != null && s.ok) t.mappings[src][slot] = s.mapping;
        step();
      }
    }
    final ruleChannels = [
      for (var ch = 0; ch < kInputChannels; ch++)
        if (allRules || (t.channels[ch]?.isAnalog ?? false)) ch,
    ];
    total = done + ruleChannels.length * kInputRulesPerChannel;
    for (final ch in ruleChannels) {
      for (var r = 0; r < kInputRulesPerChannel; r++) {
        final s = await ruleGet(node, ch, r);
        if (s != null && s.ok) t.rules[ch][r] = s.rule;
        step();
      }
    }
    return t;
  }

  /// Writes every entry of [tables] that is not null (restore) and reads each back; returns the entries
  /// that failed ("Input 3 configuration: no answer").
  Future<List<String>> writeTables(int node, InputNodeTables tables, {InputProgress? progress}) async {
    final failed = <String>[];
    final total = tables.readCount;
    var done = 0;
    void step() => progress?.call(++done, total);
    for (var ch = 0; ch < kInputChannels; ch++) {
      final c = tables.channels[ch];
      if (c == null) continue;
      final r = await cfgSet(node, ch, c);
      if (!r.ok) failed.add('${inputSourceName(ch)} configuration: ${r.text}');
      step();
    }
    for (var src = 0; src < kInputSources; src++) {
      for (var slot = 0; slot < kInputMapsPerSource; slot++) {
        final m = tables.mappings[src][slot];
        if (m == null) continue;
        final r = await mapSet(node, src, slot, m);
        if (!r.ok) failed.add('${inputSourceName(src)} mapping ${slot + 1}: ${r.text}');
        step();
      }
    }
    for (var ch = 0; ch < kInputChannels; ch++) {
      for (var i = 0; i < kInputRulesPerChannel; i++) {
        final rule = tables.rules[ch][i];
        if (rule == null) continue;
        final r = await ruleSet(node, ch, i, rule);
        if (!r.ok) failed.add('${inputSourceName(ch)} rule ${i + 1}: ${r.text}');
        step();
      }
    }
    return failed;
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
