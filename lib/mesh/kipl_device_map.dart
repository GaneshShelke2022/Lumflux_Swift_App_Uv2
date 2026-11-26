// kipl_device_map.dart - Lumflux Swift 1.1.0 (V0.6.0): what a KIPL node tells the app about its
// devices, decoded in pure Dart.
//
//   - MAP STATUS (0xC6, C-8.2): header + 8-byte entries, 8 per page; page assembly + map CRC check;
//   - STATES STATUS (0xC8, C-8.3) and DP STATUS (0xC4, C-8.1);
//   - Composition Data page 0 and the plugin's element list -> layout blob and layout hash
//     (C-9.1 / C-9.2, Locations through deviceOfLocation, C-6.3);
//   - the parameters of the vendor requests (0xC1, 0xC2, 0xC5, 0xC7) and encoders of the node's
//     answers (for fakes, tests and the diagnostics page).
//
// Every decoder takes the message PARAMETERS (the bytes after the 3-byte vendor opcode) and returns
// null for anything malformed - it never throws on input from the air.
//
// 1.4.0 (V080_design.md): the MAP entry's module bits b4..b7 (C-80.4: which module of a 4M / 6M / 8M chain holds
// the device's relay, or none - a key-only device served by the room link), carried on to the tiles; IDENTIFY
// (0xCC) and IDENTIFY STATUS (0xCD) of C-80.2.

import 'kipl_contract.dart';
import 'kipl_crc32.dart';
import 'kipl_level_map.dart';

int _u16(List<int> b, int o) => (b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8);

int _u32(List<int> b, int o) =>
    ((b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8) | ((b[o + 2] & 0xFF) << 16) | ((b[o + 3] & 0xFF) << 24)) & 0xFFFFFFFF;

List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

List<int> _le32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

// =============================================================================================
// Requests (parameters only; the opcode goes separately to sendVendorModelMessage)
// =============================================================================================

/// 0xC5 MAP GET page(1).
List<int> mapGetParams(int page) => [page & 0xFF];

/// 0xC7 STATES GET page(1).
List<int> statesGetParams(int page) => [page & 0xFF];

/// 0xC1 DP GET param(2).
List<int> dpGetParams(int dpWord) => _le16(dpWord);

/// 0xC2 DP SET / 0xC3 DP SET UNACK param(2) value(4).
List<int> dpSetParams(int dpWord, int value) => [..._le16(dpWord), ..._le32(value)];

/// 1.4.0 (C-80.2): 0xCC IDENTIFY seconds(1) module(1): [seconds] 1..60 (0 = stop), [module] 0 = every module of the
/// chain, 1..7 = chain position. 1.4.0 review fix (L-8): a value out of range is refused (RangeError) - clamping made
/// module 9 blink module 7, another board.
List<int> identifyParams(int seconds, int module) {
  RangeError.checkValueInInterval(seconds, 0, kIdentifyMaxSeconds, 'seconds');
  RangeError.checkValueInInterval(module, kIdentifyAllModules, kMaxChainModules, 'module');
  return [seconds, module];
}

/// 1.4.0 (C-80.2): 0xCD IDENTIFY STATUS seconds(1) module(1) modules(1).
class KiplIdentifyStatus {
  const KiplIdentifyStatus(this.seconds, this.module, this.modules);

  /// How long the module(s) blink (0 = stopped).
  final int seconds;

  /// What was asked: 0 = every module, 1..7 = chain position.
  final int module;

  /// Modules blinking now (0: no module answered, or [module] is not in the chain).
  final int modules;

  List<int> toBytes() => [seconds & 0xFF, module & 0xFF, modules & 0xFF];

  /// Null for fewer than 3 bytes (a longer answer is read as far as the contract goes).
  static KiplIdentifyStatus? decode(List<int> params) {
    if (params.length < 3) return null;
    return KiplIdentifyStatus(params[0] & 0xFF, params[1] & 0xFF, params[2] & 0xFF);
  }

  @override
  bool operator ==(Object other) =>
      other is KiplIdentifyStatus && other.seconds == seconds && other.module == module && other.modules == modules;

  @override
  int get hashCode => Object.hash(seconds, module, modules);

  @override
  String toString() => 'IDENTIFY STATUS ${seconds}s module $module: $modules blinking';
}

// =============================================================================================
// MAP STATUS (0xC6, C-8.2)
// =============================================================================================

/// The 22-byte header of one MAP STATUS page.
class KiplMapHeader {
  const KiplMapHeader({
    required this.format,
    required this.page,
    required this.pages,
    required this.entries,
    required this.elementCount,
    required this.state,
    required this.runningHash,
    required this.programHash,
    required this.mapCrc,
    required this.firmware,
    required this.pageEntries,
  });

