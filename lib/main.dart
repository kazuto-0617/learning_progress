import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_time_duration_picker/flutter_time_duration_picker.dart';

import 'firebase_options.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// 学習項目（マスタ）
class Subject {
  Subject({required this.docId, required this.name});

  final String docId;
  String name;

  String get normalizedName => _normalizeSubjectName(name);

  Map<String, dynamic> toMap() {
    return {'name': name};
  }

  Subject.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
    : docId = doc.id,
      name = doc.data()!['name'] as String;
}

/// 学習ログ（記録）
class StudyLog {
  StudyLog({
    required this.docId,
    required this.subjectId,
    required this.durationMinutes,
    required this.memo,
    required this.createdAt,
  });

  final String docId;
  final String subjectId;
  final int durationMinutes;
  final String memo;
  final DateTime createdAt;

  Map<String, dynamic> toMap() {
    return {
      'subjectId': subjectId,
      'durationMinutes': durationMinutes,
      'memo': memo,
      'createdAt': createdAt,
    };
  }

  StudyLog.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
    : docId = doc.id,
      subjectId = doc.data()!['subjectId'] as String,
      durationMinutes = doc.data()!['durationMinutes'] as int,
      memo = doc.data()!['memo'] as String,
      createdAt = (doc.data()!['createdAt'] as Timestamp).toDate();
}

String _normalizeSubjectName(String s) => s.trim().toLowerCase();
Future<void> _signInAnonymouslyIfNeeded() async {
  final auth = FirebaseAuth.instance;

  if (auth.currentUser != null) return;

  await auth.signInAnonymously();
}

final _firestore = FirebaseFirestore.instance;

CollectionReference<Map<String, dynamic>> _subjectsRef() {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  return _firestore.collection('users').doc(uid).collection('subjects');
}

CollectionReference<Map<String, dynamic>> _studyLogsRef() {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  return _firestore.collection('users').doc(uid).collection('studyLogs');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await _signInAnonymouslyIfNeeded();

  runApp(const LearningProgressApp());
}

