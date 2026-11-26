## 0.13.0+kipl4 (Agragamee Technologies, 19-Oct-2026)
KIPL addition for Lumflux Swift 1.4.0 (the room link of V080_design.md C-80.5 / C-80.7: several masters in one room).
- `KiplMeshCommands.modelSubscriptionDelete(elementAddress, groupAddress, modelId)`: Config Model Subscription Delete,
  fire-only like `modelSubscriptionAdd`; the answer is `onSubscriptionStatus` (its `subscriptionAddress` is the
  deleted group). A vendor model id (0x02E50001) is sent as 4 octets and its 9-octet status is parsed by the
  library (ConfigModelSubscriptionDelete / ConfigModelSubscriptionStatus, unchanged), and the library records the
  delete in its node (DefaultNoOperationMessageState, the last message to that node is the Delete).
- Kotlin `sendConfigModelSubscriptionDelete`: error NOT_FOUND for an element no node owns, as the Add answers since
  kipl2 (it was a NullPointerException).
- `KiplMeshCommands.modelSubscriptionOverwrite(elementAddress, groupAddress, modelId)` and
  `modelSubscriptionDeleteAll(elementAddress, modelId)` (independent app review L-2): the room link SETS the vendor
  DP model's list to the room group (Config Model Subscription Overwrite 0x801E) or empties it (Delete All 0x801D) -
  the firmware takes the first group of that list, so an Add whose status was lost could leave a board in its old
  room. Fire-only; the answer is `onSubscriptionStatus` (Overwrite: the group; Delete All: 0x0000). The library
  writes a vendor model id as 4 octets in both and files both statuses in its node (overwrite / remove all).
- Kotlin: new `sendConfigModelSubscriptionOverwrite`; `sendConfigModelSubscriptionDeleteAll` now goes to the node
  that owns the element (DooZ sent it to the element address itself) and answers NOT_FOUND for an element no node
  owns, as the Add / Delete.
- iOS (Swift, unchanged): add / delete exist there but send no status code and no answer at all for a group the
  Swift network does not know; the app does not use them on iOS (room link "set up from an Android phone").