  /// Layout format, 1.
  final int format;

  /// This page's number (as asked).
  final int page;

  /// Pages of the whole map = ceil(entries / 8), at least 1.
  final int pages;

  /// Entries of the whole map (V0.6.0: = N).
  final int entries;

  /// N = device elements of the node.
  final int elementCount;

  /// State bits ([kMapStateProvisioned] ...).
  final int state;

  /// Hash of the layout the node runs (= the composition's layout hash).
  final int runningHash;

  /// Hash of the program's layout (differs from [runningHash] only when STALE).
  final int programHash;

  /// CRC-32 over all entries of all pages as sent.
  final int mapCrc;

  /// Firmware major, minor, patch.
  final List<int> firmware;

  /// k = entries in this page (0..8).
  final int pageEntries;

  bool get provisioned => (state & kMapStateProvisioned) != 0;
  bool get stale => (state & kMapStateStale) != 0;
  bool get dropped => (state & kMapStateDropped) != 0;
  bool get fromGuiDpMap => (state & kMapStateGuiDpMap) != 0;
  bool get programLoaded => (state & kMapStateProgram) != 0;

  /// "0.6.0".
  String get firmwareVersion => firmware.join('.');

  /// True when the node's firmware is at least [kKiplFirmwareMin] (0.6.0).
  bool get firmwareAtLeastMin {
    for (var i = 0; i < 3; i++) {
      if (firmware[i] != kKiplFirmwareMin[i]) return firmware[i] > kKiplFirmwareMin[i];
    }
    return true;
  }

  /// True when [other] describes the same map (every field except page and k).
  bool sameMapAs(KiplMapHeader other) =>
      format == other.format &&
      pages == other.pages &&
      entries == other.entries &&
      elementCount == other.elementCount &&
      state == other.state &&
      runningHash == other.runningHash &&
      programHash == other.programHash &&
      mapCrc == other.mapCrc &&
      firmware.length == other.firmware.length &&
      firmware[0] == other.firmware[0] &&
      firmware[1] == other.firmware[1] &&
      firmware[2] == other.firmware[2];

  /// The 22 header bytes.
  List<int> toBytes() => [
        format & 0xFF,
        page & 0xFF,
        pages & 0xFF,
        entries & 0xFF,
        elementCount & 0xFF,
        state & 0xFF,
        ..._le32(runningHash),
        ..._le32(programHash),
        ..._le32(mapCrc),
        firmware[0] & 0xFF,
        firmware[1] & 0xFF,
        firmware[2] & 0xFF,
        pageEntries & 0xFF,
      ];

  static KiplMapHeader _decode(List<int> p) => KiplMapHeader(
        format: p[0] & 0xFF,
        page: p[1] & 0xFF,
        pages: p[2] & 0xFF,
        entries: p[3] & 0xFF,
        elementCount: p[4] & 0xFF,
        state: p[5] & 0xFF,
        runningHash: _u32(p, 6),
        programHash: _u32(p, 10),
        mapCrc: _u32(p, 14),
        firmware: [p[18] & 0xFF, p[19] & 0xFF, p[20] & 0xFF],
        pageEntries: p[21] & 0xFF,
      );

  @override
  String toString() => 'MAP format $format page $page/$pages entries $entries N $elementCount '
      'state 0x${state.toRadixString(16).padLeft(2, '0')} running ${kiplCrcHex(runningHash)} '
      'program ${kiplCrcHex(programHash)} crc ${kiplCrcHex(mapCrc)} fw $firmwareVersion k $pageEntries';
}

/// One 8-byte MAP entry: the element of one device.
class KiplMapEntry {
  const KiplMapEntry({
    required this.element,
    required this.type,
    required this.number,
    required this.flags,
    this.dpWord = 0,
    this.min = 0,
    this.max = 1,
  });

  /// Element index 1..N. 0 is reserved for future DP-only entries: apps skip them.
  final int element;

  /// V3 device type.
  final int type;

  /// Device number.
  final int number;

  /// [kMapFlagOnOff] | [kMapFlagLevel] | [kMapFlagOnOffOnOk] | [kMapFlagLevelSetOk].
  final int flags;

  /// The DP the Level carries, 0 = none.
  final int dpWord;

  /// Raw range of [dpWord] (0 / 1 when there is none).
  final int min;
  final int max;

  KiplDeviceId get device => KiplDeviceId(type, number);

  /// Reserved DP-only entry (element 0): not a tile.
  bool get isReserved => element == 0;

  bool get hasOnOff => (flags & kMapFlagOnOff) != 0;
  bool get hasLevel => (flags & kMapFlagLevel) != 0;

