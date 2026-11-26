# Lumflux Swift — Flutter BLE Mesh Mobile Application

[![Platform: Flutter](https://img.shields.io/badge/Platform-Flutter%20%7C%20Dart-02569B.svg?logo=flutter)](https://flutter.dev)
[![Dart SDK: ^3.12.0](https://img.shields.io/badge/Dart-3.12.0-blue.svg?logo=dart)](https://dart.dev)
[![BLE Mesh: Nordic nRF Mesh](https://img.shields.io/badge/BLE%20Mesh-Nordic%20nRF%20v0.13.0-brightgreen.svg)](https://github.com/NordicSemiconductor/Android-nRF-Mesh-Library)
[![Version: 1.10.0+12](https://img.shields.io/badge/Version-1.10.0%2B12-orange.svg)](#)

**Lumflux Swift** is a production-grade smart home automation mobile application built with Flutter. It provisions, configures, and controls lighting, fans, motorized curtains, hotel hospitality nodes (Key-Tag Holders, corridor locks), and digital input modules over a decentralized **Bluetooth Low Energy (BLE) Mesh** network.

The app interfaces seamlessly with ESP32-C3 based switch boards and an autonomous **Master Node** that stores schedules in Non-Volatile Storage (NVS) and executes them independently over the mesh — without requiring cloud servers, home gateways, or active smartphone connections at runtime.

---

## Table of Contents

- [1. Overview and Feature List](#1-overview-and-feature-list)
  - [System Overview](#system-overview)
  - [Core Feature Set](#core-feature-set)
  - [Device Type Support](#device-type-support)
- [2. Screen Previews & Visual Placeholders](#2-screen-previews--visual-placeholders)
- [3. Application Architecture](#3-application-architecture)
  - [Architecture Layers (Mermaid)](#architecture-layers-mermaid)
  - [Folder Structure](#folder-structure)
  - [State Management & Provider Pipeline](#state-management--provider-pipeline)
  - [Key Services & Classes](#key-services--classes)
- [4. BLE Mesh Integration](#4-ble-mesh-integration)
  - [Mesh Stack & Libraries](#mesh-stack--libraries)
  - [Provisioning & GATT Proxy Workflow](#provisioning--gatt-proxy-workflow)
  - [Security, Keys & Address Allocation](#security-keys--address-allocation)
  - [Command Dispatch & Transmission Pipeline](#command-dispatch--transmission-pipeline)
  - [Master Node Discovery & Lazy Binding](#master-node-discovery--lazy-binding)
- [5. Autonomous Schedules Feature](#5-autonomous-schedules-feature)
  - [User Experience & Creation Flow](#user-experience--creation-flow)
  - [Wire Protocol & Chunked Upload Pipeline](#wire-protocol--chunked-upload-pipeline)
  - [Data Model & Validation Constraints](#data-model--validation-constraints)
  - [Time Synchronization & IST Handling](#time-synchronization--ist-handling)
  - [Local Cache & Optimistic UI Loading](#local-cache--optimistic-ui-loading)
- [6. Local Storage, Offline Resilience & Permissions](#6-local-storage-offline-resilience--permissions)
  - [Hive NoSQL Local Databases](#hive-nosql-local-databases)
  - [Runtime Mobile OS Permissions](#runtime-mobile-os-permissions)
- [7. Design System, Theming & Typography](#7-design-system-theming--typography)
  - [Brand Color Palette (Touchmatik)](#brand-color-palette-touchmatik)
  - [Typography (Segoe UI)](#typography-segoe-ui)
  - [Spacing, Radius & Motion Tokens](#spacing-radius--motion-tokens)
  - [Assets & Icon Catalog](#assets--icon-catalog)
- [8. Setup, Build and Installation](#8-setup-build-and-installation)
  - [Prerequisites](#prerequisites)
  - [Dependencies & Installation](#dependencies--installation)
  - [Running & Building Commands](#running--building-commands)
  - [Android & iOS Deployment Notes](#android--ios-deployment-notes)
  - [Companion Firmware Compatibility](#companion-firmware-compatibility)
- [9. Testing, Diagnostics and Troubleshooting](#9-testing-diagnostics-and-troubleshooting)
  - [Automated Unit & Widget Test Suites](#automated-unit--widget-test-suites)
  - [Manual End-to-End Verification Checklist](#manual-end-to-end-verification-checklist)
  - [Troubleshooting Common Issues](#troubleshooting-common-issues)
  - [Known Limitations](#known-limitations)
- [10. Contributing, License & Credits](#10-contributing-license--credits)
- [11. Unverified Items / TODO](#11-unverified-items--todo)

---

## 1. Overview and Feature List

### System Overview
Lumflux Swift eliminates reliance on centralized cloud IoT hubs or vulnerable local Wi-Fi bridges for home automation:
- Nodes communicate directly with each other using the **Bluetooth SIG Mesh standard**.
- The mobile phone connects to the network via a standard **GATT Proxy Node**, enabling full bidirectional control of every node across multi-hop relay links.
- For time-based automation, the app configures an on-mesh **ESP32-C3 Master Node** that connects to local Wi-Fi, synchronizes wall-clock time via NTP (IST, UTC+5:30), and executes schedules autonomously.

```
       +-------------------------------------------------------------+
       |                  Lumflux Swift Mobile App                   |
       |  (UI, State Management, Hive DB, Vendor Schedule Protocol)  |
       +-------------------------------------------------------------+
                                      |
                                      | BLE GATT Proxy Connection
                                      v
       +-------------------------------------------------------------+
       |                    Mesh GATT Proxy Node                     |
       +-------------------------------------------------------------+
               |                     |                     |
        Multi-hop Relay       Multi-hop Relay       Multi-hop Relay
               |                     |                     |
               v                     v                     v
     +-------------------+ +-------------------+ +-------------------+
     | 4-Channel Relays  | | Motorized Curtain | |  ESP32-C3 MASTER  |
     |  (Lamps & Fans)   | |  & Input Nodes    | | (NTP / Scheduler) |
     +-------------------+ +-------------------+ +-------------------+
                                                           |
                                                    Wi-Fi NTP (UTC+5:30)
                                                           v
                                                  [Home Wi-Fi Router]
```

### Core Feature Set
- **Radar Mesh Provisioning:** Interactive custom radar-sweep animation (`radar_painter.dart`) that detects unprovisioned BLE beacons (`PB-GATT` / `PB-ADV`), assigns unicast addresses, distributes NetKey/AppKey, and allows instant naming and room assignment.
- **Smart Reconnection & Proxy Link Caching:** Remembers the last successful GATT Proxy connection (`kLinkBoxName`) to reconnect in under 2 seconds upon app launch.
- **Home Dashboard:**
  - *Quick Actions:* One-tap master controls: **All ON**, **All OFF**, **Night Mood**, and **Party Mood**.
  - *Rooms Tabs:* Horizontal swipeable room tabs grouping nodes by living area.
  - *Favorites:* Quick-access tiles for frequently toggled switches.
  - *Bulk Node Control:* Dedicated Master ON and Master OFF bars per switchboard to switch all channels simultaneously.
- **Device Management & Controls:**
  - Individual switch cards with instant visual feedback and toggle animations.
  - Rename boards, configure element-to-relay assignments, and move boards between rooms.
  - Attention / Identify mode: Blinks the board status LEDs to physically locate a node.
- **Scenes (Phone & Mesh Scenes):**
  - *Phone Scenes:* Client-orchestrated presets that dispatch multi-node state changes sequentially.
  - *Mesh Scenes:* Bluetooth SIG standard Scene Server / Client models (`0x1200` / `0x1202`) stored directly inside node flash memory for instantaneous zero-latency activation across the mesh.
- **Autonomous Scheduling:**
  - Create, view, edit, enable/disable, and delete schedules.
  - Flexible repeat options: Once (calendar date), Daily, Weekdays, Weekends, and Custom Day Bitmask.
  - Multi-target selection: Combine lamps across different physical switchboards into a single schedule.
  - Test Run (`Run Now`): Test schedule execution immediately over the mesh without changing clock time.
- **Input Node Automation (TRF-02 / AD IO):**
  - Setup dry contact digital inputs, motion sensors, and two-way wall switches.
  - Configurable automation rules binding digital inputs to mesh group addresses.
- **Settings & Field Diagnostics:**
  - Node composition inspection, element unicast address mapping, and proxy signal strength (RSSI).
  - Built-in circular memory log buffer (`app_log.dart`) with one-tap export via system share sheet.
  - Master node Wi-Fi setup walkthrough.

### Device Type Support

| Device Category | Supported Models / Profiles | Features & Controls |
| :--- | :--- | :--- |
| **Lamps / Relays** | Touchmatik 2M / 4M / 6M / 8M Boards, 4-Relay Dual-MCU | Individual ON/OFF, Power-on state defaults, Relay health status |
| **Ceiling Fans** | Phase-cut / Multi-tap Fan Controllers | Power toggle, 4 or 5-speed stepped control, animated blade speed |
| **Curtains** | Motorized Curtains & Blinds | Open, Close, Stop, aperture percentage slider |
| **Key-Tag Holders (KTH)** | Hospitality Energy Management Nodes | Card insertion detection, room power gating, guest/master card modes |
| **Corridor Locks** | Hotel Door Lock & Wait Panels | Door wait indicator, do-not-disturb, corridor illumination trigger |
| **Input Nodes** | TRF-02 Input Nodes, AD IO Modules | Digital input scanning, dry contacts, PIR presence rules, 2-way links |

---

## 2. Screen Previews & Visual Placeholders

| Screen | Placeholder Path | Description |
| :--- | :--- | :--- |
| **Home Dashboard** | `docs/screenshots/home_screen.png` | Quick actions, rooms bar, favorites, and switchboard cards |
| **Device Details** | `docs/screenshots/device_detail.png` | Lamp tiles, fan speed stepper, curtain position controls |
| **Scene Management** | `docs/screenshots/scenes_screen.png` | Preset moods, scene activation, and mesh scene editor |
| **Autonomous Schedules** | `docs/screenshots/schedules_screen.png` | Schedule list, repeat pills, time status, and target builder |
| **Radar Scanner** | `docs/screenshots/provisioning_radar.png` | Real-time BLE radar sweep scanning for unprovisioned beacons |
| **Input Node Setup** | `docs/screenshots/input_node.png` | TRF-02 digital input channel mapping and automation rules |

*(Place screenshots in `docs/screenshots/` to display previews in documentation).*

---

## 3. Application Architecture

### Architecture Layers (Mermaid)

```mermaid
flowchart TD
    subgraph UI Layer [Views & Widgets - Material 3]
        ROOT["RootShell\n(Bottom Navigation)"]
        HOME["HomeScreen\n(Quick Actions, Rooms)"]
        DEVICE["DeviceDetailScreen\n(Lamps, Fans, Curtains)"]
        SCENE["ScenesScreen\n(Phone & Mesh Scenes)"]
        SCHED["SchedulesScreen\n(Schedule Editor)"]
        SCAN["BleScanProvisionScreen\n(Radar Scanner)"]
    end

    subgraph State Management [Provider / ChangeNotifier]
        M_CTRL["MeshController\nCentral Mesh Orchestrator"]
        S_REPO["ScheduleRepository\nMaster Node Schedule Sync"]
        SC_REPO["SceneRepository\nScene Storage & Activation"]
        IN_SRV["InputNodeService\nTRF-02 Digital Input Rules"]
        MS_SRV["MeshSceneService\nSIG Model 0x1200 Backend"]
    end

    subgraph Service Layer [Business Logic & Encoding]
        M_REQ["MeshRequests\nProtocol Message Formatter"]
        CMD_ENG["CommandEngine\nSIG Generic OnOff / Level"]
        SCHED_PROTO["ScheduleProtocol\nVendor Model 0x02E50001 Enc/Dec"]
        CRC["KiplCrc32\nIEEE 802.3 CRC32 Engine"]
        LOG["AppLog\nIn-Memory Diagnostic Ring Buffer"]
    end

    subgraph Hardware & Mesh Integration [Platform Layer]
        NRF_MESH["nordic_nrf_mesh Plugin\n(Native Android/iOS Library)"]
        BLE_LINK["MeshLink\nGATT Proxy & Beacon Management"]
        REACTIVE_BLE["flutter_reactive_ble\n(Mobile BLE Abstraction)"]
    end

    subgraph Local Database [Hive NoSQL Storage]
        HIVE_CFG[("kipl_node_cfg_v1\nNode & Room Config")]
        HIVE_LINK[("kipl_link_box\nLast Working Proxy")]
        HIVE_SCENE[("mesh_scenes\nLocal Scene Cache")]
        HIVE_INPUT[("input_nodes\nInput Rules Cache")]
    end

    UI Layer --> State Management
    State Management --> Service Layer
    Service Layer --> Hardware & Mesh Integration
    State Management --> Local Database
    Hardware & Mesh Integration <-->|BLE RF Packets| MESH_NODES["Physical BLE Mesh Nodes"]
```

### Folder Structure
```
Ble_Mesh_project/Mesh_Control_App/lib/
├── main.dart                          <-- Application entry point, Hive initialization, MultiProvider setup
├── app_version.dart                   <-- Version constants, build number, and brand metadata
├── controllers/
│   └── mesh_controller.dart          <-- Primary state coordinator for nodes, rooms, and proxy status
├── features/
│   └── schedules/
│       ├── schedule_protocol.dart     <-- Pure Dart wire codec, opcodes, CRC32, and models for Vendor 0x02E5
│       ├── schedule_repository.dart   <-- Master discovery, FIFO queue, chunked upload, and status polling
│       ├── edit_schedule_screen.dart  <-- Schedule create/edit interface with target selector
│       ├── schedule_repeat_screen.dart<-- Weekly/monthly repeat option selector
│       └── schedule_time_picker_sheet.dart <-- Wheel time selector styled for Touchmatik
├── mesh/
│   ├── command_engine.dart            <-- Dispatcher for SIG Generic OnOff, Level, and Scene messages
│   ├── mesh_link.dart                 <-- Proxy connection manager and auto-reconnect state machine
│   ├── mesh_requests.dart             <-- High-level async request/response wrapper over nRF Mesh
│   ├── node_configurator.dart         <-- Model subscription and publication configurator
│   ├── node_config_store.dart         <-- Hive abstraction for persistent board and element metadata
│   ├── kipl_crc32.dart                <-- Hardware-matching IEEE 802.3 CRC32 implementation
│   ├── kipl_hotel.dart                <-- Key-Tag Holder (KTH) and Corridor lock logic
│   └── input_node_service.dart        <-- TRF-02 input node channel logic and digital input rules
├── models/
│   ├── room_model.dart                <-- Room definition, custom icon, and board ID associations
│   ├── scene_model.dart               <-- Phone-orchestrated scene state descriptor
│   └── mesh_scene_model.dart          <-- Standard SIG mesh scene definition
├── services/
│   ├── app_log.dart                   <-- Circular memory log buffer capturing debugPrint & errors
│   ├── scene_activation_service.dart  <-- Sequenced scene execution pipeline
│   └── weather_service.dart           <-- Ambient weather integration for dashboard header
├── theme/
│   ├── app_theme.dart                 <-- Central ThemeData, color palette, radius, and elevation tokens
│   ├── home_styles.dart               <-- Home dashboard typography and spacing constants
│   ├── device_details_styles.dart     <-- Control cards, fan steppers, and switch styling
│   └── schedules_styles.dart          <-- Schedule cards, repeat badges, and time typography
├── views/
│   ├── root_shell.dart                <-- Bottom navigation bar shell (Home, Scenes, Schedules, Settings)
│   ├── home/                          <-- Home dashboard, room filter bars, and board tiles
│   ├── boards/                        <-- Device detail screens, fan controls, and node diagnostics
│   ├── scenes/                        <-- Scene management screens and mesh scene builder
│   ├── schedules/                     <-- Schedule list view and empty state illustration
│   ├── scanning/                      <-- BLE radar provisioning screen and setup wizard
│   ├── rooms/                         <-- Room manager, creation dialogs, and board re-assignment
│   └── settings/                      <-- Network status, log viewer, and firmware info
└── widgets/                           <-- Common feedback modals, confirmation dialogs, and toast cards
```

### State Management & Provider Pipeline
The app leverages `package:provider` with `ChangeNotifier` to maintain predictable, one-way data flow:
1. **`MeshController`** acts as the central hub:
   - Listens to Bluetooth hardware status and GATT connection state from `MeshLink`.
   - Loads and updates node configurations from `NodeConfigStore` (Hive).
   - Exposes observable lists: `provisionedNodes`, `rooms`, `favorites`.
2. **`ScheduleRepository`** manages time-based automations:
   - Listens to `MeshController` node updates.
   - Discovers the Master node dynamically and binds AppKeys lazily.
   - Serializes schedule writes through a dedicated FIFO execution queue.
3. **`SceneRepository` & `InputNodeService`** maintain specialized operational state for lighting moods and digital sensor automation.

### Key Services & Classes

| Class / Service | File Location | Responsibility |
| :--- | :--- | :--- |
| **`MeshController`** | `lib/controllers/mesh_controller.dart` | Connects/disconnects proxy, coordinates node additions/removals, maintains room mappings. |
| **`ScheduleRepository`**| `lib/features/schedules/schedule_repository.dart` | Discovers Master, coordinates 3-step chunked uploads, polls NTP status, manages local cache. |
| **`MeshLink`** | `lib/mesh/mesh_link.dart` | Manages BLE connection lifecycle, proxy filtering, and automated link reconnection. |
| **`MeshRequests`** | `lib/mesh/mesh_requests.dart` | Low-level wrapper executing composition queries, AppKey bindings, and vendor message transfers. |
| **`NodeConfigStore`** | `lib/mesh/node_config_store.dart` | Persists user-defined board names, switch labels, icon styles, and room assignments to Hive. |
| **`AppLog`** | `lib/services/app_log.dart` | Captures console logs, exceptions, and BLE packets into an in-memory exportable log buffer. |

---

## 4. BLE Mesh Integration

### Mesh Stack & Libraries
The application incorporates a customized, production-hardened fork of **`nordic_nrf_mesh` (v0.13.0)** vendored at `./vendor/nordic_nrf_mesh`:
- Includes native Java/Kotlin bindings for Android (`Android-nRF-Mesh-Library`).
- Includes native Objective-C/Swift bindings for iOS (`IOS-nRF-Mesh-Library`).
- Vendored `reactive_ble_mobile` override ensures clean Android 12+ BLE permission handling.

### Provisioning & GATT Proxy Workflow
1. **Unprovisioned Device Beacon Scan:** The app scans for BLE advertisements containing the Mesh Provisioning Service UUID (`0x1827`).
2. **GATT Link Establishment:** Connects to the selected device over PB-GATT.
3. **Provisioning:**
   - Exchanges public keys and ECDH shared secret.
   - Assigns a free 16-bit Unicast Address (e.g. `0x0005`).
   - Distributes the primary Network Key (`NetKey Index 0x0000`).
4. **Configuration & Composition Data Read:**
   - Reads SIG Composition Data Page 0 to discover elements, models, and company IDs.
   - Binds Application Key (`AppKey Index 0x0000`) to:
     - Generic OnOff Servers (`0x1000`) on Elements 0..3.
     - Custom Schedule Vendor Model (`0x02E50001`) on Element 0 (if present).
5. **Proxy Handover:** Node reboots its BLE radio and advertises the Mesh Proxy Service (`0x1828`). The app connects and establishes an encrypted proxy bearer.

### Security, Keys & Address Allocation
- **Cryptographic Isolation:** All AES-128 CCM network and application encryption is executed within native platform libraries. No real private keys or master tokens are hardcoded or exposed in Dart code.
- **Unicast Addressing Scheme:**
  - Addresses `0x0001` through `0x0004` are reserved for provisioner/phone endpoints.
  - Nodes receive consecutive unicast addresses corresponding to their element count:
    - *Example 4-Relay Board:* Element 0 = `0x0005`, Element 1 = `0x0006`, Element 2 = `0x0007`, Element 3 = `0x0008`.

### Command Dispatch & Transmission Pipeline
- **Manual Switching (App $\to$ Node):**
  Dispatches `Generic OnOff Set Unacknowledged` (or Acknowledged) via `CommandEngine`:
  - Rapid responsiveness: Unacknowledged sets are used for slider drags and bulk toggles.
  - Acknowledged sets are used for individual switch cards to guarantee UI state synchronization.
- **Group Addressing:**
  Quick Actions (`All ON`, `All OFF`) can publish to configured mesh group addresses (`0xC000`–`0xC0FF`), allowing entire rooms to switch concurrently within a single BLE packet transmission.

### Master Node Discovery & Lazy Binding
The app identifies which node on the mesh acts as the Master Gateway dynamically:
```dart
// Inspects provisioned nodes to find the node hosting Schedule Vendor Model (0x02E50001)
final comp = await loadNodeComposition(_requests, node.uuid);
if (comp.elements.first.vendorModels.contains(kScheduleVendorModelId)) {
  _masterNode = node;
  _masterUnicast = comp.elements.first.address;
}
```
- If the Master node has not yet had its Vendor Model bound to `AppKey 0`, `ScheduleRepository` performs **Lazy Binding** automatically upon first interaction before attempting schedule transfers.

---

## 5. Autonomous Schedules Feature

### User Experience & Creation Flow
1. **Entry:** Tap the **"+"** button on the Schedules tab.
2. **Name & Time:** Enter a human-readable title (up to 16 characters) and select the execution time via the Touchmatik scroll-wheel picker (`schedule_time_picker_sheet.dart`).
3. **Repeat Rules:** Choose between:
   - `Once`: Select a specific calendar date (auto-disables in NVS after firing).
   - `Daily`: Executes every 24 hours.
   - `Weekdays`: Monday through Friday.
   - `Weekends`: Saturday and Sunday.
   - `Custom`: Interactive weekday chips allowing any combination of Sunday–Saturday.
4. **Target Actions:** Add up to 8 targets. Select the board and individual lamp, and specify the desired target state (**ON** or **OFF**).
5. **Save & Upload:** The app verifies the payload, computes an IEEE 802.3 CRC32, and uploads the schedule to the Master node via the chunked wire protocol.

### Wire Protocol & Chunked Upload Pipeline
Schedules are transferred across BLE Mesh segments using a 3-phase chunked upload sequence:

```mermaid
sequenceDiagram
    autonumber
    participant App as Lumflux Swift App
    participant Master as ESP32-C3 Master (Element 0)
    participant Flash as Master NVS (lumflux_sched)

    App->>Master: 1. Opcode 0xC1: SCHED_VND_OP_BEGIN (Header: Time, Repeat, Action Count)
    Note over Master: Allocates RAM staging buffer (15s timeout)
    Master-->>App: 2. Opcode 0xCB: SCHED_VND_OP_STATUS (0x00 OK)

    App->>Master: 3. Opcode 0xC2: SCHED_VND_OP_ACTIONS (Chunk 0: Targets, States)
    Note over Master: Staged actions appended
    Master-->>App: 4. Opcode 0xCB: SCHED_VND_OP_STATUS (0x00 OK)

    App->>Master: 5. Opcode 0xC3: SCHED_VND_OP_COMMIT (Expected CRC32)
    Note over Master: Calculates CRC32 over 60 bytes & validates ranges
    Master->>Flash: Atomic write to NVS & update index bitmask
    Master-->>App: 6. Opcode 0xCB: SCHED_VND_OP_STATUS (0x00 OK / 0x08 WARN_SYNC)
```

### Data Model & Validation Constraints
The Dart data model (`schedule_protocol.dart`) strictly mirrors the ESP32-C3 firmware structure:

| Field | Range / Format | Description |
| :--- | :--- | :--- |
| **`id`** | `1` to `16` | Unique schedule identifier slot in Master NVS |
| **`version`** | Constant `1` | Wire protocol version |
| **`enabled`** | `1` (Active) / `0` (Disabled) | Controls whether the scheduler evaluates the entry |
| **`hour` / `minute`**| `0..23` / `0..59` | Execution time strictly in India Standard Time (IST) |
| **`repeat_type`** | `0` to `4` | `0`=Once, `1`=Daily, `2`=Weekdays, `3`=Weekends, `4`=Custom |
| **`repeat_days`** | 7-bit bitmask (`0x01`..`0x7F`)| Active days for Custom repeat (Bit 0=Sun ... Bit 6=Sat) |
| **`name`** | String (Max 16 chars) | Human-readable ASCII label null-padded in wire payload |
| **`action_count`** | `1` to `8` | Total number of targets controlled by this schedule |
| **`actions`** | Array of `sched_action_t` | Target Unicast Address, Action Kind (`1`=OnOff), Value (`0`/`1`)|
| **`crc32`** | `uint32` (Little-Endian) | Standard IEEE 802.3 checksum calculated over the 60-byte payload |

### Time Synchronization & IST Handling
- The Master Node evaluates time strictly in **India Standard Time (`IST-5:30`)**.
- The app polls master time status using `SCHED_VND_OP_TIME_GET` (`0xCA`):
  - Returns `timeValid` (`true` if NTP synced, `false` if uncalibrated).
  - Returns `lastSyncEpoch` (UTC timestamp) and `tzOffsetMinutes` ($+330$).
  - If the Master has not yet connected to Wi-Fi NTP, the app displays an amber warning banner:
    > *"Schedule saved to master, but master clock is not yet NTP-synchronized. It will run automatically once the master connects to Wi-Fi."*

### Local Cache & Optimistic UI Loading
- Schedules are cached locally so the Schedules screen opens instantaneously without waiting for multi-hop mesh queries.
- When connected to the mesh proxy, `ScheduleRepository` performs a fast background list query (`SCHED_VND_OP_LIST`), compares active schedule bitmasks, and reconciles differences transparently.

---

## 6. Local Storage, Offline Resilience & Permissions

### Hive NoSQL Local Databases
Lumflux Swift uses lightweight, high-performance **Hive** NoSQL storage:

| Hive Box Name | Schema / Model | Stored Information |
| :--- | :--- | :--- |
| **`kipl_node_cfg_v1`** | `Map<String, dynamic>` | User-assigned board names, relay labels, room IDs, and icon types |
| **`kipl_link_box`** | `Map<String, dynamic>` | Last working proxy node UUID and peripheral ID for fast reconnect |
| **`mesh_scenes`** | `MeshScene` | Locally cached SIG standard scene configurations |
| **`input_nodes`** | `InputNodeConfig` | TRF-02 input node channel configurations and rule bindings |

### Runtime Mobile OS Permissions

#### Android Requirements (`AndroidManifest.xml`)
| Permission Identifier | Min / Max SDK | Purpose |
| :--- | :---: | :--- |
| `android.permission.BLUETOOTH_SCAN` | Android 12+ (API 31+) | Discovers unprovisioned beacons and proxy nodes (`neverForLocation`) |
| `android.permission.BLUETOOTH_CONNECT`| Android 12+ (API 31+) | Connects to GATT Proxy and transfers mesh commands |
| `android.permission.BLUETOOTH` | Legacy (API $\le$ 30) | Legacy Bluetooth communications |
| `android.permission.BLUETOOTH_ADMIN` | Legacy (API $\le$ 30) | Legacy Bluetooth device discovery |
| `android.permission.ACCESS_FINE_LOCATION`| Android 6–11 (API 23–30)| Required by Android OS to deliver BLE advertisement packets |
| `android.permission.INTERNET` | All versions | Required for ambient dashboard weather and debug log sharing |

#### iOS Requirements (`Info.plist`)
| Info.plist Key | Purpose / Usage Description |
| :--- | :--- |
| `NSBluetoothAlwaysUsageDescription` | *"Lumflux Swift uses Bluetooth to add Touchmatik panels to your BLE Mesh network and to control them."* |
| `NSBluetoothPeripheralUsageDescription` | *"Lumflux Swift uses Bluetooth to add Touchmatik panels to your BLE Mesh network and to control them."* |

---

## 7. Design System, Theming & Typography

### Brand Color Palette (Touchmatik)
The UI follows the official **Touchmatik Brand Guidelines** encapsulated in `AppColors`:

```
+--------------------------------------------------------------------------------+
|  Primary Action       Headings / Titles    Background Base      Secondary Card |
|  [#F28C33]            [#434242]            [#FAF5EE]            [#FFFFFF]      |
|  AppColors.           AppColors.           AppColors.           AppColors.     |
|  actionOrange         deepCharcoal         comfortCream         pureWhite      |
+--------------------------------------------------------------------------------+
```

- **`actionOrange` (`#F28C33`):** Primary interactive elements, active switches, FAB, and slider thumbs.
- **`deepCharcoal` (`#434242`):** Primary typography, card titles, app bar headers.
- **`comfortCream` (`#FAF5EE`):** Warm surface scaffold background.
- **`softShield` (`#FAD1AF`):** Secondary container backgrounds and icon badge accents.
- **`mediumGray` (`#8E8E8E`):** Secondary captions, inactive tabs, disabled controls.
- **`pureWhite` (`#FFFFFF`):** Base card surfaces and modal sheets.
- **Semantic Status Colors:**
  - Success / Connected: `successGreen` (`#2ECC71`) on `statusConnectedBg` (`#E8F8F5`).
  - Disconnected / Danger: `dangerRed` (`#E74C3C`) on `statusDisconnectedBg` (`#FDE8E5`).
  - Warning / Unsynced: `warningOrange` (`#E67E22`) on `statusWarningBg` (`#FFF3E0`).

### Typography (Segoe UI)
Configured with custom TrueType fonts under `assets/fonts/`:
- **`Segoe UI Light` (Weight 300):** Ambient temperature displays and large clock displays.
- **`Segoe UI Regular` (Weight 400):** Body text, settings descriptions, dialog prompts.
- **`Segoe UI Semi-Bold` (Weight 600):** Section headers, room titles, button labels.
- **`Segoe UI Bold` (Weight 700):** App bar titles, brand headers, card primary labels.

### Spacing, Radius & Motion Tokens
- **Spacing Scale:** `spaceXS (4)`, `spaceSM (8)`, `spaceMD (12)`, `spaceLG (16)`, `spaceXL (20)`, `spaceXXL (24)`.
- **Corner Radii:** Cards use `radiusLG (16.0)`, dialogs use `radiusXL (18.0)`, action buttons use `radiusXXL (24.0)`.
- **Haptic & Visual Feedback:**
  - Switches use `pressDownDuration (90ms)` and `pressUpDuration (180ms)` with `Curves.easeOutBack`.
  - Radar sweep rotates smoothly over `radarSweepDuration (3500ms)`.

### Assets & Icon Catalog

| Asset Path | Format | Usage in Application |
| :--- | :---: | :--- |
| `assets/icons/brandlogo.png` | PNG | Touchmatik / Lumflux brand logo on splash and settings |
| `assets/icons/fev_icon.png` | PNG | Application launcher icon |
| `assets/icons/LampON.png` / `LampOFF.png` | PNG | Switch card illumination states |
| `assets/icons/FanIcon.png` / `fan_blades.png`| PNG | Stepped fan controller cards and animated rotor blades |
| `assets/icons/CurtainIcon.jpg` | JPG | Motorized curtain controller module |
| `assets/icons/board_panel.png` | PNG | Switchboard representation in room management |
| `assets/icons/All_on_icon.svg` / `All_off_icon.svg` | SVG | Quick Action master toggle buttons |
| `assets/icons/Night_mood.svg` / `Party_mood.svg` | SVG | Quick Action atmospheric scene triggers |

---

## 8. Setup, Build and Installation

### Prerequisites
- **Flutter SDK:** Version `3.24.x` or later (Dart SDK `^3.12.0`).
- **Android Studio / Xcode:**
  - Android: Gradle 8.x, Java 17, Android SDK API 34.
  - iOS: Xcode 15+, CocoaPods 1.14+.
- Physical Android or iOS device with **Bluetooth 4.2+ LE** hardware support (Simulators do not support BLE Mesh).

### Dependencies & Installation
Clone the repository and fetch dependencies:

```bash
# 1. Clone the Lumflux application repository
git clone https://github.com/GaneshShelke2022/Lumflux_Swift_App_Uv2.git
cd Lumflux_Swift_App_Uv2

# 2. Retrieve Flutter packages and vendored plugins
flutter pub get
```

### Running & Building Commands

```bash
# Run on a connected physical device in debug mode
flutter run

# Build release APK for Android
flutter build apk --release

# Build production App Bundle for Google Play Store
flutter build appbundle --release

# Build iOS application bundle
flutter build ipa --release
```

### Android & iOS Deployment Notes
- **Android:** Ensure Location Services (GPS) are turned ON on Android 10/11 devices during BLE scanning. On Android 12+, grant the "Nearby Devices" permission when prompted.
- **iOS:** Ensure Bluetooth is enabled under iOS Settings. The app requests authorization upon launching the Provisioning or Control screens.

### Companion Firmware Compatibility
- **Target Firmware Repository:** [ESP32-C3 Firmware Repo](file:///home/yogeshwar/Desktop/Ganesh/19sep26%20complete%20working/Ble_Mesh_projectv2/README.md) (`<firmware-repo-url>`).
- **Required ESP-IDF Version:** `v6.0.1`.
- **Protocol Compatibility:** Schedule Vendor Model `0x02E50001` Version 1.

---

## 9. Testing, Diagnostics and Troubleshooting

### Automated Unit & Widget Test Suites
The app includes over **70 automated test suites** verifying wire codecs, UI typography, and mock mesh transactions:

```bash
# Run all unit and widget tests
flutter test

# Run Schedule Protocol and CRC32 tests specifically
flutter test test/schedule_protocol_test.dart

# Run Schedule Screen UI integration tests
flutter test test/schedule_screens_test.dart

# Run BLE Mesh command engine tests
flutter test test/command_engine_test.dart
```

### Manual End-to-End Verification Checklist
Follow the structured test plan detailed in [TESTING.md](TESTING.md):
- [x] **Radar Scan:** Detect unprovisioned node beacon within 3 seconds of radar sweep.
- [x] **Provisioning:** Complete PB-GATT provisioning and verify primary unicast address allocation.
- [x] **Switch Control:** Toggle relay channels; confirm matching LED/relay click on physical board.
- [x] **Master Discovery:** Open Schedules screen; verify app discovers Master node and reads time status.
- [x] **Schedule Upload:** Create a test schedule; confirm 3-phase upload (`BEGIN` $\to$ `ACTIONS` $\to$ `COMMIT`) succeeds with `0x00 OK`.
- [x] **Run Now:** Trigger `Run Now` from schedule card; verify target relays switch immediately.
- [x] **Autonomous Execution:** Close mobile app completely; confirm Master node executes schedule at set time.

### Troubleshooting Common Issues

#### 1. Device Not Found During Radar Scan
- **Cause:** Node is already provisioned (Green LED is OFF) or advertising has timed out.
- **Fix:** If previously provisioned, perform an NVS erase on the node (`idf.py erase-flash`). Ensure Green LED is solid ON.

#### 2. Reconnecting Banner Stays Red / "Disconnected"
- **Cause:** Phone is out of Bluetooth range of the GATT Proxy node, or the proxy node lost power.
- **Fix:** Walk closer to any provisioned Lumflux node. The app will automatically discover and switch to an alternative proxy.

#### 3. Schedule Upload Returns "WARN_TIME_NOT_SYNCED"
- **Cause:** Schedule saved cleanly to Master NVS, but the Master node has not yet connected to Wi-Fi to sync with NTP.
- **Fix:** Trigger Wi-Fi setup on the Master node (flip Switch #1 5 times within 10 seconds), connect to `lumflux_device`, and enter router Wi-Fi credentials.

#### 4. Schedule Upload Returns "STORAGE_FULL"
- **Cause:** Master node memory limit reached (maximum 16 schedules).
- **Fix:** Delete unused or obsolete schedules from the Schedules list.

### Known Limitations
- The BLE Mesh network supports up to **16 concurrent schedules** stored on the Master node.
- Each schedule entry supports a maximum of **8 distinct target actions**.
- Smartphone proxy connects to one node at a time over BLE GATT (standard Bluetooth Mesh proxy architecture).

---

## 10. Contributing, License & Credits

### Version Compatibility Matrix

| Component | Repository / Artifact | Compatible Version |
| :--- | :--- | :--- |
| **Mobile App** | *This Repository* (`Lumflux_Swift_App_Uv2`) | **v1.10.0+12** |
| **Node Firmware** | [ESP32-C3 Firmware Repo](<firmware-repo-url>) | **v0.1 / v1.0** (ESP-IDF v6.0.1) |
| **Schedule Protocol** | `docs/schedule_protocol.md` | **Protocol Version 1** |
| **Holtek Co-Processor**| `retrofit_V2` | **BS86D12C v2 (8 MHz)** |


### Contributing Guidelines
1. Adhere to official Dart style guidelines and run `flutter analyze` prior to committing.
2. Maintain brand design integrity using tokens defined in `AppColors` and `AppTheme`.
3. Add unit test coverage in `test/` for any newly introduced mesh wire protocols or models.

### License & Credits
- **Lead Developer:** Ganesh Shelke
- **UI/UX & Hardware Review:** Keetronics Team & Bodas Sir
- **Proprietary Notice:** © Lumflux / Touchmatik. All rights reserved.

---

## 11. Unverified Items / TODO

- [ ] **TODO: confirm** minimum iOS deployment target version (iOS 13.0 vs iOS 14.0+).
- [ ] **TODO: confirm** production server endpoint for external weather API integration in dashboard header.
- [ ] **TODO: confirm** whether cloud backup/export of Hive node configurations (`kipl_node_cfg_v1`) is planned for upcoming releases.
