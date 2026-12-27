import 'dart:io';
import 'dart:math';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class PlateOcrResult {
  final String plate;
  final String rawText;
  final String detectedColor; // 'white', 'red', 'yellow', 'blue', 'unknown'
  final String? mismatchMessage;
  final bool cancelled;

  const PlateOcrResult({
    required this.plate,
    required this.rawText,
    this.detectedColor = 'unknown',
    this.mismatchMessage,
    this.cancelled = false,
  });
}

class PlateOcrHelper {
  static final ImagePicker _picker = ImagePicker();

  /// Opens the device camera, captures a photo of the license plate,
  /// runs on-device ML Kit OCR, detects plate color (white/red/yellow/blue),
  /// and validates that the plate matches [expectedVehicleType].
  static Future<PlateOcrResult> scanPlateWithCamera({
    required String expectedVehicleType,
  }) async {
    final XFile? photo = await _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
      imageQuality: 92,
      maxWidth: 1600,
    );

    if (photo == null) {
      return const PlateOcrResult(plate: '', rawText: '', cancelled: true);
    }

    final inputImage = InputImage.fromFilePath(photo.path);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      final recognized = await recognizer.processImage(inputImage);
      final raw = recognized.text;
      final parsed = parseIraqiPlate(raw);

      // Compute combined text bounding box so we sample the actual plate + its left colored band
      double? minX, minY, maxX, maxY;
      for (final block in recognized.blocks) {
        final r = block.boundingBox;
        minX = (minX == null) ? r.left : min(minX, r.left);
        minY = (minY == null) ? r.top : min(minY, r.top);
        maxX = (maxX == null) ? r.right : max(maxX, r.right);
        maxY = (maxY == null) ? r.bottom : max(maxY, r.bottom);
      }

      String detectedColor = await _detectPlateColor(
        photo.path,
        parsedPlate: parsed,
        rawText: raw,
        minX: minX,
        minY: minY,
        maxX: maxX,
        maxY: maxY,
      );

      final mismatch = _validateColorForVehicleType(
        expectedVehicleType: expectedVehicleType,
        detectedColor: detectedColor,
        parsedPlate: parsed,
      );