  /// OnOff Set 1 is accepted (false for a lone-value device: its switch can only turn it off).
  bool get onOffOnOk => (flags & kMapFlagOnOffOnOk) != 0;

  /// Level Set is accepted.
  bool get levelSetOk => (flags & kMapFlagLevelSetOk) != 0;

  /// 1.4.0 (C-80.4): the module of the device's first relay (0 = the master module, 1 = the second board of the
  /// chain ...), [kMapModuleNoRelay] for a key-only device, or null when b7 is clear (firmware 0.7.0 and older).
  int? get module => mapModuleOf(flags);

  /// 1.4.0 (C-80.4): the device has no relay on this node - a key of this node acts on another master's device
  /// through the room link, or (a scene, a service: [isNoRelayDeviceType]) it has no relay anywhere.
  bool get noRelay => module == kMapModuleNoRelay;

  /// The 8 entry bytes.
  List<int> toBytes() =>
      [element & 0xFF, type & 0xFF, number & 0xFF, flags & 0xFF, ..._le16(dpWord), min & 0xFF, max & 0xFF];

  static KiplMapEntry _decode(List<int> b, int o) => KiplMapEntry(
        element: b[o] & 0xFF,
        type: b[o + 1] & 0xFF,
        number: b[o + 2] & 0xFF,
        flags: b[o + 3] & 0xFF,
        dpWord: _u16(b, o + 4),
        min: b[o + 6] & 0xFF,
        max: b[o + 7] & 0xFF,
      );

  @override
  bool operator ==(Object other) =>
      other is KiplMapEntry &&
      other.element == element &&
      other.type == type &&
      other.number == number &&
      other.flags == flags &&
      other.dpWord == dpWord &&
      other.min == min &&
      other.max == max;

  @override
  int get hashCode => Object.hash(element, type, number, flags, dpWord, min, max);

  @override
  String toString() => 'element $element ${defaultLabel(type, number)} flags 0x${flags.toRadixString(16)}'
      '${dpWord != 0 ? ' level DP 0x${dpWord.toRadixString(16).padLeft(4, '0')} $min..$max' : ''}'
      '${module == null ? '' : noRelay ? ' no relay' : ' module $module'}';
}

/// One MAP STATUS page as received.
class KiplMapPage {
  const KiplMapPage(this.header, this.entries, this.raw);

  final KiplMapHeader header;

  /// The k entries of this page, as sent (reserved element-0 entries included).
  final List<KiplMapEntry> entries;

  /// The page's parameters as received (kept for the store's cache).
  final List<int> raw;

  /// The entry bytes of this page, as sent (the map CRC runs over these).
  List<int> get entryBytes => raw.sublist(kMapHeaderBytes);

  /// Decodes the parameters of one MAP STATUS. Null when the length is not 22 + 8k, k > 8,
  /// the format is not 1 or pages is 0.
  static KiplMapPage? decode(List<int> params) {
    if (params.length < kMapHeaderBytes) return null;
    final header = KiplMapHeader._decode(params);
    if (header.format != kKiplLayoutFormat) return null;
    if (header.pages < 1) return null;
    final k = header.pageEntries;
    if (k > kMapEntriesPerPage) return null;
    if (params.length != kMapHeaderBytes + kMapEntryBytes * k) return null;
    final entries = [
      for (var i = 0; i < k; i++) KiplMapEntry._decode(params, kMapHeaderBytes + kMapEntryBytes * i),
    ];
    return KiplMapPage(header, List.unmodifiable(entries), List.unmodifiable(params.map((b) => b & 0xFF)));
  }
}

/// Why a MAP could not be assembled.
enum KiplMapProblem {
  /// Nothing wrong (yet).
  none,

  /// A page does not belong to the same map as the pages before it (the node changed in between,
  /// or a stale answer): read the map again from page 0.
  inconsistentHeader,

  /// A page holds more or fewer entries than "pages" and "entries" of the header say.
  wrongEntryCount,

  /// The entries do not match the map CRC of the header.
  crcMismatch,
}

/// Collects MAP pages (in any order) and checks them into one [KiplDeviceMap].
class KiplMapAssembler {
  KiplMapHeader? _header;
  final Map<int, KiplMapPage> _pages = {};
  KiplMapProblem _problem = KiplMapProblem.none;

  /// The header of the first page added, or null.
  KiplMapHeader? get header => _header;

  /// The last problem found by [add] or [build].
  KiplMapProblem get problem => _problem;

  /// Pages still to read (all pages before the first one arrives: [0]).
  List<int> get missingPages {
    final h = _header;
    if (h == null) return const [0];
    return [
      for (var p = 0; p < h.pages; p++)
        if (!_pages.containsKey(p)) p,
    ];
  }

