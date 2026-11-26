// mesh_identity.dart - Lumflux Swift 1.4.0 (19-Oct-2026): which mesh network a proxy advertisement belongs to.
//
// The 18-Oct survey found the radar telling the user that his OWN boards "belong to another network - hold SW3 +
// SW4": a provisioned board advertises the Mesh Proxy service 0x1828 whatever network it is in, and 1.2.1 only
// looked at the service UUID. An installer could reset a working board that way. The 0x1828 service data says
// which network it is (Mesh Profile 1.0.1, 7.2.2.2.2 / 7.2.2.2.3):
//
//   type 0x00  Network ID      8 bytes  = k3(NetKey)
//   type 0x01  Node Identity   8 bytes Hash + 8 bytes Random,
//                              Hash = e(IdentityKey, 0x00 * 6 | Random | unicast address) mod 2^64,
//                              IdentityKey = k1(NetKey, s1("nkik"), "id128" | 0x01)
//
// Both are checked here against the phone's NetKey(s), in pure Dart: AES-128 (FIPS-197) and AES-CMAC (RFC 4493)
// below, and the Mesh key derivations s1, k1 and k3 on top. test/lumflux_140_test.dart checks every layer with the
// published vectors (FIPS-197, RFC 4493, Mesh Profile sample data 8.1.5 / 8.2.1 / 8.2.5 - the same vectors the
// vendored Nordic library tests its SecureUtils with).
//
// The library's own networkIdMatches / nodeIdentityMatches (Android only, net key 0 only, one platform call per
// advert) stay what MeshLink uses for its proxy choice; this file serves the radar, which sorts every advert of a
// 45-s scan synchronously.

import 'dart:convert';

// =================================================================================================
// AES-128, encryption only (FIPS-197): the mesh functions below need nothing else
// =================================================================================================

int _rotl8(int x, int shift) => ((x << shift) | (x >> (8 - shift))) & 0xFF;

/// The S-box, computed rather than typed in (no transcription error possible): S(x) = affine(x^-1) in GF(2^8).
final List<int> _sbox = () {
  final box = List<int>.filled(256, 0);
  var p = 1;
  var q = 1;
  do {
    // p * 3
    p = (p ^ (p << 1) ^ ((p & 0x80) != 0 ? 0x1B : 0)) & 0xFF;
    // q / 3 (= q * 0xF6)
    q ^= q << 1;
    q ^= q << 2;
    q ^= q << 4;
    q &= 0xFF;
    if ((q & 0x80) != 0) q ^= 0x09;
    box[p] = (q ^ _rotl8(q, 1) ^ _rotl8(q, 2) ^ _rotl8(q, 3) ^ _rotl8(q, 4) ^ 0x63) & 0xFF;
  } while (p != 1);
  box[0] = 0x63; // 0 has no inverse
  return List<int>.unmodifiable(box);
}();

/// The S-box (exposed for the tests: S(0x00) = 0x63, S(0x53) = 0xED ...).
int aesSbox(int x) => _sbox[x & 0xFF];

int _xtime(int a) => ((a << 1) ^ ((a & 0x80) != 0 ? 0x1B : 0)) & 0xFF;

/// AES-128 with one key: [encrypt] one 16-byte block.
class Aes128 {
  Aes128(List<int> key) : _roundKeys = _expand(key);

  /// 11 round keys of 16 bytes, one after the other.
  final List<int> _roundKeys;

