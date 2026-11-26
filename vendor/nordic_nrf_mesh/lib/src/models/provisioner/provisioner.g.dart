// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'provisioner.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

// KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, review_lumflux B3): a provisioner without a unicast address (allowed
// by the Mesh CDB; e.g. an imported nRF Mesh network) has no 'provisionerAddress' in the Kotlin JSON (Gson leaves
// the null Integer out). `as int` threw, and with it the whole `provisioners` list. It reads as 0 now (0x0000 =
// the unassigned address): such a provisioner cannot send. Edited by hand (not regenerated).
_$_Provisioner _$_$_ProvisionerFromJson(Map<String, dynamic> json) {
  return _$_Provisioner(
    json['provisionerName'] as String,
    json['provisionerUuid'] as String,
    json['globalTtl'] as int,
    json['provisionerAddress'] as int? ?? 0,
    (json['allocatedUnicastRanges'] as List<dynamic>)
        .map((e) => AllocatedUnicastRange.fromJson(e as Map<String, dynamic>))
        .toList(),
    (json['allocatedGroupRanges'] as List<dynamic>)
        .map((e) => AllocatedGroupRange.fromJson(e as Map<String, dynamic>))
        .toList(),
    (json['allocatedSceneRanges'] as List<dynamic>)
        .map((e) => AllocatedSceneRange.fromJson(e as Map<String, dynamic>))
        .toList(),
    json['lastSelected'] as bool,
  );
}

Map<String, dynamic> _$_$_ProvisionerToJson(_$_Provisioner instance) => <String, dynamic>{
      'provisionerName': instance.provisionerName,
      'provisionerUuid': instance.provisionerUuid,
      'globalTtl': instance.globalTtl,
      'provisionerAddress': instance.provisionerAddress,
      'allocatedUnicastRanges': instance.allocatedUnicastRanges,
      'allocatedGroupRanges': instance.allocatedGroupRanges,
      'allocatedSceneRanges': instance.allocatedSceneRanges,
      'lastSelected': instance.lastSelected,
    };
