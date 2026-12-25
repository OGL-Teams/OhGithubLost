/// StateKit SelectionController 测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/state/selection_controller.dart';

void main() {
  group('SelectionController', () {
    test('toggle 进入选择态并选中；再次 toggle 取消', () {
      final SelectionController<int> s = SelectionController<int>();
      expect(s.selectionMode, isFalse);
      s.toggle(1);
      expect(s.selectionMode, isTrue);
      expect(s.isSelected(1), isTrue);
      expect(s.count, 1);
      s.toggle(2);
      expect(s.count, 2);
      s.toggle(1);
      expect(s.isSelected(1), isFalse);
      expect(s.count, 1);
    });

    test('toggleAll 全选/全不选切换', () {
      final SelectionController<String> s = SelectionController<String>();
      s.toggleAll(<String>['a', 'b', 'c']);
      expect(s.selected, <String>{'a', 'b', 'c'});
      s.toggleAll(<String>['a', 'b', 'c']);
      expect(s.hasSelection, isFalse);
    });

    test('exitMode 清空并退出；retainExisting 剔除失效 id', () {
      final SelectionController<int> s = SelectionController<int>();
      s.toggle(1, selectionMode: true);
      s.select(2);
      s.select(3);
      expect(s.retainExisting(<int>[1, 3, 4]), 1);
      expect(s.selected, <int>{1, 3});
      s.exitMode();
      expect(s.selectionMode, isFalse);
      expect(s.hasSelection, isFalse);
    });

    test('clear 保留选择态', () {
      final SelectionController<int> s =
          SelectionController<int>(selectionMode: true);
      s.select(1);
      s.clear();
      expect(s.hasSelection, isFalse);
      expect(s.selectionMode, isTrue);
    });
  });
}
