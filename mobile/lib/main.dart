import 'dart:io';

import 'recovery.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'model.dart';

void main() => runApp(
  GoodGood(
    ChatModel(ChatApi.new, storage: Recovery(), allowCold: Platform.isWindows),
  ),
);

class GoodGood extends StatefulWidget {
  final ChatModel model;
  const GoodGood(this.model, {super.key});
  @override
  State<GoodGood> createState() => _AppState();
}

class _AppState extends State<GoodGood> with WidgetsBindingObserver {
  ChatModel get m => widget.model;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      m.foreground(state == AppLifecycleState.resumed);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    m.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'GoodGood Chat',
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff5442bb),
      scaffoldBackgroundColor: const Color(0xfffaf9f6),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(),
      ),
    ),
    home: ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        final v = m.current;
        if (!m.visible) {
          return const Scaffold(body: Center(child: Text('GoodGood Chat')));
        }
        final lines = m.preview;
        if (lines != null) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('離線唯讀'),
              actions: [
                TextButton(onPressed: m.lockLocal, child: const Text('鎖定')),
              ],
            ),
            body: ListView.builder(
              itemCount: lines.length,
              itemBuilder: (_, i) => ListTile(title: Text(lines[i])),
            ),
          );
        }
        return PopScope(
          canPop: v == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) m.back();
          },
          child: Scaffold(
            appBar: AppBar(
              leading: v == null ? null : BackButton(onPressed: m.back),
              title: Text(
                m.checking ? '確認登入中…' : v?.contact.peer ?? 'GoodGood Chat',
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (m.signedIn)
                  TextButton(onPressed: m.logout, child: const Text('登出')),
              ],
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (m.busy) const LinearProgressIndicator(),
                  if (m.notice.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(m.notice),
                    ),
                  if (m.storageWarning.isNotEmpty) Text(m.storageWarning),
                  if (m.offline) const Text('連線中斷 · 自動重試中'),
                  Expanded(
                    child: m.checking
                        ? const Center(child: Text('重新驗證後顯示對話'))
                        : !m.signedIn
                        ? Login(m)
                        : v == null
                        ? Friends(m)
                        : Room(m, v, key: ObjectKey(v)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class Login extends StatefulWidget {
  final ChatModel m;
  const Login(this.m, {super.key});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final local = TextEditingController(),
      name = TextEditingController(),
      pass = TextEditingController();
  @override
  void dispose() {
    local.dispose();
    name.dispose();
    pass.dispose();
    super.dispose();
  }

  void submit(bool register) {
    final password = pass.text;
    pass.clear();
    widget.m.login(name.text.trim(), password, register: register);
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      const SizedBox(height: 32),
      const Text(
        '開始聊天',
        style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 20),
      TextField(
        controller: name,
        key: const Key('name'),
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: '帳號',
          helperText: '3–32 個英文字母、數字或底線',
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: pass,
        key: const Key('pass'),
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: '密碼',
          helperText: '12–72 位元組，請用測試專用密碼',
        ),
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: widget.m.busy ? null : () => submit(false),
        child: const Text('登入'),
      ),
      TextButton(
        onPressed: widget.m.busy ? null : () => submit(true),
        child: const Text('註冊'),
      ),
      if (widget.m.allowCold) ...[
        TextField(
          controller: local,
          key: const Key('localCode'),
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: '專用離線碼（非密碼）'),
        ),
        TextButton(
          onPressed: () {
            final token = local.text;
            local.clear();
            pass.clear();
            widget.m.unlock(name.text.trim(), token);
          },
          child: const Text('離線唯讀解鎖'),
        ),
      ],
      const Text('僅供本機合成資料測試 · 尚未提供端對端加密'),
    ],
  );
}

class Friends extends StatefulWidget {
  final ChatModel m;
  const Friends(this.m, {super.key});
  @override
  State<Friends> createState() => _Friends();
}

class _Friends extends State<Friends> {
  final code = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: m.contacts.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (m.canGrant)
                TextButton(
                  onPressed: m.grant,
                  child: const Text('產生離線唯讀碼（最長 10 分鐘）'),
                ),
              if (m.grantCode.isNotEmpty) ...[
                const Text('代碼顯示 60 秒，請另行保管。登出會清除。'),
                SelectableText(m.grantCode),
              ],
              Text(
                '好友 · ${m.me}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              ExpansionTile(
                title: const Text('我的好友碼與邀請'),
                children: [
                  SelectableText(m.code),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: code,
                          decoration: const InputDecoration(labelText: '貼上好友碼'),
                        ),
                      ),
                      TextButton(
                        onPressed: m.busy
                            ? null
                            : () {
                                m.action('invite', {'code': code.text.trim()});
                                code.clear();
                              },
                        child: const Text('邀請'),
                      ),
                    ],
                  ),
                ],
              ),
              if (m.contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('用好友碼邀請第一位朋友。'),
                ),
            ],
          );
        }
        final c = m.contacts[i - 1];
        final friend = c.state == 'friends';
        return ListTile(
          leading: CircleAvatar(child: Text(c.peer[0].toUpperCase())),
          title: Text(c.peer, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            friend
                ? '開啟對話'
                : c.state == 'blocked'
                ? '已封鎖'
                : c.incoming
                ? '好友邀請'
                : '等待回覆',
          ),
          onTap: friend ? () => m.open(c) : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c.unread > 0) Badge(label: Text('${c.unread}')),
              PopupMenuButton<String>(
                tooltip: '好友操作',
                onSelected: (path) => m.action(path, {'room': c.id}),
                itemBuilder: (_) => [
                  if (c.state == 'pending' && c.incoming) ...[
                    const PopupMenuItem(value: 'accept', child: Text('接受')),
                    const PopupMenuItem(value: 'reject', child: Text('拒絕')),
                  ],
                  if (c.state == 'blocked')
                    const PopupMenuItem(value: 'unblock', child: Text('解除封鎖'))
                  else
                    const PopupMenuItem(value: 'block', child: Text('封鎖')),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class Room extends StatefulWidget {
  final ChatModel m;
  final Conversation v;
  const Room(this.m, this.v, {super.key});
  @override
  State<Room> createState() => _Room();
}

class _Room extends State<Room> {
  final body = TextEditingController(), scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    widget.m.atBottom = true;
    body.text = widget.v.draft;
    scroll.addListener(visible);
  }

  void visible() {
    if (!mounted || !scroll.hasClients) return;
    final v = widget.v;
    widget.m.atBottom = scroll.offset < 20;
    if (v.messages.isNotEmpty) widget.m.readVisible(v, v.messages.first.id);
  }

  @override
  void dispose() {
    body.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v, m = widget.m;
    WidgetsBinding.instance.addPostFrameCallback((_) => visible());
    return Column(
      children: [
        const Text('最近 50 則 · 僅供合成資料測試'),
        Expanded(
          child: ListView.builder(
            reverse: true,
            controller: scroll,
            padding: const EdgeInsets.all(12),
            itemCount: v.messages.length,
            itemBuilder: (context, i) {
              final msg = v.messages[i], mine = msg.sender == m.me;
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  key: ValueKey(msg.id),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .78,
                  ),
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: mine ? const Color(0xffe7e3fe) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(msg.body, style: const TextStyle(fontSize: 17)),
                      Text(
                        TimeOfDay.fromDateTime(msg.time).format(context),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (v.paused)
          TextButton(
            onPressed: m.offline ? null : () => m.confirmPending(v),
            child: Text('確認補傳給 ${v.contact.peer}（${v.queue.length} 則）'),
          ),
        if (v.queue.isNotEmpty) Text('待傳 ${v.queue.length} · 尚未確認'),
        if (v.failed > 0) Text('${v.failed} 則傳送失敗，請重新輸入'),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: body,
                  onChanged: (text) => widget.m.draft(widget.v, text),
                  key: const Key('body'),
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [LengthLimitingTextInputFormatter(1000)],
                  decoration: const InputDecoration(hintText: '輸入訊息'),
                ),
              ),
              IconButton.filled(
                tooltip: '傳送',
                onPressed: () {
                  m.send(body.text);
                  body.clear();
                },
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