  static List<int> _expand(List<int> key) {
    if (key.length != 16) throw ArgumentError.value(key.length, 'key', 'an AES-128 key is 16 bytes');
    final w = List<int>.filled(176, 0);
    for (var i = 0; i < 16; i++) {
      w[i] = key[i] & 0xFF;
    }
    var rcon = 1;
    for (var i = 16; i < 176; i += 4) {
      var t0 = w[i - 4], t1 = w[i - 3], t2 = w[i - 2], t3 = w[i - 1];
      if (i % 16 == 0) {
        // RotWord, SubWord, Rcon
        final first = t0;
        t0 = _sbox[t1] ^ rcon;
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[first];
        rcon = _xtime(rcon);
      }
      w[i] = w[i - 16] ^ t0;
      w[i + 1] = w[i - 15] ^ t1;
      w[i + 2] = w[i - 14] ^ t2;
      w[i + 3] = w[i - 13] ^ t3;
    }
    return List<int>.unmodifiable(w);
  }

  /// One block. The state is the input in its byte order (column by column, as FIPS-197 lays it out).
  List<int> encrypt(List<int> block) {
    if (block.length != 16) throw ArgumentError.value(block.length, 'block', 'an AES block is 16 bytes');
    final s = [for (var i = 0; i < 16; i++) (block[i] ^ _roundKeys[i]) & 0xFF];
    for (var round = 1; round <= 10; round++) {
      // SubBytes + ShiftRows: row r moves r columns to the left
      final t = List<int>.filled(16, 0);
      for (var c = 0; c < 4; c++) {
        for (var r = 0; r < 4; r++) {
          t[r + 4 * c] = _sbox[s[r + 4 * ((c + r) % 4)]];
        }
      }
      if (round < 10) {
        // MixColumns
        for (var c = 0; c < 4; c++) {
          final a0 = t[4 * c], a1 = t[4 * c + 1], a2 = t[4 * c + 2], a3 = t[4 * c + 3];
          final all = a0 ^ a1 ^ a2 ^ a3;
          t[4 * c] = a0 ^ all ^ _xtime(a0 ^ a1);
          t[4 * c + 1] = a1 ^ all ^ _xtime(a1 ^ a2);
          t[4 * c + 2] = a2 ^ all ^ _xtime(a2 ^ a3);
          t[4 * c + 3] = a3 ^ all ^ _xtime(a3 ^ a0);
        }
      }
      final k = 16 * round;
      for (var i = 0; i < 16; i++) {
        s[i] = t[i] ^ _roundKeys[k + i];
      }
    }
    return s;
  }
}

// =================================================================================================
// AES-CMAC (RFC 4493)
// =================================================================================================

List<int> _shiftLeft(List<int> b) {
  final out = List<int>.filled(16, 0);
  for (var i = 0; i < 16; i++) {
    out[i] = ((b[i] << 1) | (i < 15 ? b[i + 1] >> 7 : 0)) & 0xFF;
  }
  if ((b[0] & 0x80) != 0) out[15] ^= 0x87;
  return out;
}

/// AES-CMAC of [message] under [key] (16 bytes out).
List<int> aesCmac(List<int> key, List<int> message) {
  final aes = Aes128(key);
  final k1 = _shiftLeft(aes.encrypt(List<int>.filled(16, 0)));
  final k2 = _shiftLeft(k1);
  final n = message.isEmpty ? 1 : (message.length + 15) ~/ 16;
  final complete = message.isNotEmpty && message.length % 16 == 0;
  var x = List<int>.filled(16, 0);
  for (var i = 0; i < n - 1; i++) {
    x = aes.encrypt([for (var j = 0; j < 16; j++) x[j] ^ message[16 * i + j]]);
  }
  final last = List<int>.filled(16, 0);
  final start = 16 * (n - 1);
  final rest = message.length - start;
  for (var j = 0; j < 16; j++) {
    final int m;
    if (j < rest) {
      m = message[start + j] & 0xFF;
    } else {
      m = (!complete && j == rest) ? 0x80 : 0x00;
    }
    last[j] = m ^ (complete ? k1[j] : k2[j]);
  }
  return aes.encrypt([for (var j = 0; j < 16; j++) x[j] ^ last[j]]);
}

// =================================================================================================
// Mesh key derivations (Mesh Profile 1.0.1, 3.8.2)
// =================================================================================================

