import 'package:hive/hive.dart';

class Song {
  final String id;
  final String title;
  final String artist;
  final String key;
  final int capo;
  final int tempo;
  final String youtube;
  final String localAudio;
  final String content;
  final int createdAt;
  final int updatedAt;

  Song({
    required this.id,
    this.title = '',
    this.artist = '',
    this.key = 'C',
    this.capo = 0,
    this.tempo = 0,
    this.youtube = '',
    this.localAudio = '',
    this.content = '',
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  Song copyWith({
    String? id,
    String? title,
    String? artist,
    String? key,
    int? capo,
    int? tempo,
    String? youtube,
    String? localAudio,
    String? content,
    int? createdAt,
    int? updatedAt,
  }) {
    return Song(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      key: key ?? this.key,
      capo: capo ?? this.capo,
      tempo: tempo ?? this.tempo,
      youtube: youtube ?? this.youtube,
      localAudio: localAudio ?? this.localAudio,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class SongAdapter extends TypeAdapter<Song> {
  @override
  final int typeId = 0;

  @override
  Song read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Song(
      id: fields[0] as String? ?? '',
      title: fields[1] as String? ?? '',
      artist: fields[2] as String? ?? '',
      key: fields[3] as String? ?? 'C',
      capo: fields[4] as int? ?? 0,
      tempo: fields[5] as int? ?? 0,
      youtube: fields[6] as String? ?? '',
      localAudio: fields[7] as String? ?? '',
      content: fields[8] as String? ?? '',
      createdAt: fields[9] as int? ?? 0,
      updatedAt: fields[10] as int? ?? 0,
    );
  }

  @override
  void write(BinaryWriter writer, Song obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.artist)
      ..writeByte(3)
      ..write(obj.key)
      ..writeByte(4)
      ..write(obj.capo)
      ..writeByte(5)
      ..write(obj.tempo)
      ..writeByte(6)
      ..write(obj.youtube)
      ..writeByte(7)
      ..write(obj.localAudio)
      ..writeByte(8)
      ..write(obj.content)
      ..writeByte(9)
      ..write(obj.createdAt)
      ..writeByte(10)
      ..write(obj.updatedAt);
  }
}
