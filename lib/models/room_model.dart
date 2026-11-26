// room_model.dart - a room and the boards in it (by node UUID).
// 1.4.0 (V080_design.md C-80.5, C-80.7): a real room that holds a KIPL board has a mesh group, the room group - the
// group the boards' vendor DP model and Scene Server subscribe to (the room link). It is allocated from the
// provisioner's group range by the mesh library ("room:<id>") and kept with the room; Favorites never has one.

class RoomModel {
  final String id;
  String name;
  String? imagePath;
  List<String> boardUuids;
  DateTime createdAt;

  /// 1.4.0: the room group (0xC000..0xFEFF), null until the room holds a KIPL board (and always for Favorites).
  int? groupAddress;

  RoomModel({
    required this.id,
    required this.name,
    this.imagePath,
    List<String>? boardUuids,
    DateTime? createdAt,
    this.groupAddress,
  })  : boardUuids = boardUuids ?? [],
        createdAt = createdAt ?? DateTime.now();

  static String normalizeUuid(String uuid) => uuid.replaceAll('-', '').toLowerCase().trim();

  bool hasBoard(String uuid) {
    final clean = normalizeUuid(uuid);
    return boardUuids.any((u) => normalizeUuid(u) == clean);
  }

  void addBoard(String uuid) {
    if (!hasBoard(uuid)) {
      boardUuids.add(uuid);
    }
  }

  void removeBoard(String uuid) {
    final clean = normalizeUuid(uuid);
    boardUuids.removeWhere((u) => normalizeUuid(u) == clean);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'imagePath': imagePath,
      'boardUuids': boardUuids,
      'createdAt': createdAt.toIso8601String(),
      // 1.4.0: only when there is one, so the map of a room without a group is the one 1.3.0 wrote
      if (groupAddress != null) 'groupAddress': groupAddress,
    };
  }

  factory RoomModel.fromMap(Map map) {
    final group = map['groupAddress'];
    return RoomModel(
      id: map['id'] as String,
      name: map['name'] as String,
      imagePath: map['imagePath'] as String?,
      boardUuids: (map['boardUuids'] as List?)?.cast<String>() ?? [],
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'] as String)
          : DateTime.now(),
      // a group address only (0xC000..0xFEFF); anything else reads as none and is allocated again
      groupAddress: group is num && group >= 0xC000 && group < 0xFF00 ? group.toInt() : null,
    );
  }
}