  bool get isComplete => _header != null && missingPages.isEmpty;

  /// Adds one page. Returns false (and keeps nothing) when it belongs to another map than the
  /// pages added before, or is a page beyond the map's pages.
  bool add(KiplMapPage page) {
    final h = _header;
    if (h != null && !h.sameMapAs(page.header)) {
      _problem = KiplMapProblem.inconsistentHeader;
      return false;
    }
    if (page.header.page >= page.header.pages) {
      // "k = 0 for a page >= pages": a valid answer, but not part of the map.
      return false;
    }
    _header ??= page.header;
    _pages[page.header.page] = page;
    return true;
  }

  /// Decodes and adds raw page parameters; false for a malformed or foreign page.
  bool addRaw(List<int> params) {
    final page = KiplMapPage.decode(params);
    return page != null && add(page);
  }

  /// The assembled map, or null while pages are missing or when a check fails ([problem]).
  KiplDeviceMap? build() {
    final h = _header;
    if (h == null || !isComplete) return null;
    final entries = <KiplMapEntry>[];
    final bytes = <int>[];
    final raws = <List<int>>[];
    for (var p = 0; p < h.pages; p++) {
      final page = _pages[p]!;
      final expected = (h.entries - p * kMapEntriesPerPage).clamp(0, kMapEntriesPerPage);
      if (page.header.pageEntries != expected) {
        _problem = KiplMapProblem.wrongEntryCount;
        return null;
      }
      entries.addAll(page.entries);
      bytes.addAll(page.entryBytes);
      raws.add(page.raw);
    }
    if (entries.length != h.entries) {
      _problem = KiplMapProblem.wrongEntryCount;
      return null;
    }
    if (kiplCrc32(bytes) != h.mapCrc) {
      _problem = KiplMapProblem.crcMismatch;
      return null;
    }
    _problem = KiplMapProblem.none;
    return KiplDeviceMap._(_pages[0]!.header, List.unmodifiable(entries), List.unmodifiable(raws));
  }

  /// A fresh page 0 plus the pages cached from an earlier read (the store's [KiplDeviceMap.rawPages]).
  /// Returns the map when the cache still matches (same header, CRC good), else null: then read
  /// the remaining pages from the node.
  static KiplDeviceMap? withCachedPages(KiplMapPage page0, List<List<int>> cachedRawPages) {
    final assembler = KiplMapAssembler();
    if (!assembler.add(page0)) return null;
    for (final raw in cachedRawPages) {
      final page = KiplMapPage.decode(raw);
      if (page == null || page.header.page == 0) continue;
      if (!assembler.add(page)) return null;
    }
    return assembler.build();
  }
}

/// A complete, CRC-checked device map of one node.
class KiplDeviceMap {
  KiplDeviceMap._(this.header, this.entries, this.rawPages);

  /// Header of page 0 (its page-specific fields are those of page 0).
  final KiplMapHeader header;

  /// Every entry of every page, in element order, as sent.
  final List<KiplMapEntry> entries;

  /// The parameters of each page as received, page 0 first (for the store's cache).
  final List<List<int>> rawPages;

  /// The device entries (reserved element-0 entries skipped).
  List<KiplMapEntry> get devices => [
        for (final e in entries)
          if (!e.isReserved) e,
      ];

  /// The entry of device element [element] (1..N), or null.
  KiplMapEntry? entryForElement(int element) {
    if (element == 0) return null;
    for (final e in entries) {
      if (e.element == element) return e;
    }
    return null;
  }

  /// Assembles raw pages (page 0 first or in any order); null when anything is wrong.
  static KiplDeviceMap? fromPages(List<List<int>> rawPages) {
    final assembler = KiplMapAssembler();
    for (final raw in rawPages) {
      if (!assembler.addRaw(raw)) return null;
    }
    return assembler.build();
  }
}

/// Encodes a whole map the way the firmware does (net_mesh_map_page): pages of 8 entries,
/// pages = ceil(entries / 8) but at least 1, map CRC over all entries.
List<List<int>> encodeMapPages({
  required List<KiplMapEntry> entries,
  int? elementCount,
  int state = kMapStateGuiDpMap | kMapStateProgram,
  required int runningHash,
  int? programHash,
  List<int> firmware = kKiplFirmwareMin,
}) {
  final pages = entries.isEmpty ? 1 : (entries.length + kMapEntriesPerPage - 1) ~/ kMapEntriesPerPage;
  return [
    for (var p = 0; p < pages; p++)
      encodeMapPage(p,
          entries: entries,
          elementCount: elementCount,
          state: state,
          runningHash: runningHash,
          programHash: programHash,
          firmware: firmware),
  ];
}

