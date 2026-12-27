/// L3 交互层 · **选择控制器**（StateKit 三件套之三，总纲 §5 / §16 A4）。
///
/// 列表的「多选模式 / 已选集合 / 全选」目前散落在各页面（issue 列表批量、搜索
/// 结果选择等），行为不一致。本控制器统一：
///
/// - [selectionMode]：是否处于选择态（`false` 时 [toggle] 视为进入并选中）；
/// - [selected]：已选集合（去重，按 id 比较）；
/// - [toggle] / [select] / [selectAll] / [clear] / [exitMode]；
/// - `Listenable` 可直接被 `ListenableBuilder` 监听；
/// - 如果条目被列表刷新移除，用 [retainExisting] 剔除失效 id（避免"选了 5 个实际 3 个"）。
library;

import 'package:flutter/foundation.dart';

/// 通用多选控制器（id 类型为 [T]）。
class SelectionController<T> extends ChangeNotifier {
  /// 创建选择控制器。
  ///
  /// - [selectionMode]：初始是否为选择态（默认 false），选择态下点击才切换选中；
  /// - [animate]：进入/退出选择态时可触发一次性清理。
  SelectionController({bool selectionMode = false})
      : _selectionMode = selectionMode;

  bool _selectionMode;
  final Set<T> _selected = <T>{};
  bool _disposed = false;

  /// 是否处于选择态。
  bool get selectionMode => _selectionMode;

  /// 已选数量。
  int get count => _selected.length;

  /// 是否有选中项。
  bool get hasSelection => _selected.isNotEmpty;

  /// 已选 id 的只读视图。
  Set<T> get selected => Set<T>.unmodifiable(_selected);

  /// [id] 是否被选中。
  bool isSelected(T id) => _selected.contains(id);

  /// 切换 [id] 的选中态；未指定 [selectionMode] 时「选中即进入选择态」。
  ///
  /// ★ 审计 b4c #22：不变量 `_selectionMode || _selected.isEmpty`
  ///   （选择态关掉时不得残留看不见的已选条目）。
  void toggle(T id, {bool? selectionMode}) {
    if (_selected.remove(id)) {
      if (selectionMode != null) {
        _selectionMode = selectionMode;
        if (!_selectionMode) {
          // 关掉选择态：其余已选条目一起清空（否则批量操作会作用在
          // 界面上已看不见的选中项上）。
          _selected.clear();
        }
      }
    } else {
      // 选中一个条目必然处于选择态（传 selectionMode: false 也不能造出
      // 「不是选择态却有已选」的状态）。
      _selected.add(id);
      _selectionMode = true;
    }
    _notify();
  }

  /// 选中 [id]（同时进入选择态）。
  ///
  /// ★ 审计 b4c #22：此前不改选择态 → `select(1)` 能造出「不是选择态但已选 1 项」。
  void select(T id) {
    if (_selected.add(id) || !_selectionMode) {
      _selectionMode = true;
      _notify();
    }
  }

  /// 取消选中 [id]。
  void deselect(T id) {
    if (_selected.remove(id)) {
      _notify();
    }
  }

  /// 全选 [ids]；若全部已选则改为全不选（切换语义，界面上"全选"按钮常用）。
  void toggleAll(Iterable<T> ids) {
    final List<T> list = ids.toList(growable: false);
    final bool allSelected = list.isNotEmpty && list.every(_selected.contains);
    if (allSelected) {
      list.forEach(_selected.remove);
    } else {
      _selected.addAll(list);
      // ★ 审计 b4c #22：全选即进入选择态（维持 `_selectionMode || _selected.isEmpty`）。
      if (_selected.isNotEmpty) {
        _selectionMode = true;
      }
    }
    _notify();
  }

  /// 清空已选（保留选择态）。
  void clear() {
    if (_selected.isEmpty) {
      return;
    }
    _selected.clear();
    _notify();
  }

  /// 退出选择态（同时清空已选）。
  void exitMode() {
    if (!_selectionMode && _selected.isEmpty) {
      return;
    }
    _selectionMode = false;
    _selected.clear();
    _notify();
  }

  /// 只保留仍存在于 [ids] 中的已选 id（列表刷新后调用）；返回被剔除的数量。
  int retainExisting(Iterable<T> ids) {
    final Set<T> alive = ids.toSet();
    final int before = _selected.length;
    _selected.retainWhere(alive.contains);
    final int removed = before - _selected.length;
    if (removed > 0) {
      _notify();
    }
    return removed;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
