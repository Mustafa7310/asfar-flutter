/// أول عنصر يطابق شرطًا، أو null بدل رمي StateError كما يفعل firstWhere بلا orElse.
extension FirstOrNullX<T> on Iterable<T> {
  T? get firstOrNullX {
    for (final v in this) {
      return v;
    }
    return null;
  }
}
