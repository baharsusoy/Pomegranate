import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// Kiosk'ta "Listeden seç" (B planı): tanınmayan öğrenciyi elle işaretlemek için.
Future<Ogrenci?> ogrenciSec(BuildContext context, List<Ogrenci> ogrenciler) {
  return showModalBottomSheet<Ogrenci>(
    context: context,
    isScrollControlled: true,
    builder: (_) => FractionallySizedBox(heightFactor: 0.8, child: _Secici(ogrenciler: ogrenciler)),
  );
}

class _Secici extends StatefulWidget {
  const _Secici({required this.ogrenciler});
  final List<Ogrenci> ogrenciler;

  @override
  State<_Secici> createState() => _SeciciState();
}

class _SeciciState extends State<_Secici> {
  String _ara = '';

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final q = _ara.toLowerCase();
    final l = widget.ogrenciler.where((o) => q.isEmpty || o.adSoyad.toLowerCase().contains(q) || o.ogrenciNo.contains(q)).toList()
      ..sort((a, b) => a.adSoyad.compareTo(b.adSoyad));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Öğrenci seç', style: NarText.display(24, color: c.text)),
        const SizedBox(height: 12),
        TextField(
          autofocus: true,
          onChanged: (v) => setState(() => _ara = v),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ad veya öğrenci no'),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            itemCount: l.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
            itemBuilder: (_, i) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(l[i].bas),
              title: Text(l[i].adSoyad, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
              subtitle: Text(l[i].ogrenciNo, style: NarText.mono(12, color: c.muted)),
              onTap: () => Navigator.pop(context, l[i]),
            ),
          ),
        ),
      ]),
    );
  }
}