class LearningProgressApp extends StatelessWidget {
  const LearningProgressApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '学習進捗アプリ',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFF7B787),
          dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
        ),
        scaffoldBackgroundColor: const Color(0xFFFFFBF7),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // ---- マスタ/ログ ----
  final List<Subject> _subjects = [];
  final List<StudyLog> _logs = [];

  String? _selectedSubjectId;

  // ---- 入力状態 ----
  Duration _duration = Duration.zero;
  final TextEditingController _memoController = TextEditingController();
  final TextEditingController _newSubjectController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSubjects();
    _loadStudyLogs();
  }

  @override
  void dispose() {
    _memoController.dispose();
    _newSubjectController.dispose();
    super.dispose();
  }

  Future<void> _loadSubjects() async {
    try {
      final snapshot = await _subjectsRef().get();
      final subjects = snapshot.docs
          .map((doc) => Subject.fromDoc(doc))
          .toList();

      if (!mounted) return;

      setState(() {
        _subjects
          ..clear()
          ..addAll(subjects);

        _selectedSubjectId = _subjects.isEmpty ? null : _subjects.first.docId;
      });
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('科目の読み込みに失敗しました: ${e.code}')));
    }
  }

  Future<void> _loadStudyLogs() async {
    try {
      final snapshot = await _studyLogsRef().get();
      final logs = snapshot.docs.map((doc) => StudyLog.fromDoc(doc)).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      if (!mounted) return;

      setState(() {
        _logs
          ..clear()
          ..addAll(logs);
      });
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('記録の読み込みに失敗しました: ${e.code}')));
    }
  }

  // ---- 表示用フォーマット ----
  String _formatMinutes(int total) {
    final h = total ~/ 60;
    final m = total % 60;
    if (h == 0) return '$m分';
    if (m == 0) return '$h時間';
    // braces警告が気になるなら連結で回避可：'$h時間$m' '分'
    return '$h時間${m}分';
  }

  String _formatDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '$y/$mo/$d $h:$mi';
  }

  Subject? _findSubject(String docId) {
    for (final s in _subjects) {
      if (s.docId == docId) return s;
    }
    return null;
  }

  int _calculateTotalMinutes() {
    var total = 0;
    for (final log in _logs) {
      total += log.durationMinutes;
    }
    return total;
  }

  int _calculateTodayMinutes() {
    final now = DateTime.now();

    var total = 0;
    for (final log in _logs) {
      if (DateUtils.isSameDay(log.createdAt, now)) {
        total += log.durationMinutes;
      }
    }
    return total;
  }

  int _calculateLast7DaysMinutes() {
    final now = DateTime.now();
    final startDate = DateUtils.dateOnly(now).subtract(const Duration(days: 6));

    var total = 0;
    for (final log in _logs) {
      final logDate = DateUtils.dateOnly(log.createdAt);
      if (!logDate.isBefore(startDate)) {
        total += log.durationMinutes;
      }
    }
    return total;
  }

  Map<String, int> _calculateMinutesBySubject() {
    final result = <String, int>{};

    for (final log in _logs) {
      result[log.subjectId] =
          (result[log.subjectId] ?? 0) + log.durationMinutes;
    }

    return result;
  }

  // ---- Duration ピッカー（ボトムシートで返す）----
  Future<Duration?> _pickDurationBottomSheet(Duration initial) async {
    final hoursController = TimeColumnController(
      initialValue: initial.inHours,
      minValue: 0,
      maxValue: 23,
    );
    final minutesController = TimeColumnController(
      initialValue: initial.inMinutes % 60,
      minValue: 0,
      maxValue: 59,
    );

    Duration temp = initial;

    final picked = await showModalBottomSheet<Duration>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('学習時間'),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(null),
                          child: const Text('キャンセル'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(temp),
                          child: const Text('完了'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              TimeDurationPicker(
                columnSpacing: 12,
                columns: [
                  TimeColumnConfig.hours(
                    controller: hoursController,
                    width: 90,
                    valueFormatter: (h) => '$h時間',
                  ),
                  TimeColumnConfig.minutes(
                    controller: minutesController,
                    width: 80,
                    valueFormatter: (m) => '$m分',
                  ),
                ],
                onChanged: (values) {
                  temp = Duration(hours: values[0], minutes: values[1]);
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    hoursController.dispose();
    minutesController.dispose();
    return picked;
  }

  Future<bool> _confirmDelete(String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('確認'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  // ---- ログ追加 ----
  Future<void> _addLog() async {
    final subjectId = _selectedSubjectId;
    if (subjectId == null) return;

    final minutes = _duration.inMinutes;
    if (minutes == 0) return;

    final memo = _memoController.text.trim();

    final docRef = _studyLogsRef().doc();
    final log = StudyLog(
      docId: docRef.id,
      subjectId: subjectId,
      durationMinutes: minutes,
      memo: memo,
      createdAt: DateTime.now(),
    );

    try {
      await docRef.set(log.toMap());

      if (!mounted) return;

      setState(() {
        _logs.add(log);
        _duration = Duration.zero;
      });

      _memoController.clear();

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('学習記録を保存しました')));
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存に失敗しました: ${e.code}')));
    }
  }

  // ---- 学習項目追加 ----
  Future<void> _addSubject() async {
    final name = _newSubjectController.text.trim();
    if (name.isEmpty) return;

    final normalized = _normalizeSubjectName(name);
    final exists = _subjects.any((s) => s.normalizedName == normalized);
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('すでに同じ項目が存在します（大文字小文字・空白は同一扱い）')),
      );
      return;
    }

    final docRef = _subjectsRef().doc();
    final subject = Subject(docId: docRef.id, name: name);

    try {
      await docRef.set(subject.toMap());

      if (!mounted) return;

      setState(() {
        _subjects.add(subject);
        _selectedSubjectId ??= subject.docId;
      });

      _newSubjectController.clear();

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('学習項目を保存しました')));
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存に失敗しました: ${e.code}')));
    }
  }

  // ---- 学習項目削除（ログで使ってたら不可） ----
  Future<void> _deleteSubject(Subject subject) async {
    final used = _logs.any((l) => l.subjectId == subject.docId);
    if (used) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('この項目はログで使用中のため削除できません')));
      return;
    }

    final ok = await _confirmDelete('「${subject.name}」を削除しますか？');
    if (!ok) return;

    setState(() {
      _subjects.removeWhere((s) => s.docId == subject.docId);
      if (_selectedSubjectId == subject.docId) {
        _selectedSubjectId = _subjects.isEmpty ? null : _subjects.first.docId;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('学習進捗'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '記録'),
              Tab(text: '項目'),
              Tab(text: '進捗'),
            ],
          ),
        ),
        body: TabBarView(
          children: [_buildLogsTab(), _buildSubjectsTab(), _buildProgressTab()],
        ),
      ),
    );
  }

  Widget _buildLogsTab() {
    final subjects = _subjects;

    return Column(
      children: [
        // 入力エリア
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                value: _selectedSubjectId,
                items: subjects
                    .map(
                      (s) =>
                          DropdownMenuItem(value: s.docId, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedSubjectId = v),
                decoration: const InputDecoration(
                  labelText: '学習項目',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final picked = await _pickDurationBottomSheet(_duration);
                  if (picked == null) return;
                  setState(() => _duration = picked);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '学習時間',
                    border: OutlineInputBorder(),
                  ),
                  child: Text(
                    _duration.inMinutes == 0
                        ? '選択してください'
                        : _formatMinutes(_duration.inMinutes),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _memoController,
                decoration: const InputDecoration(
                  labelText: 'メモ（任意）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _addLog,
                  child: const Text('追加'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        // 一覧
        Expanded(
          child: ListView.builder(
            itemCount: _logs.length,
            itemBuilder: (context, index) {
              final log = _logs[_logs.length - 1 - index]; // 新しい順に見せる
              final subject = _findSubject(log.subjectId);
              final title = subject?.name ?? '(削除済みの項目)';
              final subtitle =
                  '${_formatMinutes(log.durationMinutes)}  ・  ${_formatDateTime(log.createdAt)}';

              return Dismissible(
                key: ValueKey(log.docId),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => _confirmDelete('この記録を削除しますか？'),
                onDismissed: (_) {
                  setState(() {
                    _logs.removeWhere((l) => l.docId == log.docId);
                  });
                },
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: const Icon(Icons.delete),
                ),
                child: ListTile(
                  title: Text(title),
                  subtitle: Text(subtitle),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      final ok = await _confirmDelete('この記録を削除しますか？');
                      if (!ok) return;
                      setState(() {
                        _logs.removeWhere((l) => l.docId == log.docId);
                      });
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSubjectsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newSubjectController,
                  decoration: const InputDecoration(
                    labelText: '新しい学習項目',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addSubject(),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(onPressed: _addSubject, child: const Text('追加')),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: _subjects.length,
            itemBuilder: (context, index) {
              final s = _subjects[index];
              return ListTile(
                title: Text(s.name),
                subtitle: Text('キー: ${s.normalizedName}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => _deleteSubject(s),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildProgressTab() {
    final totalMinutes = _calculateTotalMinutes();
    final todayMinutes = _calculateTodayMinutes();
    final last7DaysMinutes = _calculateLast7DaysMinutes();
    final minutesBySubject = _calculateMinutesBySubject();

    final subjectIds = minutesBySubject.keys.toList()
      ..sort(
        (a, b) =>
            (minutesBySubject[b] ?? 0).compareTo(minutesBySubject[a] ?? 0),
      );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('累計学習時間'),
                  trailing: Text(_formatMinutes(totalMinutes)),
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('今日の学習時間'),
                  trailing: Text(_formatMinutes(todayMinutes)),
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('直近7日間の学習時間'),
                  trailing: Text(_formatMinutes(last7DaysMinutes)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ListTile(title: Text('科目別の累計学習時間')),
                  const Divider(height: 1),
                  if (subjectIds.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('まだ記録がありません'),
                    )
                  else
                    ...subjectIds.map((subjectId) {
                      final subject = _findSubject(subjectId);
                      final subjectName = subject?.name ?? '(不明な項目)';
                      final minutes = minutesBySubject[subjectId] ?? 0;

                      return ListTile(
                        title: Text(subjectName),
                        trailing: Text(_formatMinutes(minutes)),
                      );
                    }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
