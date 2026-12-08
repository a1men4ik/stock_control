import 'package:intl/intl.dart';

class AppFormatters {
  static final NumberFormat _currency = NumberFormat('#,##0', 'ru_RU');
  static final DateFormat _dateTime = DateFormat('dd.MM.yyyy HH:mm');
  static final DateFormat _date = DateFormat('dd.MM.yyyy');

  static String money(num value) => '${_currency.format(value.round())} ₸';

  static String qty(num value, [String? unit]) {
    final str = value % 1 == 0
        ? value.toInt().toString()
        : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return unit == null ? str : '$str $unit';
  }

  static String dateTime(DateTime dt) => _dateTime.format(dt.toLocal());
  static String date(DateTime dt) => _date.format(dt.toLocal());
}