/// s1(M) = AES-CMAC with a zero key.
List<int> meshS1(List<int> m) => aesCmac(List<int>.filled(16, 0), m);

/// s1 of an ASCII text (the salts "smk3", "nkik" ...).
List<int> meshS1Text(String text) => meshS1(ascii.encode(text));

/// k1(N, SALT, P) = AES-CMAC_T(P), T = AES-CMAC_SALT(N).
List<int> meshK1(List<int> n, List<int> salt, List<int> p) => aesCmac(aesCmac(salt, n), p);

/// k3(N) = AES-CMAC_T("id64" | 0x01) mod 2^64, T = AES-CMAC_s1("smk3")(N): the Network ID of NetKey [n] (8 bytes).
List<int> meshK3(List<int> n) {
  final t = aesCmac(meshS1Text('smk3'), n);
  return aesCmac(t, [...ascii.encode('id64'), 0x01]).sublist(8);
}

/// The Network ID of [netKey] (k3).
List<int> meshNetworkId(List<int> netKey) => meshK3(netKey);

/// IdentityKey = k1(NetKey, s1("nkik"), "id128" | 0x01).
List<int> meshIdentityKey(List<int> netKey) => meshK1(netKey, meshS1Text('nkik'), [...ascii.encode('id128'), 0x01]);

/// The Node Identity hash of [address] with [random] (8 bytes): e(IdentityKey, 0x00 * 6 | Random | Address) mod 2^64.
List<int> meshNodeIdentityHash(List<int> identityKey, List<int> random, int address) =>
    Aes128(identityKey).encrypt([...List<int>.filled(6, 0), ...random, (address >> 8) & 0xFF, address & 0xFF]).sublist(8);

// =================================================================================================
// 0x1828 service data -> this phone's network or not
// =================================================================================================

/// What a 0x1828 advertisement tells about its network.
enum ProxyIdentityKind {
  /// No service data, or a type this app does not read (e.g. the private identities of Mesh 1.1).
  unknown,

  /// Network ID (type 0x00) or Node Identity (type 0x01) of this phone's network.
  ours,

  /// A readable identity of another network.
  foreign,
}

/// The answer of [MeshNetworkIdentity.classify].
class ProxyIdentity {
  const ProxyIdentity(this.kind, {this.nodeIdentity = false, this.unicast, this.nodeUuid});

  static const ProxyIdentity unknown = ProxyIdentity(ProxyIdentityKind.unknown);
  static const ProxyIdentity foreign = ProxyIdentity(ProxyIdentityKind.foreign);

  final ProxyIdentityKind kind;

  /// True for a Node Identity (it names one node), false for a Network ID.
  final bool nodeIdentity;

  /// The node's unicast address (Node Identity only).
  final int? unicast;

  /// The node of this phone's list the advert belongs to (Node Identity: by address), or null.
  final String? nodeUuid;

  bool get isOurs => kind == ProxyIdentityKind.ours;

  @override
  String toString() => 'ProxyIdentity(${kind.name}${nodeIdentity ? ', node ${unicast?.toRadixString(16)}' : ''})';
}

String _hex(List<int> bytes) => [for (final b in bytes) (b & 0xFF).toRadixString(16).padLeft(2, '0')].join();

List<int>? _bytesOfHex(Object? text) {
  if (text is! String) return null;
  final clean = text.replaceAll(RegExp(r'[\s:-]'), '');
  if (clean.length != 32) return null;
  final out = <int>[];
  for (var i = 0; i < 32; i += 2) {
    final v = int.tryParse(clean.substring(i, i + 2), radix: 16);
    if (v == null) return null;
    out.add(v);
  }
  return out;
}

/// The phone's network as the radar needs it: the Network IDs and Identity Keys of its NetKeys (an old key of a
/// key refresh too) and its nodes' unicast addresses.
class MeshNetworkIdentity {
  MeshNetworkIdentity({required List<List<int>> netKeys, Map<int, String> nodes = const {}})
      : _networkIds = {for (final k in netKeys) _hex(meshNetworkId(k))},
        _identityKeys = [for (final k in netKeys) Aes128(meshIdentityKey(k))],
        nodes = Map.unmodifiable(nodes);

