import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/editorial_tokens.dart';
import 'attachment_queue.dart';

class AttachmentRows extends StatelessWidget {
  const AttachmentRows({super.key, required this.queue, required this.arabic});
  final AttachmentQueue queue;
  final bool arabic;

  @override
  Widget build(BuildContext context) {
    final files = queue.rows;
    if (files.isEmpty) return const SizedBox.shrink();
    final et = EditorialTokens.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight:
            (MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom) *
            .25,
      ),
      child: ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: files.length,
        itemBuilder: (_, i) => _row(files[i], et),
      ),
    );
  }

  String _size(int bytes) {
    if (bytes < 0) return arabic ? 'الحجم غير معروف' : 'Size unknown';
    final units = arabic
        ? ['بايت', 'ك.ب', 'م.ب', 'ج.ب']
        : ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var i = 0;
    while (value >= 1024 && i < units.length - 1) {
      value /= 1024;
      i++;
    }
    return '${value.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
  }

  Widget _row(Attachment file, EditorialTokens et) {
    final image =
        file.type == 'image' ||
        const {
          '.png',
          '.jpg',
          '.jpeg',
          '.webp',
          '.gif',
          '.heic',
          '.heif',
          '.bmp',
        }.contains(file.extension);
    final (type, icon) = image
        ? (arabic ? 'صورة' : 'Image', Icons.image_outlined)
        : switch (file.extension) {
            '.pdf' => ('PDF', Icons.picture_as_pdf_outlined),
            '.doc' || '.docx' => ('Word', Icons.description_outlined),
            '.xls' || '.xlsx' || '.csv' => (
              arabic ? 'جدول بيانات' : 'Spreadsheet',
              Icons.table_chart_outlined,
            ),
            '.zip' ||
            '.rar' => (arabic ? 'أرشيف' : 'Archive', Icons.folder_zip_outlined),
            '.txt' => (arabic ? 'نص' : 'Text', Icons.description_outlined),
            _ => (arabic ? 'ملف' : 'File', Icons.insert_drive_file_outlined),
          };
    final fallback = Icon(icon, color: et.inkFaint);
    final seconds = file.secondsLeft;
    final eta = seconds == null
        ? ''
        : arabic
        ? ' · متبقي $seconds ث'
        : ' · $seconds s left';
    final status = switch (file.state) {
      AttachmentState.queued => arabic ? 'في الانتظار' : 'Queued',
      AttachmentState.uploading =>
        '${arabic ? 'جارٍ الرفع' : 'Uploading'} ${file.percent}%$eta',
      AttachmentState.finalizing =>
        arabic ? 'جارٍ إتمام الإرسال' : 'Finalizing',
      AttachmentState.failed => arabic ? 'تعذر الإرسال' : 'Failed',
      AttachmentState.completed => arabic ? 'تم الإرسال' : 'Sent',
    };
    return Padding(
      key: ValueKey(file.id),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 38,
            child: image && file.path.isNotEmpty
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(file.path),
                      cacheWidth: 100,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                    ),
                  )
                : fallback,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: et.ink, fontSize: 14),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    Text(
                      '$type · ${_size(file.size)}',
                      style: TextStyle(color: et.inkFaint, fontSize: 12),
                    ),
                    Text(status, style: TextStyle(color: et.ink, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
          if (file.state == AttachmentState.failed)
            TextButton(
              onPressed: () => queue.retry(file),
              child: Text(
                arabic ? 'إعادة المحاولة' : 'Retry',
                style: TextStyle(color: et.accent),
              ),
            ),
        ],
      ),
    );
  }
}