/// Encodes MAP page [page] of [entries] (a page beyond the map has k = 0).
List<int> encodeMapPage(
  int page, {
  required List<KiplMapEntry> entries,
  int? elementCount,
  int state = kMapStateGuiDpMap | kMapStateProgram,
  required int runningHash,
  int? programHash,
  List<int> firmware = kKiplFirmwareMin,
}) {
  final pages = entries.isEmpty ? 1 : (entries.length + kMapEntriesPerPage - 1) ~/ kMapEntriesPerPage;
  final all = [for (final e in entries) ...e.toBytes()];
  final first = page * kMapEntriesPerPage;
  final k = (entries.length - first).clamp(0, kMapEntriesPerPage);
  final header = KiplMapHeader(
    format: kKiplLayoutFormat,
    page: page,
    pages: pages,
    entries: entries.length,
    elementCount: elementCount ?? entries.length,
    state: state,
    runningHash: runningHash,
    programHash: programHash ?? runningHash,
    mapCrc: kiplCrc32(all),
    firmware: firmware,
    pageEntries: k,
  );
  return [
    ...header.toBytes(),
    for (var i = first; i < first + k; i++) ...entries[i].toBytes(),
  ];
}

// =============================================================================================
// STATES STATUS (0xC8, C-8.3)
// =============================================================================================

/// The state of one device element.
class KiplElementState {
  const KiplElementState(this.element, this.flags, this.rawLevel);

  /// Element index (1..N).
  final int element;

  /// [kStateOnOffValue] | [kStateOnOffKnown] | [kStateLevelKnown].
  final int flags;

  /// The level field as sent (meaningful only when [levelKnown]).
  final int rawLevel;

  bool get onOffKnown => (flags & kStateOnOffKnown) != 0;
  bool get levelKnown => (flags & kStateLevelKnown) != 0;

  /// OnOff state, or null when unknown.
  bool? get onOff => onOffKnown ? (flags & kStateOnOffValue) != 0 : null;

  /// Level (int16), or null when unknown.
  int? get level => levelKnown ? rawLevel : null;

  List<int> toBytes() => [flags & 0xFF, ...int16ToBytes(rawLevel)];

  @override
  bool operator ==(Object other) =>
      other is KiplElementState && other.element == element && other.flags == flags && other.rawLevel == rawLevel;

  @override
  int get hashCode => Object.hash(element, flags, rawLevel);

  @override
  String toString() => 'e$element onOff ${onOff ?? '?'} level ${level ?? '?'}';
}

/// One STATES STATUS page: page(1) pages(1) first_element(1) count(1) + count x {flags, level}.
class KiplStatesPage {
  const KiplStatesPage(this.page, this.pages, this.firstElement, this.states);

  final int page;
  final int pages;
  final int firstElement;
  final List<KiplElementState> states;

  int get count => states.length;

  /// Decodes the parameters of one STATES STATUS; null when malformed
  /// (length != 4 + 3 x count, count > 24, pages 0).
  static KiplStatesPage? decode(List<int> params) {
    if (params.length < kStatesHeaderBytes) return null;
    final page = params[0] & 0xFF;
    final pages = params[1] & 0xFF;
    final first = params[2] & 0xFF;
    final count = params[3] & 0xFF;
    if (pages < 1 || count > kStatesPerPage) return null;
    if (params.length != kStatesHeaderBytes + kStatesElementBytes * count) return null;
    final states = [
      for (var i = 0; i < count; i++)
        KiplElementState(
          first + i,
          params[kStatesHeaderBytes + kStatesElementBytes * i] & 0xFF,
          int16FromBytes(params[kStatesHeaderBytes + kStatesElementBytes * i + 1],
              params[kStatesHeaderBytes + kStatesElementBytes * i + 2]),
        ),
    ];
    return KiplStatesPage(page, pages, first, List.unmodifiable(states));
  }

  /// The parameters of this page (as the firmware's net_mesh_states_page builds them).
  List<int> toBytes() => [
        page & 0xFF,
        pages & 0xFF,
        firstElement & 0xFF,
        states.length & 0xFF,
        for (final s in states) ...s.toBytes(),
      ];
}

// =============================================================================================
// DP STATUS (0xC4, C-8.1)
// =============================================================================================

/// DP STATUS param(2) value(4) known(1): one raw V3 DP value (reply and publication).
class KiplDpStatus {
  const KiplDpStatus(this.dpWord, this.value, this.known);

  /// V3 DP word, (DP type << 8) | number, e.g. 0x5201 fan 1 speed.
  final int dpWord;

  /// Raw value (unsigned 32-bit).
  final int value;

  /// False when the node does not know the value yet.
  final bool known;

