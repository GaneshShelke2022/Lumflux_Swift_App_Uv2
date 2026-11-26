// device_tile.dart - Lumflux Swift 1.1.0 (V0.6.0): one device tile (design 4.4 "Controls per device
// type").
//
//   Lamp / DND / MMR / Laundry / Scene   switch
//   Fan with Level                       switch (if the node accepts ON) + slider 0..4 (Off/1/2/3/4)
//   Dimmer with Level                    switch + slider 0..10
//   Thermostat                           switch + slider 16..32 deg C
//   Curtain                              Open / Stop / Close -> Level 32767 / 0 / -32768
//   Lone value (OnOff without ON)        off-only switch ("use the slider")
//
// The tile shows the truth the node reported plus the target of a command still running (D5).
// Sliders send on release only (onChangeEnd); the engine coalesces them. The widget only reports
// what the user did ([onToggle], [onValue], [onRename]); the caller sends it.
// 1.3.0 (P7, Keetronics' 17-Oct delivery D7): the device icon cross-fades and grows 0.9 -> 1.0 in 250 ms when
// lamp.displayOn changes (once when the command's target shows, again only if the node refuses it); none under
// reduced motion. Controls and states are unchanged.
// 1.4.0 (V080_design.md C-80.4): an optional [DeviceTile.badge] after the label - the room view's link badge on a
// key-only device (no relay on this node: the room link serves it). Without a badge the tile is unchanged.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-8): the icon's cross-fade takes 120 ms (was 250 ms).
// 1.10.0 (30-Oct-2026): the Level slider is public ([DeviceLevelSlider]) - the board page puts it under a dimmer's /
// thermostat's cell (the Keetronics 1.7.0+9 copy had dropped the module tiles there, and with them the level).

import 'package:flutter/material.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../mesh/kipl_level_map.dart';
import '../../theme/app_theme.dart';
import 'icon_badge.dart';
import 'lamp_icon_widget.dart';

/// P7: the icon's cross-fade when the tile's state changes. 1.9.0 (L-8): 120 ms (was 250 ms) - the change reads at once.
const Duration kTileIconSwitch = Duration(milliseconds: 120);

