import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class AiConfig {
  final String provider, model, key, host; // provider: gemini | ollama
  const AiConfig(this.provider, this.model, {this.key = '', this.host = 'http://localhost:11434'});
  String get label => '${provider == 'gemini' ? 'Gemini' : 'Ollama'} $model';
  bool get ready => model.isNotEmpty && (provider == 'ollama' || key.isNotEmpty);
}

/// Talks to the user's own Gemini key or their own Ollama.
class AiClient {
  final AiConfig c;
  final http.Client client;
  final Duration pause;
  AiClient(this.c, [http.Client? h, this.pause = const Duration(seconds: 20)]) : client = h ?? http.Client();

  static const _g = 'https://generativelanguage.googleapis.com/v1beta';

  Future<Map<String, dynamic>> _send(http.Request Function() make) async {
    for (var n = 0;; n++) {
      http.Response r;
      try {
        r = await http.Response.fromStream(await client.send(make()).timeout(const Duration(minutes: 5)));
      } on TimeoutException {
        throw const FormatException('The AI took too long to answer.');
      } on http.ClientException {
        throw FormatException(c.provider == 'ollama'
            ? 'Ollama did not answer at ${c.host}. Check that it is running.'
            : 'Gemini could not be reached. Check the internet connection.');
      }
      if (r.statusCode == 200) return Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)));
      if ((r.statusCode == 429 || r.statusCode == 503) && n < 4) {
        await Future.delayed(pause * (n + 1)); // free plans have a per-minute limit
        continue;
      }
      var m = '';
      try {
        final e = jsonDecode(r.body)['error'];
        m = e is Map ? '${e['message']}' : '$e';
      } catch (_) {}
      throw FormatException(r.statusCode == 429
          ? 'Your Gemini limit is used up for now. Continue later: finished articles are saved.'
          : 'The AI service answered ${r.statusCode}. $m');
    }
  }

  http.Request _req(String method, String url, [Object? body]) {
    final r = http.Request(method, Uri.parse(url));
    if (c.provider == 'gemini') r.headers['x-goog-api-key'] = c.key;
    if (body != null) {
      r.headers['Content-Type'] = 'application/json';
      r.body = jsonEncode(body);
    }
    return r;
  }

  Future<List<String>> models() async {
    if (c.provider == 'ollama') {
      final j = await _send(() => _req('GET', '${c.host}/api/tags'));
      return [for (final m in j['models'] ?? const []) '${m['name']}'];
    }
    final j = await _send(() => _req('GET', '$_g/models?pageSize=200'));
    return [
      for (final m in j['models'] ?? const [])
        if ((m['supportedGenerationMethods'] as List? ?? const []).contains('generateContent'))
          '${m['name']}'.replaceFirst('models/', '')
    ];
  }

  Future<String> ask(String prompt, {Uint8List? pdf}) async {
    if (c.provider == 'ollama') {
      if (pdf != null) throw const FormatException('Ollama cannot read PDF files here. Paste the article text instead, or use Gemini.');
      final j = await _send(() => _req('POST', '${c.host}/api/chat', {
            'model': c.model, 'stream': false, 'format': 'json',
            'options': {'temperature': 0},
            'messages': [{'role': 'user', 'content': prompt}],
          }));
      return '${j['message']?['content'] ?? ''}';
    }
    if (pdf != null && pdf.length > 14 << 20) {
      throw const FormatException('This PDF is too large to send. The limit is 14 MB.');
    }
    final j = await _send(() => _req('POST', '$_g/models/${Uri.encodeComponent(c.model)}:generateContent', {
          'contents': [
            {
              'role': 'user',
              'parts': [
                if (pdf != null) {'inline_data': {'mime_type': 'application/pdf', 'data': base64Encode(pdf)}},
                {'text': prompt},
              ],
            }
          ],
          'generationConfig': {'temperature': 0, 'responseMimeType': 'application/json'},
        }));
    final parts = (j['candidates'] as List?)?.firstOrNull?['content']?['parts'] as List?;
    final text = [for (final p in parts ?? const []) if (p['thought'] != true) '${p['text'] ?? ''}'].join();
    if (text.isEmpty) throw const FormatException('Gemini returned no answer for this article.');
    return text;
  }
}

/// How many PubMed records match. Only the search text is sent.
Future<int> pubmedCount(String query, [http.Client? h]) async {
  final r = await (h ?? http.Client()).post(
      Uri.parse('https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi'),
      body: {'db': 'pubmed', 'retmode': 'json', 'retmax': '0', 'term': query}).timeout(const Duration(seconds: 40));
  if (r.statusCode != 200) throw FormatException('PubMed answered ${r.statusCode}. Try again in a minute.');
  final j = jsonDecode(r.body)['esearchresult'];
  final n = int.tryParse('${j?['count']}');
  if (n == null) throw const FormatException('PubMed could not read this search.');
  return n;
}
