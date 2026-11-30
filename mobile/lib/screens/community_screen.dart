import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Community Discussion (Figure 3.6).
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _anon = false;
  String _sort = 'recent';
  late Future<List<Post>> _posts;

  @override
  void initState() {
    super.initState();
    _posts = context.read<AppState>().posts(_sort);
  }

  void _reload() => setState(() => _posts = context.read<AppState>().posts(_sort));

  Future<void> _post() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      return showSnack(context, 'Please add a title and your thoughts', error: true);
    }
    try {
      await context.read<AppState>().createPost(_title.text.trim(), _body.text.trim(), _anon);
      _title.clear();
      _body.clear();
      if (mounted) FocusScope.of(context).unfocus();
      _reload();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Community Discussion')),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
          TextField(controller: _title, decoration: const InputDecoration(hintText: 'Title')),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'Share your experience or ask a question…'),
          ),
          Row(children: [
            Checkbox(value: _anon, onChanged: (v) => setState(() => _anon = v ?? false)),
            const Text('Post anonymously'),
          ]),
          FilledButton(onPressed: _post, child: const Text('Post')),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'mine', label: Text('My posts')),
              ButtonSegment(value: 'popular', label: Text('Popular')),
              ButtonSegment(value: 'recent', label: Text('Recent')),
            ],
            selected: {_sort},
            onSelectionChanged: (s) {
              _sort = s.first;
              _reload();
            },
          ),
          const SectionTitle('Posts'),
          FutureBuilder<List<Post>>(
            future: _posts,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
              }
              if (snap.hasError) return const Text('Community needs an internet connection.');
              final posts = snap.data!;
              if (posts.isEmpty) return const Text('No posts yet — start the conversation!');
              return Column(children: [for (final p in posts) _PostCard(post: p, onChanged: _reload)]);
            },
          ),
        ]),
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.post, required this.onChanged});
  final Post post;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFEDE3E6)), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: MoonColors.blushStrong,
            child: Text(post.author[0], style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(post.author, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(DateFormat('d MMM').format(post.createdAt), style: const TextStyle(fontSize: 12, color: MoonColors.muted)),
        ]),
        const SizedBox(height: 8),
        Text(post.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(post.body),
        Row(children: [
          TextButton.icon(
            onPressed: () async {
              await app.likePost(post.id);
              onChanged();
            },
            icon: const Icon(Icons.favorite_border, size: 18),
            label: Text('${post.likes}'),
          ),
          const Spacer(),
          if (post.mine)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () async {
                await app.deletePost(post.id);
                onChanged();
              },
            ),
        ]),
      ]),
    );
  }
}
