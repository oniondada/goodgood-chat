import 'dart:convert';

import 'recovery.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

class Contact {
  final int id, unread;
  final String peer, state, binding;
  final bool incoming;
  Contact(List row, String me)
    : id = row[0],
      peer = row[1] == me ? row[2] : row[1],
      state = row[3],
      unread = row[4],
      incoming = row[2] == me,
      binding = row[5];
}

class Message {
  final int id;
  final String sender, body;
  final DateTime time;
  Message(List row)
    : id = row[0],
      sender = row[1],
      body = row[2],
      time = DateTime.fromMillisecondsSinceEpoch(row[3] * 1000);
}

class Conversation {
  final Contact contact;
  final messages = <Message>[];
  final queue = <Map<String, Object>>[];
  String draft = "";
  int seen = 0, failed = 0;
  DateTime retry = DateTime(2000);
  int backoff = 1;
  Conversation(this.contact);
}

class ChatModel extends ChangeNotifier {
  final ChatApi Function() factory;
  ChatModel(this.factory, {this.storage});
  final Recovery? storage;
  String _slot = '', storageWarning = '';
  bool _loaded = false;
  Future<void> _saved = Future.value();
  Future<void> get saved => _saved;
  void draft(Conversation v, String text) {
    if (v != current || checking || !visible) return;
    v.draft = text;
    save();
  }

  Future<void> save() {
    final store = storage, a = _api, slot = _slot;
    if (store == null || !_loaded || a == null) return Future.value();
    final snapshot = jsonEncode([
      1,
      me,
      [
        for (final v in rooms.values)
          [
            v.contact.id,
            v.contact.peer,
            v.contact.binding,
            v.draft,
            v.queue,
            [
              for (final msg in v.messages)
                [
                  msg.id,
                  msg.sender,
                  msg.body,
                  msg.time.millisecondsSinceEpoch ~/ 1000,
                ],
            ],
          ],
      ],
    ]);
    return _saved = store.serial(() async {
      try {
        await store.write(slot, snapshot);
        if (live(a) && storageWarning.isNotEmpty) {
          storageWarning = '';
          update();
        }
      } catch (_) {
        if (live(a)) {
          storageWarning = '本機儲存失敗，最新變更僅留在記憶體';
          update();
        }
      }
    });
  }

  Future<void> restore(ChatApi a) async {
    final store = storage, slot = _slot;
    if (store == null || _loaded) return;
    try {
      final raw = await store.serial(() => store.read(slot));
      if (!live(a)) return;
      final recovered = <int, Conversation>{};
      if (raw != null) {
        final data = jsonDecode(raw) as List;
        if (data[0] != 1 || data[1] != me) throw const FormatException();
        for (final row in data[2]) {
          final c = contacts
              .where(
                (x) =>
                    x.id == row[0] &&
                    x.peer == row[1] &&
                    x.binding == row[2] &&
                    x.binding.isNotEmpty &&
                    x.state == 'friends',
              )
              .firstOrNull;
          if (c == null) continue;
          final v = Conversation(c)..draft = row[3];
          for (final item in row[4]) {
            if (item['room'] != c.id ||
                item['body'] is! String ||
                !RegExp(r'^[a-f0-9]{32}$').hasMatch(item['token'])) {
              throw const FormatException();
            }
            v.queue.add({
              'room': c.id,
              'token': item['token'],
              'body': item['body'],
            });
          }
          for (final msg in row[5]) {
            if (msg[1] != me && msg[1] != c.peer) throw const FormatException();
            v.messages.add(Message(msg));
          }
          recovered[c.id] = v;
        }
      }
      rooms.addAll(recovered);
      _loaded = true;
      if (raw != null) await save();
    } catch (_) {
      if (live(a)) storageWarning = '無法開啟本機記錄，本次僅使用記憶體';
    }
  }

  void erase() {
    final store = storage, slot = _slot;
    if (store == null || slot.isEmpty) return;
    _saved = store.serial(() async {
      try {
        await store.clear(slot);
      } catch (_) {
        if (!_disposed) {
          storageWarning = '無法確認本機資料清除';
          update();
        }
      }
    });
  }

  ChatApi? _api;
  Timer? _timer, _expiry;
  String me = '', code = '', notice = '';
  bool busy = false,
      offline = false,
      visible = true,
      checking = false,
      atBottom = true;
  bool _refreshing = false, _disposed = false;
  List<Contact> contacts = [];
  final rooms = <int, Conversation>{};
  Conversation? current;
  bool get signedIn => me.isNotEmpty;
  bool live(ChatApi a) => !_disposed && identical(a, _api);
  void update() {
    if (!_disposed) notifyListeners();
  }

  void reset() {
    _slot = storageWarning = '';
    _loaded = false;
    _timer?.cancel();
    _expiry?.cancel();
    me = code = notice = '';
    rooms.clear();
    contacts = [];
    current = null;
    _api = null;
    offline = busy = _refreshing = checking = false;
    update();
  }

