// lumflux_140_test.dart - Lumflux Swift 1.4.0 (19-Oct-2026): several masters (2M / 4M / 6M / 8M) in one room
// (V080_design.md C-80.2, C-80.4, C-80.5, C-80.7). One group per item of APP_CHANGES_V1.4.0_Lumflux.txt:
//   1  the room link: the room's group ("room:<id>", the library's range, kept with the room) and the job that keeps
//      element 0's vendor DP model and Scene Server of every board subscribed to it - provisioning into a room, a
//      move (delete first, then add), a room deleted (Favorites: delete), a removed / re-added board, a refusal, no
//      answer and the run after the next connect, the start-up
//   2  IDENTIFY (0xCC / 0xCD): parameters, status, the request, the buttons (board page, long-press sheet, module)
//   3  the MAP module bits b4..b7 (old firmware with b7 = 0 too), the tiles grouped by module, the board size, the
//      room page (every board of the room, key-only duplicates left out)
//   4  Room ON / OFF and the Quick Actions on the selected room; Night Mode without its scene
//   5  the radar: AES / CMAC / k3 / Node Identity vectors, this network's boards "In your network", several boards
//      in one session ("Add another" / "Done"), more than 10 boards without overlap
//   6  a new board keeps its advertised name
//   7  the fixes: the node-list guard only while the old entry is deleted, a re-added board in no room goes to the
//      selected room, mesh-scene recall through a room's group (and no group nobody listens to)
//   8  the independent read of the review fixes (the fix-diff check): a lost Overwrite's group, iOS with an old board,
//      an old board's leftover groups, a Scene Server Delete without an answer, no vendor DP model, a lost Scene
//      Server Add, no IDENTIFY {0, 0} while an Identify blinks
//   9  the re-check of the fix diff: a lower chain count only from a reading 45 s after the first, no IDENTIFY {0, 0}
//      after an Identify asked meanwhile, on its way or answered late
// Real MeshControllers on fakes (FakeMeshRequests for the 1.4.0 requests and the commands, MapGroupBackend for the
// groups, the review harness for scans and provisioning); Hive boxes in memory. The boards, rooms and harnesses are
// in lumflux_140_support.dart.
//
// Changed with the fixes after the independent app review (review_apps_080; the tests of the findings themselves are
// test/lumflux_140_review_test.dart): the vendor DP model is SET with Overwrite / Delete All, the Scene Server gets
// Add / Delete second (L-2, L-3: the expected requests and the board page's two lines); a board older than V0.8.0
// gets no room link (L-1: the V0.6.x case); identifyParams refuses a value out of range (L-8); the identify texts
// (L-13) and the fake's identify answers (L-7); no scene in Room ON / OFF (L-4); the radar keeps 10 boards in their
// slots and lists the rest (L-9); sceneOrService (L-6).