  int get dpType => dpWord >> 8;
  int get number => dpWord & 0xFF;

  List<int> toBytes() => [..._le16(dpWord), ..._le32(value), known ? 1 : 0];

  /// Decodes the 7 parameter bytes; null for any other length.
  static KiplDpStatus? decode(List<int> params) {
    if (params.length != 7) return null;
    return KiplDpStatus(_u16(params, 0), _u32(params, 2), (params[6] & 0xFF) != 0);
  }

  @override
  bool operator ==(Object other) =>
      other is KiplDpStatus && other.dpWord == dpWord && other.value == value && other.known == known;

  @override
  int get hashCode => Object.hash(dpWord, value, known);

  @override
  String toString() => 'DP 0x${dpWord.toRadixString(16).padLeft(4, '0')} = ${known ? value : '?'}';
}

// =============================================================================================
// Composition -> layout blob / layout hash (C-6.3, C-9.1, C-9.2, C-10.6)
// =============================================================================================

/// One element of a node's composition.
class KiplCompositionElement {
  const KiplCompositionElement({
    required this.index,
    this.address = 0,
    required this.location,
    this.sigModels = const [],
    this.vendorModels = const [],
    this.publishAddresses = const {},
    this.subscriptions = const {},
  });

  /// 0 = the primary element (the panel on a KIPL node), 1..N the devices.
  final int index;

  /// Unicast address of the element (0 when decoded from raw page 0 without a node address).
  final int address;

  /// Location descriptor.
  final int location;

  /// 16-bit SIG model ids.
  final List<int> sigModels;

  /// Vendor model ids as the Nordic library numbers them, (CID << 16) | model.
  final List<int> vendorModels;

  /// Publish address per model id, when the plugin reports it (0 = none). Empty when unknown.
  final Map<int, int> publishAddresses;

  /// 1.2.1 (final-1): the addresses each model is subscribed to, as the phone's mesh database holds them (the
  /// library records every Subscription Status 0x00 of this phone; plugin `subscribedAddresses`). Empty when
  /// unknown. A Composition Data Get makes the library forget them (ProvisionedMeshNode.setCompositionData
  /// replaces the elements).
  final Map<int, List<int>> subscriptions;

  bool get hasOnOff => sigModels.contains(kSigGenericOnOffServer);
  bool get hasLevel => sigModels.contains(kSigGenericLevelServer);

  /// Every model id of the element (SIG first, then vendor).
  List<int> get modelIds => [...sigModels, ...vendorModels];

  /// The models byte of the layout blob: b0 OnOff, b1 Level.
  int get layoutModels => (hasOnOff ? 1 : 0) | (hasLevel ? 2 : 0);

  /// The device this element's Location stands for, or null (unknown Location).
  KiplDeviceId? get device => deviceOfLocation(location);

  /// One entry of the plugin's node `elements` list:
  /// `{address, locationDescriptor, models: [{modelId, publishAddress?}, ...], ...}`.
  /// [index] is the element's position in address order.
  static KiplCompositionElement fromPluginMap(Map<dynamic, dynamic> m, int index) {
    final sig = <int>[];
    final vendor = <int>[];
    final publish = <int, int>{};
    final subscribed = <int, List<int>>{};
    final models = m['models'];
    if (models is List) {
      for (final model in models) {
        if (model is! Map) continue;
        final id = model['modelId'];
        if (id is! int) continue;
        (isVendorModelId(id) ? vendor : sig).add(id);
        final pub = model['publishAddress'];
        if (pub is int) publish[id] = pub;
        final subs = model['subscribedAddresses'];
        if (subs is List && subs.isNotEmpty) subscribed[id] = List.unmodifiable(subs.whereType<int>());
      }
    }
    final address = m['address'];
    final location = m['locationDescriptor'] ?? m['location'];
    return KiplCompositionElement(
      index: index,
      address: address is int ? address : 0,
      location: location is int ? location : 0,
      sigModels: List.unmodifiable(sig),
      vendorModels: List.unmodifiable(vendor),
      publishAddresses: Map.unmodifiable(publish),
      subscriptions: Map.unmodifiable(subscribed),
    );
  }
}

/// A node's composition: page 0 header + elements in element order.
class KiplComposition {
  const KiplComposition({
    this.cid,
    this.pid,
    this.vid,
    this.crpl,
    this.features,
    required this.elements,
  });

  final int? cid;
  final int? pid;
  final int? vid;
  final int? crpl;
  final int? features;

  /// Elements in element order (element 0 first).
  final List<KiplCompositionElement> elements;

  /// KIPL mesh layout 1 (C-10.6); anything else runs in generic mode.
  bool get isKiplLayout1 => _isLayout1(cid, pid, vid);

