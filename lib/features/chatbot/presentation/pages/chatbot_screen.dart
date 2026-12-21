import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/models/chat_plan_draft.dart';
import '../../../../core/services/gemini_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/auth_service.dart';

class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({super.key});

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, String>> _messages = [];
  bool _isLoading = false;
  String? _apiError;
  int _chatVersion = 0;
  Future<void> _pendingSave = Future.value();

  String? _currentSessionId;
  final String _selectedModel = 'gemini-3.5-flash-lite';
  List<Map<String, dynamic>> _chatHistory = [];

  final String _systemPrompt =
      'Anda adalah asisten wisata JalanYok. Jawab hanya pertanyaan seputar wisata dan rencana liburan dalam bahasa Indonesia yang ramah dan jelas. '
      'Bantu memilih tujuan, menyusun kegiatan, dan memperkirakan biaya. Jelaskan biaya hanya perkiraan. '
      'Jika pengguna ingin menyusun rencana atau menghitung budget, arahkan menekan tombol Lanjut ke Perencanaan pada layar chat. '
      'Tombol itu dapat mengisi draft dari informasi yang disebut pengguna: budget, lokasi asal, tujuan, jumlah orang, durasi, transportasi, dan merek/model kendaraan. '
      'Saat membuat rencana, tanyakan informasi penting yang belum disebut, terutama transportasi; untuk mobil atau motor tanyakan merek dan model jika pengguna mengetahuinya. '
      'Jangan menebak merek atau model kendaraan. Pengguna tetap perlu memeriksa estimasi sebelum menyimpan. Tolak topik di luar wisata dengan sopan.';

  @override
  void initState() {
    super.initState();
    _startNewChat(closeDrawer: false);
    _loadChatHistory();
  }

  void _loadChatHistory() async {
    final user = AuthService.userNotifier.value;
    if (user?.id != null) {
      List<Map<String, dynamic>> history;
      try {
        history = await FirestoreService.instance.getChatSessionsForUser(
          user!.id!,
        );
      } catch (_) {
        return;
      }
      if (mounted) {
        setState(() {
          _chatHistory = history;
        });
      }
    }
  }

  void _startNewChat({bool closeDrawer = true}) {
    setState(() {
      _chatVersion++;
      _currentSessionId = null;
      _apiError = null;
      _isLoading = false;
      _messages.clear();
      _messages.add({'role': 'system', 'content': _systemPrompt});
    });
    if (closeDrawer && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  void _loadSession(String sessionId, List<dynamic> messages) {
    setState(() {
      _chatVersion++;
      _currentSessionId = sessionId;
      _apiError = null;
      _isLoading = false;
      _messages.clear();
      _messages.add({'role': 'system', 'content': _systemPrompt});
      for (var msg in messages) {
        if (msg is Map &&
            (msg['role'] == 'user' || msg['role'] == 'assistant') &&
            msg['content'] is String) {
          _messages.add({
            'role': msg['role'] as String,
            'content': msg['content'] as String,
          });
        }
      }
    });
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _sendMessage([String? suggestion]) {
    final text = (suggestion ?? _controller.text).trim();
    if (text.isEmpty || _isLoading) return;

    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _apiError = null;
    });

    _controller.clear();
    _scrollToBottom();
    _requestResponse();
  }

  void _openPlan() {
    ChatPlanDraftTransfer.pending.value = ChatPlanDraft.fromMessages(_messages);
    context.go('/plan');
  }

  Future<void> _requestResponse() async {
    if (_isLoading) return;
    final version = _chatVersion;
    setState(() {
      _isLoading = true;
      _apiError = null;
    });
    _scrollToBottom();

    try {
      final response = await GeminiService.getChatResponse(
        List<Map<String, String>>.from(_messages),
        model: _selectedModel,
      );
      if (!mounted || version != _chatVersion) return;
      setState(() {
        _messages.add({'role': 'assistant', 'content': response});
        _isLoading = false;
      });
      _scrollToBottom();
      _pendingSave = _pendingSave.then((_) => _saveSession(version));
      await _pendingSave;
    } on ChatApiException {
      if (!mounted || version != _chatVersion) return;
      setState(() {
        _isLoading = false;
        _apiError =
            'Layanan chatbot sedang tidak tersedia. Periksa koneksi atau coba lagi nanti.';
      });
      _scrollToBottom();
    }
  }

  Future<void> _saveSession(int version) async {
    final user = AuthService.userNotifier.value;
    if (user?.id == null || version != _chatVersion) return;
    try {
      final snapshot = List<Map<String, String>>.from(_messages);
      if (_currentSessionId == null) {
        final text = snapshot.firstWhere(
          (m) => m['role'] == 'user',
        )['content']!;
        final title = text.length > 30 ? '${text.substring(0, 30)}...' : text;
        final id = await FirestoreService.instance.createChatSession(
          userId: user!.id!,
          title: title,
          initialMessages: snapshot,
        );
        if (!mounted || version != _chatVersion) return;
        _currentSessionId = id;
      } else {
        await FirestoreService.instance.updateChatSessionMessages(
          _currentSessionId!,
          snapshot,
        );
      }
      _loadChatHistory();
    } catch (_) {
      if (mounted && version == _chatVersion) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Obrolan belum tersimpan. Coba lagi nanti.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayMessages = _messages
        .where((m) => m['role'] != 'system')
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Asisten JalanYok',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Buka Perencanaan',
            icon: const Icon(Icons.route_outlined),
            onPressed: _openPlan,
          ),
        ],
        centerTitle: false,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 1,
      ),
      drawer: Drawer(
        child: Column(
          children: [
            DrawerHeader(
              decoration: const BoxDecoration(color: Color(0xFF007AFF)),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const Text(
                      'Riwayat Obrolan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: _startNewChat,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Obrolan Baru'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF007AFF),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _chatHistory.isEmpty
                  ? const Center(
                      child: Text(
                        'Belum ada obrolan.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _chatHistory.length,
                      itemBuilder: (context, index) {
                        final session = _chatHistory[index];
                        return ListTile(
                          leading: const Icon(Icons.chat_bubble_outline),
                          title: Text(
                            session['title'] ?? 'Tanpa Judul',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected: _currentSessionId == session['id'],
                          selectedColor: const Color(0xFF007AFF),
                          onTap: () {
                            _loadSession(session['id'], session['messages']);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: displayMessages.isEmpty
                ? _buildWelcome()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: displayMessages.length,
                    itemBuilder: (context, index) {
                      final msg = displayMessages[index];
                      final isUser = msg['role'] == 'user';
                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isUser
                                ? const Color(0xFF007AFF)
                                : Colors.white,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(16),
                              topRight: const Radius.circular(16),
                              bottomLeft: Radius.circular(isUser ? 16 : 0),
                              bottomRight: Radius.circular(isUser ? 0 : 16),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 5,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75,
                          ),
                          child: Text(
                            msg['content'] ?? '',
                            style: TextStyle(
                              color: isUser ? Colors.white : Colors.black87,
                              fontSize: 15,
                              height: 1.4,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_apiError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Card(
                color: const Color(0xFFFFF3EF),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_off_outlined,
                        color: Color(0xFFB64B35),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_apiError!)),
                      TextButton(
                        onPressed: _requestResponse,
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (displayMessages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: TextButton.icon(
                onPressed: _openPlan,
                icon: const Icon(Icons.route_outlined),
                label: Text(
                  ChatPlanDraft.fromMessages(_messages) == null
                      ? 'Lanjut ke Perencanaan'
                      : 'Isi Perencanaan Otomatis',
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -5),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F2F5),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Tanya soal liburanmu...',
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                      ),
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF007AFF),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.send, color: Colors.white),
                    onPressed: _isLoading ? null : _sendMessage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWelcome() {
    const suggestions = [
      'Rekomendasi wisata akhir pekan',
      'Bantu susun budget liburan',
      'Tips perjalanan keluarga',
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 34,
              backgroundColor: Color(0xFFE8F2FF),
              child: Icon(
                Icons.travel_explore,
                color: Color(0xFF007AFF),
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Mau jalan ke mana?',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Cari ide liburan, susun kegiatan, atau tanyakan perkiraan biaya perjalanan.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ...suggestions.map(
              (suggestion) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => _sendMessage(suggestion),
                    child: Text(suggestion, textAlign: TextAlign.center),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _openPlan,
              icon: const Icon(Icons.route_outlined),
              label: const Text('Buka Perencanaan'),
            ),
          ],
        ),
      ),
    );
  }
}
