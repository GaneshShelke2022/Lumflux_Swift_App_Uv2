// app_version.dart - Lumflux Swift 1.10.0 (Agragamee, Oct-2026): the one place the version is written in
// code. pubspec.yaml carries the same version (1.10.0+12); test/app_version_test.dart keeps the two equal.
// The About line is the text of contract C-0, extended in 1.2.0 by the TRF-02 Input Node, in 1.4.0 by the
// panel firmware of the room link (V080_design.md C-80.7), in 1.5.0 by that of the KTH key card and the
// corridor lock (V090_design.md C-90.9) and in 1.6.0 by the AD IO Module (ADIO_V020_design.md section 3).
// 1.7.0 = Keetronics' approved V2 look (their GUI on 1.4.0) with the KTH (1.5.0) and AD IO (1.6.0) logic in it:
// one app for the 2M / 4M / 6M / 8M, the KTH and the AD IO Module. No new firmware message.
// 1.8.0 (29-Oct-2026) = the GreatWhite release (GWE_V093_design.md L-93.1 .. L-93.7): the scene toggle, the AD IO in the
// room (two-way switch, door contact, balcony door), one lamp from keys on several boards, the room's services and
// master - for TPF01-ESP-PANEL 0.9.3 and TRF02-ESP-IO 0.4.0 (older firmware keeps the 1.7.0 behaviour).
// 1.9.0 (30-Oct-2026, site fixes) = the app side of the site's six defects (GWE_V094_site_design.md L-1 .. L-10): no
// weather jank, sooner command verdicts, fewer phone PDUs (Publish Retransmit 0 and its upgrade, the page STATES GET),
// the remembered proxy, the master as a room-wide toggle with its hold (DP 0x0205 bit 1, TPF01-ESP-PANEL 0.9.4), key-only
// tiles that show a panel out of step, the AD IO page's 15 s poll - for TPF01-ESP-PANEL 0.9.4 / TRF02-ESP-IO 0.4.1.
// 1.10.0 (30-Oct-2026) = Keetronics' own changes to 1.7.0+9 (their popups, Home cards, Quick Actions with the
// curtains, per-board All ON / OFF, the curtain page, the scene editor) kept in their look, their bugs fixed, with
// every 1.8.0 / 1.9.0 feature in it. No new firmware message: the same boards as 1.9.0.
const String kAppName = 'Lumflux Swift';
const String kAppVersion = '1.10.0';
const int kAppBuild = 12;
const String kAppAbout = 'Lumflux Swift 1.10.0 (build 12) - mesh layout 1 - for TPF01-ESP-PANEL 0.6.0 and later '
    '(room link and identify: 0.8.0; KTH key card and corridor lock: 0.9.0; master lights and door wait: 0.9.3; the '
    'master\'s hold and the site fixes: 0.9.4), TRF02-ESP-INPUT 0.1.0 (input node protocol 1) and TRF02-ESP-IO 0.2.0 '
    'and later (AD IO Module: identify, rules on digital inputs; room link, two-way switch, door and balcony: 0.4.0)';