  Future<void> login(
    String name,
    String password, {
    bool register = false,
  }) async {
    if (busy || signedIn || _disposed) return;
    final a = _api = factory();
    busy = true;
    notice = '';
    update();
    try {
      final res = await a.call(register ? 'register' : 'login', {
        'name': name,
        'password': password,
      });
      if (!live(a)) return;
      if (register) {
        notice = res;
        return;
      }
      final profile = await a.call('me');
      if (!live(a)) return;
      _slot = profile[3];
      checking = true;
      me = profile[0];
      code = profile[2];
      _expiry = Timer(Duration(seconds: res[1]), () {
        if (live(a)) logout();
      });
      _timer = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => refresh(),
      );
      await refresh();
    } catch (e) {
      if (live(a)) notice = e is Failure ? e.message : '無法連線，請確認本機服務及憑證';
    } finally {
      if (live(a)) {
        if (!signedIn) {
          a.close();
          _api = null;
        }
        busy = false;
        update();
      }
    }
  }

  Future<void> logout() async {
    final a = _api;
    erase();
    reset();
    if (a == null) return;
    try {
      await a.call('logout');
    } catch (_) {
      if (_api == null) {
        notice = '本機已登出，無法確認伺服器撤銷';
        update();
      }
    } finally {
      a.close();
    }
  }

  void foreground(bool value) {
    visible = value;
    if (!value) {
      checking = signedIn;
      update();
    } else {
      refresh();
      update();
    }
  }

  void open(Contact c) {
    if (checking ||
        !signedIn ||
        c.state != 'friends' ||
        !contacts.contains(c)) {
      return;
    }
    current = rooms.putIfAbsent(c.id, () => Conversation(c));
    atBottom = true;
    notice = '';
    update();
    refresh();
  }

  void back() {
    current = null;
    notice = '';
    update();
    refresh();
  }

  void send(String text) {
    final v = current;
    if (v == null || text.trim().isEmpty || checking || !visible) return;
    v.draft = "";
    v.queue.add({
      'room': v.contact.id,
      'body': text.trim(),
      'token': ChatApi.token(),
    });
    save();
    update();
    refresh();
  }

  Future<void> action(String path, Map<String, Object> data) async {
    final a = _api;
    if (a == null || busy) return;
    busy = true;
    update();
    try {
      await a.call(path, data);
      if (live(a)) {
        if (path == 'block') {
          final removed = rooms.remove(data['room']);
          if (current == removed) current = null;
          contacts = contacts.where((c) => c.id != data['room']).toList();
          save();
        }
        notice = path == 'invite' ? '邀請已處理' : '';
        await refresh();
      }
    } catch (e) {
      if (live(a)) handle(a, e);
    } finally {
      if (live(a)) {
        busy = false;
        update();
      }
    }
  }

  void handle(ChatApi a, Object e) {
    if (e is Failure && (e.status == 401 || e.status == 403)) {
      a.close();
      erase();
      reset();
      notice = '登入或好友權限已變更，請重新登入';
    } else if (e is Failure && !e.retry) {
      notice = e.message;
    } else {
      offline = true;
    }
    update();
  }

  Future<void> refresh() async {
    final a = _api;
    if (a == null || !signedIn || _refreshing || !visible) return;
    _refreshing = true;
    try {
      final list = await a.call('contacts') as List;
      if (!live(a) || !visible) return;
      contacts = list.map((r) => Contact(r, me)).toList();
      if (!_loaded && storage != null && storageWarning.isEmpty) {
        await restore(a);
        if (!live(a) || !visible) return;
      }
      final size = rooms.length;
      rooms.removeWhere(
        (id, v) => !contacts.any(
          (c) =>
              c.id == id &&
              c.state == 'friends' &&
              c.binding == v.contact.binding,
        ),
      );
      if (size != rooms.length) save();
      if (!rooms.containsValue(current)) current = null;
      offline = checking = false;
      for (final v in rooms.values.toList()) {
        while (v.queue.isNotEmpty && DateTime.now().isAfter(v.retry)) {
          if (!live(a) || !visible) return;
          try {
            if (storage != null) await _saved;
            if (!live(a) || !visible || checking || rooms[v.contact.id] != v) {
              return;
            }
            await a.call('send', v.queue.first);
          } catch (e) {
            if (e is! Failure || e.retry) {
              v.retry = DateTime.now().add(Duration(seconds: v.backoff));
              if (v.backoff < 16) v.backoff *= 2;
              rethrow;
            }
            if (e.status == 401 || e.status == 403) rethrow;
            v.failed++;
          }
          if (!live(a)) return;
          v.queue.removeAt(0);
          save();
          v.backoff = 1;
        }
      }
      final v = current;
      if (v == null || !visible) return;
      final first = v.messages.isEmpty;
      final page = await a.call('sync', {
        'room': v.contact.id,
        'after': first ? 0 : v.messages.first.id,
      }) as List;
      if (!live(a) || v != current || !visible) return;
      if (page.isEmpty) return;
      final next = page.map((r) => Message(r));
      v.messages.insertAll(0, first ? next : next.toList().reversed);
      if (v.messages.length > 50) v.messages.removeRange(50, v.messages.length);
      save();
    } catch (e) {
      if (live(a)) handle(a, e);
    } finally {
      if (live(a)) {
        _refreshing = false;
        update();
      }
    }
  }

  Future<void> readVisible(Conversation v, int id) async {
    final a = _api;
    if (a == null ||
        current != v ||
        !visible ||
        checking ||
        !atBottom ||
        id <= v.seen) {
      return;
    }
    v.seen = id;
    try {
      await a.call('read', {'room': v.contact.id, 'upto': id});
    } catch (e) {
      if (live(a)) {
        if (v.seen == id) v.seen = 0;
        handle(a, e);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _api?.close();
    reset();
    super.dispose();
  }
}