## 0.13.0+kipl3 (Agragamee Technologies, 18-Oct-2026)
KIPL fixes for Lumflux Swift 1.2.1 (Keetronics' app test of 18-Oct-2026: the "Add board" radar listed nothing).
- `BleScanner`: scan starts are spaced - at most 4 in any 30 s (`ScanStartSpacer`, `maxStarts` / `window`).
  RxAndroidBle 1.16.0 (under flutter_reactive_ble) refuses an app's 6th scan start within 30 s at once with
  `BleScanException` UNDOCUMENTED_SCAN_THROTTLE (code 2147483646, "Undocumented scan throttle", with a suggested
  retry date), which reaches Dart as a scan error (review_lumflux A3; without RxAndroidBle, Android 7+ would
  blank such a scan silently). Every scan of the app goes through `_scanWithParamsAsStream`, so a later start
  waits (`spacedScan`, debug line "scan start waits N ms"). iOS unchanged.
- `NordicNrfMesh.onScanDelayed`: told when a scan start waits for that spacing (the app shows "waiting N s").
- `MeshManagerApi.loadMeshNetwork({timeout = 20 s})`: ends with a TimeoutException instead of waiting for ever;
  onNetworkLoadFailed still ends it with an error.
- Kotlin `DoozMeshManagerCallbacks.onNetworkLoaded(null)` sends onNetworkLoadFailed ("the mesh library loaded no
  network") - it returned without any event, so the Dart load never finished.
- Network events (review_lumflux A2): `MeshNetworkEventError.fromJson` accepts a null `error` (the Kotlin side
  passes the library's error string, which may be null; `as String` threw and the load hung); the loaded /
  imported / failed subscriptions get an `onError`, so an event that cannot be decoded ends the load with an
  error instead of an uncaught one (hand edit of `mesh_network_event.g.dart`).
- `Provisioner.fromJson` (review_lumflux B3): a provisioner without a unicast address (absent in the Gson JSON)
  reads as address 0 (unassigned) instead of throwing - it broke the whole `MeshNetwork.provisioners` list
  (hand edit of `provisioner.g.dart`).
- `BleMeshManager.refreshDeviceCache()` returns `Future<bool>` (review_lumflux B2): true = cleared; false = not
  Android, no device, or the device was not connected any more (logged; it returned silently, so callers that
  disconnected first believed the cache was cleared). Other errors are rethrown as before. Helper
  `clearGattCacheOf` (visible for testing).
- Provisioning (review_lumflux A7): a failed or cancelled run no longer calls `BleScanner.dispose()`, which closed
  the singleton's `onScanErrorStream` for good.
- Provisioning (review_lumflux B6): after Provisioning Complete, `cleanProvisioningData` / `refreshDeviceCache` /
  `disconnect` are each tried on their own and only logged - an error there reported a provisioned node as
  "Provisioning failed".

## 0.13.0+kipl2 (Agragamee Technologies, 17-Oct-2026)
KIPL additions for Lumflux Swift 1.2.0 (TRF-02 Input Node, mesh scenes; Input_Node_Design.md section 5).
Android Kotlin + Dart + vendored Android-nRF-Mesh-Library; the Swift side is unchanged (iOS has none of this).
- New method `sendSigModelMessage {address, opcode, parameters, keyIndex}` = any SIG model message with app-built
  parameters (new library class `KiplSigModelMessage`; opcodes 0x00..0x7E and 0x8000..0x83FF; errors NO_APP_KEY,
  BAD_OPCODE). Dart: `KiplMeshCommands.sigSend` and typed Scene Get / Register Get / Store / Recall / Delete
  (acknowledged and unacknowledged, TID, transition, delay) and Sensor Get / Descriptor Get / Cadence Get / Cadence
  Set / Settings Get; `KiplSigOpcodes`.
- New event `onSigModelStatus {source, destination, opcode, parameters}` for Scene Status, Scene Register Status and
  every Sensor status (Dart `KiplSigStatus`, `onSigStatus`). They were only logged before.
- `onConfigModelSubscriptionStatus` + `statusCode` (Dart `KiplSubscriptionStatus`, `onSubscriptionStatus`);
  `KiplMeshCommands.modelSubscriptionAdd` (fire-only, no hidden firstWhere).
- `sendConfigModelSubscriptionAdd` / `sendConfigModelPublicationSet`: error NOT_FOUND for an element no node owns
  (was a NullPointerException).
- Library patches (marked "KIPL 0.13.0+kipl2"): Scene Register Status always passed up (the Register Get answer was
  dropped); Scene / Sensor statuses the library cannot parse go up raw (`KiplSigStatusMessage`) instead of being
  lost; `SensorStatus` Marshalled Sensor Data format B fixed (zero-based length, property id byte order).

## 0.13.0+kipl1 (Agragamee Technologies, 15-Oct-2026)
KIPL fork for Lumflux Swift 1.1.0 (Touchmatik 2M V0.6.0, design contract C-11). Android Kotlin + Dart only;
the Swift side is unchanged (iOS is not a V0.6.0 target). The DooZ Android-nRF-Mesh-Library is unchanged.
- Dart `MeshManagerApi.rawEvents`: every native event map, unparsed (broadcast).
- New `KiplMeshCommands` (`lib/src/kipl/kipl_mesh_commands.dart`, exported): typed status events with status
  codes (`KiplModelAppStatus`, `KiplAppKeyStatus`, `KiplPublicationStatus`, `KiplNodeResetStatus`,
  `KiplVendorMessage`), fire-only sends, `compositionHeader`, `rawElements` and `waitFor` (subscribe before
  sending). Publication Set uses explicit C-10.1 values (the old default `publicationResolution: 100` is not
  a 2-bit code).
- New method `sendVendorModelMessage {address, companyId, modelId, opcode, parameters, acknowledged, keyIndex}`
  (VendorModelMessageAcked / Unacked).
- New event `onVendorModelMessage {source, destination (-1 unknown), accessPayload}` from both library paths:
  `VendorModelMessageStatus` and `onUnknownPduReceived` (vendor opcodes only). Both were dropped before.
- `onConfigModelAppStatus` + `source`, `statusCode`, `isSuccessful`; `onConfigAppKeyStatus` + `statusCode`,
  `appKeyIndex`; `onConfigModelPublicationStatus` + `source`, `statusCode`. A failed bind no longer looks
  like a success.
- Node channel: `compositionHeader` -> `{cid, pid, vid, crpl, elementCount}`; the `elements` model maps gain
  `publishAddress` (0 = none); `elementAt` answers notImplemented (it never answered, so a call hung).
- `deprovision` replies exactly once: true (Node Reset sent), false (send failed), error NOT_FOUND.
  It replied twice before ("Reply already submitted").
- `provisioning(..., reconnectAndConfigure: false, timeout:)`: returns right after Provisioning Complete;
  one overall guard (default 90 s with the reconnect, 60 s without) ending in
  `NrfMeshProvisioningException(timeout)`. The flow disposes only the callbacks it created and clears
  `BleMeshManager.callbacks` only while it still holds them; `cancelProvisioning` disposes only provisioning
  callbacks and ends a running provisioning at once with `NrfMeshProvisioningException(unknown, 'cancelled')`.
- `BleMeshManager`: the notification listener tolerates `callbacks == null` (it threw a null-check error).
- `BleMeshManager.sendPduOrThrow` (16-Oct-2026, review R4): like `sendPdu`, but a write that still fails after
  the retries throws, so the app's PDU queue counts it. `sendPdu` keeps the DooZ behaviour (logged and
  skipped). Neither throws any more when the callbacks were released after a write that worked.
- `BleManager.connect` (16-Oct-2026): its timeout timer completes and cancels only its own connect. A connect
  abandoned by `disconnect()` failed the NEXT connect with a TimeoutException when its timer fired, and never
  returned itself; now it ends with that TimeoutException.
- Not added (design review P1): any Proxy Configuration / proxy-filter method.

## 0.13.0
- Use of Nordic Semiconductor's Android SDK v3.2.4
- Use of Nordic Semiconductor's iOS SDK v3.2.0 (iOS 12.0 required as a result)
- Upgraded Gradle version and dependencies
- Upgraded Dart dependencies
- Now need Flutter 3.0 to use plugin
- Updated example app to request needed permissions
- Updated README.md to explain how to install plugin
## 0.12.0

- Use of Nordic Semiconductor's Android SDK v3.2.1
- Upgraded Gradle version and dependencies
- Upgraded Dart dependencies

## 0.11.0

- Use of Nordic Semiconductor's Android SDK v3.1.8
- Updated example app
- Updated readme

## 0.10.1

- fix pubspec issue seen by `flutter pub publish --dry-run`

## 0.10.0

First open source release ! :rocket:

- add missing documentation
- remove unused API and dependency
- refresh `example/`, `ios/` and `android/` folders to be up to date with the latest Flutter version (2.10.3)

## 0.9.1

- revert app's manifest changes

## 0.9.0

- compile against Android 12 (API 31) and update BLE permissions in app's manifest

## 0.8.0

- Add DooZ scenario protocol V2 messages. `DoozEpochSet` and `DoozEpochStatus` are tested on both platforms, whereas `DoozScenarioSet` and `DoozScenarioStatus` are added in Android version but not used for now (prepare for next release)
- Expose `ConfigModelPublicationGet` msg
- Use of Nordic's Android SDK v3.1.7
- Use of Nordic's iOS SDK v3.1.5

## 0.7.0

- added getter for `BleStatus`
- provisioning events now pass the target BLE device data
- workflow `on_pr.yml` now forces Flutter version to 2.5.3

## 0.6.0

- fix bug in adding a provisioner on iOS device
- expose ConfigBeacon API
- negociate MTU before enabling notifications (Fix bug on Android where Secure Network Beacons were truncated)
- Ignore timing criterias to accept an incoming Secure Network Beacon (useful when network has just been loaded from its JSON representation in which the IV Index last transition date is not stored)
- `searchForSpecificNode` will now return a result if the given String matches the device's id **or** name

## 0.5.0

- expose some of the API needed to execute a Key Refresh Procedure on Android using [this](https://github.com/NordicSemiconductor/Android-nRF-Mesh-Library/pull/381) Pull Request as reference
- allow to choose the name of a provisioner when asking to create one using `IMeshNetwork.addProvisioner` method (defaults to `'DooZ Mesh Provisioner'`)

## 0.4.0

- added a new scanning method where a user may choose the BLE services to look for
- implement a whitelist parameter in BleManager.connect method. Useful when using iOS device and consumer know in advance which MAC addresses belong to the loaded **DooZ** mesh network
- added new error codes for BleManagerFailureCode related to the DooZ custom BLE service
- migrate Gradle build script artifacts repository from`jcenter()` to `mavenCentral()`
- fix `GetV2MagicLevelArguments` `correlation` parameter data type

## 0.3.0

- now use flutter_reactive_ble v4.0.1
- added iOS support
- added new error code for BleManagerFailureCode enum for the case where we get a disconnection event before device is ready for communication
- added handler for UndeliverableException to avoid app crashes if a BLE event occurs without any attached listener
- during provisioning process, connection auto retry now handles one more case which is when we fail to work with BLE charac notifications
- minimum iOS version is now 11.0
- work on reading DooZ custom BLE characteristic so we can read MAC even on iOS

## 0.2.1

- fix Completer error if error occurs during gatt data out stream subscription
- add more error codes for provisioning failure + update docs
- fix unhandled disconnection event during provisioning
- fix bug in disconnection event handlers

## 0.2.0

- Work on error handling for BleManager and BleMeshManager. Implement two ways to handle errors for the consumer : either by asynchronous errors, or with dedicated StreamControllers that, if defined, would propagate any error