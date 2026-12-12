import 'package:tayseer_insight/services/farshiat_db.dart';

/// A few farshiat in memory, so screens can be tested without a database.
class FakeFarshiatRepository implements FarshiatRepository {
  static final _items = [
    FarshiatItem(1, 'رضوان'),
    FarshiatItem(2, 'المحصنات، محصنات'),
    FarshiatItem(3, 'الصراط'),
    FarshiatItem(4, 'مالك يوم الدين'),
  ];

  @override
  Future<List<FarshiatItem>> items() async => _items;

  @override
  Future<FarshiatDetail?> detail(int id) async {
    switch (id) {
      case 1:
        return const FarshiatDetail(
          id: 1,
          word: 'رضوان',
          shatbia: 'البيت 548: وَرِضْوَانٌ اضْمُمْ غَيْرَ ثَانِي الْعُقُودِ كَسْرَهُ صَحَّ',
          dora: 'البيت 12: رِضْوَانَ ضُمَّ',
          exceptions: [
            'الاستثناء: في سورة المائدة، الآية 16 («رضوانه سبل السلام»): شعبة عن عاصم: «رِضوان» (بكسر الراء) كباقي القراء.',
          ],
          wujuh: [
            FarshWajh(
              id: 88,
              text: 'رِضوان',
              comment: 'بكسر الراء',
              hasSound: true,
              readers: 'الرواة: نافع، ابن كثير، أبو عمرو.',
            ),
            FarshWajh(
              id: 89,
              text: 'رُضوان',
              comment: 'بضم الراء',
              hasSound: false,
              readers: 'الرواة: شعبة عن عاصم.',
            ),
          ],
        );
      case 3:
        return const FarshiatDetail(
          id: 3,
          word: 'الصراط',
          shatbia: '',
          dora: '',
          exceptions: [],
          wujuh: [
            FarshWajh(
              id: 20,
              text: 'الصراط',
              comment: '',
              hasSound: true,
              readers: 'الرواة: جميع القراء.',
            ),
          ],
        );
      case 4:
        // No rule for the whole Quran: two groups of places.
        return const FarshiatDetail(
          id: 4,
          word: 'مالك يوم الدين',
          shatbia: '',
          dora: '',
          exceptions: [],
          wujuh: [],
          cases: [
            FarshCase(
              places: ['سورة الفاتحة، الآية 4 («مالك يوم الدين»)'],
              wujuh: [
                FarshWajh(
                    id: 40,
                    text: 'مَالِكِ',
                    comment: 'بالألف',
                    hasSound: false,
                    readers: 'الرواة: عاصم، الكسائي.'),
                FarshWajh(
                    id: 41,
                    text: 'مَلِكِ',
                    comment: 'بحذف الألف',
                    hasSound: false,
                    readers: 'الرواة: نافع.'),
              ],
            ),
            FarshCase(
              places: ['سورة آل عمران، الآية 26', 'سورة الناس، الآية 2'],
              wujuh: [
                FarshWajh(
                    id: 42,
                    text: 'مَالِكَ',
                    comment: '',
                    hasSound: false,
                    readers: 'الرواة: جميع القراء.'),
              ],
            ),
          ],
        );
    }
    return null;
  }
}
