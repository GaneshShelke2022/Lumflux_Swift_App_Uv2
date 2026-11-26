# Phase 3: Autonomous Schedule System Verification & Testing Guide

This document provides a comprehensive end-to-end verification and testing guide for Phase 3 (Flutter App Scheduling feature) integrated with Phase 2 (ESP32-C3 Master Node Autonomous Scheduler).

---

## 1. System Architecture Overview

```
 +------------------------+              BLE Mesh (Proxy)
 |                        |    Vendor Model 0x02E50001
 |   Flutter Mobile App   | <===============================> +---------------------------+
 | (Touchmatik / Lumflux) |    OpBEGIN / OpACTIONS / OpCOMMIT |     ESP32-C3 MASTER       |
 |                        |    OpENABLE / OpDELETE / OpRUN    |  (Autonomous Scheduler)   |
 +------------------------+                                   +-------------+-------------+
                                                                            |
                                            +-------------------------------+-------------------------------+
                                            | Wi-Fi (NTP)                                                   | BLE Mesh Generic OnOff
                                            v                                                               v
                                   +-----------------+                                           +---------------------+
                                   | NTP Time Server |                                           | Provisioned Mesh    |
                                   |  (IST, UTC+5:30)|                                           | Nodes (Lamps/Sw.)   |
                                   +-----------------+                                           +---------------------+
```

- **ESP32-C3 Master Node**: Stores up to 16 schedules in non-volatile flash (NVS). Runs internal scheduler tick every second. Calibrates internal clock with NTP (IST, UTC+5:30) via Wi-Fi. Controls its own local relays and transmits Generic OnOff Set commands to remote mesh nodes autonomously without requiring the mobile phone.
- **Flutter Mobile App**: Connects to the master node via BLE Mesh Vendor Model (`Company ID: 0x02E5`, `Model ID: 0x0001`). Creates, lists, edits, enables/disables, test-runs, and deletes schedules.

---

## 2. Firmware Prerequisites & Flashing

1. Build and flash the Phase 2 firmware to your ESP32-C3 Master Node:
   ```bash
   cd ble_mesh_node
   idf.py build
   idf.py -p /dev/ttyUSB0 flash monitor
   ```
2. Verify boot logs:
   - Device role identified as **MASTER**.
   - Vendor server model `0x02E50001` registered on Element 0.
   - Timezone configured as `IST-5:30`.
   - Scheduler initialized with free slots.

---

## 3. Wi-Fi NTP Time Synchronization