import 'dart:async';
import 'dart:convert';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_identify.dart';
import 'package:ble_mesh_app/mesh/mesh_identity.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/mesh/nearby_board.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/mesh/room_link.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/identify_action.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scanning/radar_layout.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_editor_screen.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_widgets.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'kipl_test_support.dart';
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp, kRoomBox, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'mesh_link_test.dart' show FakeLinkBackend, kUuid;
import 'review_lumflux_121_test.dart' show ControllerHarness, answers, kBoardId, mockPluginChannels, newBoard;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================
  group('1 room link (C-80.5, C-80.7)', () {
    test('a room keeps its group with it; a room without one has the map of 1.3.0; only 0xC000..0xFEFF is a group', () {
      final plain = RoomModel(id: 'room_x', name: 'X', createdAt: DateTime(2026));
      expect(plain.toMap().containsKey('groupAddress'), isFalse);
      final grouped = RoomModel.fromMap({...plain.toMap(), 'groupAddress': 0xC003});
      expect(grouped.groupAddress, 0xC003);
      expect(RoomModel.fromMap(grouped.toMap()).groupAddress, 0xC003);
      expect(RoomModel.fromMap({...plain.toMap(), 'groupAddress': 0x0005}).groupAddress, isNull,
          reason: 'a unicast is no group');
      expect(RoomModel.fromMap({...plain.toMap(), 'groupAddress': 0xFF01}).groupAddress, isNull,
          reason: 'a fixed group is no room group');
      expect(roomGroupName('room_l1'), 'room:room_l1');
      expect(roomIdOfGroupName('room:room_l1'), 'room_l1');
      expect(roomIdOfGroupName('Hall keys'), isNull);
      expect(roomIdOfGroupName('room:'), isNull);
    });

    test('the models the link subscribes: element 0 vendor DP model + Scene Server; V0.6.x: the vendor model only; '
        'an Input Node or a generic node: none', () {
      expect(roomLinkModels(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]).composition), [kVendor, kSigSceneServer]);
      expect(roomLinkModels(v080Board(kA, kUA, [(kDevSwitch, 1, 0)], scenes: false).composition), [kVendor]);
      final generic = FakeNode(uuid: kC, unicast: kUC, elements: [
        {
          'address': kUC,
          'locationDescriptor': 0,
          'models': [
            {'modelId': kSigConfigurationServer},
            {'modelId': kSigGenericOnOffServer}
          ]
        },
      ]);
      expect(roomLinkModels(generic.composition), isEmpty);
    });

    test('the record keeps what the node confirmed (stored, read back) - review L-2: the whole list of the vendor '
        'model, the groups sent without an answer - and loses it with the configuration', () {
      final rec = NodeConfigRecord(uuid: kA, unicast: kUA);
      rec.roomLink.noteListSet(kVendor, 0xC000); // an Overwrite answered 0x00
      rec.roomLink.noteAdded(kSigSceneServer, 0xC000);
      rec.roomLink.noteSending(kSigSceneServer, group: 0xC001); // an Add without an answer
      rec.roomLink.noteRefused(kSigSceneServer, 0xC002, kStatusInsufficientResources, add: true);
      final back = NodeConfigRecord.fromMap(jsonDecode(jsonEncode(rec.toMap())) as Map)!;
      expect(back.roomLink.exactListOf(kVendor), {0xC000});
      expect(back.roomLink.exactListOf(kSigSceneServer), isNull, reason: 'Adds never tell the whole list');
      expect(back.roomLink.groupsOf(kSigSceneServer), {0xC000});
      expect(back.roomLink.unsureOf(kSigSceneServer), {0xC001});
      expect(back.roomLink.refused[kSigSceneServer]!.status, kStatusInsufficientResources);
      back.roomLink.noteSending(kVendor, wholeList: true);
      expect(back.roomLink.exactListOf(kVendor), isNull, reason: 'while an Overwrite / Delete All is out: not known');
      back.roomLink.noteListSet(kVendor, null); // a Delete All answered 0x00
      expect(back.roomLink.exactListOf(kVendor), isEmpty);
      back.roomLink.noteAdded(kSigSceneServer, 0xC001);
      expect(back.roomLink.unsureOf(kSigSceneServer), isEmpty, reason: 'the answer settles it');
      back.clearConfiguration();
      expect(back.roomLink.isEmpty, isTrue, reason: 'a node provisioned again holds no subscription');
      expect(NodeConfigRecord(uuid: kB, unicast: kUB).toMap().containsKey('roomLink'), isFalse,
          reason: 'a record without a link is the 1.3.0 record');
      // a record of the first 1.4.0 build (no "exact"): its vendor list is not known - sent again
      final first = RoomLinkRecord.fromMap({
        'added': {'02e50001': [0xC000]},
        'refused': {},
      });
      expect(first.groupsOf(kVendor), {0xC000});
      expect(first.exactListOf(kVendor), isNull);
    });

    test('the status of the board page: on / pending / failed / off / not applicable / set up from Android / needs '
        'V0.8.0; the room scenes on their own (review L-1, L-3, L-11)', () {
      final linked = RoomLinkRecord()
        ..noteListSet(kVendor, 0xC000)
        ..noteAdded(kSigSceneServer, 0xC000);
      const models = [kVendor, kSigSceneServer];
      RoomLinkStatus s({bool kipl = true, bool inRoom = true, int? wanted = 0xC000, List<int> m = models,
              RoomLinkRecord? record, bool working = false, bool supported = true,
              List<int>? firmware = kKiplFirmwareRoomLink}) =>
          roomLinkStatus(
              kipl: kipl,
              inRoom: inRoom,
              wanted: wanted,
              models: m,
              record: record,
              firmware: firmware,
              working: working,
              supported: supported);
      expect(s(record: linked).text, 'Room link: on (group 0xC000)');
      expect(s(record: linked).scenes!.text, 'Room scenes: on');
      // the vendor model alone decides the room link (L-3)
      final vendorOnly = RoomLinkRecord()..noteListSet(kVendor, 0xC000);
      expect(s(record: vendorOnly).phase, RoomLinkPhase.on);
      expect(s(record: vendorOnly).scenes!.text, 'Room scenes: pending - waiting for the board');
      final refusedScenes = RoomLinkRecord()
        ..noteListSet(kVendor, 0xC000)
        ..noteRefused(kSigSceneServer, 0xC000, kStatusInsufficientResources, add: true);
      expect(s(record: refusedScenes).text, 'Room link: on (group 0xC000)');
      expect(s(record: refusedScenes).scenes!.text, 'Room scenes: not on this board (0x05: no free subscription slot)');
      // an Add the vendor model confirmed is no proof of its list (L-2): only an Overwrite is
      expect(s(record: RoomLinkRecord()..noteAdded(kVendor, 0xC000)).phase, RoomLinkPhase.pending);
      expect(s(record: RoomLinkRecord()).text, 'Room link: pending - waiting for the board');
      expect(s(record: linked, wanted: 0xC001).phase, RoomLinkPhase.pending, reason: 'moved: the new group to come');
      expect(
          s(record: RoomLinkRecord()..noteRefused(kVendor, 0xC000, kStatusInvalidModel, add: true)).text,
          'Room link: failed (0x02: the board has no such model) - tried again at the next connect');
      expect(s(inRoom: false, wanted: null, record: RoomLinkRecord()..noteListSet(kVendor, null)).text,
          'Room link: off (not in a room)');
      // the fix-diff check (note 7): nothing says the board ever held a room group - off, though its one Delete All
      // has not been confirmed yet; one sent without an answer - pending
      expect(s(inRoom: false, wanted: null, record: RoomLinkRecord()).text, 'Room link: off (not in a room)');
      expect(s(inRoom: false, wanted: null, record: RoomLinkRecord()..noteSending(kVendor, group: 0xC001, wholeList: true))
          .text, contains('the old room\'s group leaves the board'));
      expect(s(inRoom: false, wanted: null, record: linked).text, contains('the old room\'s group leaves the board'));
      expect(s(inRoom: false, wanted: null, record: linked).scenes, isNull);
      expect(s(wanted: null, record: RoomLinkRecord()).text, contains('the room gets its group first'));
      expect(s(m: const [], record: RoomLinkRecord()).text, contains('being set up'));
      expect(s(firmware: null, record: linked).text, contains('being set up'), reason: 'no MAP read yet');
      expect(s(working: true).phase, RoomLinkPhase.working);
      expect(s(kipl: false).text, isNull, reason: 'no room link for an Input Node or a generic node');
      expect(s(m: const [kSigSceneServer]).text, isNull, reason: 'no vendor DP model: no room link (fix-diff note 9)');
      expect(s(supported: false).text, 'Room link: set up from an Android phone');
      expect(s(firmware: kKiplFirmwareScenes, record: linked).text, 'Room link: needs panel firmware V0.8.0');
      expect(s(firmware: kKiplFirmwareScenes, record: linked).isOn, isFalse);
      expect(s(firmware: kKiplFirmwareScenes, supported: false).text, 'Room link: needs panel firmware V0.8.0',
          reason: 'fix-diff finding 3: also on iOS - an Android phone cannot link it either');
    });

    test('a board of a room: the vendor DP model\'s list SET to the room group (Overwrite, review L-2), then the room '
        'group added to the Scene Server; confirmed = on and stored; the next run sends nothing', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        final status = j.run(kA);
        expect(j.fake.texts(), linkOps(kUA, [('=', kVendor, 0xC000), ('+', kSigSceneServer, 0xC000)]));
        expect(status.text, 'Room link: on (group 0xC000)');
        expect(status.scenes!.isOn, isTrue);
        expect(j.record(kA).exactListOf(kVendor), {0xC000});
        expect(j.record(kA).groupsOf(kSigSceneServer), {0xC000});
        expect(j.node(kA).groupsOf(0, kVendor), [0xC000], reason: 'the node holds it');
        expect(j.node(kA).firmwareRoomGroup, 0xC000, reason: 'the group the firmware uses');
        final before = j.fake.requests.length;
        expect(j.run(kA).isOn, isTrue);
        expect(j.fake.requests.length, before, reason: 'nothing left to send');
      });
    });

    test('a move: one Overwrite puts the new room\'s group into the vendor model (the firmware takes the first group of '
        'its list), then the Scene Server swaps the old room\'s for the new', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.run(kA);
        final from = j.fake.requests.length;
        j.want(kA, 0xC001);
        final status = j.run(kA);
        expect(j.fake.textsFrom(from), linkOps(kUA, [
          ('=', kVendor, 0xC001),
          ('-', kSigSceneServer, 0xC000),
          ('+', kSigSceneServer, 0xC001),
        ]));
        expect(status.text, 'Room link: on (group 0xC001)');
        expect(j.node(kA).groupsOf(0, kVendor), [0xC001]);
        expect(j.node(kA).groupsOf(0, kSigSceneServer), [0xC001]);
        expect(j.record(kA).allGroups, {0xC001});
      });
    });

    test('the room deleted (the board is in Favorites now): Delete All on the vendor model, the room group leaves the '
        'Scene Server, the link is off', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.run(kA);
        final from = j.fake.requests.length;
        j.want(kA, null);
        final status = j.run(kA);
        expect(j.fake.textsFrom(from), linkOps(kUA, [('x', kVendor, 0), ('-', kSigSceneServer, 0xC000)]));
        expect(status.phase, RoomLinkPhase.off);
        expect(j.record(kA).allGroups, isEmpty);
        expect(j.record(kA).exactListOf(kVendor), isEmpty, reason: 'known to be empty: the next run sends nothing');
        expect(j.node(kA).groupsOf(0, kVendor), isEmpty);
        expect(j.node(kA).firmwareRoomGroup, isNull);
        final before = j.fake.requests.length;
        expect(j.run(kA).phase, RoomLinkPhase.off);
        expect(j.fake.requests.length, before);
      });
    });

    test('no answer: pending, nothing confirmed (P15) - the group is kept as "maybe on the board"; the next run (after '
        'the next connect) finishes it', () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
        final j = LinkJob(async, [node]);
        j.want(kA, 0xC000);
        node.silent = true;
        final status = j.run(kA);
        expect(status.text, 'Room link: pending - waiting for the board');
        expect(j.fake.texts(), List.filled(kPolicyRoomLink.tries, linkOps(kUA, [('=', kVendor, 0xC000)]).single),
            reason: '3 attempts of the vendor model\'s Overwrite, then the job waits (no Scene Server request)');
        // the fix-diff check (finding 1): the Overwrite may have reached the board - its group stays known as
        // possibly there, the whole list as not known
        expect(j.record(kA).groupsOf(kVendor), isEmpty);
        expect(j.record(kA).exactListOf(kVendor), isNull);
        expect(j.record(kA).unsureOf(kVendor), {0xC000});
        node.silent = false;
        expect(j.run(kA).isOn, isTrue);
        expect(j.record(kA).unsureOf(kVendor), isEmpty, reason: 'settled by the answer');
      });
    });

    test('refusals: the Scene Server\'s (0x05: no free slot) leaves the room link on and shows "Room scenes: not on '
        'this board" (L-3); the vendor model\'s is "failed"; the next run tries again', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.fake.onSubscriptionAdd = (element, model, group) =>
            model == kSigSceneServer ? kStatusInsufficientResources : kStatusSuccess;
        final status = j.run(kA);
        expect(status.phase, RoomLinkPhase.on, reason: 'the vendor model holds the room group: the room link works');
        expect(status.scenes!.text, 'Room scenes: not on this board (0x05: no free subscription slot)');
        expect(j.record(kA).exactListOf(kVendor), {0xC000});
        j.fake.onSubscriptionAdd = null;
        var from = j.fake.requests.length;
        final again = j.run(kA);
        expect(again.scenes!.isOn, isTrue);
        expect(j.fake.textsFrom(from), linkOps(kUA, [('+', kSigSceneServer, 0xC000)]), reason: 'only what was refused');
        expect(j.record(kA).refused, isEmpty);

        // the vendor model refuses (a board without the vendor model's subscriptions): failed, tried again
        j.fake.onSubscriptionOverwrite = (element, model, group) => kStatusInvalidModel;
        j.want(kA, 0xC001);
        final failed = j.run(kA);
        expect(failed.phase, RoomLinkPhase.failed);
        expect(failed.text, 'Room link: failed (0x02: the board has no such model) - tried again at the next connect');
        j.fake.onSubscriptionOverwrite = null;
        from = j.fake.requests.length;
        expect(j.run(kA).isOn, isTrue);
        expect(j.fake.textsFrom(from).first, linkOps(kUA, [('=', kVendor, 0xC001)]).single);

        // a refusal of a group the board no longer wants (it went to Favorites) is no failure any more
        j.fake.onSubscriptionOverwrite = (element, model, group) => kStatusInvalidModel;
        j.want(kA, 0xC002);
        expect(j.run(kA).phase, RoomLinkPhase.failed);
        j.fake.onSubscriptionOverwrite = null;
        j.want(kA, null);
        final gone = j.run(kA);
        expect(gone.phase, RoomLinkPhase.off);
        expect(j.record(kA).refused, isEmpty);
      });
    });

    test('a transient status (0x0E) is sent again after the retry wait, then confirmed', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        var first = true;
        j.fake.onSubscriptionOverwrite = (element, model, group) {
          if (first) {
            first = false;
            return kStatusTemporarilyUnable;
          }
          return kStatusSuccess;
        };
        expect(j.run(kA).isOn, isTrue);
        expect(j.fake.texts().first, j.fake.texts()[1], reason: 'the same Overwrite twice');
      });
    });

    test('no link: pending "not connected", nothing sent, nothing recorded', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.fake.linkUp = false;
        final status = j.run(kA);
        expect(status.text, 'Room link: pending - not connected');
        expect(j.fake.texts(), isEmpty);
        expect(j.record(kA).isEmpty, isTrue,
            reason: 'nothing left the phone: what was noted before the send is taken back (fix-diff check)');
        // a board whose list is known moved while there is no link: the list stays known, the new group is not "maybe"
        j.fake.linkUp = true;
        expect(j.run(kA).isOn, isTrue);
        j.want(kA, 0xC001);
        j.fake.linkUp = false;
        expect(j.run(kA).text, 'Room link: pending - not connected');
        expect(j.record(kA).exactListOf(kVendor), {0xC000});
        expect(j.record(kA).unsureOf(kVendor), isEmpty);
      });
    });

    test('a board older than V0.8.0 gets nothing at all (review L-1: a V0.6.x one without, a V0.7.0 one with the Scene '
        'Server); a node that is not a KIPL board: nothing', () {
      fakeAsync((async) {
        final generic = FakeNode(uuid: kC, unicast: kUC, elements: [
          {
            'address': kUC,
            'locationDescriptor': 0,
            'models': [
              {'modelId': kSigConfigurationServer},
              {'modelId': kSigGenericOnOffServer}
            ]
          },
        ], header: {'cid': 0x0059, 'pid': 1, 'vid': 1, 'crpl': 10, 'elementCount': 1});
        final v06 = FakeNode.kipl(uuid: kA, unicast: kUA, devices: [TestDeviceElement(locationOf(kDevSwitch, 1))]);
        final v07 = v080Board(kB, kUB, [(kDevSwitch, 1, 0)], moduleBits: false);
        final j = LinkJob(async, [v06, v07, generic]);
        for (final uuid in [kA, kB, kC]) {
          j.want(uuid, 0xC000);
        }
        expect(j.run(kA).text, 'Room link: needs panel firmware V0.8.0');
        expect(j.run(kB).text, 'Room link: needs panel firmware V0.8.0');
        expect(j.run(kC).phase, RoomLinkPhase.notApplicable);
        expect(j.fake.texts(), isEmpty, reason: 'they work exactly as with 1.3.0');
      });
    });

    test('only room groups are ever deleted from the Scene Server: an Input Node\'s group stays, an old room\'s group '
        'the mesh database lists goes', () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])
          ..subscribe(0, kSigSceneServer, 0xC005) // an Input Node's default group (subscribeNodeToGroup)
          ..subscribe(0, kSigSceneServer, 0xC002); // the group of a room deleted earlier
        final j = LinkJob(async, [node]);
        j.owned.add(0xC002);
        j.want(kA, 0xC000);
        expect(j.run(kA).isOn, isTrue);
        expect(j.fake.texts(), linkOps(kUA, [
          ('=', kVendor, 0xC000),
          ('-', kSigSceneServer, 0xC002),
          ('+', kSigSceneServer, 0xC000),
        ]));
        expect(node.groupsOf(0, kSigSceneServer), [0xC005, 0xC000], reason: 'the freed slot took the room group');
      });
    });

    test('one job per node: a second call while one runs runs once more after it (a move during a move); a cancelled '
        'job records no answer and sends no more', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        RoomLinkStatus? second;
        j.service.reconcile(kA);
        async.elapse(const Duration(milliseconds: 10));
        expect(j.service.isWorking(kA), isTrue);
        j.want(kA, 0xC001);
        j.service.reconcile(kA).then((s) => second = s);
        async.elapse(const Duration(minutes: 1));
        expect(second?.text, 'Room link: on (group 0xC001)');
        expect(j.fake.texts(), linkOps(kUA, [
          ('=', kVendor, 0xC000),
          ('+', kSigSceneServer, 0xC000),
          ('=', kVendor, 0xC001),
          ('-', kSigSceneServer, 0xC000),
          ('+', kSigSceneServer, 0xC001),
        ]));
        expect(j.node(kA).firmwareRoomGroup, 0xC001);

        // cancel: the node is being reset
        final k = LinkJob(async, [v080Board(kB, kUB, [(kDevSwitch, 1, 0)])]);
        k.want(kB, 0xC000);
        k.service.reconcile(kB);
        async.elapse(const Duration(milliseconds: 10));
        k.service.cancel(kB);
        async.elapse(const Duration(minutes: 1));
        expect(k.fake.texts().length, 1, reason: 'the request in flight, nothing after it');
        expect(k.record(kB).groupsOf(kVendor), isEmpty, reason: 'its answer is not recorded');
        expect(k.record(kB).unsureOf(kVendor), {0xC000}, reason: 'the Overwrite in flight may have reached the board');
      });
    });

    test('a node provisioned again while its job runs: nothing is written to its new record', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.service.reconcile(kA);
        async.elapse(const Duration(milliseconds: 10));
        j.store.resetForProvisioning(kA, kUA);
        async.elapse(const Duration(minutes: 1));
        expect(j.record(kA).isEmpty, isTrue);
      });
    });

    testWidgets('a room gets its group when it first holds a KIPL board (the library\'s next free address, '
        '"room:<id>", stored with the room); the board is linked; a second board reuses it; Favorites gets none',
        (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)]), 'Living right');
      await c.assignBoardToRoom(kA, kFav);
      await settle(tester);
      expect(c.groups.data, isEmpty, reason: 'Favorites is no room: no group');
      expect(c.roomLinkStatusOf(kA).text, 'Room link: off (Favorites is not a room)');
      expect(c.sent(), linkOps(kUA, [('x', kVendor, 0)]),
          reason: 'review L-2: its vendor model is emptied once (this record does not know it to be empty)');

      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      expect(c.groups.data, {0xC000: 'room:$kLiving'});
      expect(c.rooms.firstWhere((r) => r.id == kLiving).groupAddress, 0xC000);
      expect(Hive.box<Map>(kRoomBox).get(kLiving)!['groupAddress'], 0xC000, reason: 'stored with the room');
      expect(c.sent(), linkOps(kUA, [('x', kVendor, 0), ('=', kVendor, 0xC000), ('+', kSigSceneServer, 0xC000)]));
      expect(c.roomLinkStatusOf(kA).text, 'Room link: on (group 0xC000)');

      final from = c.fake.requests.length;
      await c.assignBoardToRoom(kB, kLiving);
      await settle(tester);
      expect(c.groups.adds, 1, reason: 'one group per room');
      expect(c.sent(from: from), linkOps(kUB, [('=', kVendor, 0xC000), ('+', kSigSceneServer, 0xC000)]));
      expect(c.roomGroupAddresses(), {0xC000});
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('a move takes the link along; deleting the room deletes the group from its boards (now in '
        'Favorites), and the group leaves the network once no board holds it', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)]), 'Living right');
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kB, kLiving);
      await settle(tester);

      var from = c.fake.requests.length;
      await c.assignBoardToRoom(kB, kKitchen);
      await settle(tester);
      expect(c.rooms.firstWhere((r) => r.id == kKitchen).groupAddress, 0xC001);
      expect(c.sent(from: from), linkOps(kUB, [
        ('=', kVendor, 0xC001),
        ('-', kSigSceneServer, 0xC000),
        ('+', kSigSceneServer, 0xC001),
      ]));
      expect(c.roomLinkStatusOf(kB).text, 'Room link: on (group 0xC001)');
      expect(c.fake.nodeAt(kUB)!.firmwareRoomGroup, 0xC001);

      from = c.fake.requests.length;
      expect(await c.deleteRoom(kLiving), 1);
      await settle(tester);
      expect(c.getRoomForBoard(kA)!.id, kFav);
      expect(c.sent(from: from), linkOps(kUA, [('x', kVendor, 0), ('-', kSigSceneServer, 0xC000)]));
      expect(c.roomLinkStatusOf(kA).phase, RoomLinkPhase.off);
      expect(c.fake.nodeAt(kUA)!.firmwareRoomGroup, isNull);
      expect(c.groups.data, {0xC001: 'room:$kKitchen'}, reason: 'the deleted room\'s group left the network');
      expect(c.roomGroupAddresses(), {0xC001});
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('a removed board loses its room link record with its configuration; added again (same room) it is '
        'linked again', (tester) async {
      final c = await roomController();
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
      await c.addBoard(node, 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      expect(c.store.record(kA)!.roomLink.allGroups, {0xC000});

      final removing = c.forceRemoveNode(kA, keepRoom: true);
      await tester.pump(const Duration(seconds: 25)); // the node list reload (the plugin's 20-s load time-out)
      await removing;
      expect(c.store.record(kA)!.roomLink.isEmpty, isTrue, reason: 'a reset board holds no subscription');

      // provisioned again (re-add keeps the room) and configured (its MAP read): its job links it again
      await c.store.resetForProvisioning(kA, kUA);
      await c.store.noteMap(kA, KiplDeviceMap.fromPages(node.mapPages)!);
      final from = c.fake.requests.length;
      final job = c.retryRoomLink(kA);
      await settle(tester);
      expect((await job).isOn, isTrue);
      expect(c.sent(from: from), linkOps(kUA, [('=', kVendor, 0xC000), ('+', kSigSceneServer, 0xC000)]));
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('retried on the next connect: a board that did not answer is linked by the run the session starts '
        'after its configuration', (tester) async {
      final c = await roomController();
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
      await c.addBoard(node, 'Living left');
      node.silent = true;
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester, seconds: 15);
      expect(c.roomLinkStatusOf(kA).text, 'Room link: pending - waiting for the board');

      node.silent = false;
      c.session.onConfigured!(
          kA,
          NodeConfigResult(
            uuid: kA,
            unicast: kUA,
            isKipl: true,
            complete: true,
            health: NodeHealth.ok,
            stop: ConfigStop.none,
            stepsDone: 1,
            stepsTotal: 1,
            requests: 0,
          ));
      await settle(tester);
      expect(c.roomLinkStatusOf(kA).text, 'Room link: on (group 0xC000)');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    test('the room\'s line on the room page and on Home (review L-1, L-11): linked boards only promise keys across the '
        'boards when every board is linked; a board that needs V0.8.0 is named; iOS', () {
      const on = RoomLinkStatus(RoomLinkPhase.on, group: 0xC000);
      const pending = RoomLinkStatus(RoomLinkPhase.pending, group: 0xC000, detail: 'waiting for the board');
      const old = RoomLinkStatus(RoomLinkPhase.needsFirmware);
      const ios = RoomLinkStatus(RoomLinkPhase.unsupported);
      RoomLinkSummary of(List<(String, RoomLinkStatus)> b) => RoomLinkSummary.of(b, group: 0xC000);
      expect(of([('A', on)]).text, 'Room link on for its board (group 0xC000).');
      expect(of([('A', on), ('B', on)]).text,
          'Room link on for all 2 boards (group 0xC000) - their keys work across the boards.');
      expect(of([('A', on), ('B', on)]).short, 'room link on');
      expect(of([('A', on), ('B', on)]).allOn, isTrue);
      expect(of([('A', on), ('B', pending)]).text,
          'Room link on for 1 of 2 boards - the others follow once they are reached.');
      expect(of([('A', on), ('B', pending)]).short, 'room link 1 of 2');
      expect(of([('A', on), ('Hall', old)]).text,
          'Room link on for 1 of 2 boards (group 0xC000) - Hall needs panel firmware V0.8.0: its keys and devices work '
          'on that board only.');
      expect(of([('A', on), ('Hall', old)]).allOn, isFalse);
      expect(of([('A', pending), ('Hall', old), ('Desk', old)]).text,
          'Room link on for 0 of 3 boards - Hall, Desk need panel firmware V0.8.0, the others follow once they are '
          'reached.');
      expect(of([('Hall', old)]).text, 'No room link: Hall needs panel firmware V0.8.0.');
      expect(of([('Hall', old)]).short, 'room link needs V0.8.0');
      expect(of([('A', ios), ('B', ios)]).text, 'The room link is set up from an Android phone.');
      expect(of([('A', ios)]).short, 'room link from an Android phone');
      expect(of(const []).text, isNull);
      expect(of([('Input', const RoomLinkStatus(RoomLinkPhase.notApplicable))]).text, isNull);
    });

    testWidgets('the board page: the room scenes on their own line - a Scene Server full of Input Node groups (0x05) '
        'leaves the room link on, with Retry for the scenes (review L-3)', (tester) async {
      phone(tester);
      final c = await roomController();
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])
        ..subscribe(0, kSigSceneServer, 0xC005)
        ..subscribe(0, kSigSceneServer, 0xC006)
        ..subscribe(0, kSigSceneServer, 0xC007);
      await c.addBoard(node, 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      // 1.7.0: V2's page says nothing while the room link is on - only the room scenes' problem, with Retry
      expect(c.roomLinkStatusOf(kA).text, 'Room link: on (group 0xC000)');
      expect(find.byKey(const ValueKey('board-room-link')), findsNothing);
      expect(find.text('Room scenes: not on this board (0x05: no free subscription slot)'), findsOneWidget);
      expect(find.byKey(const ValueKey('board-room-link-retry')), findsOneWidget);
      // an Input Node group leaves the Scene Server: Retry puts the room group there
      node.unsubscribe(0, kSigSceneServer, 0xC007);
      await tester.tap(find.byKey(const ValueKey('board-room-link-retry')));
      await settle(tester);
      expect(c.roomLinkStatusOf(kA).scenes!.isOn, isTrue);
      expect(find.byKey(const ValueKey('board-room-scenes')), findsNothing, reason: 'all well: the line goes');
      expect(find.byKey(const ValueKey('board-room-link-retry')), findsNothing);
      expect(node.groupsOf(0, kSigSceneServer), [0xC005, 0xC006, 0xC000]);
      await closeApp(tester, c);
    });

    testWidgets('a board added by the radar starts with an empty vendor list (review L-2): in Favorites it gets no '
        'Delete All', (tester) async {
      final c = await roomController();
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
      await c.addBoard(node, 'Living left');
      // what provision() writes right after the plugin provisioned the node
      await c.store.noteRoomLinkSet(kA, kKiplVendorModelId, null);
      await c.assignBoardToRoom(kA, kFav);
      await settle(tester);
      expect(c.sent(), isEmpty);
      expect(c.roomLinkStatusOf(kA).text, 'Room link: off (Favorites is not a room)');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('start-up: every room that holds a KIPL board gets its group even without a link (pending); the '
        'board page shows the link with Retry', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      final living = c.rooms.firstWhere((r) => r.id == kLiving)..addBoard(kA);
      await Hive.box<Map>(kRoomBox).put(kLiving, living.toMap());
      c.fake.linkUp = false;
      unawaited(c.reconcileRoomLinks());
      await settle(tester);
      expect(living.groupAddress, 0xC000);
      expect(c.sent(), isEmpty);
      expect(c.roomLinkStatusOf(kA).phase, RoomLinkPhase.pending);

      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      c.fake.linkUp = true;
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      expect(find.byKey(const ValueKey('board-room-link')), findsOneWidget);
      expect(find.text('Room link: pending - waiting for the board'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('board-room-link-retry')));
      await settle(tester);
      // 1.7.0: on = nothing to say on V2's page
      expect(c.roomLinkStatusOf(kA).text, 'Room link: on (group 0xC000)');
      expect(find.byKey(const ValueKey('board-room-link')), findsNothing);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('2 identify (C-80.2)', () {
    test('IDENTIFY {seconds, module} and IDENTIFY STATUS {seconds, module, modules}', () {
      expect(kOpIdentify, 0xCC, reason: '0xC0 | 0x0C');
      expect(kOpIdentifyStatus, 0xCD);
      expect(vendorOpcodeBytes(kOpIdentify), [0xCC, 0xE5, 0x02]);
      expect(identifyParams(6, 0), [6, 0]);
      // review L-8: a value out of range is refused (1.4.0's first build clamped module 9 onto module 7, another board)
      expect(() => identifyParams(99, 0), throwsRangeError, reason: 'seconds 0..60');
      expect(() => identifyParams(6, 9), throwsRangeError, reason: 'module 0..7');
      expect(identifyParams(60, 7), [60, 7]);
      expect(identifyParams(0, 2), [0, 2], reason: '0 = stop');
      final s = KiplIdentifyStatus.decode([6, 0, 2])!;
      expect((s.seconds, s.module, s.modules), (6, 0, 2));
      expect(s.toBytes(), [6, 0, 2]);
      expect(KiplIdentifyStatus.decode([6, 0]), isNull);
      expect(kOpRoomSet, 0xC9);
      expect(kOpRoomStatus, 0xCA);
      expect(kOpRoomGet, 0xCB);
    });

    test('the request: to element 0 with the vendor model, the answer must echo the module; no answer = the '
        'firmware has none (0.7.0)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        // review L-7: the fake answers as the firmware does - module 0: the chain's 2 modules, one module: 1
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)], chain: 2);
        fake.addNode(node);
        IdentifyResult? r;
        identifyKiplBoard(fake, kUA).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(r!.ok, isTrue);
        expect(r!.modules, 2);
        expect(fake.requests.single.text, 'vendor 0010 cc');
        expect(fake.requests.single.params, [kIdentifySeconds, 0]);

        identifyKiplBoard(fake, kUA, module: 2).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(fake.requests.last.params, [kIdentifySeconds, 2]);
        expect(r!.status!.module, 2);
        expect(r!.modules, 1, reason: 'one module blinks');
        identifyKiplBoard(fake, kUA, module: 3).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect((r!.ok, r!.modules), (true, 0), reason: 'chain position 3 is not in a 4M');

        fake.onVendorRequest = (node, opcode, params) => [6, 3, 1]; // an answer for another module
        identifyKiplBoard(fake, kUA, module: 1).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(r!.outcome, IdentifyOutcome.noAnswer);

        fake.onVendorRequest = null;
        node.chainModules = null; // a V0.7.0 board: no IDENTIFY
        final before = fake.requests.length;
        identifyKiplBoard(fake, kUA).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(r!.outcome, IdentifyOutcome.noAnswer);
        expect(fake.requests.length - before, kIdentifyTries);

        fake.linkUp = false;
        identifyKiplBoard(fake, kUA).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(r!.outcome, IdentifyOutcome.noLink);
      });
    });

    test('the toast texts', () {
      // review L-13: the status LED blinks fast; nothing promises a backlight "at full"
      const ok = IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 0, 2));
      expect(identifyResultText(ok, 'Living left'), 'Living left: the status LEDs of its 2 modules blink fast for 6 s.');
      expect(identifyResultText(const IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 0, 1)), 'Hall'),
          'Hall: its status LED blinks fast for 6 s.');
      expect(identifyResultText(const IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 2, 1)), 'Hall',
          module: 2), 'Hall, board 2: its status LED blinks fast for 6 s.');
      expect(identifyResultText(const IdentifyResult(IdentifyOutcome.needsFirmware), 'Hall'),
          'Hall has a panel firmware older than V0.8.0 - Identify needs V0.8.0 or later.');
      expect(identifyResultText(const IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 4, 0)), 'Hall',
          module: 4), 'Board 4 of Hall did not answer - it is not in the chain.');
      expect(identifyResultText(const IdentifyResult(IdentifyOutcome.noAnswer), 'Hall'),
          'Hall did not answer. Identify needs the panel firmware V0.8.0 or later.');
    });

    testWidgets('the board page: Identify in the top bar (every module, 6 s) and per module; TalkBack names it; '
        'no Identify for a node that is not a KIPL board', (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)]), 'Living left');
      c.provisionedNodes = [...c.provisionedNodes, ProvisionedMeshNode(kC)];
      c.setTiles([...tilesA(), ...tilesC()]);
      // (the fake board answers IDENTIFY as the firmware does: its chain has 2 modules - review L-7)
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      final button = find.byKey(const ValueKey('identify-$kA-0'));
      expect(button, findsOneWidget);
      expect(tester.getSemantics(button).tooltip,
          'Identify Living left: its status LED blinks fast for 6 s and its backlight wakes up');
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 200));
      expect(c.fake.requests.last.text, 'vendor 0010 cc');
      expect(c.fake.requests.last.params, [6, 0]);
      expect(find.text('Living left: the status LEDs of its 2 modules blink fast for 6 s.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      // 1.7.0: V2's board page has no module headings - each module's Identify is on the room page
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester); // (the room link of the move runs first)
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('identify-$kA-2')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(c.fake.requests.lastWhere((r) => r.text == 'vendor 0010 cc').params, [6, 2],
          reason: 'the second board of the chain');
      expect(find.text('Living left, board 2: its status LED blinks fast for 6 s.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kC))));
      await tester.pump();
      expect(find.byType(IdentifyButton), findsNothing, reason: 'not a KIPL board: no Identify');
      semantics.dispose();
      await closeApp(tester, c);
    });

    testWidgets('the long-press sheet of a board card: Identify on top (disabled without a link), Move to room below',
        (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.assignBoardToRoom(kA, kFav);
      await settle(tester);
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.longPress(find.byKey(const ValueKey('home-board-$kA')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('board-identify')), findsOneWidget);
      expect(find.text('Move to room'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('board-identify')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(c.fake.requests.last.text, 'vendor 0010 cc');
      expect(find.text('Living left: its status LED blinks fast for 6 s.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      c.link = ProxyConnectionState.disconnected;
      c.notifyAppListeners();
      await tester.longPress(find.byKey(const ValueKey('home-board-$kA')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<ListTile>(find.byKey(const ValueKey('board-identify'))).enabled, isFalse);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('3 module bits, grouping, the room page (C-80.4, C-80.7)', () {
    test('MAP flags b4..b7: b7 = 1 -> b4..b6 = the module, 7 = no relay on this node; b7 = 0 (V0.7.0) -> unknown', () {
      expect(mapModuleOf(0x85), 0, reason: 'bench_mesh Switch 1 (V0.8.0)');
      expect(mapModuleOf(0x8F), 0, reason: 'bench_mesh Fan 1');
      expect(mapModuleOf(0xF5), kMapModuleNoRelay, reason: 'bench_mesh Scene 1: no relay');
      expect(mapModuleOf(0x95), 1);
      expect(mapModuleOf(0xE5), 6);
      expect(mapModuleOf(0x05), isNull, reason: 'b7 = 0: firmware 0.7.0 and older');
      // review L-6: no relay on any master = the services and the scenes; room-wide (C-80.5) = the services only
      expect([for (final t in [0x03, kDevDoNotDisturb, kDevMakeMyRoom, kDevLaundry, kDevScene]) isNoRelayDeviceType(t)],
          everyElement(isTrue));
      expect(isNoRelayDeviceType(kDevSwitch), isFalse);
      expect(isRoomWideDeviceType(kDevScene), isFalse, reason: 'each master\'s scene n is its own');
      expect(isRoomWideDeviceType(kDevMakeMyRoom), isTrue);
      expect(mapFlagsWithModule(kMapFlagOnOff | kMapFlagOnOffOnOk, 3), 0xB5);
      // b0..b3 are unchanged by the module bits
      final e = KiplMapEntry(element: 1, type: kDevFan, number: 1, flags: 0x9F, dpWord: 0x5201, max: 4);
      expect((e.hasOnOff, e.hasLevel, e.onOffOnOk, e.levelSetOk, e.module, e.noRelay), (true, true, true, true, 1, false));
      // and they travel through a page and its CRC
      final pages = encodeMapPages(entries: [e], runningHash: 0x12345678);
      expect(KiplDeviceMap.fromPages(pages)!.entries.single.module, 1);
    });

    test('the tiles carry the module of their device (composition + MAP); an older board (b7 = 0) none - the flat '
        'list of before, no size', () {
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1), (kDevScene, 1, kMapModuleNoRelay)]);
      final tiles = buildNodeTiles(
          nodeUuid: kA, unicast: kUA, composition: node.composition, map: KiplDeviceMap.fromPages(node.mapPages));
      expect([for (final t in tiles) t.module], [0, 1, kMapModuleNoRelay]);
      expect(tiles.last.sceneOrService, isTrue, reason: 'a scene has no relay on any master');
      expect(tiles.last.keyOnly, isFalse);
      expect(boardModuleCount(tiles), 2);

      // a V0.7.0 MAP (b7 = 0): no module, no headings, no size
      final old = v080Board(kC, kUC, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)], moduleBits: false);
      final oldTiles = buildNodeTiles(
          nodeUuid: kC, unicast: kUC, composition: old.composition, map: KiplDeviceMap.fromPages(old.mapPages));
      expect(oldTiles.map((t) => t.module), [null, null]);
      expect(groupTilesByModule(oldTiles).single.module, isNull, reason: 'no headings for an older board');
      expect(boardModuleCount(oldTiles), isNull);
    });

    test('the contract fixtures (bench_mesh, written by the V0.8.0 twin): Switch 1 0x85 and Fan 1 0x8F on the master, '
        'Scene 1 0xF5 without relay; the same page from a V0.7.0 panel (b7 = 0) = no module bits', () {
      final fixture = loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh');
      final node = FakeNode.fromFixture(fixture, uuid: kC, unicast: kUC);
      final map = KiplDeviceMap.fromPages(node.mapPages)!;
      expect(map.header.firmware, kKiplFirmwareRoomLink, reason: 'the twin ran TPF01-ESP-PANEL 0.8.0');
      expect(map.devices.map((e) => e.flags), [0x85, 0x8F, 0xF5]);
      final tiles = buildNodeTiles(nodeUuid: kC, unicast: kUC, composition: node.composition, map: map);
      expect(tiles.map((t) => t.label), ['Lamp 1', 'Fan 1', 'Scene 1']);
      expect(tiles.map((t) => t.module), [0, 0, kMapModuleNoRelay]);
      expect(tiles.map((t) => t.keyOnly), [false, false, false], reason: 'a scene has no relay on any master');
      expect([for (final g in groupTilesByModule(tiles)) g.title], ['Board 1 (master)', 'Scenes and services']);
      expect(boardSizeText(boardModuleCount(tiles)), '2M');

      // the same board with V0.7.0 (the fixture as the twin wrote it before V0.8.0): one flat list, no size
      final old = KiplDeviceMap.fromPages([kBenchMeshMapV070])!;
      expect(old.header.firmware, kKiplFirmwareScenes);
      expect(old.header.runningHash, map.header.runningHash, reason: 'same device layout');
      final oldTiles = buildNodeTiles(nodeUuid: kC, unicast: kUC, composition: node.composition, map: old);
      expect(oldTiles.map((t) => t.label), ['Lamp 1', 'Fan 1', 'Scene 1']);
      expect(oldTiles.map((t) => t.module), [null, null, null]);
      expect(groupTilesByModule(oldTiles).single.title, 'Devices');
      expect(boardModuleCount(oldTiles), isNull);
    });

    test('grouping: the modules in chain order ("Board 1 (master)", "Board 2" ...), the scenes and services, the '
        'key-only devices last; identify positions; the board size (with a module without any relay too)', () {
      final groups = groupTilesByModule([
        tile(kA, kUA, 1, module: 1),
        tile(kA, kUA, 2, module: kMapModuleNoRelay),
        tile(kA, kUA, 3, type: kDevScene, number: 1, module: kMapModuleNoRelay),
        tile(kA, kUA, 4, module: 0),
      ]);
      expect([for (final g in groups) g.title], ['Board 1 (master)', 'Board 2', 'Scenes and services', 'Served by the room link']);
      expect([for (final g in groups) g.chainPosition], [1, 2, null, null]);
      expect(groups.last.keyOnly, isTrue);
      expect(groupTilesByModule(tilesC()).single.title, 'Devices');
      expect(groupTilesByModule(const []), isEmpty);

      expect(boardSizeText(boardModuleCount(tilesA())), '4M');
      expect(boardSizeText(boardModuleCount(tilesB())), '2M');
      expect(boardSizeText(boardModuleCount([tile(kA, kUA, 1, module: 0), tile(kA, kUA, 2, module: 2)])), '6M',
          reason: 'modules 0 and 2: the chain has 3 at least');
      expect(boardSizeText(boardModuleCount([tile(kA, kUA, 1, module: 3)])), '8M');
      expect(boardModuleCount([tile(kA, kUA, 1, module: kMapModuleNoRelay)]), 1, reason: 'keys only: one module');
      expect(boardModuleCount(tilesC()), isNull);
    });

    test('a key-only tile is a duplicate when another board of the room shows the owner\'s tile of the device; '
        'without the owner it stays; scenes and services are never duplicates', () {
      final room = [...tilesA(), ...tilesB()];
      final keyOnly = tilesA().last;
      expect(keyOnly.keyOnly, isTrue);
      expect(isKeyOnlyDuplicate(room.firstWhere((t) => t.nodeUuid == kA && t.keyOnly), room), isTrue);
      expect(roomViewTiles(tilesA(), room).length, 4, reason: 'Lamp 9 is shown with board B');
      expect(roomViewTiles(tilesA(), tilesA()).length, 5, reason: 'the owner is not in the room: the key-only tile stays');
      expect(roomViewTiles(tilesB(), room).length, 2, reason: 'Scene 1 has no owner anywhere: it stays');
    });

    testWidgets('the room page: one section per board ("<name> · <size>"), its tiles under its modules with Identify, '
        'the key-only duplicate left out, an older board flat; reached from Home', (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0)]), 'Living right');
      c.provisionedNodes = [...c.provisionedNodes, ProvisionedMeshNode(kC)];
      await c.updateNodeName(kC, 'Hall');
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kB, kLiving);
      await c.assignBoardToRoom(kC, kLiving);
      await settle(tester);
      c.setTiles([...tilesA(), ...tilesB(), ...tilesC()]);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      // 1.10.0: Keetronics' Home has no "All devices of" row (their home_favorites_simplified 1): the selected room tab
      // opens the room page, the card's size is read by TalkBack, the summary is the room page's
      expect(c.roomLinkSummaryOf(kLiving).short, 'room link on');
      expect(find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains('Living · 4M')), findsOneWidget,
          reason: 'the card says the board size');
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(RoomDetailScreen), findsOneWidget);
      expect(find.text('Living left · 4M'), findsOneWidget);
      expect(find.text('Living right · 2M'), findsOneWidget);
      expect(find.text('Hall'), findsOneWidget, reason: 'an older board: no size');
      expect(find.text('Board 1 (master) · 2 devices'), findsOneWidget);
      expect(find.text('Board 2 · 2 devices'), findsOneWidget);
      expect(find.text('Board 1 (master) · 1 device'), findsOneWidget, reason: 'board B');
      expect(find.text('Scenes and services · 1 device'), findsOneWidget);
      expect(find.text('Served by the room link · 1 device'), findsNothing, reason: 'Lamp 9 is shown with its owner');
      expect(find.byKey(const ValueKey('room-board-hidden-$kA')), findsOneWidget);
      expect(find.text('Lamp 9'), findsOneWidget);
      expect(find.byKey(const ValueKey('identify-$kA-2')), findsOneWidget, reason: 'Identify per module');
      expect(find.byKey(ValueKey('module-group-$kC-null')), findsNothing, reason: 'Hall: no headings');
      expect(find.text('3 boards · 8 devices'), findsOneWidget);
      expect(find.byKey(const ValueKey('room-summary-link')), findsOneWidget);
      // TalkBack: the module headings are headings
      expect(tester.getSemantics(find.text('Board 2 · 2 devices')), isSemantics(isHeader: true));
      semantics.dispose();
      await closeApp(tester, c);
    });

    testWidgets('the size the chain reports (review L-5): a module the program needs that the chain does not have is '
        'pointed out once a second reading agrees (fix-diff finding 2); without the chain\'s answer the MAP rule stays',
        (tester) async {
      phone(tester);
      final c = await roomController();
      // a 4M program (relays on modules 0 and 1) on a chain that reports one module: a module is missing
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)], chain: 1);
      await c.addBoard(node, 'Living left');
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester, seconds: 8);
      final tiles = [tile(kA, kUA, 1, module: 0), tile(kA, kUA, 2, module: 1)];
      c.setTiles(tiles);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      // one low reading is not believed (right after a power-up the chain may still be finding its modules)
      // (1.7.0: the size shows on V2's Home card - c.boardSizeOf; the missing module on the board page)
      expect(c.boardSizeOf(kA), '4M');
      expect(find.byKey(const ValueKey('board-size-missing')), findsNothing);
      final asked = c.fake.texts({'vendor'}).length;
      await settle(tester, seconds: 50); // kChainRecheck: read again
      expect(c.fake.texts({'vendor'}).length, asked + 1, reason: 'IDENTIFY {0, 0} once more');
      expect(c.boardSizeOf(kA), '2M');
      expect(find.text('Its program uses 2 modules - check the chain cable and the boards.'), findsOneWidget);

      // the module is back (the next connect): taken at once, the warning goes
      node.chainModules = 2;
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester, seconds: 8);
      c.setTiles(tiles); // (the connect rebuilt the tiles from the plugin's mocks)
      await tester.pump();
      expect(c.boardSizeOf(kA), '4M');
      expect(find.byKey(const ValueKey('board-size-missing')), findsNothing);

      // a low reading that the second one does not confirm (found meanwhile) changes nothing
      node.chainModules = 1;
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester, seconds: 8);
      c.setTiles(tiles);
      node.chainModules = 2;
      await settle(tester, seconds: 50);
      expect(c.boardSizeOf(kA), '4M');
      expect(c.store.record(kA)!.notes[kNoteChainModulesLow], isNull);

      // a board that has not answered IDENTIFY {0, 0} (yet): the MAP rule, no warning
      await c.store.setNote(kA, kNoteChainModules, null);
      c.notifyAppListeners();
      await tester.pump();
      expect(c.boardSizeOf(kA), '4M');
      expect(find.byKey(const ValueKey('board-size-missing')), findsNothing);
      await closeApp(tester, c);
    });

    testWidgets('the board page: the size, the room link, the tiles under their modules (a key-only device with its '
        'link badge, as the board has it)', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.setTiles(tilesA());
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      // 1.7.0: V2's board page - every tile as a lamp cell, nothing to say while all is well (the size is on the Home
      // card, the room link and the modules with their badges on the room page)
      expect(c.boardSizeOf(kA), '4M');
      expect(c.roomLinkStatusOf(kA).text, 'Room link: on (group 0xC000)');
      expect(find.byKey(const ValueKey('board-room-link')), findsNothing);
      for (final t in tilesA()) {
        expect(find.byKey(ValueKey('lamp-cell-${t.elementAddress}')), findsOneWidget);
      }
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await tester.pump();
      expect(find.text('Served by the room link · 1 device'), findsOneWidget);
      expect(find.byKey(const ValueKey('room-link-badge')), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('4 Room ON / OFF, Quick Actions on the selected room (C-80.7)', () {
    test('the targets: every switchable load of every board of the room, the owners - never a key-only mirror, '
        'never a scene (review L-4: Scene 1 of board B, 0x22); another room\'s boards not', () {
      final all = [...tilesA(), ...tilesB(), ...tilesC()];
      final pairs = roomOnOffTargets(all, [kA, kB], true);
      expect([for (final p in pairs) p.$1.elementAddress], [0x11, 0x12, 0x13, 0x14, 0x21]);
      expect(pairs.every((p) => p.$2), isTrue);
      expect(roomOnOffTargets(all, [kC], false).length, 2);
    });

    testWidgets('Room ON / OFF on the room page: our bulk path with the room\'s pairs; TalkBack names the room',
        (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      c.provisionedNodes = [ProvisionedMeshNode(kA), ProvisionedMeshNode(kB), ProvisionedMeshNode(kC)];
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kB, kLiving);
      await c.assignBoardToRoom(kC, kKitchen);
      await settle(tester);
      c.setTiles([...tilesA(), ...tilesB(), ...tilesC()]);
      c.answerOnOff();
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await tester.pump();
      expect(tester.getSemantics(find.byKey(const ValueKey('room-on'))),
          isSemantics(label: 'Switch every light and appliance of Living on', isButton: true));
      await tester.tap(find.byKey(const ValueKey('room-on')));
      await tester.pump(const Duration(seconds: 3));
      expect([for (final p in c.bulkCalls.single) p.$1.elementAddress], [0x11, 0x12, 0x13, 0x14, 0x21]);
      expect(
          c.fake.texts({'onOffSet'}),
          unorderedEquals([
            for (final a in [0x11, 0x12, 0x13, 0x14, 0x21]) 'onOffSet ${h4(a)} on',
          ]),
          reason: 'the key-only Lamp 9 of board A is not sent: its owner on board B is; review L-4: no scene');
      semantics.dispose();
      await closeApp(tester, c);
    });

    testWidgets('Quick Actions: All ON / All OFF act globally on all boards regardless of selected tab',
        (tester) async {
      phone(tester);
      final c = await roomController();
      c.provisionedNodes = [ProvisionedMeshNode(kA), ProvisionedMeshNode(kB), ProvisionedMeshNode(kC)];
      for (final (uuid, name) in [(kA, 'Living left'), (kB, 'Living right'), (kC, 'Hall')]) {
        await c.updateNodeName(uuid, name);
      }
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kB, kLiving);
      await c.assignBoardToRoom(kC, kFav);
      await settle(tester);
      c.setTiles([...tilesA(), ...tilesB(), ...tilesC()]);
      c.answerOnOff();
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.selectedRoomId, kLiving, reason: 'Home tells the controller');
      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Turning ON all lights'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect({for (final p in c.bulkCalls.last) p.$1.nodeUuid}, {kA, kB, kC});
      expect(c.bulkCalls.last.any((p) => p.$1.keyOnly), isFalse);

      await tester.tap(find.byKey(const ValueKey('home-tab-$kFav')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('All OFF'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Turning OFF all lights'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(c.bulkCalls.last.length, c.switchableLamps.where((l) => !l.keyOnly).length, reason: 'Global: every board');
      await closeApp(tester, c);
    });

    testWidgets('Night Mode: an empty Night scene switches nothing and says how to set it up (no "first tile of the '
        'first board"); a Night scene runs globally across all boards', (tester) async {
      phone(tester);
      final c = await roomController();
      c.provisionedNodes = [ProvisionedMeshNode(kA), ProvisionedMeshNode(kC)];
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kC, kKitchen);
      await settle(tester);
      c.setTiles([...tilesA(), ...tilesC()]);
      c.answerOnOff();
      expect(c.nightModeReadiness(), NightModeOutcome.notSetUp);
      // 1.10.0: Night is global (Keetronics 1.7.0+9) - no room parameter
      expect(await c.setNightMode(), NightModeOutcome.notSetUp);
      expect(c.bulkCalls, isEmpty, reason: '1.3.0: Lamp 1 of the first board on, every other tile off');

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.text('NIGHT')); // 1.7.0: V2's Quick Action label
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Night Mode has no devices yet. Choose them in Scenes > Night Mode (Edit).'), findsOneWidget);
      expect(c.bulkCalls, isEmpty);
      await tester.pump(const Duration(seconds: 4));

      // the user's Night scene: Lamp 2 of board A on, Lamp 1 of board C on
      final night = c.sceneRepository.getSceneById(SceneModel.idNightMode)!.clone()
        ..nodes = [
          SceneNode(nodeId: kA, lamps: [SceneLamp(elementIndex: 1, deviceType: kDevSwitch, deviceNumber: 2)]),
          SceneNode(nodeId: kC, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1)]),
        ];
      await c.sceneRepository.saveScene(night);
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('NIGHT'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Night mode activated'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(c.fake.texts({'onOffSet'}), ['onOffSet 0012 on', 'onOffSet 0031 on'], reason: 'global scene entries across rooms');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('5 the radar (C-80.7)', () {
    test('AES-128: FIPS-197 C.1 and appendix B; the computed S-box', () {
      expect(aesSbox(0x00), 0x63);
      expect(aesSbox(0x01), 0x7C);
      expect(aesSbox(0x53), 0xED);
      expect(aesSbox(0xFF), 0x16);
      expect(Aes128(hexBytes('000102030405060708090a0b0c0d0e0f')).encrypt(hexBytes('00112233445566778899aabbccddeeff')),
          hexBytes('69c4e0d86a7b0430d8cdb78070b4c55a'));
      expect(Aes128(hexBytes('2b7e151628aed2a6abf7158809cf4f3c')).encrypt(hexBytes('3243f6a8885a308d313198a2e0370734')),
          hexBytes('3925841d02dc09fbdc118597196a0b32'));
    });

    test('AES-CMAC: RFC 4493 examples 1-4', () {
      final key = hexBytes('2b7e151628aed2a6abf7158809cf4f3c');
      final m = hexBytes('6bc1bee22e409f96e93d7e117393172a ae2d8a571e03ac9c9eb76fac45af8e51'
          '30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710');
      expect(aesCmac(key, const []), hexBytes('bb1d6929e95937287fa37d129b756746'));
      expect(aesCmac(key, m.sublist(0, 16)), hexBytes('070a16b46b4d4144f79bdd9dd04a287c'));
      expect(aesCmac(key, m.sublist(0, 40)), hexBytes('dfa66747de9ae63030ca32611497c827'));
      expect(aesCmac(key, m), hexBytes('51f0bebf7e3b9d92fc49741779363cfe'));
    });

    test('k3 = Network ID: Mesh Profile 8.1.5 and 8.2.1; IdentityKey 8.2.5; the Node Identity hash 8.2.5', () {
      expect(meshK3(hexBytes('f7a2a44f8e8a8029064f173ddc1e2b00')), hexBytes('ff046958233db014'));
      expect(meshNetworkId(kNetKey), kNetworkId);
      expect(meshIdentityKey(kNetKey), hexBytes('84396c435ac48560b5965385253e210c'));
      expect(meshNodeIdentityHash(hexBytes('84396c435ac48560b5965385253e210c'), hexBytes('34ae608fbbc1f2c6'), 0x1201),
          hexBytes('00861765aefcc57b'));
    });

    test('0x1828 service data: this network\'s Network ID / Node Identity (with its node), another network, nothing '
        'readable; the keys and nodes come from the network export', () {
      final identity = MeshNetworkIdentity(netKeys: [kNetKey], nodes: {0x1201: kA});
      expect(identity.classify([0x00, ...kNetworkId]).isOurs, isTrue);
      expect(identity.classify([0x00, ...kNetworkId]).nodeIdentity, isFalse);
      expect(identity.classify([0x00, 1, 2, 3, 4, 5, 6, 7, 8]).kind, ProxyIdentityKind.foreign);
      // Mesh Profile 8.2.5: Node Identity of 0x1201
      final node = identity.classify(hexBytes('01 00861765aefcc57b 34ae608fbbc1f2c6'));
      expect((node.kind, node.unicast, node.nodeUuid), (ProxyIdentityKind.ours, 0x1201, kA));
      expect(MeshNetworkIdentity(netKeys: [kNetKey], nodes: {0x0005: kA})
          .classify(hexBytes('01 00861765aefcc57b 34ae608fbbc1f2c6')).kind, ProxyIdentityKind.foreign);
      expect(identity.classify(const []).kind, ProxyIdentityKind.unknown);
      expect(identity.classify([0x02, 1, 2, 3]).kind, ProxyIdentityKind.unknown, reason: 'Mesh 1.1 private identity');
      expect(identity.classify([0x00, 1, 2]).kind, ProxyIdentityKind.unknown, reason: 'truncated');

      final export = jsonEncode({
        'meshUUID': 'x',
        'netKeys': [
          {'name': 'Primary', 'index': 0, 'key': '7DD7364CD842AD18C17C2B820C84C3D6', 'phase': 0},
          {'name': 'Old', 'index': 1, 'key': 'F7A2A44F8E8A8029064F173DDC1E2B00', 'oldKey': '00000000000000000000000000000000'},
        ],
        'nodes': [
          {'UUID': '000000000000100080000000000000A1', 'unicastAddress': '1201'},
          {'UUID': 'zz', 'unicastAddress': 'not hex'},
        ],
      });
      final read = MeshNetworkIdentity.fromExport(export)!;
      expect(read.nodes, {0x1201: '000000000000100080000000000000A1'});
      expect(read.classify([0x00, ...kNetworkId]).isOurs, isTrue);
      expect(read.classify([0x00, ...hexBytes('ff046958233db014')]).isOurs, isTrue, reason: 'every NetKey counts');
      expect(MeshNetworkIdentity.fromExport('not json'), isNull);
      expect(MeshNetworkIdentity.fromExport(jsonEncode({'netKeys': []})), isNull);
    });

    test('a KIPL board in a mesh: this network\'s = ownNetwork ("In your network", no reset advice); another or '
        'unreadable = inMesh with 1.2.1\'s text', () {
      DiscoveredDevice proxy(List<int> data) => DiscoveredDevice(
            id: kBoardId,
            name: 'KIPL-2M-D4E5F6',
            serviceData: {Uuid.parse('1828'): Uint8List.fromList(data)},
            manufacturerData: Uint8List(0),
            rssi: -50,
            serviceUuids: [Uuid.parse('1828')],
          );
      final identity = MeshNetworkIdentity(netKeys: [kNetKey]);
      expect(classifyBoardAdvert(proxy([0x00, ...kNetworkId]), identity).$1, BoardAdvertState.ownNetwork);
      expect(classifyBoardAdvert(proxy([0x00, 9, 9, 9, 9, 9, 9, 9, 9]), identity).$1, BoardAdvertState.inMesh);
      expect(classifyBoardAdvert(proxy([0x00, ...kNetworkId]), null).$1, BoardAdvertState.inMesh,
          reason: 'without the keys: as 1.2.1');
      const own = NearbyBoard(
          id: kBoardId, name: 'KIPL-2M-D4E5F6', rssi: -50, state: BoardAdvertState.ownNetwork, nodeUuid: kA,
          boardName: 'Living left', roomName: 'Living');
      expect(own.title, 'In your network: Living left');
      expect(own.hint, isNot(contains('SW3')));
      expect(own.hint, contains('room Living'));
      const unknownNode =
          NearbyBoard(id: kBoardId, name: 'KIPL-2M-D4E5F6', rssi: -50, state: BoardAdvertState.ownNetwork);
      expect(unknownNode.title, 'In your network: KIPL-2M-D4E5F6');
      const other = NearbyBoard(id: 'x', name: 'KIPL-2M-000001', rssi: -60, state: BoardAdvertState.inMesh);
      expect(other.title, 'KIPL-2M-000001 (-60 dBm)');
      expect(other.hint, contains('SW3 + SW4'));
    });

    testWidgets('the radar names this network\'s boards ("In your network: <board name>", first, no SW3 + SW4) and '
        'keeps 1.2.1\'s text for another network\'s; the keys are read from the export at the scan start',
        (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      h.c.provisionedNodes = [ProvisionedMeshNode(kUuid)];
      await h.c.updateNodeName(kUuid, 'Living left');
      answers['exportMeshNetwork'] = (_) => jsonEncode({
            'netKeys': [
              {'index': 0, 'key': '7dd7364cd842ad18c17c2b820c84c3d6'}
            ],
            'nodes': [
              {'UUID': kUuid, 'unicastAddress': '0002'}
            ],
          });
      await tester.pumpWidget(appOf(h.c, const BleScanProvisionScreen(roomId: kFav)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.meshIdentity, isNotNull, reason: 'read when the scan started');
      DiscoveredDevice proxy(String id, String name, List<int> data) => DiscoveredDevice(
            id: id,
            name: name,
            serviceData: {Uuid.parse('1828'): Uint8List.fromList(data)},
            manufacturerData: Uint8List(0),
            rssi: -55,
            serviceUuids: [Uuid.parse('1828')],
          );
      h.scan!.add(proxy('A1:B2:C3:00:00:99', 'KIPL-2M-000099', [0x00, 1, 1, 1, 1, 1, 1, 1, 1]));
      h.scan!.add(proxy(kBoardId, 'KIPL-2M-D4E5F6', [0x00, ...kNetworkId])); // kUuid's MAC
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.c.otherBoards[kBoardId]!.state, BoardAdvertState.ownNetwork);
      expect(h.c.otherBoards[kBoardId]!.nodeUuid, kUuid);
      expect(find.text('In your network: Living left'), findsOneWidget);
      expect(find.textContaining('KIPL-2M-D4E5F6 is already in this phone\'s network'), findsOneWidget);
      expect(find.text('KIPL-2M-000099 (-55 dBm)'), findsOneWidget);
      expect(find.textContaining('SW3 + SW4'), findsOneWidget, reason: 'only the other network\'s board');
      final own = tester.getTopLeft(find.text('In your network: Living left'));
      final other = tester.getTopLeft(find.text('KIPL-2M-000099 (-55 dBm)'));
      expect(own.dy, lessThan(other.dy), reason: 'this network\'s boards first');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
      await Hive.close();
    });

    test('more than 10 boards: the first ten keep the slots of 1.2.1 whatever comes after them (review L-9), every '
        'further board is listed under the radar', () {
      for (final diameter in [240.0, 304.0, 360.0]) {
        final ten = radarSlots(10, diameter);
        expect(ten.every((s) => s != null), isTrue, reason: 'the 10 slots of 1.2.1');
        for (var n = 1; n <= 40; n++) {
          final slots = radarSlots(n, diameter);
          expect(slots.length, n);
          for (var i = 0; i < n; i++) {
            if (i < kRadarClassicSlots) {
              expect(slots[i]!.box, ten[i]!.box, reason: 'board $i of $n on $diameter keeps its slot');
            } else {
              expect(slots[i], isNull, reason: 'board $i of $n is listed under the radar');
            }
          }
        }
      }
      expect(radarSlots(10, 304).first!.box.center.dx, closeTo(152 + 0.75 * 152, 0.01), reason: '1.2.1 slot 0');
      expect(radarSlots(11, 304)[10], isNull, reason: '1.2.1 put the 11th board on slot 0, over the 1st');
      expect(radarSlots(0, 304), isEmpty);
    });

    testWidgets('14 boards on the radar: the first ten in their slots - they do not move when the next four come - and '
        'the four in the row under it, each shown once and tappable', (tester) async {
      tester.view.physicalSize = const Size(1080, 1900); // a small phone: 393 x 691 dp
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(appOf(h.c, const BleScanProvisionScreen(roomId: kFav)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      String id(int i) => 'A1:B2:C3:00:00:${(0x10 + i).toRadixString(16).toUpperCase().padLeft(2, '0')}';
      void hear(int i) => h.scan!.add(DiscoveredDevice(
            id: id(i),
            name: 'KIPL-2M-0000${id(i).substring(id(i).length - 2)}',
            serviceData: const {},
            manufacturerData: Uint8List(0),
            rssi: -60,
            serviceUuids: [Uuid.parse('1827')],
          ));
      for (var i = 0; i < 10; i++) {
        hear(i);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final before = [for (var i = 0; i < 10; i++) tester.getRect(find.byKey(ValueKey('radar-board-${id(i)}')))];
      expect(find.byKey(const ValueKey('radar-overflow')), findsNothing);

      for (var i = 10; i < 14; i++) {
        hear(i);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        expect(tester.getRect(find.byKey(ValueKey('radar-board-${id(i)}'))), before[i], reason: 'board $i stays');
      }
      expect(find.byKey(const ValueKey('radar-overflow')), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        expect(find.text('KIPL-2M-0000${id(i).substring(id(i).length - 2)}'), findsOneWidget, reason: 'board $i once');
      }
      // the row under the radar scrolls sideways: each of the four is there once, not on the radar, and tappable
      for (var i = 10; i < 14; i++) {
        final chip = find.byKey(ValueKey('radar-overflow-${id(i)}'));
        await tester.dragUntilVisible(chip, find.byKey(const ValueKey('radar-overflow')), const Offset(-100, 0));
        expect(find.text('KIPL-2M-0000${id(i).substring(id(i).length - 2)}'), findsOneWidget, reason: 'board $i once');
        expect(find.byKey(ValueKey('radar-board-${id(i)}')), findsNothing);
        expect(tester.widget<ActionChip>(chip).onPressed, isNotNull, reason: 'a tap adds it, as on the radar');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
    });

    testWidgets('several boards in one session: after an add the radar stays open ("Add another" scans again, a count '
        'and Done follow), Done goes back to Home with the boards', (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      await addRoom(h.c, kKitchen, 'Kitchen');
      bool? popped;
      await tester.pumpWidget(appOf(
          h.c,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    popped = await Navigator.push<bool>(
                        context, MaterialPageRoute(builder: (_) => const BleScanProvisionScreen(roomId: kKitchen)));
                  },
                  child: const Text('open radar'),
                ),
              ),
            ),
          )));
      await tester.tap(find.text('open radar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.isScanningUnprovisioned, isTrue);

      h.scan!.add(newBoard());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('KIPL-2M-D4E5F6'));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.text('Cancel')); // connecting to the board: its setup finishes later
      for (var i = 0; i < 40 && find.text('Add another').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Device Provisioned'), findsOneWidget);
      // the fix-diff check (note 10): provision() noted the new node's vendor DP list as known to be empty (a board
      // the radar adds to Favorites then gets no Delete All; this one goes to Kitchen and gets its Overwrite)
      expect(h.c.store.record(kUuid)!.roomLink.exactListOf(kVendor), isEmpty);
      expect(find.text('Done'), findsOneWidget, reason: 'the dialog\'s; the top bar has none while it is open');
      final scans = h.newBoardScans;
      await tester.tap(find.text('Add another'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byType(BleScanProvisionScreen), findsOneWidget, reason: 'the radar stays open');
      expect(h.newBoardScans, scans + 1, reason: 'it scans again for the next board');
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(find.text('1 board added - tap the next one, or Done'), findsOneWidget);
      expect(find.byKey(const ValueKey('radar-done')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('radar-done')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(BleScanProvisionScreen), findsNothing);
      expect(popped, isTrue, reason: 'Home then shows the boards\' room (G2)');
      expect(h.c.getRoomForBoard(kUuid)!.id, kKitchen);
      await closeApp(tester, h.c, wait: const Duration(seconds: 25));
    });
  });

  // ===============================================================================================
  group('6 names', () {
    testWidgets('a new board keeps its advertised name (KIPL-2M-XXYYZZ, not TMNode-<uuid tail>); a name it already '
        'has stays; editable as before', (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      expect(h.c.getNodeDisplayName(kUuid), 'TMNode-4E5F6', reason: 'the fallback of before');
      unawaited(h.c.startUnprovisionedScan());
      await tester.pump(const Duration(milliseconds: 10));
      h.scan!.add(newBoard());
      await tester.pump();
      ProvisionResult? result;
      unawaited(h.c.provision(h.c.unprovisionedDevices.values.single).then((r) => result = r));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await h.c.cancelProvisioning();
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.c.getNodeDisplayName(kUuid), 'KIPL-2M-D4E5F6');

      // the user renames it; a re-add keeps the user's name
      await h.c.updateNodeName(kUuid, 'Living left');
      result = null;
      unawaited(h.c.startUnprovisionedScan());
      await tester.pump(const Duration(milliseconds: 10));
      h.scan!.add(newBoard());
      await tester.pump();
      unawaited(h.c.provision(h.c.unprovisionedDevices.values.single).then((r) => result = r));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await h.c.cancelProvisioning();
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.c.getNodeDisplayName(kUuid), 'Living left');
      await tester.pump(const Duration(seconds: 25));
      h.c.dispose();
      await tester.pump();
      await Hive.close();
    });
  });

  // ===============================================================================================
  group('7 fixes', () {
    testWidgets('the node-list guard is relaxed only while the old entry of a re-added board is deleted - not while '
        'the plugin provisions (1.3.0: the whole provisioning)', (tester) async {
      await openMemoryBoxes();
      final scan = StreamController<DiscoveredDevice>.broadcast();
      final ble = StreamController<BleStatus>.broadcast();
      late MeshController c;
      bool? relaxedWhileProvisioning;
      c = MeshController(
        store: NodeConfigStore(MapNodeConfigBackend()),
        inputBackend: MapInputNodeBackend(),
        meshSceneBackend: MapMeshSceneBackend(),
        linkBackend: FakeLinkBackend(() => Duration.zero),
        bleStatusStream: ble.stream,
        newBoardScan: () => scan.stream,
        unprovisionedScan: () => scan.stream,
        askPermissions: () async => null,
        checkPermissions: () async => null,
        provisionNode: (device, uuid, events) async {
          relaxedWhileProvisioning = c.nodeListGuardRelaxed;
          throw NrfMeshProvisioningException(ProvisioningFailureCode.unknown, 'the test ends it here');
        },
      );
      c.networkLoaded = true;
      ble.add(BleStatus.ready);
      await c.initHive();
      unawaited(c.startUnprovisionedScan());
      await tester.pump(const Duration(milliseconds: 10));
      scan.add(newBoard());
      await tester.pump();
      ProvisionResult? result;
      unawaited(c.provision(c.unprovisionedDevices.values.single).then((r) => result = r));
      for (var i = 0; i < 40 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(result, ProvisionResult.failed);
      expect(relaxedWhileProvisioning, isFalse);
      expect(c.nodeListGuardRelaxed, isFalse);
      c.dispose();
      await scan.close();
      await ble.close();
      await tester.pump();
      await Hive.close();
    });

    testWidgets('a re-added board that is in no room goes to the room selected on Home (not to the room the last '
        'radar left behind)', (tester) async {
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      await addRoom(h.c, kKitchen, 'Kitchen');
      await addRoom(h.c, 'room_b1', 'Bedroom');
      h.c.provisionedNodes = [ProvisionedMeshNode(kUuid)];
      h.c.activeRoomIdForProvisioning = 'room_b1'; // what the last radar left
      h.c.selectedRoomId = kKitchen; // the tab on Home
      expect(h.c.getRoomForBoard(kUuid), isNull);
      expect(h.c.roomForNewBoard, kKitchen);
      ReAddResult? result;
      unawaited(h.c.reAddNode(kUuid, force: true).then((r) => result = r));
      for (var i = 0; i < 40 && h.scan == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      h.scan!.add(newBoard());
      for (var i = 0; i < 80 && !h.backend.scanning && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.provisioned, [kUuid]);
      expect(h.c.getRoomForBoard(kUuid)!.id, kKitchen);
      await h.c.cancelProvisioning();
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump(const Duration(seconds: 25));
      h.c.dispose();
      await tester.pump();
      await Hive.close();
    });

    testWidgets('mesh scenes: the groups offered are the rooms\' and those a board listens to (no group nobody '
        'listens to); "Recall for <room>" sends one unacknowledged recall to the room\'s group', (tester) async {
      phone(tester);
      final c = await roomController();
      final a = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])..subscribe(0, kSigSceneServer, 0xC005);
      await c.addBoard(a, 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.groups.data[0xC005] = 'Hall keys';
      c.groups.data[0xC006] = 'Nobody';
      final groups = await c.sceneRecallGroups();
      expect([for (final g in groups) (g.address, g.name, g.boards)], [
        (0xC000, 'Room Living', 1),
        (0xC005, 'Hall keys', 1),
      ]);

      c.sceneOverride = MeshSceneService(
        ops: MeshSceneOps(c.fake),
        repository: c.meshScenes,
        nodeOf: (_) async => null,
        applyStates: (_) async => null,
      );
      final scene = MeshSceneModel(
        id: 'mesh_evening',
        number: 0x0012,
        name: 'Evening',
        members: [SceneNode(nodeId: kA)],
      );
      await c.meshScenes.save(scene);
      await tester.pumpWidget(appOf(c, Scaffold(body: MeshSceneCard(scene: scene))));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the menu opens
      expect(find.text('Recall for Living'), findsOneWidget, reason: 'every member is in Living');
      expect(find.text('Recall via group'), findsNothing);
      await tester.tap(find.text('Recall for Living'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.fake.texts({'sendSig'}), ['sendSig c000 8243', 'sendSig c000 8243'],
          reason: 'two copies of one unacknowledged recall to the room group');
      expect(find.text('"Evening" sent to every board of Living.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      // the editor: the room group and the group a board listens to; a group nobody listens to is marked
      final legacy = scene.clone()..groupAddress = 0xC006;
      await tester.pumpWidget(appOf(c, MeshSceneEditorScreen(scene: legacy)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.byKey(const ValueKey('mesh-scene-group')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('mesh-scene-group')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the menu opens
      expect(find.text('Room Living (0xC000)'), findsWidgets);
      expect(find.text('Hall keys (0xC005) - 1 board'), findsWidgets);
      expect(find.text('group 0xC006 - no board is subscribed (reaches nobody)'), findsWidgets);
      expect(find.textContaining('Nobody'), findsNothing);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('8 the independent read of the review fixes (fix-diff check)', () {
    testWidgets('finding 1: an Overwrite without an answer keeps its group "maybe on the board" - deleting that room '
        'keeps its group in the network until the board\'s Delete All is confirmed', (tester) async {
      final c = await roomController();
      final node = v080Board(kB, kUB, [(kDevSwitch, 1, 0)]);
      await c.addBoard(node, 'Living right');
      await c.assignBoardToRoom(kB, kKitchen);
      await settle(tester);
      expect(c.roomLinkStatusOf(kB).isOn, isTrue);
      await addRoom(c, 'room_d1', 'Den');
      // the move to Den: the Overwrite reaches the board, its status is lost and the link drops
      c.fake.loseSubscriptionStatus = (op, element, model, group) {
        if (op != 'overwrite') return false;
        c.fake.linkUp = false;
        return true;
      };
      await c.assignBoardToRoom(kB, 'room_d1');
      await settle(tester, seconds: 15);
      final den = c.rooms.firstWhere((r) => r.id == 'room_d1').groupAddress!;
      expect(node.firmwareRoomGroup, den, reason: 'the board took it');
      expect(c.store.record(kB)!.roomLink.unsureOf(kVendor), {den});
      // Den is deleted while the board cannot be reached: its group must not be handed to the next room
      await c.deleteRoom('room_d1');
      await settle(tester, seconds: 15);
      expect(c.groups.data.containsKey(den), isTrue, reason: 'a board may still hold it');
      expect(c.roomLinkStatusOf(kB).text, contains('the old room\'s group leaves the board'));
      // reachable again: Delete All confirmed, then the group leaves the network
      c.fake
        ..loseSubscriptionStatus = null
        ..linkUp = true;
      unawaited(c.retryRoomLink(kB));
      await settle(tester);
      expect(node.firmwareRoomGroup, isNull);
      expect(c.groups.data.containsKey(den), isFalse);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('finding 3: on iOS a board older than V0.8.0 still says it needs V0.8.0, and the room line names it',
        (tester) async {
      phone(tester);
      final c = await roomController(supported: false);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.addBoard(v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false), 'Hall');
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kC, kLiving);
      await settle(tester);
      expect(c.roomLinkStatusOf(kA).text, 'Room link: set up from an Android phone');
      expect(c.roomLinkStatusOf(kC).text, 'Room link: needs panel firmware V0.8.0');
      expect(c.roomLinkSummaryOf(kLiving).text,
          'The room link is set up from an Android phone. Hall needs panel firmware V0.8.0 for it.');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    test('note 4: a board older than V0.8.0 whose record holds room groups (the first 1.4.0 build subscribed them) gets '
        'a Delete of exactly those, once; then nothing', () {
      fakeAsync((async) {
        final old = v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false)
          ..subscribe(0, kVendor, 0xC000)
          ..subscribe(0, kSigSceneServer, 0xC000)
          ..subscribe(0, kSigSceneServer, 0xC005); // an Input Node's group: not this phone's room link
        final j = LinkJob(async, [old]);
        j.record(kC)
          ..noteAdded(kVendor, 0xC000)
          ..noteAdded(kSigSceneServer, 0xC000);
        j.want(kC, 0xC000);
        expect(j.run(kC).text, 'Room link: needs panel firmware V0.8.0');
        expect(j.fake.texts(), linkOps(kUC, [('-', kVendor, 0xC000), ('-', kSigSceneServer, 0xC000)]));
        expect(old.groupsOf(0, kVendor), isEmpty);
        expect(old.groupsOf(0, kSigSceneServer), [0xC005]);
        expect(j.record(kC).allMaybeGroups, isEmpty);
        final before = j.fake.requests.length;
        expect(j.run(kC).text, 'Room link: needs panel firmware V0.8.0');
        expect(j.fake.requests.length, before, reason: 'as 1.3.0 from now on');
      });
    });

    test('note 8: an old room\'s group the Scene Server keeps (its Delete not answered) - the room scenes are not "on"',
        () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
        final j = LinkJob(async, [node]);
        j.want(kA, 0xC000);
        // the room scenes are on: the Scene Server confirmed the room group
        expect(j.run(kA).scenes!.isOn, isTrue);
        // (the re-check of the fix diff, F3: the line itself is checked) a deleted room's group on the board and in
        // the mesh database; its Delete gets no answer
        node.subscribe(0, kSigSceneServer, 0xC002);
        j.owned.add(0xC002);
        j.fake.script('unsubscribe 0010 1203 - c002', [null, null, null]);
        final status = j.run(kA);
        expect(status.isOn, isTrue);
        expect(status.scenes!.isOn, isFalse, reason: 'the Scene Server may still hold 0xC002');
        expect(j.record(kA).unsureOf(kSigSceneServer), {0xC002});
        final again = j.run(kA);
        expect(again.scenes!.isOn, isTrue, reason: 'deleted at the next run');
        expect(node.groupsOf(0, kSigSceneServer), [0xC000]);
      });
    });

    test('note 9: a node with the KIPL layout but no vendor DP model has no room link - nothing is sent', () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
        (node.elements.first['models'] as List).removeWhere((m) => (m as Map)['modelId'] == kVendor);
        final j = LinkJob(async, [node]);
        j.want(kA, 0xC000);
        expect(j.run(kA).phase, RoomLinkPhase.notApplicable);
        expect(j.fake.texts(), isEmpty);
      });
    });

    test('note 10: a lost Scene Server Add, then a move - the next run deletes the old group there too; a board without '
        'a Scene Server: the vendor model only, no room scenes line', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.fake.loseSubscriptionStatus = (op, element, model, group) => model == kSigSceneServer && op == 'add';
        j.run(kA);
        expect(j.node(kA).groupsOf(0, kSigSceneServer), [0xC000], reason: 'the board took it');
        expect(j.record(kA).unsureOf(kSigSceneServer), {0xC000});
        j.fake.loseSubscriptionStatus = null;
        j.want(kA, 0xC001);
        expect(j.run(kA).scenes!.isOn, isTrue);
        expect(j.node(kA).groupsOf(0, kSigSceneServer), [0xC001], reason: 'the old room\'s group left');

        final v = LinkJob(async, [v080Board(kB, kUB, [(kDevSwitch, 1, 0)], scenes: false)]);
        v.want(kB, 0xC000);
        final status = v.run(kB);
        expect(v.fake.texts(), linkOps(kUB, [('=', kVendor, 0xC000)]));
        expect(status.isOn, isTrue);
        expect(status.scenes, isNull);
      });
    });

    testWidgets('note 5: no IDENTIFY {0, 0} at a connect while an Identify of this phone blinks (it would end it)',
        (tester) async {
      var now = DateTime(2026, 10, 19, 12);
      final c = await roomController(now: () => now);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)]), 'Living left');
      unawaited(c.identifyBoard(kA, module: 2));
      await tester.pump(const Duration(milliseconds: 200));
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester);
      expect([for (final r in c.fake.requests) if (r.kind == 'vendor') r.params], [
        [kIdentifySeconds, 2]
      ], reason: 'no {0, 0} after it');
      now = now.add(const Duration(seconds: 8));
      await tester.pump(const Duration(seconds: 8));
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester);
      expect(c.fake.requests.where((r) => r.kind == 'vendor').last.params, [0, 0], reason: 'once it is over');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // ===============================================================================================
  group('9 the re-check of the fix diff', () {
    /// Fake time and the controller's clock together (the chain notes are timed with the clock).
    Future<void> waitMs(WidgetTester tester, void Function(Duration) advance, int ms) async {
      for (var t = 0; t < ms; t += 250) {
        advance(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    List<List<int>?> vendorParams(RoomTestController c) => [
          for (final r in c.fake.requests)
            if (r.kind == 'vendor') r.params,
        ];

    testWidgets('F1: a lower chain count is believed only from a reading at least 45 s after the first - not from an '
        'Identify of the whole board a moment later; a count that is taken ends the recheck', (tester) async {
      var now = DateTime(2026, 10, 19, 12);
      final c = await roomController(now: () => now);
      Future<void> wait(int seconds) => waitMs(tester, (d) => now = now.add(d), seconds * 1000);
      // a 4M program (relays on modules 0 and 1) on a chain that reports one module
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)], chain: 1);
      final tiles = [tile(kA, kUA, 1, module: 0), tile(kA, kUA, 2, module: 1)];
      await c.addBoard(node, 'Living left');
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(2);
      expect(c.store.record(kA)!.notes[kNoteChainModulesLow], 1, reason: 'one low reading: not believed');
      // a moment later the installer identifies the whole board - the chain still says one module
      unawaited(c.identifyBoard(kA));
      await wait(2);
      c.setTiles(tiles); // (the connect rebuilt the tiles from the plugin's mocks)
      expect(vendorParams(c).last, [kIdentifySeconds, 0]);
      expect(c.store.record(kA)!.notes[kNoteChainModules], isNull, reason: 'two readings 2 s apart prove nothing');
      expect(c.boardModulesOf(kA), 2, reason: 'the program\'s size');
      expect(c.missingChainModulesOf(kA), isNull);
      // the recheck, 45 s after the last low reading: still one module - now it is believed
      await wait(46);
      expect(vendorParams(c).last, [0, 0]);
      expect(c.store.record(kA)!.notes[kNoteChainModules], 1);
      expect(c.missingChainModulesOf(kA), 2);
      expect(c.store.record(kA)!.notes[kNoteChainModulesLowAt], isNull);
      // the same count at the next connect: nothing to read again
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(2);
      expect(c.store.record(kA)!.notes[kNoteChainModulesLow], isNull);
      final read = vendorParams(c).length;
      await wait(50);
      expect(vendorParams(c).length, read, reason: 'the count taken before is not read again');

      // a count that is taken ends the recheck: a low reading, then the module is back 10 s later
      await c.store.setNote(kA, kNoteChainModules, null);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(10);
      expect(c.store.record(kA)!.notes[kNoteChainModulesLow], 1);
      node.chainModules = 2;
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(2);
      expect(c.store.record(kA)!.notes[kNoteChainModules], 2);
      final asked = vendorParams(c).length;
      await wait(50);
      expect(vendorParams(c).length, asked, reason: 'no recheck {0, 0} once a count is taken');

      // a lower count noted in an earlier session (more than 45 s ago): the next reading that agrees is believed
      node.chainModules = 1;
      await c.store.setNote(kA, kNoteChainModulesLow, 1);
      await c.store.setNote(kA, kNoteChainModulesLowAt, now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(2);
      expect(c.store.record(kA)!.notes[kNoteChainModules], 1);
      expect(c.store.record(kA)!.notes[kNoteChainModulesLow], isNull);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('F2: an IDENTIFY {0, 0} without an answer is not sent again after an Identify asked meanwhile (it '
        'would end that one)', (tester) async {
      var now = DateTime(2026, 10, 19, 12);
      final c = await roomController(now: () => now);
      Future<void> wait(int ms) => waitMs(tester, (d) => now = now.add(d), ms);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)]), 'Living left');
      var lose = 1; // the connect's first {0, 0} gets no answer
      c.fake.onVendorRequest = (node, opcode, params) {
        if (opcode == kOpIdentify && params[0] == 0 && params[1] == 0 && lose-- > 0) return null;
        return c.fake.nodeAt(node)?.identifyAnswer(params);
      };
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(1000);
      unawaited(c.identifyBoard(kA, module: 2)); // during the {0, 0}'s 3 s wait
      await wait(12000);
      expect(vendorParams(c), [
        [0, 0],
        [kIdentifySeconds, 2],
      ], reason: 'no second {0, 0} after the Identify');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('F2: no IDENTIFY {0, 0} at a connect while an Identify waits for its answer (or for its turn at the '
        'board), nor while one answered late blinks', (tester) async {
      var now = DateTime(2026, 10, 19, 12);
      final c = await roomController(now: () => now);
      Future<void> wait(int ms) => waitMs(tester, (d) => now = now.add(d), ms);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)]), 'Living left');

      // on its way for 8 s (the plugin sends one request per node at a time): a connect at 7.5 s sends no {0, 0}
      final normal = c.fake.answerDelay;
      c.fake.answerDelay = const Duration(seconds: 8);
      unawaited(c.identifyBoard(kA, module: 2));
      await wait(7500);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(1000);
      c.fake.answerDelay = normal;
      expect(vendorParams(c), [
        [kIdentifySeconds, 2],
      ], reason: 'no {0, 0} while the Identify is on its way');
      await wait(10000);

      // answered at its second attempt (3 s): it blinks from then on - a connect 8 s after the tap sends no {0, 0}
      c.fake.requests.clear();
      var lose = 1;
      c.fake.onVendorRequest = (node, opcode, params) {
        if (opcode == kOpIdentify && params[0] == kIdentifySeconds && lose-- > 0) return null;
        return c.fake.nodeAt(node)?.identifyAnswer(params);
      };
      unawaited(c.identifyBoard(kA, module: 2));
      await wait(8000);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(1000);
      expect(vendorParams(c), [
        [kIdentifySeconds, 2],
        [kIdentifySeconds, 2],
      ], reason: 'no {0, 0} while it blinks');
      // once it is over, the next connect reads the chain
      await wait(3000);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await wait(1000);
      expect(vendorParams(c).last, [0, 0]);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });
}