      return PlateOcrResult(
        plate: parsed,
        rawText: raw,
        detectedColor: detectedColor,
        mismatchMessage: mismatch,
      );
    } finally {
      await recognizer.close();
    }
  }

  /// Detects whether the plate is White (Private), Red (Taxi/Bus),
  /// Yellow (Truck/Freight), or Blue (Governmental/Police).
  static Future<String> _detectPlateColor(
    String imagePath, {
    required String parsedPlate,
    required String rawText,
    double? minX,
    double? minY,
    double? maxX,
    double? maxY,
  }) async {
    // Immediate text cues for Governmental / Police plates
    if (parsedPlate.startsWith('G-') || rawText.contains('پۆلیس') || rawText.contains('بوليس')) {
      return 'blue';
    }

    try {
      final bytes = await File(imagePath).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return 'unknown';

      final w = decoded.width;
      final h = decoded.height;

      // Expand text bounding box to cover the full plate + left colored IRQ/KR band
      int left = 0, top = 0, right = w - 1, bottom = h - 1;
      if (minX != null && minY != null && maxX != null && maxY != null) {
        final bw = max(20.0, maxX - minX);
        final bh = max(20.0, maxY - minY);
        left = max(0, (minX - bw * 0.35).floor());
        right = min(w - 1, (maxX + bw * 0.12).ceil());
        top = max(0, (minY - bh * 0.25).floor());
        bottom = min(h - 1, (maxY + bh * 0.35).ceil());
      } else {
        // Fallback: center 60% of the image
        left = (w * 0.2).floor();
        right = (w * 0.8).floor();
        top = (h * 0.25).floor();
        bottom = (h * 0.75).floor();
      }

      int redCount = 0;
      int yellowCount = 0;
      int blueCount = 0;
      int totalSampled = 0;

      final stepX = max(1, ((right - left) / 90).floor());
      final stepY = max(1, ((bottom - top) / 45).floor());

      for (int y = top; y <= bottom; y += stepY) {
        for (int x = left; x <= right; x += stepX) {
          final pixel = decoded.getPixel(x, y);
          final r = pixel.r / 255.0;
          final g = pixel.g / 255.0;
          final b = pixel.b / 255.0;

          final maxC = max(r, max(g, b));
          final minC = min(r, min(g, b));
          final delta = maxC - minC;
          final val = maxC;
          final sat = maxC == 0 ? 0.0 : delta / maxC;

          // Skip very dark pixels (black text/borders)
          if (val < 0.22) continue;
          totalSampled++;

          if (sat >= 0.38 && val >= 0.25) {
            double hue = 0;
            if (delta > 0) {
              if (maxC == r) {
                hue = 60 * (((g - b) / delta) % 6);
              } else if (maxC == g) {
                hue = 60 * (((b - r) / delta) + 2);
              } else {
                hue = 60 * (((r - g) / delta) + 4);
              }
              if (hue < 0) hue += 360;
            }

            if (hue <= 18 || hue >= 338) {
              redCount++;
            } else if (hue >= 32 && hue <= 68 && val >= 0.35) {
              yellowCount++;
            } else if (hue >= 195 && hue <= 255) {
              blueCount++;
            }
          }
        }
      }

      if (totalSampled < 20) return 'unknown';

      final redRatio = redCount / totalSampled;
      final yellowRatio = yellowCount / totalSampled;
      final blueRatio = blueCount / totalSampled;

      // On new plates the colored left stripe is ~8-14% of the plate width;
      // on old plates the color is ~50%+ of the plate. 0.055 threshold catches both cleanly.
      const double minColorRatio = 0.055;
      final maxRatio = max(redRatio, max(yellowRatio, blueRatio));
      if (maxRatio >= minColorRatio) {
        if (redRatio == maxRatio) return 'red';
        if (yellowRatio == maxRatio) return 'yellow';
        if (blueRatio == maxRatio) return 'blue';
      }
      return 'white';
    } catch (_) {
      return 'unknown';
    }
  }

  static String? _validateColorForVehicleType({
    required String expectedVehicleType,
    required String detectedColor,
    required String parsedPlate,
  }) {
    if (detectedColor == 'unknown') return null;

    const colorNames = {
      'white': 'سپی (تایبەت)',
      'red': 'سوور (تاکسی / پاس)',
      'yellow': 'زەرد (بارهەڵگر)',
      'blue': 'شین (حکومی / پۆلیس)',
    };
    final detectedLabel = colorNames[detectedColor] ?? detectedColor;

    // Yellow (Truck/Freight) is not allowed for Private, Taxi, Bus, or Governmental
    if (detectedColor == 'yellow') {
      return 'ئەم تابلۆیە $detectedLabelـە و ڕێگەپێدراو نییە بۆ ئەم بەشە!';
    }

    switch (expectedVehicleType) {
      case 'Private':
        if (detectedColor != 'white') {
          return 'تۆ بەشی (تایبەت - تابلۆی سپی)ـت هەڵبژاردووە، بەڵام ئەم تابلۆیە $detectedLabelـە!';
        }
        return null;

      case 'Taxi':
      case 'Bus':
        if (detectedColor != 'red') {
          final sectionLabel = expectedVehicleType == 'Taxi' ? 'تاکسی' : 'پاس';
          return 'تۆ بەشی ($sectionLabel - تابلۆی سوور)ـت هەڵبژاردووە، بەڵام ئەم تابلۆیە $detectedLabelـە!';
        }
        return null;

      case 'Governmental':
        if (detectedColor != 'blue' && !parsedPlate.startsWith('G-')) {
          return 'تۆ بەشی (حکومی - تابلۆی شین)ـت هەڵبژاردووە، بەڵام ئەم تابلۆیە $detectedLabelـە!';
        }
        return null;

      default:
        return null;
    }
  }

  /// Normalizes Arabic-Indic / Persian digits to Western digits and extracts
  /// all Iraqi & Kurdistan plate formats:
  /// - New Private / Taxi / Commercial / Bus (e.g. 22 C 79770, 22 A 860, 22 A 43406)
  /// - New Governmental / Police (e.g. G-TP 391)
  /// - Old numeric plates (white, yellow, red, blue/police, e.g. ١٠٢٣٤٥ -> 102345)
  static String parseIraqiPlate(String rawText) {
    if (rawText.trim().isEmpty) return '';

    const arabicDigits = {
      '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
      '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
      '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
      '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
    };

    final buf = StringBuffer();
    for (final ch in rawText.split('')) {
      buf.write(arabicDigits[ch] ?? ch);
    }

    String normalized = buf.toString().toUpperCase();
    normalized = normalized.replaceAll(RegExp(r'\b(IRQ|IRAQ|KR|KRD|I\s*R\s*Q|I\s*R\s*Q\s*K\s*R)\b'), ' ');
    normalized = normalized.replaceAll(RegExp(r'[\n\r\t|•·._]+'), ' ');
    normalized = normalized.replaceAll(RegExp(r'\s+'), ' ').trim();

    // 1) New Kurdistan / Iraq plate: 2 digits + 1 letter + 2-6 digits (e.g. 22 C 79770, 22 A 860, 22 A 43406)
    final newPlateReg = RegExp(r'\b(\d{2})\s*[-– ]?\s*([A-Z])\s*[-– ]?\s*(\d{2,6})\b');
    final mNew = newPlateReg.firstMatch(normalized);
    if (mNew != null) {
      return '${mNew.group(1)}-${mNew.group(2)}-${mNew.group(3)}';
    }

    // 2) Reverse / OCR-split variant: 1 letter + 2-6 digits + 2 digits
    final revReg = RegExp(r'\b([A-Z])\s*[-– ]?\s*(\d{2,6})\s*[-– ]?\s*(\d{2})\b');
    final mRev = revReg.firstMatch(normalized);
    if (mRev != null) {
      return '${mRev.group(3)}-${mRev.group(1)}-${mRev.group(2)}';
    }

    // 3) New Governmental / Police plate: e.g. G-TP 391 or G TP 391
    final govReg = RegExp(r'\b(G)\s*[-– ]+\s*([A-Z]{1,3})\s*[-– ]?\s*(\d{2,6})\b');
    final mGov = govReg.firstMatch(normalized);
    if (mGov != null) {
      return '${mGov.group(1)}-${mGov.group(2)}-${mGov.group(3)}';
    }

    // 4) Old plate format (white, yellow, red, blue/police): 3 to 7 digit number (e.g. 102345)
    final oldReg = RegExp(r'\b(\d{3,7})\b');
    final mOld = oldReg.firstMatch(normalized);
    if (mOld != null) {
      return mOld.group(1)!;
    }

    final fallback = normalized.replaceAll(RegExp(r'[^A-Z0-9-]'), '');
    return fallback.length >= 3 ? fallback : '';
  }
}
