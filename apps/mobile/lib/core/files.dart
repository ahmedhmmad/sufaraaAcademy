import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// حفظ ملف من التطبيق (D161 ب-9): «تنزيل» يفتح نافذة الحفظ في النظام فيختار المعلم المكان (بلا صلاحية تخزين)،
/// و«إرسال» يشاركه مع تطبيق آخر. يعيد مسار الحفظ أو null إن ألغى المستخدم.
Future<String?> downloadFile(Uint8List bytes, String fileName) =>
    FlutterFileDialog.saveFile(params: SaveFileDialogParams(data: bytes, fileName: fileName));

Future<void> shareFile(Uint8List bytes, String fileName, {String? mime, String? title, String? text}) async {
  final dir = await getTemporaryDirectory();
  final file = await File('${dir.path}/$fileName').writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mime)], title: title, text: text));
}
