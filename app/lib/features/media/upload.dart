import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/models.dart';

/// Cloudinary delivery URL with a transformation inserted after `/upload/`.
String cloudinaryTransform(String url, String t) =>
    url.contains('/upload/') ? url.replaceFirst('/upload/', '/upload/$t/') : url;

/// Square thumbnail for a photo or video. Video thumbs are the first frame as JPG.
String thumbFor(String secureUrl, String kind) {
  final t = cloudinaryTransform(secureUrl, 'c_fill,w_480,h_480,q_auto');
  if (kind != 'video') return t;
  final dot = t.lastIndexOf('.');
  return dot > t.lastIndexOf('/') ? '${t.substring(0, dot)}.jpg' : '$t.jpg';
}

/// Body for POST /media, built from Cloudinary's upload response.
Map<String, dynamic> mediaPayload({
  required String day,
  int? eventId,
  required String kind,
  required Map<String, dynamic> cloud,
  String? caption,
}) {
  final url = cloud['secure_url'] as String;
  final c = caption?.trim();
  return {
    'day': day,
    'event_id': ?eventId,
    'kind': kind,
    'url': url,
    'thumb_url': thumbFor(url, kind),
    'public_id': cloud['public_id'],
    if (c != null && c.isNotEmpty) 'caption': c,
    if (cloud['width'] is num) 'width': (cloud['width'] as num).round(),
    if (cloud['height'] is num) 'height': (cloud['height'] as num).round(),
    if (cloud['duration'] is num) 'duration': cloud['duration'],
  };
}

const maxVideoSeconds = 60;

/// Sign → upload the file straight to Cloudinary → register it with the API.
/// [onProgress] gets 0..1 as bytes go out.
Future<Media> uploadMedia({
  required XFile file,
  required String kind, // photo | video
  required String day,
  int? eventId,
  String? caption,
  void Function(double)? onProgress,
}) async {
  final body = await uploadToCloudinary(file, kind == 'video' ? 'video' : 'image', onProgress: onProgress);
  final json = await Api.instance.post(
    '/media',
    mediaPayload(day: day, eventId: eventId, kind: kind, cloud: body, caption: caption),
  );
  return Media.fromJson(json as Map<String, dynamic>);
}

/// Signed upload of [file] straight to Cloudinary; returns Cloudinary's JSON (secure_url etc.).
/// [resourceType] is image or video (video also covers audio, e.g. voice notes).
Future<Map<String, dynamic>> uploadToCloudinary(XFile file, String resourceType,
    {void Function(double)? onProgress}) async {
  final sign = await Api.instance.post('/media/sign', {'resource_type': resourceType}) as Map<String, dynamic>;
  final length = await file.length();
  var sent = 0;
  final stream = file.openRead().map((chunk) {
    sent += chunk.length;
    onProgress?.call(length == 0 ? 1 : sent / length);
    return chunk;
  });
  // Only the signed fields go along: anything extra breaks the signature.
  final req = http.MultipartRequest('POST', Uri.parse(sign['upload_url'] as String))
    ..fields.addAll({
      'api_key': '${sign['api_key']}',
      'timestamp': '${sign['timestamp']}',
      'signature': '${sign['signature']}',
      'folder': '${sign['folder']}',
    })
    ..files.add(http.MultipartFile('file', stream, length, filename: file.name));
  final res = await http.Response.fromStream(await req.send().timeout(const Duration(minutes: 5)));
  final body = res.body.isEmpty ? null : jsonDecode(res.body);
  if (res.statusCode < 200 || res.statusCode >= 300 || body is! Map<String, dynamic>) {
    final msg = body is Map && body['error'] is Map ? body['error']['message'] : null;
    throw ApiException(res.statusCode, msg is String ? msg : 'Upload failed (${res.statusCode})');
  }
  return body;
}
