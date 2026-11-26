// scene_codec.dart - Lumflux Swift 1.2.0: SIG Scene messages in pure Dart (Mesh Model 1.0.1 section 5.2.2)
// and the Generic Default Transition Time format (3.1.3) that Scene Recall and the Input Node's mappings
// and rules use.
//
// The parameters of the requests are built by KiplMeshCommands (plugin 0.13.0+kipl2); the answers arrive
// raw (event onSigModelStatus) and are decoded here. Decoders never throw on input from the air.

/// Scene status codes (Mesh Model Table 5.3).
const int kSceneStatusSuccess = 0x00;
const int kSceneStatusRegisterFull = 0x01;
const int kSceneStatusNotFound = 0x02;

String sceneStatusText(int status) {
  switch (status) {
    case kSceneStatusSuccess:
      return 'OK';
    case kSceneStatusRegisterFull:
      return 'scene register full';
    case kSceneStatusNotFound:
      return 'scene not found';
    default:
      return 'status $status';
  }
}

/// Scene Status (0x5E): status(1) current(2) [target(2) remaining time(1)].
class SceneStatusMessage {
  const SceneStatusMessage(this.status, this.currentScene, {this.targetScene, this.remainingTime});

  final int status;
  final int currentScene;
  final int? targetScene;
  final int? remainingTime;

  bool get ok => status == kSceneStatusSuccess;

  static SceneStatusMessage? decode(List<int> p) {
    if (p.length != 3 && p.length != 6) return null;
    final current = (p[1] & 0xFF) | ((p[2] & 0xFF) << 8);
    if (p.length == 3) return SceneStatusMessage(p[0] & 0xFF, current);
    return SceneStatusMessage(p[0] & 0xFF, current,
        targetScene: (p[3] & 0xFF) | ((p[4] & 0xFF) << 8), remainingTime: p[5] & 0xFF);
  }

  List<int> toBytes() => [
        status & 0xFF,
        currentScene & 0xFF,
        (currentScene >> 8) & 0xFF,
        if (targetScene != null) ...[targetScene! & 0xFF, (targetScene! >> 8) & 0xFF, (remainingTime ?? 0) & 0xFF],
      ];

  @override
  String toString() => 'Scene Status ${sceneStatusText(status)} current $currentScene'
      '${targetScene != null ? ' target $targetScene' : ''}';
}

/// Scene Register Status (0x8245): status(1) current(2) then the stored scene numbers (2 each).
class SceneRegisterStatusMessage {
  const SceneRegisterStatusMessage(this.status, this.currentScene, this.scenes);

  final int status;
  final int currentScene;
  final List<int> scenes;

  bool get ok => status == kSceneStatusSuccess;

  bool holds(int scene) => scenes.contains(scene);

  static SceneRegisterStatusMessage? decode(List<int> p) {
    if (p.length < 3 || (p.length - 3).isOdd) return null;
    return SceneRegisterStatusMessage(
      p[0] & 0xFF,
      (p[1] & 0xFF) | ((p[2] & 0xFF) << 8),
      List.unmodifiable([for (var o = 3; o < p.length; o += 2) (p[o] & 0xFF) | ((p[o + 1] & 0xFF) << 8)]),
    );
  }

  List<int> toBytes() => [
        status & 0xFF,
        currentScene & 0xFF,
        (currentScene >> 8) & 0xFF,
        for (final s in scenes) ...[s & 0xFF, (s >> 8) & 0xFF],
      ];

  @override
  String toString() => 'Scene Register ${sceneStatusText(status)} current $currentScene scenes $scenes';
}

// ---------------------------------------------------------------------------------------------
// Generic Default Transition Time (Mesh Model 3.1.3): steps(6 bits) | resolution(2 bits) << 6
// ---------------------------------------------------------------------------------------------

/// Step resolutions: 100 ms, 1 s, 10 s, 10 min.
const List<int> kTransitionResolutionMs = [100, 1000, 10000, 600000];

/// The longest transition the format can express (62 x 10 min).
const Duration kTransitionMax = Duration(minutes: 620);

/// The transition time byte for [time]: the finest resolution whose 62 steps reach it, rounded to the
/// nearest step.
int encodeTransitionTime(Duration time) {
  final ms = time.inMilliseconds;
  if (ms <= 0) return 0;
  for (var r = 0; r < kTransitionResolutionMs.length; r++) {
    final step = kTransitionResolutionMs[r];
    final steps = (ms / step).round();
    if (steps <= 0x3E) return (r << 6) | steps;
  }
  return (3 << 6) | 0x3E;
}

/// The transition time a byte stands for; null for steps 0x3F (unknown).
Duration? decodeTransitionTime(int byte) {
  final steps = byte & 0x3F;
  if (steps == 0x3F) return null;
  return Duration(milliseconds: steps * kTransitionResolutionMs[(byte >> 6) & 0x03]);
}

/// "0 s", "300 ms", "2 s", "5 min" for a transition byte.
String transitionText(int byte) {
  final d = decodeTransitionTime(byte);
  if (d == null) return 'unknown';
  final ms = d.inMilliseconds;
  if (ms == 0) return 'instant';
  if (ms < 1000) return '$ms ms';
  if (ms < 60000) return ms % 1000 == 0 ? '${ms ~/ 1000} s' : '${(ms / 1000).toStringAsFixed(1)} s';
  return ms % 60000 == 0 ? '${ms ~/ 60000} min' : '${(ms / 60000).toStringAsFixed(1)} min';
}

/// Delay field of Scene Recall / Generic Set and of the Input Node's mappings: 5 ms steps.
const int kDelayStepMs = 5;