  /// N = device elements (every element after element 0).
  int get deviceElementCount => elements.isEmpty ? 0 : elements.length - 1;

  /// True when this is a real Composition Data page 0 (fix_lumflux R1). Right after PB-GATT
  /// provisioning the Nordic library fills the node with one placeholder element per address in use,
  /// Location 0 and no models (ProvisionedMeshNode.java:102-105), and the header ids stay null until
  /// a Composition Data Status arrives. Such a node has NO composition: its company id is unknown and
  /// no element carries a model (a real page 0 always has the Configuration Server on element 0).
  bool get isKnown => cid != null && elements.any((e) => e.modelIds.isNotEmpty);

  /// Decodes Composition Data page 0 as the node sends it (C-6.3, without the leading page byte):
  /// CID PID VID CRPL features, then per element Loc(2) NumS(1) NumV(1) SIG(2 each) vendor(4 each).
  /// Null when the bytes are truncated or there is no element.
  static KiplComposition? decodePage0(List<int> data) {
    if (data.length < 10) return null;
    final elements = <KiplCompositionElement>[];
    var o = 10;
    while (o < data.length) {
      if (o + 4 > data.length) return null;
      final location = _u16(data, o);
      final numS = data[o + 2] & 0xFF;
      final numV = data[o + 3] & 0xFF;
      o += 4;
      if (o + 2 * numS + 4 * numV > data.length) return null;
      final sig = [for (var i = 0; i < numS; i++) _u16(data, o + 2 * i)];
      o += 2 * numS;
      final vendor = [
        for (var i = 0; i < numV; i++) (_u16(data, o + 4 * i) << 16) | _u16(data, o + 4 * i + 2),
      ];
      o += 4 * numV;
      elements.add(KiplCompositionElement(
        index: elements.length,
        location: location,
        sigModels: List.unmodifiable(sig),
        vendorModels: List.unmodifiable(vendor),
      ));
    }
    if (elements.isEmpty) return null;
    return KiplComposition(
      cid: _u16(data, 0),
      pid: _u16(data, 2),
      vid: _u16(data, 4),
      crpl: _u16(data, 6),
      features: _u16(data, 8),
      elements: List.unmodifiable(elements),
    );
  }

  /// From the plugin: `compositionHeader` ({cid, pid, vid, crpl, elementCount}, values may be null)
  /// and the node's `elements` list. Elements are put in address order.
  static KiplComposition fromPlugin({Map<dynamic, dynamic>? header, required List<dynamic> elements}) {
    final maps = [
      for (final e in elements)
        if (e is Map) e,
    ];
    maps.sort((a, b) {
      final x = a['address'];
      final y = b['address'];
      return (x is int ? x : 0).compareTo(y is int ? y : 0);
    });
    int? field(String key) {
      final v = header?[key];
      return v is int ? v : null;
    }

    return KiplComposition(
      cid: field('cid'),
      pid: field('pid'),
      vid: field('vid'),
      crpl: field('crpl'),
      elements: List.unmodifiable([
        for (var i = 0; i < maps.length; i++) KiplCompositionElement.fromPluginMap(maps[i], i),
      ]),
    );
  }

  /// The layout blob the node would store for this composition (C-9.1):
  /// `01 | N | N x {type, number, models}`. Null when an element after element 0 has a Location
  /// outside the table (= MISMATCH, C-10.6).
  List<int>? layoutBlob() {
    final devices = elements.length > 1 ? elements.sublist(1) : const <KiplCompositionElement>[];
    final blob = <int>[kKiplLayoutFormat, devices.length & 0xFF];
    for (final e in devices) {
      final device = e.device;
      if (device == null) return null;
      blob.addAll([device.type, device.number, e.layoutModels]);
    }
    return blob;
  }

  /// The layout hash = CRC-32 of [layoutBlob] (C-9.2), or null when the layout is unknown.
  int? layoutHash() {
    final blob = layoutBlob();
    return blob == null ? null : kiplCrc32(blob);
  }

  /// MISMATCH check of C-10.6: the composition's layout hash equals the MAP's running hash.
  bool matchesMap(KiplDeviceMap map) {
    final hash = layoutHash();
    return hash != null && hash == map.header.runningHash;
  }
}

// isKiplLayout1 (kipl_contract.dart) under a name that does not clash with the getter of KiplComposition.
bool _isLayout1(int? cid, int? pid, int? vid) => isKiplLayout1(cid, pid, vid);

/// The layout hash of a layout blob (C-9.2). A blob whose format byte is not 1 is
/// "not rebuildable": null.
int? layoutHashOfBlob(List<int> blob) {
  if (blob.length < 2 || blob[0] != kKiplLayoutFormat) return null;
  if (blob.length != 2 + 3 * blob[1]) return null;
  return kiplCrc32(blob);
}

