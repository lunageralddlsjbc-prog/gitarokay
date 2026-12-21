import 'package:hive/hive.dart';
import '../models/song.dart';

abstract class SongRepository {
  Future<List<Song>> getAll();
  Stream<List<Song>> watchAll();
  Future<void> save(Song song);
  Future<void> delete(String id);
  Future<Song?> getById(String id);
}

class HiveSongRepository implements SongRepository {
  static const _boxName = 'songs';
  Box<Song>? _box;

  Future<Box<Song>> _open() async {
    _box ??= await Hive.openBox<Song>(_boxName);
    return _box!;
  }

  @override
  Future<List<Song>> getAll() async {
    final box = await _open();
    return box.values.toList();
  }

  @override
  Stream<List<Song>> watchAll() async* {
    final box = await _open();
    yield box.values.toList();
    await for (final _ in box.watch()) {
      yield box.values.toList();
    }
  }

  @override
  Future<void> save(Song song) async {
    final box = await _open();
    await box.put(song.id, song);
  }

  @override
  Future<void> delete(String id) async {
    final box = await _open();
    await box.delete(id);
  }

  @override
  Future<Song?> getById(String id) async {
    final box = await _open();
    return box.get(id);
  }
}
