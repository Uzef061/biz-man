import 'package:uuid/uuid.dart';

class IdGenerator {
  IdGenerator._();

  static const Uuid _uuid = Uuid();

  static String newId() => _uuid.v4();

  static String reference(String prefix, int sequence) {
    final year = DateTime.now().year;
    final padded = sequence.toString().padLeft(4, '0');
    return '$prefix-$year-$padded';
  }
}
