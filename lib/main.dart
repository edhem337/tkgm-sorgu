import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const TkgmApp());

class TkgmApp extends StatelessWidget {
  const TkgmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TKGM 3D Sorgu',
      debugShowCheckedModeBanner: false,
      home: const SorguEkrani(),
    );
  }
}

class KayitliKod {
  final String kod;
  final int? durumKodu;
  final String aciklama;

  KayitliKod({required this.kod, this.durumKodu, required this.aciklama});

  Map<String, dynamic> toJson() => {
        'kod': kod,
        'durumKodu': durumKodu,
        'aciklama': aciklama,
      };

  factory KayitliKod.fromJson(Map<String, dynamic> json) => KayitliKod(
        kod: (json['kod'] ?? '').toString(),
        durumKodu: json['durumKodu'] is int
            ? json['durumKodu'] as int
            : int.tryParse(json['durumKodu']?.toString() ?? ''),
        aciklama: (json['aciklama'] ?? '').toString(),
      );
}

class SorguEkrani extends StatefulWidget {
  const SorguEkrani({super.key});

  @override
  State<SorguEkrani> createState() => _SorguEkraniState();
}

class _SorguEkraniState extends State<SorguEkrani> {
  static const _storageKey = 'tkgm_kayitli_kodlar_v1';
  static const _apiUrl =
      'https://3dbinadogrulaservis.tkgm.gov.tr/api/ArchitecturalBuilding/ArchitecturalBuildingControlStateControl';

  final _controller = TextEditingController();
  List<KayitliKod> _kayitlar = [];

  bool _yukleniyor = false;
  String _durumBaslik = 'Kod girin ve Sorgula\'ya basın.';
  String _aciklama = '';
  Color _kartRenk = const Color(0xFFF0F0F0);
  Color _yaziRenk = const Color(0xFF222222);

  @override
  void initState() {
    super.initState();
    _kayitlariYukle();
  }

  Future<void> _kayitlariYukle() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      setState(() {
        _kayitlar = list
            .map((e) => KayitliKod.fromJson(e as Map<String, dynamic>))
            .where((e) => e.kod.isNotEmpty)
            .toList();
      });
    } catch (_) {}
  }

  Future<void> _kayitlariKaydet() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_kayitlar.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  Future<void> _kayitEkleVeyaGuncelle(KayitliKod yeni) async {
    setState(() {
      _kayitlar.removeWhere((e) => e.kod == yeni.kod);
      _kayitlar.insert(0, yeni);
    });
    await _kayitlariKaydet();
  }

  Future<void> _kayitSil(String kod) async {
    setState(() {
      _kayitlar.removeWhere((e) => e.kod == kod);
    });
    await _kayitlariKaydet();
  }

  (Color, Color) _renkSec(int? kod) {
    switch (kod) {
      case 1:
        return (const Color(0xFFFFF2CC), Colors.black);
      case 2:
        return (const Color(0xFFDDEBF7), Colors.black);
      case 4:
      case 7:
        return (const Color(0xFFFF0000), Colors.white);
      case 6:
        return (const Color(0xFF00B0F0), Colors.black);
      case 8:
        return (const Color(0xFF92D050), Colors.black);
      default:
        return (const Color(0xFFE9ECEF), const Color(0xFF111111));
    }
  }

  String _temizle(dynamic val) {
    if (val == null) return '';
    return val
        .toString()
        .replaceAll(RegExp(r'(\r\n|\r|\n){2,}'), '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
  }

  Future<void> _sorgula([String? hazirKod]) async {
    final kod = (hazirKod ?? _controller.text).trim().toUpperCase();
    if (kod.isEmpty) return;

    _controller.text = kod;

    setState(() {
      _yukleniyor = true;
      _durumBaslik = 'Sorgulanıyor ($kod)...';
      _aciklama = '';
      _kartRenk = const Color(0xFFF0F0F0);
      _yaziRenk = const Color(0xFF222222);
    });

    try {
      final resp = await http
          .post(
            Uri.parse(_apiUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'validationCode': kod}),
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode != 200) {
        final (bg, fg) = _renkSec(4);
        setState(() {
          _kartRenk = bg;
          _yaziRenk = fg;
          _durumBaslik = 'Hata: ${resp.statusCode}';
          _aciklama = resp.statusCode == 429
              ? 'Hız sınırı (429) — birkaç dakika bekleyin.'
              : 'Sunucu yanıtı alınamadı.';
        });
        return;
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final stateCode = data['stateCode'];
      final kodInt = int.tryParse(stateCode.toString());
      final (bg, fg) = _renkSec(kodInt);

      final desc = _temizle(data['stateDescription']);
      final defn = _temizle(data['stateDefinition']);
      final metin = (desc.isNotEmpty && defn.isNotEmpty && desc != defn)
          ? 'Sonuç: $desc\nAçıklama: $defn'
          : (desc.isNotEmpty ? desc : defn);

      setState(() {
        _kartRenk = bg;
        _yaziRenk = fg;
        _durumBaslik = 'Durum Kodu: $stateCode ($kod)';
        _aciklama = metin;
      });

      await _kayitEkleVeyaGuncelle(
        KayitliKod(kod: kod, durumKodu: kodInt, aciklama: metin),
      );
    } catch (e) {
      final (bg, fg) = _renkSec(4);
      setState(() {
        _kartRenk = bg;
        _yaziRenk = fg;
        _durumBaslik = 'Bağlantı Hatası';
        _aciklama = e.toString();
      });
    } finally {
      setState(() => _yukleniyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TKGM 3D Bina Doğrulama')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Validasyon Kodu',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => _sorgula(v),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _yukleniyor ? null : () => _sorgula(),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  ),
                  child: const Text('Sorgula'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _kartRenk,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.black26),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _durumBaslik,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: _yaziRenk,
                    ),
                  ),
                  if (_aciklama.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      _aciklama,
                      style: TextStyle(fontSize: 15, color: _yaziRenk),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'Kayıtlı Kodlar (${_kayitlar.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _kayitlar.isEmpty
                  ? const Center(child: Text('Henüz kayıtlı kod yok.'))
                  : ListView.builder(
                      itemCount: _kayitlar.length,
                      itemBuilder: (context, index) {
                        final item = _kayitlar[index];
                        final (bg, fg) = _renkSec(item.durumKodu);
                        return Card(
                          color: bg,
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(
                              '${item.kod}  •  Durum: ${item.durumKodu ?? "-"}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: fg,
                              ),
                            ),
                            subtitle: item.aciklama.isEmpty
                                ? null
                                : Text(
                                    item.aciklama,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: fg),
                                  ),
                            onTap: _yukleniyor ? null : () => _sorgula(item.kod),
                            trailing: IconButton(
                              icon: Icon(Icons.delete_outline, color: fg),
                              tooltip: 'Sil',
                              onPressed: () => _kayitSil(item.kod),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