  /// Reads the NetKeys ("netKeys": key and oldKey) and the nodes ("nodes": UUID and unicastAddress) of the
  /// network export (the Mesh Configuration Database JSON the Nordic library writes). Null when the text is not
  /// such a file or holds no key.
  static MeshNetworkIdentity? fromExport(String? json) {
    if (json == null || json.isEmpty) return null;
    Object? data;
    try {
      data = jsonDecode(json);
    } catch (_) {
      return null;
    }
    if (data is! Map) return null;
    final keys = <List<int>>[];
    final rawKeys = data['netKeys'];
    if (rawKeys is List) {
      for (final k in rawKeys) {
        if (k is! Map) continue;
        for (final field in const ['key', 'oldKey']) {
          final bytes = _bytesOfHex(k[field]);
          if (bytes != null) keys.add(bytes);
        }
      }
    }
    if (keys.isEmpty) return null;
    final nodes = <int, String>{};
    final rawNodes = data['nodes'];
    if (rawNodes is List) {
      for (final n in rawNodes) {
        if (n is! Map) continue;
        final uuid = n['UUID'];
        final address = n['unicastAddress'];
        final unicast = address is String ? int.tryParse(address, radix: 16) : (address is int ? address : null);
        if (uuid is String && unicast != null && unicast > 0) nodes[unicast] = uuid;
      }
    }
    return MeshNetworkIdentity(netKeys: keys, nodes: nodes);
  }

  final Set<String> _networkIds;

  /// One cipher per NetKey (the hash is one AES block per node and key).
  final List<Aes128> _identityKeys;

  /// Unicast address -> node UUID (the phone's provisioner may be among them; it never advertises).
  final Map<int, String> nodes;

  /// The last answers, by service data: a board advertises the same data many times a second.
  final Map<String, ProxyIdentity> _cache = {};

  /// What the 0x1828 [serviceData] says (Mesh Profile 7.2.2.2): this network (and for a Node Identity which node),
  /// another network, or nothing readable.
  ProxyIdentity classify(List<int>? serviceData) {
    if (serviceData == null || serviceData.isEmpty) return ProxyIdentity.unknown;
    final key = _hex(serviceData);
    final cached = _cache[key];
    if (cached != null) return cached;
    final result = _classify(serviceData);
    if (_cache.length > 256) _cache.clear();
    _cache[key] = result;
    return result;
  }

  ProxyIdentity _classify(List<int> data) {
    switch (data[0]) {
      case 0x00:
        if (data.length < 9) return ProxyIdentity.unknown;
        return _networkIds.contains(_hex(data.sublist(1, 9)))
            ? const ProxyIdentity(ProxyIdentityKind.ours)
            : ProxyIdentity.foreign;
      case 0x01:
        if (data.length < 17) return ProxyIdentity.unknown;
        final hash = _hex(data.sublist(1, 9));
        final random = data.sublist(9, 17);
        for (final aes in _identityKeys) {
          for (final entry in nodes.entries) {
            final block = [...List<int>.filled(6, 0), ...random, (entry.key >> 8) & 0xFF, entry.key & 0xFF];
            if (_hex(aes.encrypt(block).sublist(8)) == hash) {
              return ProxyIdentity(ProxyIdentityKind.ours,
                  nodeIdentity: true, unicast: entry.key, nodeUuid: entry.value);
            }
          }
        }
        // a Node Identity of none of our nodes: another network (or a node this phone has forgotten - the
        // radar cannot tell those apart, and treats it as foreign, as 1.2.1 did)
        return ProxyIdentity.foreign;
      default:
        return ProxyIdentity.unknown;
    }
  }
}
