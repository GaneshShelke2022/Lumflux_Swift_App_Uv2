// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'mesh_network_event.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$_MeshNetworkEventData _$_$_MeshNetworkEventDataFromJson(Map<String, dynamic> json) {
  return _$_MeshNetworkEventData(
    json['id'] as String,
  );
}

Map<String, dynamic> _$_$_MeshNetworkEventDataToJson(_$_MeshNetworkEventData instance) => <String, dynamic>{
      'id': instance.id,
    };

// KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, review_lumflux A2): the Kotlin side sends onNetworkLoadFailed /
// onNetworkImportFailed with the library's error string, which may be null; `as String` threw inside the event
// map and the load never ended. Edited by hand (this plugin's generated files are not regenerated).
_$_MeshNetworkEventError _$_$_MeshNetworkEventErrorFromJson(Map<String, dynamic> json) {
  return _$_MeshNetworkEventError(
    json['error'] as String? ?? 'the mesh library gave no reason',
  );
}

Map<String, dynamic> _$_$_MeshNetworkEventErrorToJson(_$_MeshNetworkEventError instance) => <String, dynamic>{
      'error': instance.error,
    };