For schedules to execute automatically, the Master Node must synchronize its clock with NTP:
1. Trigger Wi-Fi provisioning mode on the master node (flip Switch #1 5 times within 10 seconds, or enable `CONFIG_WIFI_PROV_FORCE_START=y`).
2. Connect phone to the AP `lumflux_device` (or use Web GUI at `http://192.168.4.1`).
3. Submit home/office 2.4 GHz Wi-Fi credentials.
4. Verify master node serial log output:
   ```
   I (xxxx) wifi_prov: Wi-Fi STA connected, obtaining IP...
   I (xxxx) wifi_prov: IP obtained: 192.168.1.xxx
   I (xxxx) ntp_sync: SNTP time sync completed: 2026-11-06 17:30:00 IST
   ```

---

## 4. End-to-End Flutter App Test Plan

### Test Case 1: Master Node Discovery & Empty State
1. Launch the Flutter app on Android/iOS.
2. Ensure the Master Node is provisioned into the mesh network.
3. Open the **Schedules** bottom navigation tab.
4. **Expected Results**:
   - Title "Schedules" and subtitle "Automated timers & schedules" display cleanly.
   - If no schedules exist, the empty state displays:
     - Clock badge icon.
     - "No schedules configured".
     - "Automated schedules stored on the master node will appear here."
     - Orange **Create Schedule** action button.
   - If mesh proxy is disconnected: Red banner displays "Mesh Proxy Disconnected".
   - If master time is not yet NTP-synced: Blue banner displays "Master Time Not Synchronized" with a "Check Time" action.

---

### Test Case 2: Create a Schedule (Atomic 3-Step Upload)
1. Tap the **"+"** button on the AppBar or **Create Schedule** on the empty state.
2. The **Create Schedule** screen opens:
   - **Schedule Name**: Enter "Porch Lights" (enforces max 16 characters).
   - **Execution Time**: Tap the row. The Cupertino wheel picker sheet appears:
     - Rotate hours/minutes (e.g. `06:30 PM`).
     - Tap **Confirm**.
     - Verify time reflects `06:30 PM` and caption confirms India Standard Time (IST, UTC+5:30).
   - **Repeat**: Tap the row. The recurrence screen appears:
     - Select **Mon - Fri** (or **Every day**, **Once only**, or **Custom**).
     - Verify summary updates accordingly.
   - **Target Devices**:
     - Tap the **"+"** button on the AppBar to add a board.
     - Select boards from the bottom sheet.
     - Toggle devices to include in the schedule.
     - Change target state via the **ON / OFF** dropdown.
     - Note that fan and curtain devices display "Not supported in schedules yet" and cannot be checked.
     - Verify the counter displays `X / 8 actions`. Attempting to add >8 displays a warning.
3. Tap **Save Schedule**:
   - The app computes standard IEEE 802.3 CRC32 over the binary payload.
   - Sends `OP_BEGIN` (29 bytes) -> receives `STATUS (0x00)`.
   - Sends `OP_ACTIONS` chunk(s) -> receives `STATUS (0x00)`.
   - Sends `OP_COMMIT` (5 bytes) with CRC32 -> receives `STATUS (0x00)`.
   - Green feedback modal displays: `"Great! Schedule saved on the master node."`
   - Screen closes and returns to the Schedules list.

---

### Test Case 3: Read-back & Schedule Card Verification
1. On the Schedules list page:
   - The newly created schedule card appears:
     - Clock badge icon.
     - Title: "Porch Lights".
     - Recurrence summary: "6:30 PM · Mon - Fri".
     - Device count: "2 Devices".
     - Active toggle switch (default: ON).
     - Three-dot popup menu.
2. Pull-to-refresh:
   - Swipe down on the list.
   - The app sends `OP_TIME_GET` and `OP_LIST` to read back all schedules from the master node NVS.

---

### Test Case 4: Test Run ("Run Now")
1. On the schedule card, tap the three-dot popup menu (`⋮`).
2. Select **Test Run Now**:
   - The app sends `OP_RUN_NOW (0xC9)` with the Schedule ID to the master node.
   - Master node immediately triggers the Generic OnOff commands for all actions in this schedule.
   - Verify that the target lamps switch to their configured ON/OFF states instantly.
   - Feedback modal displays: `"Test Triggered: Schedule actions executed on the master node."`

---

### Test Case 5: Pause / Resume Toggle
1. On the schedule card, toggle the switch to OFF (paused):
   - App sends `OP_ENABLE (0xC5)` with `enabled = 0`.
   - Toast displays: `"Schedule paused"`.
   - Card icon dims to gray and caption updates to secondary color.
2. Toggle the switch to ON (active):
   - App sends `OP_ENABLE (0xC5)` with `enabled = 1`.
   - Toast displays: `"Schedule enabled"`.
   - Card icon highlights in orange.

---

### Test Case 6: Edit Schedule
1. On the schedule card, tap the three-dot popup menu (`⋮`) and select **Edit**.
2. Modify the schedule:
   - Update execution time to `07:15 PM`.
   - Toggle one device state from ON to OFF.
3. Tap **Update Schedule**:
   - App transmits updated schedule with `schedule_id = <existing ID>`.
   - Master node replaces previous schedule in NVS.
   - Modal displays `"Great! Schedule updated on the master node."`
   - Schedules list reflects updated time `7:15 PM`.

---

### Test Case 7: Autonomous Master Node Execution (Phone Disconnected)
1. Create a schedule set to trigger **2 minutes** from current IST time.
2. **Turn off Bluetooth on your phone or close the Flutter app completely**.
3. Watch the master node serial monitor and target lights:
   - At the exact scheduled minute, the master node logs:
     ```
     I (xxxx) scheduler: Schedule #1 'Porch Lights' triggered (IST 18:32)
     I (xxxx) scheduler: Executing action 1/2: Dest 0x0010 -> ON
     I (xxxx) scheduler: Executing action 2/2: Dest 0x0012 -> OFF
     ```
   - Target lights switch automatically without any mobile phone connection!

---

### Test Case 8: Delete Schedule
1. Open the three-dot menu on the schedule card and tap **Delete** (or tap **Delete Schedule** in the editor).
2. Confirmation dialog appears: `"Delete Schedule? Are you sure you want to delete 'Porch Lights'?"`
3. Tap **Delete**:
   - App sends `OP_DELETE (0xC4)` with Schedule ID.
   - Master frees the slot in NVS and updates active mask.
   - Toast displays: `"Schedule deleted"`.
   - Schedule card is removed from the UI.

---

## 5. Automated Tests Execution

To run all automated protocol, UI widget, and screen integration tests in Flutter:

```bash
# Run wire protocol codec & CRC32 tests (10 tests)
flutter test test/schedule_protocol_test.dart

# Run Cupertino time picker & repeat recurrence tests (4 tests)
flutter test test/schedule_ui_widgets_test.dart

# Run Schedules list & editor screen tests (4 tests)
flutter test test/schedule_screens_test.dart

# Run complete Flutter analyzer check (0 warnings, 0 errors)
flutter analyze
```

---

## 6. Error & Status Code Reference

| Status Code | Name | Meaning | App Behavior |
|---|---|---|---|
| `0x00` | `OK` | Success | Operation confirmed |
| `0x01` | `ERR_BAD_VERSION` | Protocol version != 1 | Shows protocol incompatibility error |
| `0x02` | `ERR_BAD_RANGE` | Invalid hour/min/month | Highlights invalid time selection |
| `0x03` | `ERR_TOO_MANY_ACTIONS` | Actions > 8 | Prompts user to deselect devices |
| `0x04` | `ERR_STORAGE_FULL` | 16 schedules already in NVS | Displays "Memory full. Delete a schedule first." |
| `0x05` | `ERR_CRC_MISMATCH` | CRC32 mismatch on COMMIT | Re-attempts upload sequence |
| `0x06` | `ERR_BUSY` | Master node handling flash write | Retries with backoff |
| `0x07` | `ERR_UNKNOWN_ID` | Schedule ID not in NVS | Refreshes schedule list |
| `0x08` | `WARN_TIME_NOT_SYNCED` | Saved, but NTP not synced | Shows sync warning banner |
| `0x09` | `ERR_DUPLICATE_TARGET` | Same element targeted twice | Prevents multiple actions on same lamp |
| `0x0A` | `ERR_STAGING_TIMEOUT` | Upload timed out (>10s) | Re-initiates upload |