class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.lamp,
    this.enabled = true,
    this.onToggle,
    this.onValue,
    this.onRename,
    this.badge,
  });

  final LampElement lamp;

  /// 1.4.0: shown after the label (the link badge of a key-only device); null = none.
  final Widget? badge;

  /// False while there is no proxy link: the controls are shown, but disabled.
  final bool enabled;

  /// The switch was moved.
  final ValueChanged<bool>? onToggle;

  /// A slider was released (raw value: fan 0..4, dimmer 0..10, thermostat 16..32) or a curtain
  /// button pressed (1 open, 0 stop, 2 close).
  final ValueChanged<int>? onValue;

  final VoidCallback? onRename;

  bool get _active => enabled && lamp.isReady;

  @override
  Widget build(BuildContext context) {
    final address = lamp.elementAddress;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIconBadge(
              isActive: lamp.displayOn,
              size: 44,
              backgroundColor: Colors.transparent,
              child: _animatedIcon(context),
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    lamp.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppColors.deepCharcoal),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 4),
                  badge!,
                ],
                if (onRename != null) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: onRename,
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.edit_outlined, size: 16, color: AppColors.mediumGray),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              lamp.statusLine,
              key: Key('tile-status-$address'),
              style: TextStyle(
                fontSize: 12,
                color: lamp.bindState == LampBindState.failed ? AppColors.dangerRed : AppColors.mediumGray,
              ),
            ),
            trailing: _trailing(),
            onLongPress: onRename,
          ),
          if (lamp.isReady && lamp.hasSlider)
            DeviceLevelSlider(
              key: Key('tile-slider-$address'),
              lamp: lamp,
              enabled: _active,
              onValue: onValue,
            ),
          if (lamp.isReady && lamp.hasCurtainButtons) _curtainButtons(address),
          if (lamp.isReady && lamp.offOnly && lamp.hasSwitch)
            const Padding(
              padding: EdgeInsets.only(left: 56, bottom: 4),
              child: Text(
                'This switch only turns it off: use the slider.',
                style: TextStyle(fontSize: 11, color: AppColors.mediumGray),
              ),
            ),
        ],
      ),
    );
  }

  /// P7: the icon follows lamp.displayOn with a cross-fade and a 0.9 -> 1.0 scale.
  Widget _animatedIcon(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return _icon();
    return AnimatedSwitcher(
      duration: kTileIconSwitch,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween<double>(begin: 0.9, end: 1.0).animate(animation), child: child),
      ),
      child: KeyedSubtree(key: ValueKey<bool>(lamp.displayOn), child: _icon()),
    );
  }

  Widget _icon() {
    switch (lamp.deviceType) {
      case kDevFan:
        return Icon(Icons.wind_power, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevDimmer:
        return Icon(Icons.light_mode, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevThermostat:
        return Icon(Icons.thermostat, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevCurtain:
        return Icon(lamp.curtainState == kCurtainClose ? Icons.curtains_closed : Icons.curtains,
            size: 22, color: AppColors.actionOrange);
      case kDevDoNotDisturb:
        return Icon(Icons.do_not_disturb_on, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevMakeMyRoom:
        return Icon(Icons.cleaning_services, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevLaundry:
        return Icon(Icons.local_laundry_service,
            size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      case kDevScene:
        return Icon(Icons.auto_awesome, size: 22, color: lamp.displayOn ? AppColors.actionOrange : AppColors.mediumGray);
      default:
        return LampIconWidget(isOn: lamp.displayOn, size: 24);
    }
  }

  Widget? _trailing() {
    switch (lamp.bindState) {
      case LampBindState.binding:
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.actionOrange),
        );
      case LampBindState.failed:
        return const Icon(Icons.error_outline, color: AppColors.dangerRed, size: 24);
      case LampBindState.ready:
        break;
    }
    if (!lamp.hasSwitch) return null;
    final on = lamp.displayOn;
    // a lone-value device: the switch can only turn it off
    final canMove = _active && onToggle != null && (!lamp.offOnly || on);
    return Switch(
      key: Key('tile-switch-${lamp.elementAddress}'),
      value: on,
      activeThumbColor: AppColors.actionOrange,
      activeTrackColor: AppColors.softShield,
      inactiveThumbColor: AppColors.mediumGray,
      inactiveTrackColor: const Color(0xFFEFE8DE),
      onChanged: canMove
          ? (v) {
              if (lamp.offOnly && v) return;
              onToggle!(v);
            }
          : null,
    );
  }

  Widget _curtainButtons(int address) {
    final state = lamp.curtainState;
    Widget button(String text, IconData icon, int command, String key) {
      final selected = state == command;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: OutlinedButton.icon(
            key: Key('tile-curtain-$key-$address'),
            onPressed: _active && onValue != null ? () => onValue!(command) : null,
            icon: Icon(icon, size: 18),
            label: Text(text),
            style: OutlinedButton.styleFrom(
              foregroundColor: selected ? AppColors.pureWhite : AppColors.deepCharcoal,
              backgroundColor: selected ? AppColors.actionOrange : null,
              side: const BorderSide(color: Color(0xFFEFE8DE)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 48, bottom: 6),
      child: Row(
        children: [
          button('Open', Icons.unfold_more, kCurtainOpen, 'open'),
          button('Stop', Icons.stop, kCurtainStop, 'stop'),
          button('Close', Icons.unfold_less, kCurtainClose, 'close'),
        ],
      ),
    );
  }
}

/// The Level slider of a fan, dimmer or thermostat: raw units, one division per step, sent on
/// release only. 1.10.0: [padding], [valueStyle] and [valueWidth] let a page put it in its own look (the board page).
class DeviceLevelSlider extends StatefulWidget {
  const DeviceLevelSlider({
    super.key,
    required this.lamp,
    required this.enabled,
    this.onValue,
    this.padding = const EdgeInsets.only(left: 40),
    this.valueStyle,
    this.valueWidth = 52,
  });

  final LampElement lamp;
  final bool enabled;
  final ValueChanged<int>? onValue;
  final EdgeInsetsGeometry padding;
  final TextStyle? valueStyle;
  final double valueWidth;

  @override
  State<DeviceLevelSlider> createState() => _DeviceLevelSliderState();
}

class _DeviceLevelSliderState extends State<DeviceLevelSlider> {
  double? _dragging;

  String _text(int v) {
    final lamp = widget.lamp;
    if (lamp.deviceType == kDevThermostat) return '$v °C';
    if (lamp.deviceType == kDevFan && v == lamp.levelMin) return 'Off';
    return '$v';
  }

  @override
  Widget build(BuildContext context) {
    final lamp = widget.lamp;
    final lo = lamp.levelMin;
    final hi = lamp.levelMax > lo ? lamp.levelMax : lo + 1;
    final shown = (_dragging ?? (lamp.displayValue ?? lo).toDouble()).clamp(lo.toDouble(), hi.toDouble());
    return Padding(
      padding: widget.padding,
      child: Row(
        children: [
          Expanded(
            child: Slider(
              value: shown,
              min: lo.toDouble(),
              max: hi.toDouble(),
              divisions: hi - lo,
              label: _text(shown.round()),
              activeColor: AppColors.actionOrange,
              inactiveColor: const Color(0xFFEFE8DE),
              onChanged: widget.enabled && widget.onValue != null ? (v) => setState(() => _dragging = v) : null,
              onChangeEnd: widget.enabled && widget.onValue != null
                  ? (v) {
                      setState(() => _dragging = null);
                      widget.onValue!(v.round());
                    }
                  : null,
            ),
          ),
          SizedBox(
            width: widget.valueWidth,
            child: Text(
              lamp.displayValue == null && _dragging == null ? '?' : _text(shown.round()),
              textAlign: TextAlign.end,
              maxLines: 1,
              style: widget.valueStyle ??
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.deepCharcoal),
            ),
          ),
        ],
      ),
    );
  }
}