// =============================================================================================
// Per-element description for the tiles (design 4.4): composition + MAP
// =============================================================================================

/// The DP a device's Level carries when no MAP was read: curtain its own DP 0x41nn,
/// fan 0x52nn, dimmer 0x62nn, thermostat 0x73nn; 0 for the others.
int defaultLevelDp(int type, int number) {
  switch (type) {
    case kDevCurtain:
      return (kDevCurtain << 8) | number;
    case kDevFan:
      return (kDpFanSpeed << 8) | number;
    case kDevDimmer:
      return (kDpDimmerLevel << 8) | number;
    case kDevThermostat:
      return (kDpSetTemperature << 8) | number;
    default:
      return 0;
  }
}

/// What a tile needs to know about one device element.
class KiplElementInfo {
  const KiplElementInfo({
    required this.elementIndex,
    required this.elementAddress,
    required this.location,
    required this.device,
    required this.hasOnOff,
    required this.hasLevel,
    required this.onOffOnOk,
    required this.levelSetOk,
    required this.levelDp,
    required this.levelMin,
    required this.levelMax,
    this.module,
  });

  /// 1..N on a KIPL node (generic nodes: the element's position, 0 included).
  final int elementIndex;

  /// Unicast address of the element (0 if the composition did not carry addresses).
  final int elementAddress;

  /// Location (C-6.3) of the element.
  final int location;

  /// The device (Location table, else the MAP entry); null on a generic node or an unknown Location.
  final KiplDeviceId? device;

  /// Generic OnOff / Level servers (composition).
  final bool hasOnOff;
  final bool hasLevel;

  /// MAP b2 / b3; true when no MAP was read.
  final bool onOffOnOk;
  final bool levelSetOk;

  /// The DP the Level carries and its raw range (MAP, else the C-7 defaults).
  final int levelDp;
  final int levelMin;
  final int levelMax;

  /// 1.4.0 (C-80.4): the MAP entry's module (0..6, [kMapModuleNoRelay]); null without a MAP or with b7 clear.
  final int? module;

  /// The default tile label (design 4.4).
  String get defaultTileLabel {
    final d = device;
    return d != null ? defaultLabel(d.type, d.number) : defaultLabelOfLocation(location);
  }

  /// A lone-value device: its switch only turns it off ("use the slider").
  bool get isLoneValue => hasOnOff && !onOffOnOk;
}

/// The device elements of a node, in element order (design 4.4, D9).
///
/// KIPL layout 1: elements 1..N; the device comes from the Location table (else the MAP entry of
/// that element), the flags and Level range from the MAP (else C-7 defaults).
/// Generic node: one OnOff element per Generic OnOff Server, no Level, no MAP.
List<KiplElementInfo> describeElements(KiplComposition composition, {KiplDeviceMap? map}) {
  final result = <KiplElementInfo>[];
  if (!composition.isKiplLayout1) {
    for (final e in composition.elements) {
      if (!e.hasOnOff) continue;
      result.add(KiplElementInfo(
        elementIndex: e.index,
        elementAddress: e.address,
        location: e.location,
        device: null,
        hasOnOff: true,
        hasLevel: false,
        onOffOnOk: true,
        levelSetOk: false,
        levelDp: 0,
        levelMin: 0,
        levelMax: 1,
      ));
    }
    return result;
  }
  for (final e in composition.elements) {
    if (e.index == 0) continue; // element 0 is the panel, never a tile
    final entry = map?.entryForElement(e.index);
    final device = e.device ?? entry?.device;
    final type = device?.type ?? -1;
    final number = device?.number ?? 0;
    final range = defaultLevelRange(type);
    // the MAP's Level DP and range win; without one, the C-7 defaults of the device type
    final levelEntry = (entry != null && entry.dpWord != 0) ? entry : null;
    result.add(KiplElementInfo(
      elementIndex: e.index,
      elementAddress: e.address,
      location: e.location,
      device: device,
      hasOnOff: e.hasOnOff,
      hasLevel: e.hasLevel,
      onOffOnOk: entry?.onOffOnOk ?? true,
      levelSetOk: entry?.levelSetOk ?? e.hasLevel,
      levelDp: levelEntry?.dpWord ?? (e.hasLevel ? defaultLevelDp(type, number) : 0),
      levelMin: levelEntry?.min ?? (type == kDevCurtain ? kCurtainStop : range[0]),
      levelMax: levelEntry?.max ?? (type == kDevCurtain ? kCurtainClose : range[1]),
      module: entry?.module,
    ));
  }
  return result;
}
