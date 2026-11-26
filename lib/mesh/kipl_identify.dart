// kipl_identify.dart - Lumflux Swift 1.4.0 (19-Oct-2026): "which board is this?" - the vendor IDENTIFY of
// V080_design.md C-80.2.
//
// IDENTIFY (opcode 0x0C, on the air 0xCC 0xE5 0x02) {seconds, module} to element 0 of a KIPL board: the status LED of
// the module (module 1..7 = its chain position) or of every module of the chain (module 0) blinks fast for [seconds]
// and the panel's backlight wakes up (the panel dims it again after its own delay); the board answers IDENTIFY STATUS
// (0x0D) {seconds, module, modules blinking}. A board of firmware 0.7.0 and older does not know the opcode and answers
// nothing.
//
// A node that is not a KIPL board gets no Identify (kipl_contract.dart kAttentionTime: the plugin has no Health
// messages and no AppKey is bound to a Health Server).
//
// 1.4.0 review fixes (review_apps_080):
//   - L-8: a module or a time out of range is refused (nothing is sent), not clamped onto another module; a board
//     whose MAP says firmware older than 0.8.0 is told so at once by the controller ([IdentifyOutcome.needsFirmware])
//     instead of after 2 x 3 s without an answer;
//   - L-5: [readChainModules] - IDENTIFY {0, 0} blinks nothing (it ends a running identify) and answers the number of
//     modules in the chain (`panel_chain_modules()`), the board's real size; the controller keeps it in the node's
//     record ([kNoteChainModules]);
//   - the re-check of the fix diff (F2): the caller is asked before each attempt of [readChainModules] - its second
//     attempt must not go out after an Identify asked meanwhile.
//
// Pure logic over MeshRequests (test/lumflux_140_test.dart, test/lumflux_140_review_test.dart).

import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';

/// 1.4.0 review fix (L-5): the node record's note with the module count its chain reported (IDENTIFY STATUS of
/// module 0), an int 1..7; written by the controller after a connect and after an Identify of the whole board. A count
/// lower than the program's needs a second reading that agrees (the fix-diff check, finding 2: right after a power-up
/// the chain manager may still be finding its modules - it searches again after 30 s).
const String kNoteChainModules = 'chainModules';

/// The fix-diff check (finding 2): a lower count read once, not believed yet (it is when a reading at least
/// [kChainRecheck] later agrees).
const String kNoteChainModulesLow = 'chainModulesLow';

/// The re-check of the fix diff (F1): when the lower count of [kNoteChainModulesLow] was first read (milliseconds
/// since the epoch) - a reading sooner than [kChainRecheck] after it (an Identify of the whole board, a quick
/// reconnect) proves nothing yet.
const String kNoteChainModulesLowAt = 'chainModulesLowAt';

/// When a lower count is read again (the chain manager's own retry is 30 s, PC_GIVE_UP_MS).
const Duration kChainRecheck = Duration(seconds: 45);

enum IdentifyOutcome {
  /// IDENTIFY STATUS came ([IdentifyResult.status]).
  ok,

  /// No answer after [kIdentifyTries] attempts (firmware 0.7.0 and older, or the board is off).
  noAnswer,

  /// No proxy link.
  noLink,

  /// Not a KIPL board, not in the network, or a module / a time out of range (review L-8: refused, not clamped).
  notSupported,

  /// 1.4.0 review fix (L-8): the board's MAP says firmware older than 0.8.0 - it has no IDENTIFY; nothing was sent.
  needsFirmware,
}

class IdentifyResult {
  const IdentifyResult(this.outcome, {this.status});

  final IdentifyOutcome outcome;
  final KiplIdentifyStatus? status;

  bool get ok => outcome == IdentifyOutcome.ok;

  /// Modules blinking (0 when none answered or the module asked for is not in the chain).
  int get modules => status?.modules ?? 0;

  @override
  String toString() => 'IdentifyResult(${outcome.name}${status == null ? '' : ', $status'})';
}

/// IDENTIFY to the KIPL board at [unicast]: [seconds] (1..60, 0 = stop) on [module] (0 = every module of the chain,
/// 1..7 = chain position). Two attempts of [kIdentifyWait]; the answer must echo the module asked for. A [module] or
/// [seconds] out of range is refused at once ([IdentifyOutcome.notSupported], nothing sent). [mayContinue], when
/// given, is asked before every attempt: false sends nothing more ([IdentifyOutcome.noAnswer]).
Future<IdentifyResult> identifyKiplBoard(MeshRequests requests, int unicast,
    {int seconds = kIdentifySeconds,
    int module = kIdentifyAllModules,
    MeshLogger log = meshLogNothing,
    bool Function()? mayContinue}) async {
  final List<int> params;
  try {
    params = identifyParams(seconds, module);
  } on RangeError catch (e) {
    log('IDENTIFY', '${meshHex(unicast)}: not sent - ${e.name} ${e.invalidValue} is out of range (module '
        '0..$kMaxChainModules, seconds 0..$kIdentifyMaxSeconds)');
    return const IdentifyResult(IdentifyOutcome.notSupported);
  }
  try {
    for (var t = 0; t < kIdentifyTries; t++) {
      if (mayContinue != null && !mayContinue()) {
        log('IDENTIFY', '${meshHex(unicast)}: ${t == 0 ? 'not sent' : 'not sent again'} - not now');
        return const IdentifyResult(IdentifyOutcome.noAnswer);
      }
      final answer = await requests.vendorRequest(unicast, kOpIdentify, params,
          answerOpcode: kOpIdentifyStatus,
          match: (p) => p.length >= 2 && (p[1] & 0xFF) == params[1],
          timeout: kIdentifyWait,
          modelId: kKiplVendorModelId);
      if (answer == null) continue;
      final status = KiplIdentifyStatus.decode(answer);
      if (status == null) continue;
      log('IDENTIFY', '${meshHex(unicast)}: $status');
      return IdentifyResult(IdentifyOutcome.ok, status: status);
    }
  } on MeshLinkDownException {
    return const IdentifyResult(IdentifyOutcome.noLink);
  }
  log('IDENTIFY', '${meshHex(unicast)}: no IDENTIFY STATUS (firmware 0.7.0 or older, or the board is off)');
  return const IdentifyResult(IdentifyOutcome.noAnswer);
}

/// 1.4.0 review fix (L-5): the number of modules in the chain of the V0.8.0 board at [unicast] - IDENTIFY {0, 0}
/// (nothing blinks; a running identify ends), answered {0, 0, modules}. Null without an answer or a usable count.
/// [mayAsk] is asked before each of the two attempts (the re-check of the fix diff, F2: the second one must not
/// follow an Identify asked meanwhile).
Future<int?> readChainModules(MeshRequests requests, int unicast,
    {MeshLogger log = meshLogNothing, bool Function()? mayAsk}) async {
  final result = await identifyKiplBoard(requests, unicast,
      seconds: 0, module: kIdentifyAllModules, log: log, mayContinue: mayAsk);
  final modules = result.status?.modules;
  if (!result.ok || modules == null || modules < 1 || modules > kMaxChainModules) return null;
  return modules;
}
